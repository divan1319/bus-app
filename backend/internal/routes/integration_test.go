package routes_test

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
	"github.com/bus-app/backend/internal/routes"
)

func TestRoutesCatalogIntegration(t *testing.T) {
	if os.Getenv("DATABASE_URL") == "" {
		_ = os.Setenv("DATABASE_URL", "postgres://busapp:busapp@localhost:5433/busapp?sslmode=disable")
	}
	cfg, err := config.LoadWithEnvFile("../../.env")
	if err != nil {
		t.Fatalf("load config: %v", err)
	}

	pool, err := postgres.NewPool(context.Background(), cfg.DatabaseURL)
	if err != nil {
		t.Skipf("skipping integration test (postgres unavailable): %v", err)
	}
	defer pool.Close()

	repo := routes.NewPostgresRepository(pool)
	svc := routes.NewService(repo)
	handler := routes.NewHandler(svc, nil)
	router := httpapi.NewRouter(httpapi.RouterDeps{
		ListRoutes:      handler.ListRoutes,
		GetRouteVariant: handler.GetVariantDetail,
	})

	// List routes
	rec := httptest.NewRecorder()
	req := httptest.NewRequest(http.MethodGet, "/api/v1/routes", nil)
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("GET /api/v1/routes expected 200, got %d: %s", rec.Code, rec.Body.String())
	}

	var listResp routes.ListRoutesResponse
	if err := json.Unmarshal(rec.Body.Bytes(), &listResp); err != nil {
		t.Fatalf("unmarshal list response: %v", err)
	}
	if len(listResp.Routes) < 3 {
		t.Fatalf("expected at least 3 seeded routes, got %d", len(listResp.Routes))
	}
	firstVariantID := listResp.Routes[0].Variants[0].ID

	// Get variant detail
	detRec := httptest.NewRecorder()
	detReq := httptest.NewRequest(http.MethodGet, "/api/v1/routes/"+itoa(firstVariantID), nil)
	router.ServeHTTP(detRec, detReq)
	if detRec.Code != http.StatusOK {
		t.Fatalf("GET /api/v1/routes/%d expected 200, got %d: %s", firstVariantID, detRec.Code, detRec.Body.String())
	}
	var detail routes.VariantDetailDTO
	if err := json.Unmarshal(detRec.Body.Bytes(), &detail); err != nil {
		t.Fatalf("unmarshal detail response: %v", err)
	}
	if len(detail.Geometry) == 0 {
		t.Fatalf("expected GeoJSON geometry, got empty")
	}
	var geom map[string]any
	if err := json.Unmarshal(detail.Geometry, &geom); err != nil {
		t.Fatalf("geometry is not valid JSON: %v", err)
	}
	if geom["type"] != "LineString" {
		t.Fatalf("expected LineString geometry, got %v", geom["type"])
	}
	if len(detail.Stops) < 4 {
		t.Fatalf("expected ordered stops, got %d", len(detail.Stops))
	}
	for i := 1; i < len(detail.Stops); i++ {
		if detail.Stops[i].SequenceOrder <= detail.Stops[i-1].SequenceOrder {
			t.Fatalf("stops not ordered by sequence_order: %+v", detail.Stops)
		}
	}

	// Non-existent variant returns 404 JSON error envelope
	nfRec := httptest.NewRecorder()
	nfReq := httptest.NewRequest(http.MethodGet, "/api/v1/routes/999999", nil)
	router.ServeHTTP(nfRec, nfReq)
	if nfRec.Code != http.StatusNotFound {
		t.Fatalf("expected 404, got %d: %s", nfRec.Code, nfRec.Body.String())
	}
	var errResp httpapi.ErrorResponse
	if err := json.Unmarshal(nfRec.Body.Bytes(), &errResp); err != nil {
		t.Fatalf("unmarshal error envelope: %v", err)
	}
	if errResp.Error.Code != httpapi.ErrCodeNotFound {
		t.Fatalf("expected code %q, got %q", httpapi.ErrCodeNotFound, errResp.Error.Code)
	}
}

func itoa(n int64) string {
	if n == 0 {
		return "0"
	}
	var buf [20]byte
	i := len(buf)
	for n > 0 {
		i--
		buf[i] = byte('0' + n%10)
		n /= 10
	}
	return string(buf[i:])
}
