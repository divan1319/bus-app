package telemetry

import "github.com/bus-app/backend/internal/httpapi"

// PingRequest is the JSON request body for POST /api/v1/telemetry/ping.
// Numeric fields use pointers so missing fields are rejected with validation_error
// instead of silently defaulting to zero values.
type PingRequest struct {
	SessionID string   `json:"session_id"`
	VariantID int64    `json:"variant_id"`
	Lat       *float64 `json:"lat"`
	Lng       *float64 `json:"lng"`
	Speed     *float64 `json:"speed"`
	Heading   *float64 `json:"heading"`
	TS        string   `json:"ts,omitempty"`
}

// PingAcceptedResponse is the 200 OK JSON body for POST /api/v1/telemetry/ping.
type PingAcceptedResponse struct {
	Status     string `json:"status"`
	SessionID  string `json:"session_id"`
	VariantID  int64  `json:"variant_id"`
	TTLSeconds int    `json:"ttl_seconds"`
	ServerTS   string `json:"server_ts"`
}

// OffRouteResponse is the 422 Unprocessable Entity JSON body when a ping is outside the corridor.
type OffRouteResponse struct {
	Status         string            `json:"status"`
	DistanceMeters float64           `json:"distance_meters"`
	Error          httpapi.ErrorBody `json:"error"`
}

// ImmobileResponse is the 422 Unprocessable Entity JSON body when a session is paused due to prolonged immobility.
type ImmobileResponse struct {
	Status            string            `json:"status"`
	StationarySeconds int               `json:"stationary_seconds"`
	Error             httpapi.ErrorBody `json:"error"`
}

// RateLimitedResponse is the 429 Too Many Requests JSON body when a session pings too frequently.
type RateLimitedResponse struct {
	Status            string            `json:"status"`
	RetryAfterSeconds int               `json:"retry_after_seconds"`
	Error             httpapi.ErrorBody `json:"error"`
}
