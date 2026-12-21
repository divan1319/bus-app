package search_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"

	"github.com/bus-app/backend/internal/config"
	"github.com/bus-app/backend/internal/httpapi"
	"github.com/bus-app/backend/internal/platform/postgres"
	"github.com/bus-app/backend/internal/search"
)

func openTestDB(t *testing.T) (*search.Service, *search.Handler, func()) {
	t.Helper()

	_ = os.Setenv("DATABASE_URL", envOrDefault("DATABASE_URL", "postgres://busapp:busapp@localhost:5433/busapp?sslmode=disable"))
	cfg, err := config.LoadWithEnvFile("../../.env")
	if err != nil {
		t.Fatalf("load config: %v", err)
	}

	ctx := context.Background()
	pool, err := postgres.NewPool(ctx, cfg.DatabaseURL)
	if err != nil {
		t.Skipf("skipping integration test (postgres unavailable): %v", err)
	}

	placesRepo := search.NewPostgresPlacesRepository(pool)
	finder := search.NewDirectRouteFinder(pool)
	transferFinder := search.NewPostGISTransferFinder(pool, cfg.TransferMaxWalkMeters)
	svc := search.NewService(placesRepo, finder).WithTransferFinder(transferFinder)
	handler := search.NewHandler(svc, nil)
	return svc, handler, pool.Close
}

func envOrDefault(k, fallback string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return fallback
}

func TestSearchRoutesDirectionalPostGIS(t *testing.T) {
	svc, handler, cleanup := openTestDB(t)
	defer cleanup()
	ctx := context.Background()

	// Route 42: Plaza Gerardo Barrios (13.6978, -89.1912) <-> Salvador del Mundo (13.7013, -89.2244)
	origLat, origLng := 13.6978, -89.1912 // Plaza Gerardo Barrios
	destLat, destLng := 13.7013, -89.2244 // Plaza Divino Salvador del Mundo

	t.Run("A to B matches route 42 outbound and not inbound", func(t *testing.T) {
		results, err := svc.SearchRoutes(ctx, search.RouteSearchQuery{
			OrigLat:      origLat,
			OrigLng:      origLng,
			DestLat:      destLat,
			DestLng:      destLng,
			RadiusMeters: 600,
		})
		if err != nil {
			t.Fatalf("SearchRoutes A->B failed: %v", err)
		}
		if len(results) == 0 {
			t.Fatalf("expected at least 1 route for A->B, got 0")
		}

		foundOutbound42 := false
		for _, r := range results {
			if r.OriginFraction >= r.DestinationFraction {
				t.Errorf("expected origin_fraction < destination_fraction, got %f >= %f on %s/%s",
					r.OriginFraction, r.DestinationFraction, r.RouteCode, r.Direction)
			}
			if r.RouteCode == "42" && r.Direction == "outbound" {
				foundOutbound42 = true
			}
			if r.RouteCode == "42" && r.Direction == "inbound" {
				t.Errorf("route 42 inbound must NOT match A->B")
			}
		}
		if !foundOutbound42 {
			t.Fatalf("expected route 42 outbound in A->B results: %+v", results)
		}
		for i := 1; i < len(results); i++ {
			if results[i].TotalWalkMeters < results[i-1].TotalWalkMeters {
				t.Errorf("results not ordered by total_walk_meters ASC: %+v", results)
			}
		}
	})

	t.Run("B to A matches route 42 inbound and not outbound", func(t *testing.T) {
		results, err := svc.SearchRoutes(ctx, search.RouteSearchQuery{
			OrigLat:      destLat,
			OrigLng:      destLng,
			DestLat:      origLat,
			DestLng:      origLng,
			RadiusMeters: 600,
		})
		if err != nil {
			t.Fatalf("SearchRoutes B->A failed: %v", err)
		}
		if len(results) == 0 {
			t.Fatalf("expected at least 1 route for B->A, got 0")
		}

		foundInbound42 := false
		for _, r := range results {
			if r.OriginFraction >= r.DestinationFraction {
				t.Errorf("expected origin_fraction < destination_fraction, got %f >= %f on %s/%s",
					r.OriginFraction, r.DestinationFraction, r.RouteCode, r.Direction)
			}
			if r.RouteCode == "42" && r.Direction == "inbound" {
				foundInbound42 = true
			}
			if r.RouteCode == "42" && r.Direction == "outbound" {
				t.Errorf("route 42 outbound must NOT match B->A")
			}
		}
		if !foundInbound42 {
			t.Fatalf("expected route 42 inbound in B->A results: %+v", results)
		}
	})

	t.Run("far away coordinates return empty JSON array", func(t *testing.T) {
		router := httpapi.NewRouter(httpapi.RouterDeps{SearchRoutes: handler.SearchRoutes})
		// Santa Ana, far outside San Salvador 600m radius.
		req := httptest.NewRequest(http.MethodGet, "/api/v1/search/routes?origLat=13.9942&origLng=-89.5597&destLat=13.9800&destLng=-89.5500&radiusMeters=600", nil)
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, req)

		if rec.Code != http.StatusOK {
			t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
		}
		var payload search.SearchRoutesResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &payload); err != nil {
			t.Fatalf("unmarshal response: %v", err)
		}
		if payload.Results == nil {
			t.Fatalf("expected empty JSON array [], got null: %s", rec.Body.String())
		}
		if payload.Transfers == nil {
			t.Fatalf("expected empty transfers JSON array [], got null: %s", rec.Body.String())
		}
		if len(payload.Results) != 0 || len(payload.Transfers) != 0 {
			t.Fatalf("expected 0 results and 0 transfers for far-away coords, got %d / %d", len(payload.Results), len(payload.Transfers))
		}
	})
}

func TestSearchRoutesTransfersPostGIS(t *testing.T) {
	svc, handler, cleanup := openTestDB(t)
	defer cleanup()
	ctx := context.Background()

	// Salvador del Mundo (13.7013, -89.2244) on Ruta 42 inbound ->
	// Plaza Mundo (13.6988, -89.1496) on Ruta 29 outbound via Centro Histórico (Plaza Gerardo Barrios).
	t.Run("Salvador del Mundo to Plaza Mundo finds 42 inbound -> 29 outbound transfer", func(t *testing.T) {
		direct, transfers, err := svc.SearchRoutesWithTransfers(ctx, search.RouteSearchQuery{
			OrigLat:          13.7013,
			OrigLng:          -89.2244,
			DestLat:          13.6988,
			DestLng:          -89.1496,
			RadiusMeters:     600,
			IncludeTransfers: true,
		})
		if err != nil {
			t.Fatalf("SearchRoutesWithTransfers failed: %v", err)
		}
		if len(direct) != 0 {
			t.Fatalf("expected no direct routes from Salvador del Mundo to Plaza Mundo, got %+v", direct)
		}
		if len(transfers) == 0 {
			t.Fatalf("expected at least 1 transfer itinerary, got 0")
		}
		if len(transfers) > 5 {
			t.Fatalf("expected at most 5 transfer results, got %d", len(transfers))
		}

		found42to29 := false
		for _, tr := range transfers {
			if tr.FirstLeg.RouteID == tr.SecondLeg.RouteID {
				t.Errorf("transfer must use distinct route_ids: %+v", tr)
			}
			if tr.FirstLeg.OriginFraction >= tr.FirstLeg.DestinationFraction {
				t.Errorf("first leg direction invalid: %+v", tr.FirstLeg)
			}
			if tr.SecondLeg.OriginFraction >= tr.SecondLeg.DestinationFraction {
				t.Errorf("second leg direction invalid: %+v", tr.SecondLeg)
			}
			if tr.TransferWalkMeters > 350.0 {
				t.Errorf("transfer walk exceeds 350m: %+v", tr)
			}
			if tr.FirstLeg.RouteCode == "42" && tr.FirstLeg.Direction == "inbound" &&
				tr.SecondLeg.RouteCode == "29" && tr.SecondLeg.Direction == "outbound" {
				found42to29 = true
				if tr.TransferPoint.Name != "Plaza Gerardo Barrios" {
					t.Errorf("expected transfer at Plaza Gerardo Barrios, got %+v", tr.TransferPoint)
				}
			}
		}
		if !found42to29 {
			t.Fatalf("expected 42 inbound -> 29 outbound transfer, got: %+v", transfers)
		}
	})

	t.Run("includeTransfers=false returns empty transfers array via HTTP", func(t *testing.T) {
		router := httpapi.NewRouter(httpapi.RouterDeps{SearchRoutes: handler.SearchRoutes})
		req := httptest.NewRequest(http.MethodGet, "/api/v1/search/routes?origLat=13.7013&origLng=-89.2244&destLat=13.6988&destLng=-89.1496&radiusMeters=600&includeTransfers=false", nil)
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, req)

		if rec.Code != http.StatusOK {
			t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
		}
		var payload search.SearchRoutesResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &payload); err != nil {
			t.Fatalf("unmarshal response: %v", err)
		}
		if payload.Transfers == nil || len(payload.Transfers) != 0 {
			t.Fatalf("expected non-nil empty transfers array, got %+v", payload.Transfers)
		}
	})

	t.Run("default includeTransfers=true returns transfers via HTTP", func(t *testing.T) {
		router := httpapi.NewRouter(httpapi.RouterDeps{SearchRoutes: handler.SearchRoutes})
		req := httptest.NewRequest(http.MethodGet, "/api/v1/search/routes?origLat=13.7013&origLng=-89.2244&destLat=13.6988&destLng=-89.1496&radiusMeters=600", nil)
		rec := httptest.NewRecorder()
		router.ServeHTTP(rec, req)

		if rec.Code != http.StatusOK {
			t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
		}
		var payload search.SearchRoutesResponse
		if err := json.Unmarshal(rec.Body.Bytes(), &payload); err != nil {
			t.Fatalf("unmarshal response: %v", err)
		}
		if len(payload.Transfers) == 0 {
			t.Fatalf("expected non-empty transfers by default, got: %s", rec.Body.String())
		}
	})
}

func TestSearchPlacesPostGIS(t *testing.T) {
	svc, _, cleanup := openTestDB(t)
	defer cleanup()
	ctx := context.Background()

	places, err := svc.SearchPlaces(ctx, "rosal")
	if err != nil {
		t.Fatalf("SearchPlaces failed: %v", err)
	}
	if len(places) == 0 {
		t.Fatalf("expected matches for partial query 'rosal', got 0")
	}
	if len(places) > 10 {
		t.Fatalf("expected at most 10 results, got %d", len(places))
	}

	foundStop := false
	foundPOI := false
	for _, p := range places {
		if p.Source == "stop" && p.Name == "Hospital Rosales" {
			foundStop = true
		}
		if p.Source == "poi" && p.Name == "Hospital Nacional Rosales" {
			foundPOI = true
		}
	}
	if !foundStop || !foundPOI {
		t.Fatalf("expected both stop and POI for 'rosal', got: %+v", places)
	}

	// Trigram fuzzy match (small typo)
	fuzzy, err := svc.SearchPlaces(ctx, "cuscatln")
	if err != nil {
		t.Fatalf("fuzzy SearchPlaces failed: %v", err)
	}
	if len(fuzzy) == 0 {
		t.Fatalf("expected trigram match for 'cuscatln', got 0")
	}
}
