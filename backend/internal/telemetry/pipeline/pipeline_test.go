package pipeline_test

import (
	"context"
	"errors"
	"math"
	"testing"
	"time"

	"github.com/bus-app/backend/internal/telemetry/pipeline"
)

const testUUID = "550e8400-e29b-41d4-a716-446655440000"

type fakeRateLimiter struct {
	allowed    bool
	retryAfter int
	err        error
	calls      int
	lastID     string
	lastMin    time.Duration
}

func (f *fakeRateLimiter) CheckRateLimit(_ context.Context, sessionID string, minInterval time.Duration) (bool, int, error) {
	f.calls++
	f.lastID = sessionID
	f.lastMin = minInterval
	return f.allowed, f.retryAfter, f.err
}

type fakeCorridor struct {
	dist      float64
	exists    bool
	err       error
	calls     int
	lastVarID int64
	lastLat   float64
	lastLng   float64
}

func (f *fakeCorridor) DistanceToVariantMeters(_ context.Context, variantID int64, lat, lng float64) (float64, bool, error) {
	f.calls++
	f.lastVarID = variantID
	f.lastLat = lat
	f.lastLng = lng
	return f.dist, f.exists, f.err
}

type fakeStore struct {
	err     error
	calls   int
	last    pipeline.Ping
	lastTTL time.Duration
}

func (f *fakeStore) SavePing(_ context.Context, ping pipeline.Ping, ttl time.Duration) error {
	f.calls++
	f.last = ping
	f.lastTTL = ttl
	return f.err
}

func validPing() pipeline.Ping {
	return pipeline.Ping{
		SessionID: testUUID,
		VariantID: 1,
		Lat:       13.6985,
		Lng:       -89.2240,
		Speed:     8.4,
		Heading:   275.0,
	}
}

func TestValidateStage(t *testing.T) {
	fixedNow := time.Date(2026, 12, 20, 12, 0, 0, 0, time.UTC)
	stage := &pipeline.ValidateStage{Now: func() time.Time { return fixedNow }}

	t.Run("valid ping normalizes UUID and defaults TS", func(t *testing.T) {
		p := validPing()
		p.SessionID = "550E8400-E29B-41D4-A716-446655440000"
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if p.SessionID != testUUID {
			t.Errorf("expected lowercase uuid %q, got %q", testUUID, p.SessionID)
		}
		if !p.TS.Equal(fixedNow) {
			t.Errorf("expected default TS %v, got %v", fixedNow, p.TS)
		}
	})

	t.Run("preserves explicit TS converted to UTC", func(t *testing.T) {
		loc := time.FixedZone("CST", -6*3600)
		ts := time.Date(2026, 12, 20, 6, 30, 0, 0, loc)
		p := validPing()
		p.TS = ts
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if !p.TS.Equal(ts.UTC()) || p.TS.Location() != time.UTC {
			t.Errorf("expected UTC timestamp %v, got %v", ts.UTC(), p.TS)
		}
	})

	cases := []struct {
		name   string
		mutate func(p *pipeline.Ping)
	}{
		{"empty UUID", func(p *pipeline.Ping) { p.SessionID = "" }},
		{"bad UUID format", func(p *pipeline.Ping) { p.SessionID = "not-a-uuid" }},
		{"nil UUID", func(p *pipeline.Ping) { p.SessionID = "00000000-0000-0000-0000-000000000000" }},
		{"zero variant_id", func(p *pipeline.Ping) { p.VariantID = 0 }},
		{"negative variant_id", func(p *pipeline.Ping) { p.VariantID = -3 }},
		{"lat too high", func(p *pipeline.Ping) { p.Lat = 90.1 }},
		{"lat too low", func(p *pipeline.Ping) { p.Lat = -90.1 }},
		{"lat NaN", func(p *pipeline.Ping) { p.Lat = math.NaN() }},
		{"lng too high", func(p *pipeline.Ping) { p.Lng = 180.1 }},
		{"lng too low", func(p *pipeline.Ping) { p.Lng = -180.1 }},
		{"lng Inf", func(p *pipeline.Ping) { p.Lng = math.Inf(1) }},
		{"negative speed", func(p *pipeline.Ping) { p.Speed = -0.1 }},
		{"speed NaN", func(p *pipeline.Ping) { p.Speed = math.NaN() }},
		{"heading negative", func(p *pipeline.Ping) { p.Heading = -1 }},
		{"heading over 360", func(p *pipeline.Ping) { p.Heading = 360.1 }},
		{"heading Inf", func(p *pipeline.Ping) { p.Heading = math.Inf(-1) }},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			p := validPing()
			tc.mutate(&p)
			err := stage.Process(context.Background(), &p)
			if !errors.Is(err, pipeline.ErrValidation) {
				t.Fatalf("expected ErrValidation, got %v", err)
			}
			var valErr *pipeline.ValidationError
			if !errors.As(err, &valErr) {
				t.Fatalf("expected *ValidationError, got %T", err)
			}
		})
	}
}

func TestRateLimitStage(t *testing.T) {
	t.Run("allowed", func(t *testing.T) {
		rl := &fakeRateLimiter{allowed: true}
		stage := pipeline.NewRateLimitStage(rl, 10*time.Second)
		p := validPing()
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if rl.calls != 1 || rl.lastID != testUUID || rl.lastMin != 10*time.Second {
			t.Errorf("unexpected limiter call: calls=%d id=%q min=%v", rl.calls, rl.lastID, rl.lastMin)
		}
	})

	t.Run("rate limited returns RetryAfterSeconds", func(t *testing.T) {
		rl := &fakeRateLimiter{allowed: false, retryAfter: 6}
		stage := pipeline.NewRateLimitStage(rl, 10*time.Second)
		p := validPing()
		err := stage.Process(context.Background(), &p)
		if !errors.Is(err, pipeline.ErrRateLimited) {
			t.Fatalf("expected ErrRateLimited, got %v", err)
		}
		var rlErr *pipeline.RateLimitedError
		if !errors.As(err, &rlErr) || rlErr.RetryAfterSeconds != 6 {
			t.Fatalf("expected RetryAfterSeconds=6, got %#v", err)
		}
	})

	t.Run("rate limited clamps retry after to minimum 1", func(t *testing.T) {
		rl := &fakeRateLimiter{allowed: false, retryAfter: 0}
		stage := pipeline.NewRateLimitStage(rl, 10*time.Second)
		p := validPing()
		err := stage.Process(context.Background(), &p)
		var rlErr *pipeline.RateLimitedError
		if !errors.As(err, &rlErr) || rlErr.RetryAfterSeconds != 1 {
			t.Fatalf("expected RetryAfterSeconds=1, got %#v", err)
		}
	})

	t.Run("backend error propagates", func(t *testing.T) {
		boom := errors.New("redis down")
		rl := &fakeRateLimiter{err: boom}
		stage := pipeline.NewRateLimitStage(rl, 10*time.Second)
		p := validPing()
		if err := stage.Process(context.Background(), &p); !errors.Is(err, boom) {
			t.Fatalf("expected %v, got %v", boom, err)
		}
	})
}

func TestCorridorStage(t *testing.T) {
	t.Run("within corridor passes", func(t *testing.T) {
		c := &fakeCorridor{dist: 42.3, exists: true}
		stage := pipeline.NewCorridorStage(c, 100)
		p := validPing()
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if c.lastVarID != 1 || c.lastLat != p.Lat || c.lastLng != p.Lng {
			t.Errorf("unexpected corridor args: %#v", c)
		}
	})

	t.Run("missing variant returns ErrVariantNotFound", func(t *testing.T) {
		c := &fakeCorridor{exists: false}
		stage := pipeline.NewCorridorStage(c, 100)
		p := validPing()
		err := stage.Process(context.Background(), &p)
		if !errors.Is(err, pipeline.ErrVariantNotFound) {
			t.Fatalf("expected ErrVariantNotFound, got %v", err)
		}
	})

	t.Run("beyond max distance returns OffRouteError", func(t *testing.T) {
		c := &fakeCorridor{dist: 185.42, exists: true}
		stage := pipeline.NewCorridorStage(c, 100)
		p := validPing()
		err := stage.Process(context.Background(), &p)
		if !errors.Is(err, pipeline.ErrOffRoute) {
			t.Fatalf("expected ErrOffRoute, got %v", err)
		}
		var offErr *pipeline.OffRouteError
		if !errors.As(err, &offErr) || offErr.DistanceMeters != 185.42 {
			t.Fatalf("expected DistanceMeters=185.42, got %#v", err)
		}
	})

	t.Run("beyond max distance evicts active session when evictor configured", func(t *testing.T) {
		c := &fakeCorridor{dist: 210.0, exists: true}
		ev := &fakeEvictor{}
		stage := pipeline.NewCorridorStage(c, 100).WithEvictor(ev)
		p := validPing()
		err := stage.Process(context.Background(), &p)
		if !errors.Is(err, pipeline.ErrOffRoute) {
			t.Fatalf("expected ErrOffRoute, got %v", err)
		}
		if len(ev.evicted) != 1 || ev.evicted[0] != testUUID {
			t.Fatalf("expected evicted session %q, got %v", testUUID, ev.evicted)
		}
	})

	t.Run("exact boundary passes", func(t *testing.T) {
		c := &fakeCorridor{dist: 100, exists: true}
		stage := pipeline.NewCorridorStage(c, 100)
		p := validPing()
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("unexpected error at exact boundary: %v", err)
		}
	})

	t.Run("db error propagates", func(t *testing.T) {
		boom := errors.New("postgres down")
		c := &fakeCorridor{err: boom}
		stage := pipeline.NewCorridorStage(c, 100)
		p := validPing()
		if err := stage.Process(context.Background(), &p); !errors.Is(err, boom) {
			t.Fatalf("expected %v, got %v", boom, err)
		}
	})
}

func TestStoreStage(t *testing.T) {
	t.Run("stores ping with ttl", func(t *testing.T) {
		st := &fakeStore{}
		stage := pipeline.NewStoreStage(st, 120*time.Second)
		p := validPing()
		if err := stage.Process(context.Background(), &p); err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if st.calls != 1 || st.lastTTL != 120*time.Second || st.last.SessionID != testUUID {
			t.Errorf("unexpected store call: %#v", st)
		}
	})

	t.Run("store error propagates", func(t *testing.T) {
		boom := errors.New("write failed")
		st := &fakeStore{err: boom}
		stage := pipeline.NewStoreStage(st, 120*time.Second)
		p := validPing()
		if err := stage.Process(context.Background(), &p); !errors.Is(err, boom) {
			t.Fatalf("expected %v, got %v", boom, err)
		}
	})
}

func TestFullPipeline(t *testing.T) {
	t.Run("happy path runs all stages in order", func(t *testing.T) {
		rl := &fakeRateLimiter{allowed: true}
		corridor := &fakeCorridor{dist: 15.0, exists: true}
		store := &fakeStore{}
		fixedNow := time.Date(2026, 12, 20, 12, 0, 0, 0, time.UTC)

		pipe := pipeline.New(
			&pipeline.ValidateStage{Now: func() time.Time { return fixedNow }},
			pipeline.NewRateLimitStage(rl, 10*time.Second),
			pipeline.NewCorridorStage(corridor, 100),
			pipeline.NewStoreStage(store, 120*time.Second),
		)

		p := validPing()
		if err := pipe.Run(context.Background(), &p); err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if rl.calls != 1 || corridor.calls != 1 || store.calls != 1 {
			t.Errorf("expected all stages called once, got rl=%d corridor=%d store=%d",
				rl.calls, corridor.calls, store.calls)
		}
		if !store.last.TS.Equal(fixedNow) {
			t.Errorf("expected stored TS %v, got %v", fixedNow, store.last.TS)
		}
	})

	t.Run("validation failure short-circuits pipeline", func(t *testing.T) {
		rl := &fakeRateLimiter{allowed: true}
		corridor := &fakeCorridor{dist: 10, exists: true}
		store := &fakeStore{}

		pipe := pipeline.New(
			pipeline.NewValidateStage(),
			pipeline.NewRateLimitStage(rl, 10*time.Second),
			pipeline.NewCorridorStage(corridor, 100),
			pipeline.NewStoreStage(store, 120*time.Second),
		)

		p := validPing()
		p.SessionID = "bad"
		err := pipe.Run(context.Background(), &p)
		if !errors.Is(err, pipeline.ErrValidation) {
			t.Fatalf("expected ErrValidation, got %v", err)
		}
		if rl.calls != 0 || corridor.calls != 0 || store.calls != 0 {
			t.Errorf("expected downstream stages skipped, got rl=%d corridor=%d store=%d",
				rl.calls, corridor.calls, store.calls)
		}
	})

	t.Run("rate limit runs before corridor and short-circuits", func(t *testing.T) {
		rl := &fakeRateLimiter{allowed: false, retryAfter: 4}
		corridor := &fakeCorridor{dist: 10, exists: true}
		store := &fakeStore{}

		pipe := pipeline.New(
			pipeline.NewValidateStage(),
			pipeline.NewRateLimitStage(rl, 10*time.Second),
			pipeline.NewCorridorStage(corridor, 100),
			pipeline.NewStoreStage(store, 120*time.Second),
		)

		p := validPing()
		err := pipe.Run(context.Background(), &p)
		if !errors.Is(err, pipeline.ErrRateLimited) {
			t.Fatalf("expected ErrRateLimited, got %v", err)
		}
		if corridor.calls != 0 || store.calls != 0 {
			t.Errorf("expected corridor and store skipped, got corridor=%d store=%d",
				corridor.calls, store.calls)
		}
	})

	t.Run("off route short-circuits store", func(t *testing.T) {
		rl := &fakeRateLimiter{allowed: true}
		corridor := &fakeCorridor{dist: 250, exists: true}
		store := &fakeStore{}

		pipe := pipeline.New(
			pipeline.NewValidateStage(),
			pipeline.NewRateLimitStage(rl, 10*time.Second),
			pipeline.NewCorridorStage(corridor, 100),
			pipeline.NewStoreStage(store, 120*time.Second),
		)

		p := validPing()
		err := pipe.Run(context.Background(), &p)
		if !errors.Is(err, pipeline.ErrOffRoute) {
			t.Fatalf("expected ErrOffRoute, got %v", err)
		}
		if store.calls != 0 {
			t.Errorf("expected store skipped, got %d", store.calls)
		}
	})
}
