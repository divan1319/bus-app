package realtime

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"sync"
	"time"
)

const (
	defaultSweepInterval = 5 * time.Second
	defaultBufferSize    = 16
	defaultReadTimeout   = 3 * time.Second
	defaultRetryDelay    = 1 * time.Second
)

// ErrHubClosed is returned when subscribing to a Hub that has been closed.
var ErrHubClosed = errors.New("realtime hub is closed")

// HubConfig tunes Hub watcher intervals, buffers, clustering, and timeouts.
type HubConfig struct {
	SweepInterval time.Duration
	BufferSize    int
	ReadTimeout   time.Duration
	RetryDelay    time.Duration
	Clusterer     Clusterer
	Logger        *slog.Logger
	Now           func() time.Time
}

type variantRoom struct {
	subscribers     map[chan StreamEvent]struct{}
	cancel          context.CancelFunc
	hasFingerprint  bool
	lastFingerprint string
}

// Hub fans out variant position updates from Redis Pub/Sub and periodic TTL-expiry
// sweeps to connected SSE subscribers. Subscriptions to Pub/Sub are created lazily
// when the first subscriber joins a variant and torn down when the last one leaves.
type Hub struct {
	reader PositionReader
	pubsub PubSubSource
	cfg    HubConfig

	mu       sync.RWMutex
	closed   bool
	variants map[int64]*variantRoom
	wg       sync.WaitGroup
}

// NewHub constructs a Hub using reader for snapshots and pubsub for live notifications.
func NewHub(reader PositionReader, pubsub PubSubSource, cfg HubConfig) *Hub {
	if cfg.SweepInterval <= 0 {
		cfg.SweepInterval = defaultSweepInterval
	}
	if cfg.BufferSize <= 0 {
		cfg.BufferSize = defaultBufferSize
	}
	if cfg.ReadTimeout <= 0 {
		cfg.ReadTimeout = defaultReadTimeout
	}
	if cfg.RetryDelay <= 0 {
		cfg.RetryDelay = defaultRetryDelay
	}
	if cfg.Logger == nil {
		cfg.Logger = slog.Default()
	}
	if cfg.Now == nil {
		cfg.Now = time.Now
	}
	return &Hub{
		reader:   reader,
		pubsub:   pubsub,
		cfg:      cfg,
		variants: make(map[int64]*variantRoom),
	}
}

// Subscribe registers a new subscriber for variantID, starts the variant's lazy
// Pub/Sub watcher if needed, and returns the update channel, an initial snapshot
// event, and an idempotent unsubscribe callback.
func (h *Hub) Subscribe(ctx context.Context, variantID int64) (<-chan StreamEvent, StreamEvent, func(), error) {
	ch := make(chan StreamEvent, h.cfg.BufferSize)

	h.mu.Lock()
	if h.closed {
		h.mu.Unlock()
		close(ch)
		return nil, StreamEvent{}, func() {}, ErrHubClosed
	}

	room, exists := h.variants[variantID]
	if !exists {
		watchCtx, cancel := context.WithCancel(context.Background())
		room = &variantRoom{
			subscribers: make(map[chan StreamEvent]struct{}),
			cancel:      cancel,
		}
		h.variants[variantID] = room
		h.wg.Add(1)
		go h.runVariantWatcher(watchCtx, variantID, room)
	}
	room.subscribers[ch] = struct{}{}
	h.mu.Unlock()

	var once sync.Once
	unsubscribe := func() {
		once.Do(func() {
			h.removeSubscriber(variantID, room, ch)
		})
	}

	readCtx, cancelRead := context.WithTimeout(ctx, h.cfg.ReadTimeout)
	defer cancelRead()
	buses, err := h.reader.ListActiveByVariant(readCtx, variantID)
	if err != nil {
		unsubscribe()
		return nil, StreamEvent{}, func() {}, fmt.Errorf("load initial snapshot for variant %d: %w", variantID, err)
	}
	buses = h.processBuses(buses)
	fp := busesFingerprint(buses)

	h.mu.Lock()
	if cur, ok := h.variants[variantID]; ok && cur == room && !room.hasFingerprint {
		room.lastFingerprint = fp
		room.hasFingerprint = true
	}
	h.mu.Unlock()

	initial := StreamEvent{
		Type: "snapshot",
		Payload: PositionsPayload{
			VariantID: variantID,
			ServerTS:  h.cfg.Now().UTC().Format(time.RFC3339),
			Buses:     buses,
		},
	}

	return ch, initial, unsubscribe, nil
}

// Snapshot returns the current (clustered) active bus positions payload for variantID.
func (h *Hub) Snapshot(ctx context.Context, variantID int64) (PositionsPayload, error) {
	readCtx, cancel := context.WithTimeout(ctx, h.cfg.ReadTimeout)
	defer cancel()

	buses, err := h.reader.ListActiveByVariant(readCtx, variantID)
	if err != nil {
		return PositionsPayload{}, fmt.Errorf("load snapshot for variant %d: %w", variantID, err)
	}
	buses = h.processBuses(buses)
	return PositionsPayload{
		VariantID: variantID,
		ServerTS:  h.cfg.Now().UTC().Format(time.RFC3339),
		Buses:     buses,
	}, nil
}

// ActiveVariants returns the number of variants that currently have at least one subscriber.
func (h *Hub) ActiveVariants() int {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.variants)
}

// Close cancels all active variant watchers, closes all subscriber channels, and
// waits for background watcher goroutines to exit.
func (h *Hub) Close() {
	h.mu.Lock()
	if h.closed {
		h.mu.Unlock()
		h.wg.Wait()
		return
	}
	h.closed = true
	for variantID, room := range h.variants {
		room.cancel()
		for ch := range room.subscribers {
			delete(room.subscribers, ch)
			close(ch)
		}
		delete(h.variants, variantID)
	}
	h.mu.Unlock()

	h.wg.Wait()
}

func (h *Hub) removeSubscriber(variantID int64, room *variantRoom, ch chan StreamEvent) {
	h.mu.Lock()
	defer h.mu.Unlock()

	cur, ok := h.variants[variantID]
	if !ok || cur != room {
		return
	}
	if _, present := room.subscribers[ch]; present {
		delete(room.subscribers, ch)
		close(ch)
	}
	if len(room.subscribers) == 0 {
		room.cancel()
		delete(h.variants, variantID)
	}
}

func (h *Hub) runVariantWatcher(ctx context.Context, variantID int64, room *variantRoom) {
	defer h.wg.Done()

	channelName := fmt.Sprintf("pubsub:variant:%d", variantID)
	var sub Subscription
	var msgCh <-chan string
	defer func() {
		if sub != nil {
			_ = sub.Close()
		}
	}()

	trySubscribe := func() (Subscription, <-chan string) {
		if h.pubsub == nil {
			return nil, nil
		}
		s, err := h.pubsub.Subscribe(ctx, channelName)
		if err != nil {
			if ctx.Err() == nil {
				h.cfg.Logger.Warn("pubsub subscribe failed, will retry",
					"variant_id", variantID,
					"channel", channelName,
					"error", err,
				)
			}
			return nil, nil
		}
		return s, s.Channel()
	}

	sub, msgCh = trySubscribe()
	var retryTimer *time.Timer
	var retryCh <-chan time.Time
	defer func() {
		if retryTimer != nil {
			retryTimer.Stop()
		}
	}()

	scheduleRetry := func() {
		if retryTimer != nil {
			retryTimer.Stop()
		}
		retryTimer = time.NewTimer(h.cfg.RetryDelay)
		retryCh = retryTimer.C
	}

	if sub == nil && h.pubsub != nil && ctx.Err() == nil {
		scheduleRetry()
	}

	ticker := time.NewTicker(h.cfg.SweepInterval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return

		case <-retryCh:
			retryCh = nil
			sub, msgCh = trySubscribe()
			if sub == nil && ctx.Err() == nil {
				scheduleRetry()
			}

		case _, ok := <-msgCh:
			if !ok {
				if sub != nil {
					_ = sub.Close()
					sub = nil
				}
				msgCh = nil
				if ctx.Err() == nil {
					scheduleRetry()
				}
				continue
			}
			h.refreshAndBroadcast(ctx, variantID, room, true)

		case <-ticker.C:
			h.refreshAndBroadcast(ctx, variantID, room, false)
		}
	}
}

func (h *Hub) refreshAndBroadcast(ctx context.Context, variantID int64, room *variantRoom, force bool) {
	readCtx, cancel := context.WithTimeout(ctx, h.cfg.ReadTimeout)
	buses, err := h.reader.ListActiveByVariant(readCtx, variantID)
	cancel()
	if err != nil {
		if ctx.Err() == nil {
			h.cfg.Logger.Warn("list active buses failed", "variant_id", variantID, "error", err)
		}
		return
	}
	buses = h.processBuses(buses)
	fp := busesFingerprint(buses)

	h.mu.Lock()
	cur, ok := h.variants[variantID]
	if h.closed || !ok || cur != room {
		h.mu.Unlock()
		return
	}
	if !force && room.hasFingerprint && room.lastFingerprint == fp {
		h.mu.Unlock()
		return
	}
	room.lastFingerprint = fp
	room.hasFingerprint = true

	evt := StreamEvent{
		Type: "positions",
		Payload: PositionsPayload{
			VariantID: variantID,
			ServerTS:  h.cfg.Now().UTC().Format(time.RFC3339),
			Buses:     buses,
		},
	}

	// Non-blocking fan-out so slow clients never stall the hub or other subscribers.
	for ch := range room.subscribers {
		select {
		case ch <- evt:
		default:
		}
	}
	h.mu.Unlock()
}

func (h *Hub) processBuses(buses []BusPosition) []BusPosition {
	if h.cfg.Clusterer != nil {
		return nonNilBuses(h.cfg.Clusterer.Cluster(buses))
	}
	if len(buses) == 0 {
		return []BusPosition{}
	}
	out := make([]BusPosition, len(buses))
	for i, b := range buses {
		if b.ReportCount < 1 {
			b.ReportCount = 1
		}
		if b.Confidence == "" {
			b.Confidence = ConfidenceForCount(b.ReportCount)
		}
		out[i] = b
	}
	return out
}

func nonNilBuses(buses []BusPosition) []BusPosition {
	if buses == nil {
		return []BusPosition{}
	}
	return buses
}

func busesFingerprint(buses []BusPosition) string {
	b, _ := json.Marshal(buses)
	return string(b)
}
