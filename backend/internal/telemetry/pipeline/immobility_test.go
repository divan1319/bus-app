package pipeline_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/bus-app/backend/internal/telemetry/pipeline"
)

type fakeAnchorStore struct {
	anchors     map[string]pipeline.Anchor
	getErr      error
	setErr      error
	delErr      error
	setCalls    int
	delCalls    int
	lastSetTTL  time.Duration
	lastDeleted string
}

func newFakeAnchorStore() *fakeAnchorStore {
	return &fakeAnchorStore{anchors: make(map[string]pipeline.Anchor)}
}

func (s *fakeAnchorStore) GetAnchor(_ context.Context, sessionID string) (pipeline.Anchor, bool, error) {
	if s.getErr != nil {
		return pipeline.Anchor{}, false, s.getErr
	}
	a, ok := s.anchors[sessionID]
	return a, ok, nil
}

func (s *fakeAnchorStore) SetAnchor(_ context.Context, sessionID string, anchor pipeline.Anchor, ttl time.Duration) error {
	s.setCalls++
	s.lastSetTTL = ttl
	if s.setErr != nil {
		return s.setErr
	}
	s.anchors[sessionID] = anchor
	return nil
}

func (s *fakeAnchorStore) DeleteAnchor(_ context.Context, sessionID string) error {
	s.delCalls++
	s.lastDeleted = sessionID
	if s.delErr != nil {
		return s.delErr
	}
	delete(s.anchors, sessionID)
	return nil
}

type fakeEvictor struct {
	evicted []string
	err     error
}

func (e *fakeEvictor) DeleteSession(_ context.Context, sessionID string) error {
	e.evicted = append(e.evicted, sessionID)
	return e.err
}

func TestImmobilityStage(t *testing.T) {
	base := time.Date(2026, 12, 21, 1, 0, 0, 0, time.UTC)

	t.Run("first ping sets anchor with safe ttl", func(t *testing.T) {
		store := newFakeAnchorStore()
		evictor := &fakeEvictor{}
		stage := pipeline.NewImmobilityStage(store, evictor, 180*time.Second, 25.0, 120*time.Second)
		stage.Now = func() time.Time { return base }

		p := validPing()
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if store.setCalls != 1 {
			t.Fatalf("expected 1 SetAnchor call, got %d", store.setCalls)
		}
		if store.lastSetTTL != 240*time.Second {
			t.Fatalf("expected anchor TTL clamped to maxDuration+60s (240s), got %v", store.lastSetTTL)
		}
		a := store.anchors[testUUID]
		if a.Lat != p.Lat || a.Lng != p.Lng || !a.Since.Equal(base) {
			t.Fatalf("unexpected anchor stored: %+v", a)
		}
	})

	t.Run("small drift under max duration passes without resetting anchor", func(t *testing.T) {
		store := newFakeAnchorStore()
		evictor := &fakeEvictor{}
		stage := pipeline.NewImmobilityStage(store, evictor, 180*time.Second, 25.0, 240*time.Second)

		now := base
		stage.Now = func() time.Time { return now }

		p := validPing()
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("first ping failed: %v", err)
		}

		// Move ~11 meters north (< 25m) after 179 seconds (< 180s).
		now = base.Add(179 * time.Second)
		p.Lat += 0.0001
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("second ping should pass, got %v", err)
		}
		if store.setCalls != 1 {
			t.Fatalf("anchor should not reset on small drift, setCalls=%d", store.setCalls)
		}
		if len(evictor.evicted) != 0 {
			t.Fatalf("session must not be evicted before maxDuration")
		}
	})

	t.Run("movement >= minMoveMeters resets anchor", func(t *testing.T) {
		store := newFakeAnchorStore()
		evictor := &fakeEvictor{}
		stage := pipeline.NewImmobilityStage(store, evictor, 180*time.Second, 25.0, 240*time.Second)

		now := base
		stage.Now = func() time.Time { return now }

		p := validPing()
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("first ping failed: %v", err)
		}

		// Move ~33 meters north (>= 25m) after 200 seconds.
		now = base.Add(200 * time.Second)
		p.Lat += 0.0003
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("moved ping should pass, got %v", err)
		}
		if store.setCalls != 2 {
			t.Fatalf("expected anchor reset, setCalls=%d", store.setCalls)
		}
		if !store.anchors[testUUID].Since.Equal(now) {
			t.Fatalf("expected anchor Since updated to %v, got %v", now, store.anchors[testUUID].Since)
		}
	})

	t.Run("stationary >= maxDuration evicts session, deletes anchor, and returns ImmobileError", func(t *testing.T) {
		store := newFakeAnchorStore()
		evictor := &fakeEvictor{}
		stage := pipeline.NewImmobilityStage(store, evictor, 180*time.Second, 25.0, 240*time.Second)

		now := base
		stage.Now = func() time.Time { return now }

		p := validPing()
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("first ping failed: %v", err)
		}

		// Stay within ~11 meters for 185 seconds.
		now = base.Add(185 * time.Second)
		p.Lat += 0.0001
		err := stage.Process(context.Background(), &p)
		if !errors.Is(err, pipeline.ErrImmobile) {
			t.Fatalf("expected ErrImmobile, got %v", err)
		}
		var immErr *pipeline.ImmobileError
		if !errors.As(err, &immErr) {
			t.Fatalf("expected *ImmobileError, got %T", err)
		}
		if immErr.StationarySeconds != 185 {
			t.Fatalf("expected StationarySeconds=185, got %d", immErr.StationarySeconds)
		}
		if immErr.DistanceMeters <= 0 || immErr.DistanceMeters >= 25.0 {
			t.Fatalf("unexpected DistanceMeters: %v", immErr.DistanceMeters)
		}
		if len(evictor.evicted) != 1 || evictor.evicted[0] != testUUID {
			t.Fatalf("expected session evicted, got %v", evictor.evicted)
		}
		if store.delCalls != 1 || store.lastDeleted != testUUID {
			t.Fatalf("expected anchor deleted, delCalls=%d last=%q", store.delCalls, store.lastDeleted)
		}
	})

	t.Run("immobility short-circuits store stage in pipeline", func(t *testing.T) {
		store := newFakeAnchorStore()
		evictor := &fakeEvictor{}
		pingStore := &fakeStore{}
		now := base

		imm := pipeline.NewImmobilityStage(store, evictor, 180*time.Second, 25.0, 240*time.Second)
		imm.Now = func() time.Time { return now }

		pipe := pipeline.New(
			&pipeline.ValidateStage{Now: func() time.Time { return now }},
			pipeline.NewRateLimitStage(&fakeRateLimiter{allowed: true}, 10*time.Second),
			pipeline.NewCorridorStage(&fakeCorridor{dist: 10, exists: true}, 100),
			imm,
			pipeline.NewStoreStage(pingStore, 120*time.Second),
		)

		p := validPing()
		if err := pipe.Run(context.Background(), &p); err != nil {
			t.Fatalf("first run failed: %v", err)
		}
		now = base.Add(190 * time.Second)
		err := pipe.Run(context.Background(), &p)
		if !errors.Is(err, pipeline.ErrImmobile) {
			t.Fatalf("expected ErrImmobile, got %v", err)
		}
		if pingStore.calls != 1 {
			t.Fatalf("expected store skipped on immobile ping, calls=%d", pingStore.calls)
		}
	})
}
