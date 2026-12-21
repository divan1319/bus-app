package main

import (
	"context"
	"log/slog"
	"os"

	"github.com/bus-app/backend/internal/config"
	"github.com/bus-app/backend/internal/platform/postgres"
	"github.com/bus-app/backend/migrations"
)

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{Level: slog.LevelInfo}))

	cfg, err := config.Load()
	if err != nil {
		logger.Error("failed to load config", "error", err)
		os.Exit(1)
	}

	ctx := context.Background()
	if err := postgres.RunMigrations(ctx, cfg.DatabaseURL, migrations.FS); err != nil {
		logger.Error("failed to run migrations", "error", err)
		os.Exit(1)
	}

	logger.Info("migrations applied")
}
