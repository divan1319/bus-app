package pipeline

import (
	"context"
	"fmt"
	"time"
)

// RateLimiter checks and consumes a session's ping throttle slot.
type RateLimiter interface {
	CheckRateLimit(ctx context.Context, sessionID string, minInterval time.Duration) (allowed bool, retryAfterSeconds int, err error)
}

// RateLimitStage enforces a minimum interval between pings for the same session.
type RateLimitStage struct {
	limiter     RateLimiter
	minInterval time.Duration
}

// NewRateLimitStage creates a RateLimitStage enforcing minInterval per session.
func NewRateLimitStage(limiter RateLimiter, minInterval time.Duration) *RateLimitStage {
	return &RateLimitStage{
		limiter:     limiter,
		minInterval: minInterval,
	}
}

// Process returns *RateLimitedError if the session has pinged within minInterval.
func (s *RateLimitStage) Process(ctx context.Context, ping *Ping) error {
	allowed, retryAfter, err := s.limiter.CheckRateLimit(ctx, ping.SessionID, s.minInterval)
	if err != nil {
		return fmt.Errorf("rate limit check: %w", err)
	}
	if !allowed {
		if retryAfter < 1 {
			retryAfter = 1
		}
		return &RateLimitedError{RetryAfterSeconds: retryAfter}
	}
	return nil
}
