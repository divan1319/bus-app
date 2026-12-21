package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/bus-app/backend/internal/config"
	"github.com/bus-app/backend/internal/httpapi"
	"github.com/bus-app/backend/internal/platform/postgres"
	"github.com/bus-app/backend/internal/platform/redis"
	"github.com/bus-app/backend/internal/realtime"
	"github.com/bus-app/backend/internal/routes"
	"github.com/bus-app/backend/internal/search"
	"github.com/bus-app/backend/internal/telemetry"
	"github.com/bus-app/backend/internal/telemetry/pipeline"
)

type positionReaderAdapter struct {
	repo *telemetry.RedisRepository
}

func (a positionReaderAdapter) ListActiveByVariant(ctx context.Context, variantID int64) ([]realtime.BusPosition, error) {
	active, err := a.repo.ListActiveByVariant(ctx, variantID)
	if err != nil {
		return nil, err
	}
	out := make([]realtime.BusPosition, len(active))
	for i, b := range active {
		out[i] = realtime.BusPosition{
			SessionID: b.SessionID,
			Lat:       b.Lat,
			Lng:       b.Lng,
			Speed:     b.Speed,
			Heading:   b.Heading,
			UpdatedAt: b.UpdatedAt,
		}
	}
	return out, nil
}

func main() {
	cfg, err := config.Load()
	if err != nil {
		slog.New(slog.NewJSONHandler(os.Stdout, nil)).Error("failed to load config", "error", err)
		os.Exit(1)
	}

	logger := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{
		Level: cfg.SlogLevel(),
	}))
	slog.SetDefault(logger)

	ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
	defer stop()

	pool, err := postgres.NewPool(ctx, cfg.DatabaseURL)
	if err != nil {
		logger.Error("failed to connect to postgres", "error", err)
		os.Exit(1)
	}
	defer pool.Close()

	redisClient := redis.NewClientWithTLS(cfg.RedisAddr, cfg.RedisPassword, cfg.RedisDB, cfg.RedisTLS)
	defer func() {
		if err := redisClient.Close(); err != nil {
			logger.Warn("redis close error", "error", err)
		}
	}()
	if err := redis.Health(ctx, redisClient); err != nil {
		logger.Error("failed to connect to redis", "error", err)
		os.Exit(1)
	}

	sessionTTL := time.Duration(cfg.SessionTTLSeconds) * time.Second
	pingMinInterval := time.Duration(cfg.PingMinIntervalSeconds) * time.Second
	immobilityMax := time.Duration(cfg.ImmobilityMaxSeconds) * time.Second
	anchorTTL := immobilityMax + 60*time.Second
	if sessionTTL > anchorTTL {
		anchorTTL = sessionTTL
	}

	routesHandler := routes.NewHandler(
		routes.NewService(routes.NewPostgresRepository(pool)),
		logger,
	)
	searchService := search.NewService(
		search.NewPostgresPlacesRepository(pool),
		search.NewDirectRouteFinder(pool),
	).WithTransferFinder(search.NewPostGISTransferFinder(pool, cfg.TransferMaxWalkMeters))
	if cfg.PhotonBaseURL != "" {
		photonGeocoder := search.NewCachedPhotonGeocoder(
			search.PhotonConfig{
				BaseURL:  cfg.PhotonBaseURL,
				CacheTTL: time.Duration(cfg.PhotonCacheTTLSeconds) * time.Second,
				BiasLat:  cfg.PhotonBiasLat,
				BiasLng:  cfg.PhotonBiasLng,
				Logger:   logger,
			},
			search.NewRedisPhotonCache(redisClient),
		)
		searchService.WithExternalGeocoder(photonGeocoder)
	}
	searchHandler := search.NewHandler(searchService, logger)

	telemetryRepo := telemetry.NewRedisRepository(redisClient, sessionTTL)
	corridorRepo := telemetry.NewCorridorRepository(pool)
	telemetryPipe := pipeline.New(
		pipeline.NewValidateStage(),
		pipeline.NewRateLimitStage(telemetryRepo, pingMinInterval),
		pipeline.NewCorridorStage(corridorRepo, cfg.CorridorMaxMeters).WithEvictor(telemetryRepo),
		pipeline.NewImmobilityStage(telemetryRepo, telemetryRepo, immobilityMax, cfg.ImmobilityMinMoveMeters, anchorTTL),
		pipeline.NewStoreStage(telemetryRepo, sessionTTL),
	)
	telemetryHandler := telemetry.NewHandler(telemetryPipe, telemetryRepo, cfg.SessionTTLSeconds, logger)

	clusterer := realtime.NewProximityClusterer(
		cfg.ClusterMaxDistanceMeters,
		cfg.ClusterMaxHeadingDiffDegrees,
		cfg.ClusterMaxSpeedDiffMPS,
	)
	realtimeHub := realtime.NewHub(
		positionReaderAdapter{repo: telemetryRepo},
		realtime.NewRedisPubSubSource(redisClient),
		realtime.HubConfig{
			SweepInterval: 5 * time.Second,
			Clusterer:     clusterer,
			Logger:        logger,
		},
	)
	defer realtimeHub.Close()

	sseHandler := realtime.NewSSEHandler(realtimeHub, corridorRepo, 15*time.Second, logger)

	healthHandler := httpapi.NewHealthHandler(
		func(checkCtx context.Context) error { return postgres.Health(checkCtx, pool) },
		func(checkCtx context.Context) error { return redis.Health(checkCtx, redisClient) },
	)

	router := httpapi.NewRouter(httpapi.RouterDeps{
		Logger:                 logger,
		CORSAllowedOrigins:     cfg.CORSAllowedOrigins,
		RequestTimeout:         15 * time.Second,
		Health:                 healthHandler,
		ListRoutes:             routesHandler.ListRoutes,
		GetRouteVariant:        routesHandler.GetVariantDetail,
		SearchPlaces:           searchHandler.SearchPlaces,
		SearchRoutes:           searchHandler.SearchRoutes,
		TelemetryPing:          telemetryHandler.HandlePing,
		DeleteTelemetrySession: telemetryHandler.HandleDeleteSession,
		RouteStream:            sseHandler.HandleStream,
		RouteBuses:             sseHandler.HandleSnapshot,
	})

	server := &http.Server{
		Addr:              ":" + cfg.Port,
		Handler:           router,
		ReadHeaderTimeout: 10 * time.Second,
		// WriteTimeout is intentionally omitted so long-lived SSE streams stay open.
	}

	errCh := make(chan error, 1)
	go func() {
		logger.Info("api server starting",
			"addr", server.Addr,
			"corridor_max_meters", cfg.CorridorMaxMeters,
			"ping_min_interval_seconds", cfg.PingMinIntervalSeconds,
			"session_ttl_seconds", cfg.SessionTTLSeconds,
			"immobility_max_seconds", cfg.ImmobilityMaxSeconds,
			"immobility_min_move_meters", cfg.ImmobilityMinMoveMeters,
			"cluster_max_distance_meters", cfg.ClusterMaxDistanceMeters,
			"transfer_max_walk_meters", cfg.TransferMaxWalkMeters,
			"photon_enabled", cfg.PhotonBaseURL != "",
		)
		if err := server.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			errCh <- err
		}
		close(errCh)
	}()

	select {
	case err := <-errCh:
		if err != nil {
			logger.Error("api server failed", "error", err)
			os.Exit(1)
		}
	case <-ctx.Done():
		logger.Info("shutdown signal received")
	}

	shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	if err := server.Shutdown(shutdownCtx); err != nil {
		logger.Error("http server shutdown error", "error", err)
	}
	realtimeHub.Close()
	logger.Info("api server stopped cleanly")
}
