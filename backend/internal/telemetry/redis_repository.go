package telemetry

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"sort"
	"strconv"
	"time"

	"github.com/bus-app/backend/internal/telemetry/pipeline"
	goredis "github.com/redis/go-redis/v9"
)

// RedisRepository stores active telemetry sessions, enforces per-session rate
// limits, and publishes variant update notifications over Redis Pub/Sub.
type RedisRepository struct {
	client     *goredis.Client
	sessionTTL time.Duration
	now        func() time.Time
}

// NewRedisRepository creates a RedisRepository using sessionTTL to prune expired ZSET members.
func NewRedisRepository(client *goredis.Client, sessionTTL time.Duration) *RedisRepository {
	if sessionTTL <= 0 {
		sessionTTL = 120 * time.Second
	}
	return &RedisRepository{
		client:     client,
		sessionTTL: sessionTTL,
		now:        time.Now,
	}
}

// CheckRateLimit atomically checks and sets the session rate-limit key using SET NX PX.
// When rate-limited, retryAfterSeconds is always at least 1.
func (r *RedisRepository) CheckRateLimit(ctx context.Context, sessionID string, minInterval time.Duration) (bool, int, error) {
	if minInterval <= 0 {
		return true, 0, nil
	}
	key := RateLimitKey(sessionID)
	ok, err := r.client.SetNX(ctx, key, "1", minInterval).Result()
	if err != nil {
		return false, 0, fmt.Errorf("redis setnx rate limit: %w", err)
	}
	if ok {
		return true, 0, nil
	}

	ttl, err := r.client.TTL(ctx, key).Result()
	if err != nil {
		return false, 0, fmt.Errorf("redis ttl rate limit: %w", err)
	}
	retryAfter := int(math.Ceil(ttl.Seconds()))
	if retryAfter < 1 {
		retryAfter = 1
	}
	return false, retryAfter, nil
}

// SavePing persists the session JSON with TTL, updates the variant ZSET, prunes
// expired ZSET entries, cleans up any previous variant if the session switched
// variants, and publishes update notifications.
func (r *RedisRepository) SavePing(ctx context.Context, p pipeline.Ping, ttl time.Duration) error {
	if ttl <= 0 {
		ttl = r.sessionTTL
	}
	now := r.now().UTC()
	sessionKey := SessionKey(p.SessionID)

	var prevVariantID int64
	prevRaw, err := r.client.Get(ctx, sessionKey).Result()
	if err == nil {
		var prev StoredSession
		if unmarshalErr := json.Unmarshal([]byte(prevRaw), &prev); unmarshalErr == nil {
			prevVariantID = prev.VariantID
		}
	} else if !errors.Is(err, goredis.Nil) {
		return fmt.Errorf("redis get previous session: %w", err)
	}

	record := StoredSession{
		SessionID: p.SessionID,
		VariantID: p.VariantID,
		Lat:       p.Lat,
		Lng:       p.Lng,
		Speed:     p.Speed,
		Heading:   p.Heading,
		UpdatedAt: now,
	}
	payload, err := json.Marshal(record)
	if err != nil {
		return fmt.Errorf("marshal telemetry session: %w", err)
	}

	nowUnix := float64(now.Unix())
	cutoff := strconv.FormatInt(now.Add(-ttl).Unix(), 10)
	zsetKey := VariantZSetKey(p.VariantID)
	channel := VariantChannel(p.VariantID)

	pipe := r.client.TxPipeline()
	pipe.Set(ctx, sessionKey, payload, ttl)
	pipe.ZAdd(ctx, zsetKey, goredis.Z{
		Score:  nowUnix,
		Member: p.SessionID,
	})
	pipe.ZRemRangeByScore(ctx, zsetKey, "-inf", cutoff)

	if prevVariantID > 0 && prevVariantID != p.VariantID {
		prevZSet := VariantZSetKey(prevVariantID)
		pipe.ZRem(ctx, prevZSet, p.SessionID)
		pipe.Publish(ctx, VariantChannel(prevVariantID), "update")
	}

	pipe.Publish(ctx, channel, "update")

	if _, err := pipe.Exec(ctx); err != nil {
		return fmt.Errorf("redis save ping pipeline: %w", err)
	}
	return nil
}

// GetAnchor loads a session's immobility anchor from Redis.
func (r *RedisRepository) GetAnchor(ctx context.Context, sessionID string) (pipeline.Anchor, bool, error) {
	raw, err := r.client.Get(ctx, AnchorKey(sessionID)).Result()
	if err != nil {
		if errors.Is(err, goredis.Nil) {
			return pipeline.Anchor{}, false, nil
		}
		return pipeline.Anchor{}, false, fmt.Errorf("redis get anchor: %w", err)
	}
	var anchor pipeline.Anchor
	if err := json.Unmarshal([]byte(raw), &anchor); err != nil {
		return pipeline.Anchor{}, false, fmt.Errorf("unmarshal telemetry anchor: %w", err)
	}
	anchor.Since = anchor.Since.UTC()
	return anchor, true, nil
}

// SetAnchor persists a session's immobility anchor with at least sessionTTL expiration.
func (r *RedisRepository) SetAnchor(ctx context.Context, sessionID string, anchor pipeline.Anchor, ttl time.Duration) error {
	if ttl < r.sessionTTL {
		ttl = r.sessionTTL
	}
	anchor.Since = anchor.Since.UTC()
	payload, err := json.Marshal(anchor)
	if err != nil {
		return fmt.Errorf("marshal telemetry anchor: %w", err)
	}
	if err := r.client.Set(ctx, AnchorKey(sessionID), payload, ttl).Err(); err != nil {
		return fmt.Errorf("redis set anchor: %w", err)
	}
	return nil
}

// DeleteAnchor removes a session's immobility anchor key idempotently.
func (r *RedisRepository) DeleteAnchor(ctx context.Context, sessionID string) error {
	if err := r.client.Del(ctx, AnchorKey(sessionID)).Err(); err != nil {
		return fmt.Errorf("redis delete anchor: %w", err)
	}
	return nil
}

// DeleteSession idempotently deletes a session, its rate-limit key, and its anchor key,
// removes it from its variant ZSET, and notifies subscribers on the variant Pub/Sub channel.
func (r *RedisRepository) DeleteSession(ctx context.Context, sessionID string) error {
	sessionKey := SessionKey(sessionID)
	rateLimitKey := RateLimitKey(sessionID)
	anchorKey := AnchorKey(sessionID)

	var variantID int64
	raw, err := r.client.Get(ctx, sessionKey).Result()
	if err == nil {
		var s StoredSession
		if unmarshalErr := json.Unmarshal([]byte(raw), &s); unmarshalErr == nil {
			variantID = s.VariantID
		}
	} else if !errors.Is(err, goredis.Nil) {
		return fmt.Errorf("redis get session for delete: %w", err)
	}

	pipe := r.client.TxPipeline()
	pipe.Del(ctx, sessionKey, rateLimitKey, anchorKey)
	if variantID > 0 {
		pipe.ZRem(ctx, VariantZSetKey(variantID), sessionID)
		pipe.Publish(ctx, VariantChannel(variantID), "delete")
	}
	if _, err := pipe.Exec(ctx); err != nil {
		return fmt.Errorf("redis delete session pipeline: %w", err)
	}
	return nil
}

// ListActiveByVariant returns all non-expired active buses for variantID sorted by session_id.
func (r *RedisRepository) ListActiveByVariant(ctx context.Context, variantID int64) ([]ActiveBus, error) {
	zsetKey := VariantZSetKey(variantID)
	cutoff := strconv.FormatInt(r.now().UTC().Add(-r.sessionTTL).Unix(), 10)

	if err := r.client.ZRemRangeByScore(ctx, zsetKey, "-inf", cutoff).Err(); err != nil {
		return nil, fmt.Errorf("redis prune variant zset: %w", err)
	}

	sessionIDs, err := r.client.ZRange(ctx, zsetKey, 0, -1).Result()
	if err != nil {
		return nil, fmt.Errorf("redis zrange variant sessions: %w", err)
	}
	if len(sessionIDs) == 0 {
		return []ActiveBus{}, nil
	}

	keys := make([]string, len(sessionIDs))
	for i, id := range sessionIDs {
		keys[i] = SessionKey(id)
	}

	values, err := r.client.MGet(ctx, keys...).Result()
	if err != nil {
		return nil, fmt.Errorf("redis mget sessions: %w", err)
	}

	buses := make([]ActiveBus, 0, len(values))
	var staleMembers []any

	for i, val := range values {
		if val == nil {
			staleMembers = append(staleMembers, sessionIDs[i])
			continue
		}
		str, ok := val.(string)
		if !ok {
			staleMembers = append(staleMembers, sessionIDs[i])
			continue
		}
		var s StoredSession
		if err := json.Unmarshal([]byte(str), &s); err != nil {
			staleMembers = append(staleMembers, sessionIDs[i])
			continue
		}
		// Guard against a session that switched variants before lazy cleanup ran.
		if s.VariantID != variantID {
			staleMembers = append(staleMembers, sessionIDs[i])
			continue
		}
		buses = append(buses, ActiveBus{
			SessionID: s.SessionID,
			Lat:       s.Lat,
			Lng:       s.Lng,
			Speed:     s.Speed,
			Heading:   s.Heading,
			UpdatedAt: s.UpdatedAt.UTC(),
		})
	}

	if len(staleMembers) > 0 {
		_ = r.client.ZRem(ctx, zsetKey, staleMembers...).Err()
	}

	sort.Slice(buses, func(i, j int) bool {
		return buses[i].SessionID < buses[j].SessionID
	})
	return buses, nil
}
