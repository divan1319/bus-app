package pipeline

import (
	"context"
	"math"
	"time"
)

const earthRadiusMeters = 6371000.0

// Anchor records the reference position and start time for immobility tracking.
type Anchor struct {
	Lat   float64   `json:"lat"`
	Lng   float64   `json:"lng"`
	Since time.Time `json:"since"`
}

// AnchorStore persists per-session immobility anchors.
type AnchorStore interface {
	GetAnchor(ctx context.Context, sessionID string) (Anchor, bool, error)
	SetAnchor(ctx context.Context, sessionID string, anchor Anchor, ttl time.Duration) error
	DeleteAnchor(ctx context.Context, sessionID string) error
}

// SessionEvictor removes a paused/immobile session from active telemetry storage.
type SessionEvictor interface {
	DeleteSession(ctx context.Context, sessionID string) error
}

// ImmobilityStage tracks each session's movement relative to its anchor point
// and pauses (evicts) sessions that fail to move at least MinMoveMeters within MaxDuration.
type ImmobilityStage struct {
	store         AnchorStore
	evictor       SessionEvictor
	maxDuration   time.Duration
	minMoveMeters float64
	anchorTTL     time.Duration
	Now           func() time.Time
}

// NewImmobilityStage constructs an ImmobilityStage with safe defaults for anchorTTL.
func NewImmobilityStage(
	store AnchorStore,
	evictor SessionEvictor,
	maxDuration time.Duration,
	minMoveMeters float64,
	anchorTTL time.Duration,
) *ImmobilityStage {
	if maxDuration <= 0 {
		maxDuration = 180 * time.Second
	}
	if minMoveMeters <= 0 {
		minMoveMeters = 25.0
	}
	minAnchorTTL := maxDuration + 60*time.Second
	if anchorTTL < minAnchorTTL {
		anchorTTL = minAnchorTTL
	}
	return &ImmobilityStage{
		store:         store,
		evictor:       evictor,
		maxDuration:   maxDuration,
		minMoveMeters: minMoveMeters,
		anchorTTL:     anchorTTL,
		Now:           time.Now,
	}
}

// Process checks whether the ping has moved far enough from the session's anchor.
// If stationary for >= maxDuration, it evicts the session, deletes the anchor, and returns *ImmobileError.
func (s *ImmobilityStage) Process(ctx context.Context, ping *Ping) error {
	nowFn := s.Now
	if nowFn == nil {
		nowFn = time.Now
	}
	now := nowFn().UTC()

	anchor, found, err := s.store.GetAnchor(ctx, ping.SessionID)
	if err != nil {
		return err
	}
	if !found {
		return s.store.SetAnchor(ctx, ping.SessionID, Anchor{
			Lat:   ping.Lat,
			Lng:   ping.Lng,
			Since: now,
		}, s.anchorTTL)
	}

	dist := haversineMeters(anchor.Lat, anchor.Lng, ping.Lat, ping.Lng)
	if dist >= s.minMoveMeters {
		return s.store.SetAnchor(ctx, ping.SessionID, Anchor{
			Lat:   ping.Lat,
			Lng:   ping.Lng,
			Since: now,
		}, s.anchorTTL)
	}

	stationary := now.Sub(anchor.Since)
	if stationary >= s.maxDuration {
		if s.evictor != nil {
			if err := s.evictor.DeleteSession(ctx, ping.SessionID); err != nil {
				return err
			}
		}
		if err := s.store.DeleteAnchor(ctx, ping.SessionID); err != nil {
			return err
		}
		secs := int(stationary.Seconds())
		if secs < int(s.maxDuration.Seconds()) {
			secs = int(s.maxDuration.Seconds())
		}
		return &ImmobileError{
			StationarySeconds: secs,
			DistanceMeters:    dist,
		}
	}

	return nil
}

func haversineMeters(lat1, lng1, lat2, lng2 float64) float64 {
	rLat1 := lat1 * math.Pi / 180
	rLat2 := lat2 * math.Pi / 180
	dLat := (lat2 - lat1) * math.Pi / 180
	dLng := (lng2 - lng1) * math.Pi / 180

	sinLat := math.Sin(dLat / 2)
	sinLng := math.Sin(dLng / 2)
	h := sinLat*sinLat + math.Cos(rLat1)*math.Cos(rLat2)*sinLng*sinLng
	if h > 1 {
		h = 1
	}
	c := 2 * math.Atan2(math.Sqrt(h), math.Sqrt(1-h))
	return earthRadiusMeters * c
}
