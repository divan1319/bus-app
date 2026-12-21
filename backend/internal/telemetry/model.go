package telemetry

import (
	"fmt"
	"time"
)

// Ping represents a validated or incoming bus telemetry ping.
type Ping struct {
	SessionID string
	VariantID int64
	Lat       float64
	Lng       float64
	Speed     float64
	Heading   float64
	TS        time.Time
}

// StoredSession is the JSON record persisted at telemetry:session:{session_id}.
type StoredSession struct {
	SessionID string    `json:"session_id"`
	VariantID int64     `json:"variant_id"`
	Lat       float64   `json:"lat"`
	Lng       float64   `json:"lng"`
	Speed     float64   `json:"speed"`
	Heading   float64   `json:"heading"`
	UpdatedAt time.Time `json:"updated_at"`
}

// ActiveBus represents an active bus location returned from Redis.
type ActiveBus struct {
	SessionID string    `json:"session_id"`
	Lat       float64   `json:"lat"`
	Lng       float64   `json:"lng"`
	Speed     float64   `json:"speed"`
	Heading   float64   `json:"heading"`
	UpdatedAt time.Time `json:"updated_at"`
}

// SessionKey returns the Redis key storing a session's latest telemetry JSON.
func SessionKey(sessionID string) string {
	return "telemetry:session:" + sessionID
}

// VariantZSetKey returns the Redis ZSET key indexing active sessions for a variant.
func VariantZSetKey(variantID int64) string {
	return fmt.Sprintf("telemetry:variant:%d", variantID)
}

// RateLimitKey returns the Redis key enforcing per-session ping throttling.
func RateLimitKey(sessionID string) string {
	return "telemetry:ratelimit:" + sessionID
}

// AnchorKey returns the Redis key storing a session's immobility anchor JSON.
func AnchorKey(sessionID string) string {
	return "telemetry:anchor:" + sessionID
}

// VariantChannel returns the Redis Pub/Sub channel notifying subscribers of variant updates.
func VariantChannel(variantID int64) string {
	return fmt.Sprintf("pubsub:variant:%d", variantID)
}
