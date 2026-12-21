package realtime_test

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/bus-app/backend/internal/httpapi"
	"github.com/bus-app/backend/internal/realtime"
)

type fakePositionReader struct {
	mu    sync.RWMutex
	buses map[int64][]realtime.BusPosition
}

func newFakePositionReader() *fakePositionReader {
	return &fakePositionReader{
		buses: make(map[int64][]realtime.BusPosition),
	}
}

func (f *fakePositionReader) set(variantID int64, buses []realtime.BusPosition) {
	f.mu.Lock()
	defer f.mu.Unlock()
	copied := make([]realtime.BusPosition, len(buses))
	copy(copied, buses)
	f.buses[variantID] = copied
}

func (f *fakePositionReader) ListActiveByVariant(_ context.Context, variantID int64) ([]realtime.BusPosition, error) {
	f.mu.RLock()
	defer f.mu.RUnlock()
	src := f.buses[variantID]
	out := make([]realtime.BusPosition, len(src))
	copy(out, src)
	return out, nil
}

type fakeSubscription struct {
	ch        chan string
	closeOnce sync.Once
	closed    atomic.Bool
}

func (s *fakeSubscription) Channel() <-chan string { return s.ch }

func (s *fakeSubscription) Close() error {
	s.closeOnce.Do(func() {
		s.closed.Store(true)
		close(s.ch)
	})
	return nil
}

type fakePubSub struct {
	mu      sync.Mutex
	subs    map[string][]*fakeSubscription
	created atomic.Int64
	closed  atomic.Int64
}

func newFakePubSub() *fakePubSub {
	return &fakePubSub{subs: make(map[string][]*fakeSubscription)}
}

func (p *fakePubSub) Subscribe(_ context.Context, channel string) (realtime.Subscription, error) {
	sub := &fakeSubscription{ch: make(chan string, 16)}
	p.mu.Lock()
	p.subs[channel] = append(p.subs[channel], sub)
	p.mu.Unlock()
	p.created.Add(1)
	return &trackedSub{fakeSubscription: sub, onClose: func() {
		p.closed.Add(1)
	}}, nil
}

type trackedSub struct {
	*fakeSubscription
	onCloseOnce sync.Once
	onClose     func()
}

func (t *trackedSub) Close() error {
	err := t.fakeSubscription.Close()
	t.onCloseOnce.Do(t.onClose)
	return err
}

func (p *fakePubSub) publish(channel, payload string) {
	p.mu.Lock()
	list := append([]*fakeSubscription(nil), p.subs[channel]...)
	p.mu.Unlock()
	for _, s := range list {
		if s.closed.Load() {
			continue
		}
		select {
		case s.ch <- payload:
		default:
		}
	}
}

type fakeVariantChecker struct {
	exists map[int64]bool
}

func (f fakeVariantChecker) VariantExists(_ context.Context, variantID int64) (bool, error) {
	return f.exists[variantID], nil
}

func discardLogger() *slog.Logger {
	return slog.New(slog.NewTextHandler(io.Discard, nil))
}

func waitForEvent(t *testing.T, ch <-chan realtime.StreamEvent, timeout time.Duration) realtime.StreamEvent {
	t.Helper()
	select {
	case evt, ok := <-ch:
		if !ok {
			t.Fatalf("channel closed unexpectedly while waiting for event")
		}
		return evt
	case <-time.After(timeout):
		t.Fatalf("timed out waiting for event after %v", timeout)
		return realtime.StreamEvent{}
	}
}

func TestHubLazySubscribePublishAndUnsubscribe(t *testing.T) {
	reader := newFakePositionReader()
	ps := newFakePubSub()
	hub := realtime.NewHub(reader, ps, realtime.HubConfig{
		SweepInterval: time.Hour,
		BufferSize:    8,
		Logger:        discardLogger(),
	})
	defer hub.Close()

	now := time.Now().UTC().Truncate(time.Second)
	reader.set(1, []realtime.BusPosition{{
		SessionID: "bus-1",
		Lat:       13.7,
		Lng:       -89.2,
		Speed:     7.5,
		Heading:   90,
		UpdatedAt: now,
	}})

	if ps.created.Load() != 0 {
		t.Fatalf("expected 0 lazy subscriptions before first client, got %d", ps.created.Load())
	}

	ch1, init1, unsub1, err := hub.Subscribe(context.Background(), 1)
	if err != nil {
		t.Fatalf("subscribe 1 failed: %v", err)
	}
	if init1.Type != "snapshot" || len(init1.Payload.Buses) != 1 || init1.Payload.Buses[0].SessionID != "bus-1" {
		t.Fatalf("unexpected initial snapshot: %+v", init1)
	}

	ch2, _, unsub2, err := hub.Subscribe(context.Background(), 1)
	if err != nil {
		t.Fatalf("subscribe 2 failed: %v", err)
	}

	// Wait briefly for lazy watcher to attach to fake Pub/Sub.
	deadline := time.Now().Add(time.Second)
	for ps.created.Load() == 0 && time.Now().Before(deadline) {
		time.Sleep(5 * time.Millisecond)
	}
	if ps.created.Load() != 1 {
		t.Fatalf("expected exactly 1 shared pubsub subscription for variant 1, got %d", ps.created.Load())
	}

	reader.set(1, []realtime.BusPosition{{
		SessionID: "bus-1",
		Lat:       13.701,
		Lng:       -89.202,
		Speed:     8.2,
		Heading:   95,
		UpdatedAt: now.Add(10 * time.Second),
	}})
	ps.publish("pubsub:variant:1", "update")

	evt1 := waitForEvent(t, ch1, time.Second)
	evt2 := waitForEvent(t, ch2, time.Second)
	if evt1.Type != "positions" || evt1.Payload.Buses[0].Lat != 13.701 {
		t.Fatalf("unexpected evt1: %+v", evt1)
	}
	if evt2.Type != "positions" || evt2.Payload.Buses[0].Lat != 13.701 {
		t.Fatalf("unexpected evt2: %+v", evt2)
	}

	// Unsubscribing one client keeps watcher alive.
	unsub1()
	if hub.ActiveVariants() != 1 {
		t.Fatalf("expected variant 1 still active with 1 subscriber, got %d", hub.ActiveVariants())
	}
	unsub1() // idempotent

	// Unsubscribing last client tears down watcher and closes subscription.
	unsub2()
	if hub.ActiveVariants() != 0 {
		t.Fatalf("expected 0 active variants after last unsubscribe, got %d", hub.ActiveVariants())
	}
	deadline = time.Now().Add(time.Second)
	for ps.closed.Load() < 1 && time.Now().Before(deadline) {
		time.Sleep(5 * time.Millisecond)
	}
	if ps.closed.Load() != 1 {
		t.Fatalf("expected pubsub subscription closed when last subscriber left, got %d", ps.closed.Load())
	}
}

func TestHubTTLExpirySweep(t *testing.T) {
	reader := newFakePositionReader()
	ps := newFakePubSub()
	hub := realtime.NewHub(reader, ps, realtime.HubConfig{
		SweepInterval: 30 * time.Millisecond,
		BufferSize:    8,
		Logger:        discardLogger(),
	})
	defer hub.Close()

	reader.set(7, []realtime.BusPosition{{
		SessionID: "expiring-bus",
		Lat:       13.69,
		Lng:       -89.22,
		Speed:     5.0,
		Heading:   180,
		UpdatedAt: time.Now().UTC(),
	}})

	ch, initEvt, unsub, err := hub.Subscribe(context.Background(), 7)
	if err != nil {
		t.Fatalf("subscribe failed: %v", err)
	}
	defer unsub()
	if len(initEvt.Payload.Buses) != 1 {
		t.Fatalf("expected 1 initial bus, got %d", len(initEvt.Payload.Buses))
	}

	// Simulate TTL expiry without any Pub/Sub message.
	reader.set(7, nil)

	evt := waitForEvent(t, ch, time.Second)
	if evt.Type != "positions" || len(evt.Payload.Buses) != 0 {
		t.Fatalf("expected empty positions event from TTL sweep, got %+v", evt)
	}
}

func TestHubSlowSubscriberDoesNotBlockFast(t *testing.T) {
	reader := newFakePositionReader()
	ps := newFakePubSub()
	hub := realtime.NewHub(reader, ps, realtime.HubConfig{
		SweepInterval: time.Hour,
		BufferSize:    2,
		Logger:        discardLogger(),
	})
	defer hub.Close()

	_, _, slowUnsub, err := hub.Subscribe(context.Background(), 2)
	if err != nil {
		t.Fatalf("slow subscribe failed: %v", err)
	}
	defer slowUnsub()

	fastCh, _, fastUnsub, err := hub.Subscribe(context.Background(), 2)
	if err != nil {
		t.Fatalf("fast subscribe failed: %v", err)
	}
	defer fastUnsub()

	deadline := time.Now().Add(time.Second)
	for ps.created.Load() == 0 && time.Now().Before(deadline) {
		time.Sleep(5 * time.Millisecond)
	}

	const total = 10
	for i := 1; i <= total; i++ {
		reader.set(2, []realtime.BusPosition{{
			SessionID: "bus-fast",
			Lat:       13.7 + float64(i)*0.001,
			Lng:       -89.2,
			Speed:     6,
			Heading:   0,
			UpdatedAt: time.Now().UTC(),
		}})
		ps.publish("pubsub:variant:2", "update")
		evt := waitForEvent(t, fastCh, time.Second)
		if evt.Type != "positions" {
			t.Fatalf("expected positions event, got %s", evt.Type)
		}
	}
}

func TestHubConcurrentAccessAndClose(t *testing.T) {
	reader := newFakePositionReader()
	ps := newFakePubSub()
	hub := realtime.NewHub(reader, ps, realtime.HubConfig{
		SweepInterval: 15 * time.Millisecond,
		BufferSize:    4,
		Logger:        discardLogger(),
	})

	var wg sync.WaitGroup
	for i := 0; i < 12; i++ {
		wg.Add(1)
		go func(id int) {
			defer wg.Done()
			variantID := int64((id % 3) + 1)
			ch, _, unsub, err := hub.Subscribe(context.Background(), variantID)
			if err != nil {
				return
			}
			defer unsub()

			reader.set(variantID, []realtime.BusPosition{{
				SessionID: fmt.Sprintf("bus-%d", id),
				Lat:       13.7,
				Lng:       -89.2,
				UpdatedAt: time.Now().UTC(),
			}})
			ps.publish(fmt.Sprintf("pubsub:variant:%d", variantID), "update")

			select {
			case <-ch:
			case <-time.After(40 * time.Millisecond):
			}
		}(i)
	}

	time.Sleep(50 * time.Millisecond)
	hub.Close()
	hub.Close() // idempotent
	wg.Wait()

	if _, _, _, err := hub.Subscribe(context.Background(), 1); err != realtime.ErrHubClosed {
		t.Fatalf("expected ErrHubClosed after Close, got %v", err)
	}
}

func TestSSEHandlerValidationAndStreaming(t *testing.T) {
	reader := newFakePositionReader()
	ps := newFakePubSub()
	hub := realtime.NewHub(reader, ps, realtime.HubConfig{
		SweepInterval: time.Hour,
		BufferSize:    8,
		Logger:        discardLogger(),
	})
	defer hub.Close()

	checker := fakeVariantChecker{exists: map[int64]bool{1: true}}
	sse := realtime.NewSSEHandler(hub, checker, 40*time.Millisecond, discardLogger())
	router := httpapi.NewRouter(httpapi.RouterDeps{
		Logger:      discardLogger(),
		RouteStream: sse.HandleStream,
	})
	srv := httptest.NewServer(router)
	defer srv.Close()

	t.Run("invalid variantId returns 400", func(t *testing.T) {
		resp, err := http.Get(srv.URL + "/api/v1/routes/abc/stream")
		if err != nil {
			t.Fatalf("request failed: %v", err)
		}
		defer resp.Body.Close()
		if resp.StatusCode != http.StatusBadRequest {
			t.Fatalf("expected 400, got %d", resp.StatusCode)
		}
	})

	t.Run("missing variant returns 404 before SSE headers", func(t *testing.T) {
		resp, err := http.Get(srv.URL + "/api/v1/routes/999/stream")
		if err != nil {
			t.Fatalf("request failed: %v", err)
		}
		defer resp.Body.Close()
		if resp.StatusCode != http.StatusNotFound {
			t.Fatalf("expected 404, got %d", resp.StatusCode)
		}
		if ct := resp.Header.Get("Content-Type"); strings.Contains(ct, "text/event-stream") {
			t.Fatalf("expected JSON error content-type, got %q", ct)
		}
	})

	t.Run("streams snapshot, positions, and keepalive", func(t *testing.T) {
		reader.set(1, []realtime.BusPosition{{
			SessionID: "bus-sse",
			Lat:       13.6985,
			Lng:       -89.2240,
			Speed:     8.4,
			Heading:   275,
			UpdatedAt: time.Now().UTC().Truncate(time.Second),
		}})

		ctx, cancel := context.WithCancel(context.Background())
		defer cancel()
		req, _ := http.NewRequestWithContext(ctx, http.MethodGet, srv.URL+"/api/v1/routes/1/stream", nil)
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatalf("stream request failed: %v", err)
		}
		defer resp.Body.Close()

		if resp.StatusCode != http.StatusOK {
			t.Fatalf("expected 200, got %d", resp.StatusCode)
		}
		if ct := resp.Header.Get("Content-Type"); ct != "text/event-stream" {
			t.Fatalf("unexpected Content-Type: %q", ct)
		}
		if resp.Header.Get("X-Accel-Buffering") != "no" {
			t.Fatalf("expected X-Accel-Buffering=no, got %q", resp.Header.Get("X-Accel-Buffering"))
		}

		sc := bufio.NewScanner(resp.Body)
		if !sc.Scan() || sc.Text() != "event: snapshot" {
			t.Fatalf("expected event: snapshot, got %q", sc.Text())
		}
		if !sc.Scan() || !strings.HasPrefix(sc.Text(), "data: ") {
			t.Fatalf("expected data line, got %q", sc.Text())
		}
		var snap realtime.PositionsPayload
		if err := json.Unmarshal([]byte(strings.TrimPrefix(sc.Text(), "data: ")), &snap); err != nil {
			t.Fatalf("invalid snapshot JSON: %v", err)
		}
		if snap.VariantID != 1 || len(snap.Buses) != 1 || snap.Buses[0].SessionID != "bus-sse" {
			t.Fatalf("unexpected snapshot payload: %+v", snap)
		}

		// Wait for lazy subscription, publish an update, expect positions + keepalive.
		deadline := time.Now().Add(time.Second)
		for ps.created.Load() == 0 && time.Now().Before(deadline) {
			time.Sleep(5 * time.Millisecond)
		}
		reader.set(1, []realtime.BusPosition{{
			SessionID: "bus-sse",
			Lat:       13.6999,
			Lng:       -89.2255,
			Speed:     9.0,
			Heading:   280,
			UpdatedAt: time.Now().UTC().Truncate(time.Second),
		}})
		ps.publish("pubsub:variant:1", "update")

		var sawPositions, sawKeepalive bool
		readDeadline := time.After(time.Second)
		lines := make(chan string, 32)
		go func() {
			for sc.Scan() {
				lines <- sc.Text()
			}
			close(lines)
		}()

		for !(sawPositions && sawKeepalive) {
			select {
			case line, ok := <-lines:
				if !ok {
					t.Fatalf("stream ended early (sawPositions=%v sawKeepalive=%v)", sawPositions, sawKeepalive)
				}
				if line == "event: positions" {
					sawPositions = true
				}
				if line == ": keepalive" {
					sawKeepalive = true
				}
			case <-readDeadline:
				t.Fatalf("timed out waiting for SSE lines (sawPositions=%v sawKeepalive=%v)", sawPositions, sawKeepalive)
			}
		}

		cancel()
		deadline = time.Now().Add(time.Second)
		for hub.ActiveVariants() != 0 && time.Now().Before(deadline) {
			time.Sleep(10 * time.Millisecond)
		}
		if hub.ActiveVariants() != 0 {
			t.Fatalf("expected hub to clean up after client disconnect, active=%d", hub.ActiveVariants())
		}
	})
}

func TestSnapshotHandlerWithClustering(t *testing.T) {
	reader := newFakePositionReader()
	ps := newFakePubSub()
	hub := realtime.NewHub(reader, ps, realtime.HubConfig{
		SweepInterval: time.Hour,
		Clusterer:     realtime.NewProximityClusterer(60, 45, 5),
		Logger:        discardLogger(),
	})
	defer hub.Close()

	now := time.Now().UTC().Truncate(time.Second)
	reader.set(1, []realtime.BusPosition{
		{SessionID: "550e8400-1111", Lat: 13.69850, Lng: -89.22400, Speed: 8.0, Heading: 270, UpdatedAt: now},
		{SessionID: "660e8400-2222", Lat: 13.69855, Lng: -89.22405, Speed: 8.5, Heading: 275, UpdatedAt: now.Add(2 * time.Second)},
		{SessionID: "770e8400-3333", Lat: 13.69852, Lng: -89.22402, Speed: 8.2, Heading: 268, UpdatedAt: now.Add(3 * time.Second)},
		{SessionID: "solo-bus-0001", Lat: 13.70500, Lng: -89.21000, Speed: 6.0, Heading: 90, UpdatedAt: now},
	})

	checker := fakeVariantChecker{exists: map[int64]bool{1: true}}
	sse := realtime.NewSSEHandler(hub, checker, 15*time.Second, discardLogger())
	router := httpapi.NewRouter(httpapi.RouterDeps{
		Logger:     discardLogger(),
		RouteBuses: sse.HandleSnapshot,
	})

	t.Run("invalid variantId returns 400", func(t *testing.T) {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/api/v1/routes/bad/buses", nil)
		router.ServeHTTP(rec, req)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("expected 400, got %d", rec.Code)
		}
	})

	t.Run("missing variant returns 404", func(t *testing.T) {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/api/v1/routes/999/buses", nil)
		router.ServeHTTP(rec, req)
		if rec.Code != http.StatusNotFound {
			t.Fatalf("expected 404, got %d", rec.Code)
		}
	})

	t.Run("returns clustered buses with report_count and confidence", func(t *testing.T) {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(http.MethodGet, "/api/v1/routes/1/buses", nil)
		router.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
		}
		var payload realtime.PositionsPayload
		if err := json.Unmarshal(rec.Body.Bytes(), &payload); err != nil {
			t.Fatalf("decode snapshot: %v", err)
		}
		if payload.VariantID != 1 || payload.ServerTS == "" || len(payload.Buses) != 2 {
			t.Fatalf("expected 2 buses (1 cluster + 1 solo), got %+v", payload)
		}
		if payload.Buses[0].SessionID != "cluster-550e8400" || payload.Buses[0].ReportCount != 3 || payload.Buses[0].Confidence != "high" {
			t.Fatalf("unexpected cluster bus: %+v", payload.Buses[0])
		}
		if payload.Buses[1].SessionID != "solo-bus-0001" || payload.Buses[1].ReportCount != 1 || payload.Buses[1].Confidence != "low" {
			t.Fatalf("unexpected solo bus: %+v", payload.Buses[1])
		}
	})
}
