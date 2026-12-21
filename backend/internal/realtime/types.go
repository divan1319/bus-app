package realtime

import (
	"context"
	"time"
)

// BusPosition matches the per-bus JSON schema emitted over SSE and REST snapshots.
type BusPosition struct {
	SessionID   string    `json:"session_id"`
	Lat         float64   `json:"lat"`
	Lng         float64   `json:"lng"`
	Speed       float64   `json:"speed"`
	Heading     float64   `json:"heading"`
	UpdatedAt   time.Time `json:"updated_at"`
	ReportCount int       `json:"report_count"`
	Confidence  string    `json:"confidence"`
}

// PositionsPayload is the JSON data body for SSE "snapshot" and "positions" events.
type PositionsPayload struct {
	VariantID int64         `json:"variant_id"`
	ServerTS  string        `json:"server_ts"`
	Buses     []BusPosition `json:"buses"`
}

// StreamEvent wraps an SSE event name and its JSON payload.
type StreamEvent struct {
	Type    string
	Payload PositionsPayload
}

// PositionReader loads active bus positions for a route variant.
type PositionReader interface {
	ListActiveByVariant(ctx context.Context, variantID int64) ([]BusPosition, error)
}

// VariantChecker verifies whether a route variant exists and is active.
type VariantChecker interface {
	VariantExists(ctx context.Context, variantID int64) (bool, error)
}

// Subscription represents an active Pub/Sub channel subscription.
type Subscription interface {
	Channel() <-chan string
	Close() error
}

// PubSubSource creates lazy Pub/Sub subscriptions for variant notification channels.
type PubSubSource interface {
	Subscribe(ctx context.Context, channel string) (Subscription, error)
}
