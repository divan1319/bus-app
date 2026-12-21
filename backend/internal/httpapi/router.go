package httpapi

import (
	"log/slog"
	"net/http"
	"time"
)

// RouterDeps bundles HTTP handlers and middleware settings for NewRouter.
// Telemetry and realtime handlers are optional hooks so Phase 2 modules can
// plug in without modifying the core router.
type RouterDeps struct {
	Logger             *slog.Logger
	CORSAllowedOrigins []string
	RequestTimeout     time.Duration

	Health          http.Handler
	ListRoutes      http.HandlerFunc
	GetRouteVariant http.HandlerFunc
	SearchPlaces    http.HandlerFunc
	SearchRoutes    http.HandlerFunc

	// Optional Phase 2 / Phase 3 hooks.
	TelemetryPing          http.HandlerFunc
	DeleteTelemetrySession http.HandlerFunc
	RouteStream            http.HandlerFunc
	RouteBuses             http.HandlerFunc
	RegisterExtra          func(mux *http.ServeMux)
}

// NewRouter builds the net/http ServeMux wrapped with recovery, logging, CORS,
// and timeout middleware (timeout bypassed for SSE paths ending in "/stream").
func NewRouter(deps RouterDeps) http.Handler {
	mux := http.NewServeMux()

	if deps.Health != nil {
		mux.Handle("GET /health", deps.Health)
	}
	if deps.ListRoutes != nil {
		mux.HandleFunc("GET /api/v1/routes", deps.ListRoutes)
	}
	if deps.GetRouteVariant != nil {
		mux.HandleFunc("GET /api/v1/routes/{variantId}", deps.GetRouteVariant)
	}
	if deps.SearchPlaces != nil {
		mux.HandleFunc("GET /api/v1/search/places", deps.SearchPlaces)
	}
	if deps.SearchRoutes != nil {
		mux.HandleFunc("GET /api/v1/search/routes", deps.SearchRoutes)
	}

	if deps.TelemetryPing != nil {
		mux.HandleFunc("POST /api/v1/telemetry/ping", deps.TelemetryPing)
	}
	if deps.DeleteTelemetrySession != nil {
		mux.HandleFunc("DELETE /api/v1/telemetry/session/{sessionId}", deps.DeleteTelemetrySession)
	}
	if deps.RouteStream != nil {
		mux.HandleFunc("GET /api/v1/routes/{variantId}/stream", deps.RouteStream)
	}
	if deps.RouteBuses != nil {
		mux.HandleFunc("GET /api/v1/routes/{variantId}/buses", deps.RouteBuses)
	}
	if deps.RegisterExtra != nil {
		deps.RegisterExtra(mux)
	}

	timeout := deps.RequestTimeout
	if timeout <= 0 {
		timeout = 15 * time.Second
	}

	return Chain(
		mux,
		RecoveryMiddleware(deps.Logger),
		LoggingMiddleware(deps.Logger),
		CORSMiddleware(deps.CORSAllowedOrigins),
		TimeoutMiddleware(timeout),
	)
}
