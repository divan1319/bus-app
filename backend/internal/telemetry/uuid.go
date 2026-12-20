package telemetry

import (
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"

	"github.com/bus-app/backend/internal/telemetry/pipeline"
)

// ErrInvalidUUID is returned when a string is not a valid non-nil RFC 4122 UUID.
var ErrInvalidUUID = errors.New("invalid UUID")

// ParseUUID validates that s is a canonical 36-character hex UUID (8-4-4-4-12)
// and not the nil UUID, returning its lowercase canonical form.
func ParseUUID(s string) (string, error) {
	canonical, ok := pipeline.ParseUUID(s)
	if !ok {
		return "", ErrInvalidUUID
	}
	return canonical, nil
}

// NewUUIDv4 generates a random RFC 4122 version 4 UUID string.
func NewUUIDv4() (string, error) {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", fmt.Errorf("generate uuid v4: %w", err)
	}
	b[6] = (b[6] & 0x0f) | 0x40 // version 4
	b[8] = (b[8] & 0x3f) | 0x80 // variant 10
	return fmt.Sprintf("%s-%s-%s-%s-%s",
		hex.EncodeToString(b[0:4]),
		hex.EncodeToString(b[4:6]),
		hex.EncodeToString(b[6:8]),
		hex.EncodeToString(b[8:10]),
		hex.EncodeToString(b[10:16]),
	), nil
}
