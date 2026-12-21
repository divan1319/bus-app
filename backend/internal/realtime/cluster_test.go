package realtime_test

import (
	"math"
	"testing"
	"time"

	"github.com/bus-app/backend/internal/realtime"
)

func almostEqual(a, b, tol float64) bool {
	return math.Abs(a-b) <= tol
}

func TestProximityClusterer(t *testing.T) {
	c := realtime.NewProximityClusterer(60.0, 45.0, 5.0)
	t0 := time.Date(2026, 12, 21, 1, 0, 0, 0, time.UTC)

	t.Run("empty input returns non-nil empty slice", func(t *testing.T) {
		out := c.Cluster(nil)
		if out == nil || len(out) != 0 {
			t.Fatalf("expected non-nil empty slice, got %#v", out)
		}
	})

	t.Run("single bus keeps session_id, report_count=1, confidence=low", func(t *testing.T) {
		out := c.Cluster([]realtime.BusPosition{{
			SessionID: "550e8400-aaaa-bbbb-cccc-000000000001",
			Lat:       13.6985,
			Lng:       -89.2240,
			Speed:     8.0,
			Heading:   270,
			UpdatedAt: t0,
		}})
		if len(out) != 1 {
			t.Fatalf("expected 1 bus, got %d", len(out))
		}
		if out[0].SessionID != "550e8400-aaaa-bbbb-cccc-000000000001" {
			t.Fatalf("unexpected session_id: %q", out[0].SessionID)
		}
		if out[0].ReportCount != 1 || out[0].Confidence != "low" {
			t.Fatalf("expected report_count=1 low, got %d %q", out[0].ReportCount, out[0].Confidence)
		}
	})

	t.Run("two compatible buses merge to medium confidence with deterministic cluster id", func(t *testing.T) {
		out := c.Cluster([]realtime.BusPosition{
			{
				SessionID: "990e8400-e29b-41d4-a716-446655440000",
				Lat:       13.69850,
				Lng:       -89.22400,
				Speed:     8.0,
				Heading:   350.0,
				UpdatedAt: t0,
			},
			{
				SessionID: "550e8400-e29b-41d4-a716-446655440000",
				Lat:       13.69860, // ~11m north
				Lng:       -89.22400,
				Speed:     10.0,
				Heading:   10.0, // circular diff = 20° <= 45°
				UpdatedAt: t0.Add(5 * time.Second),
			},
		})
		if len(out) != 1 {
			t.Fatalf("expected 1 cluster, got %d: %+v", len(out), out)
		}
		b := out[0]
		if b.SessionID != "cluster-550e8400" {
			t.Fatalf("expected cluster-550e8400, got %q", b.SessionID)
		}
		if b.ReportCount != 2 || b.Confidence != "medium" {
			t.Fatalf("expected report_count=2 medium, got %d %q", b.ReportCount, b.Confidence)
		}
		if !almostEqual(b.Lat, 13.69855, 1e-6) || !almostEqual(b.Speed, 9.0, 1e-6) {
			t.Fatalf("unexpected centroid/speed: %+v", b)
		}
		// Circular mean of 350° and 10° is 0°.
		if !(almostEqual(b.Heading, 0, 1e-3) || almostEqual(b.Heading, 360, 1e-3)) {
			t.Fatalf("expected circular mean heading ~0, got %f", b.Heading)
		}
		if !b.UpdatedAt.Equal(t0.Add(5 * time.Second)) {
			t.Fatalf("expected latest updated_at, got %v", b.UpdatedAt)
		}
	})

	t.Run("three compatible buses merge to high confidence", func(t *testing.T) {
		out := c.Cluster([]realtime.BusPosition{
			{SessionID: "c-session-3", Lat: 13.6985, Lng: -89.2240, Speed: 8.0, Heading: 90, UpdatedAt: t0},
			{SessionID: "a-session-1", Lat: 13.6986, Lng: -89.2240, Speed: 8.5, Heading: 95, UpdatedAt: t0.Add(1 * time.Second)},
			{SessionID: "b-session-2", Lat: 13.69855, Lng: -89.2241, Speed: 9.0, Heading: 85, UpdatedAt: t0.Add(2 * time.Second)},
		})
		if len(out) != 1 {
			t.Fatalf("expected 1 cluster, got %d", len(out))
		}
		if out[0].ReportCount != 3 || out[0].Confidence != "high" {
			t.Fatalf("expected report_count=3 high, got %+v", out[0])
		}
		if out[0].SessionID != "cluster-a-sessio" {
			t.Fatalf("unexpected cluster id: %q", out[0].SessionID)
		}
	})

	t.Run("opposite directions at >= 1.5 m/s do NOT cluster", func(t *testing.T) {
		out := c.Cluster([]realtime.BusPosition{
			{SessionID: "dir-east", Lat: 13.6985, Lng: -89.2240, Speed: 8.0, Heading: 90, UpdatedAt: t0},
			{SessionID: "dir-west", Lat: 13.6985, Lng: -89.2240, Speed: 8.0, Heading: 270, UpdatedAt: t0},
		})
		if len(out) != 2 {
			t.Fatalf("expected 2 separate buses for opposite headings, got %d", len(out))
		}
	})

	t.Run("stopped buses (< 1.5 m/s) ignore heading difference", func(t *testing.T) {
		out := c.Cluster([]realtime.BusPosition{
			{SessionID: "stop-1", Lat: 13.6985, Lng: -89.2240, Speed: 0.5, Heading: 90, UpdatedAt: t0},
			{SessionID: "stop-2", Lat: 13.69855, Lng: -89.2240, Speed: 0.8, Heading: 270, UpdatedAt: t0},
		})
		if len(out) != 1 {
			t.Fatalf("expected stopped buses to cluster regardless of heading, got %d", len(out))
		}
		if out[0].Confidence != "medium" {
			t.Fatalf("expected medium confidence, got %q", out[0].Confidence)
		}
	})

	t.Run("speed diff > 5.0 m/s prevents clustering", func(t *testing.T) {
		out := c.Cluster([]realtime.BusPosition{
			{SessionID: "slow", Lat: 13.6985, Lng: -89.2240, Speed: 2.0, Heading: 90, UpdatedAt: t0},
			{SessionID: "fast", Lat: 13.6985, Lng: -89.2240, Speed: 8.0, Heading: 90, UpdatedAt: t0},
		})
		if len(out) != 2 {
			t.Fatalf("expected 2 buses for speed diff > 5 m/s, got %d", len(out))
		}
	})

	t.Run("distance > 60m prevents clustering and output is sorted by session_id", func(t *testing.T) {
		out := c.Cluster([]realtime.BusPosition{
			{SessionID: "z-bus", Lat: 13.6985, Lng: -89.2240, Speed: 8.0, Heading: 90, UpdatedAt: t0},
			{SessionID: "a-bus", Lat: 13.6995, Lng: -89.2240, Speed: 8.0, Heading: 90, UpdatedAt: t0}, // ~111m
		})
		if len(out) != 2 {
			t.Fatalf("expected 2 buses for distance > 60m, got %d", len(out))
		}
		if out[0].SessionID != "a-bus" || out[1].SessionID != "z-bus" {
			t.Fatalf("expected sorted output, got %q, %q", out[0].SessionID, out[1].SessionID)
		}
	})
}
