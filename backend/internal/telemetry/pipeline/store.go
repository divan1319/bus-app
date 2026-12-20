package pipeline

import (
	"context"
	"fmt"
	"time"
)

// Store persists accepted pings and notifies realtime subscribers.
type Store interface {
	SavePing(ctx context.Context, ping Ping, ttl time.Duration) error
}

// StoreStage writes accepted telemetry pings to the backing store with a TTL.
type StoreStage struct {
	store Store
	ttl   time.Duration
}

// NewStoreStage creates a StoreStage persisting pings with the given TTL.
func NewStoreStage(store Store, ttl time.Duration) *StoreStage {
	return &StoreStage{
		store: store,
		ttl:   ttl,
	}
}

// Process persists ping via the configured Store.
func (s *StoreStage) Process(ctx context.Context, ping *Ping) error {
	if err := s.store.SavePing(ctx, *ping, s.ttl); err != nil {
		return fmt.Errorf("store ping: %w", err)
	}
	return nil
}
