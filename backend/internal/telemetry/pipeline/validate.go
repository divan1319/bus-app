package pipeline

import (
	"context"
	"math"
	"strings"
	"time"
)

const nilUUID = "00000000-0000-0000-0000-000000000000"

// ParseUUID validates that s is a canonical 36-character hex UUID (8-4-4-4-12)
// and not the nil UUID, returning its lowercase canonical representation.
func ParseUUID(s string) (string, bool) {
	s = strings.TrimSpace(s)
	if len(s) != 36 {
		return "", false
	}
	if s[8] != '-' || s[13] != '-' || s[18] != '-' || s[23] != '-' {
		return "", false
	}
	for i := 0; i < len(s); i++ {
		if i == 8 || i == 13 || i == 18 || i == 23 {
			continue
		}
		c := s[i]
		isHex := (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')
		if !isHex {
			return "", false
		}
	}
	lower := strings.ToLower(s)
	if lower == nilUUID {
		return "", false
	}
	return lower, true
}

// ValidateStage validates ping field formats and ranges and defaults TS if zero.
type ValidateStage struct {
	Now func() time.Time
}

// NewValidateStage creates a ValidateStage using time.Now for missing timestamps.
func NewValidateStage() *ValidateStage {
	return &ValidateStage{Now: time.Now}
}

// Process validates and normalizes ping in place.
func (s *ValidateStage) Process(_ context.Context, ping *Ping) error {
	canonicalID, ok := ParseUUID(ping.SessionID)
	if !ok {
		return &ValidationError{Message: "session_id must be a valid non-nil UUID"}
	}
	ping.SessionID = canonicalID

	if ping.VariantID <= 0 {
		return &ValidationError{Message: "variant_id must be a positive integer"}
	}
	if math.IsNaN(ping.Lat) || math.IsInf(ping.Lat, 0) || ping.Lat < -90 || ping.Lat > 90 {
		return &ValidationError{Message: "lat must be between -90 and 90"}
	}
	if math.IsNaN(ping.Lng) || math.IsInf(ping.Lng, 0) || ping.Lng < -180 || ping.Lng > 180 {
		return &ValidationError{Message: "lng must be between -180 and 180"}
	}
	if math.IsNaN(ping.Speed) || math.IsInf(ping.Speed, 0) || ping.Speed < 0 {
		return &ValidationError{Message: "speed must be a non-negative number"}
	}
	if math.IsNaN(ping.Heading) || math.IsInf(ping.Heading, 0) || ping.Heading < 0 || ping.Heading > 360 {
		return &ValidationError{Message: "heading must be between 0 and 360"}
	}

	if ping.TS.IsZero() {
		nowFn := s.Now
		if nowFn == nil {
			nowFn = time.Now
		}
		ping.TS = nowFn().UTC()
	} else {
		ping.TS = ping.TS.UTC()
	}
	return nil
}
