package config

import (
	"bufio"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"strconv"
	"strings"
)

// Config holds runtime configuration for the API server and CLI tools.
type Config struct {
	Port                   string
	DatabaseURL            string
	RedisAddr              string
	RedisPassword          string
	RedisDB                int
	LogLevel               string
	PingMinIntervalSeconds int
	CorridorMaxMeters      float64
	SessionTTLSeconds      int
	CORSAllowedOrigins     []string
}

// Load reads an optional .env file from the current directory and loads
// configuration from environment variables with sensible defaults.
// Existing environment variables always take precedence over .env values.
func Load() (Config, error) {
	return LoadWithEnvFile(".env")
}

// LoadWithEnvFile reads an optional env file at envPath (ignored if missing)
// and populates Config from environment variables with defaults.
func LoadWithEnvFile(envPath string) (Config, error) {
	if envPath != "" {
		if err := loadDotEnv(envPath); err != nil && !errors.Is(err, os.ErrNotExist) {
			return Config{}, fmt.Errorf("load env file %q: %w", envPath, err)
		}
	}

	redisDB, err := getEnvInt("REDIS_DB", 0)
	if err != nil {
		return Config{}, err
	}
	if redisDB < 0 {
		return Config{}, fmt.Errorf("REDIS_DB must be >= 0, got %d", redisDB)
	}

	pingMinInterval, err := getEnvInt("PING_MIN_INTERVAL_SECONDS", 10)
	if err != nil {
		return Config{}, err
	}
	if pingMinInterval <= 0 {
		return Config{}, fmt.Errorf("PING_MIN_INTERVAL_SECONDS must be > 0, got %d", pingMinInterval)
	}

	corridorMaxMeters, err := getEnvFloat("CORRIDOR_MAX_METERS", 100)
	if err != nil {
		return Config{}, err
	}
	if corridorMaxMeters <= 0 {
		return Config{}, fmt.Errorf("CORRIDOR_MAX_METERS must be > 0, got %v", corridorMaxMeters)
	}

	sessionTTL, err := getEnvInt("SESSION_TTL_SECONDS", 120)
	if err != nil {
		return Config{}, err
	}
	if sessionTTL <= 0 {
		return Config{}, fmt.Errorf("SESSION_TTL_SECONDS must be > 0, got %d", sessionTTL)
	}

	rawOrigins := getEnvString("CORS_ALLOWED_ORIGINS", "*")
	origins := parseCSV(rawOrigins)
	if len(origins) == 0 {
		origins = []string{"*"}
	}

	return Config{
		Port:                   getEnvString("PORT", "8080"),
		DatabaseURL:            getEnvString("DATABASE_URL", "postgres://busapp:busapp@localhost:5433/busapp?sslmode=disable"),
		RedisAddr:              getEnvString("REDIS_ADDR", "localhost:6379"),
		RedisPassword:          getEnvString("REDIS_PASSWORD", ""),
		RedisDB:                redisDB,
		LogLevel:               getEnvString("LOG_LEVEL", "info"),
		PingMinIntervalSeconds: pingMinInterval,
		CorridorMaxMeters:      corridorMaxMeters,
		SessionTTLSeconds:      sessionTTL,
		CORSAllowedOrigins:     origins,
	}, nil
}

// SlogLevel converts LogLevel string to slog.Level (defaults to slog.LevelInfo).
func (c Config) SlogLevel() slog.Level {
	switch strings.ToLower(strings.TrimSpace(c.LogLevel)) {
	case "debug":
		return slog.LevelDebug
	case "warn", "warning":
		return slog.LevelWarn
	case "error":
		return slog.LevelError
	default:
		return slog.LevelInfo
	}
}

func loadDotEnv(path string) error {
	f, err := os.Open(path)
	if err != nil {
		return err
	}
	defer f.Close()

	scanner := bufio.NewScanner(f)
	lineNo := 0
	for scanner.Scan() {
		lineNo++
		line := strings.TrimSpace(scanner.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		if strings.HasPrefix(line, "export ") {
			line = strings.TrimSpace(strings.TrimPrefix(line, "export "))
		}
		key, val, ok := strings.Cut(line, "=")
		if !ok {
			return fmt.Errorf("invalid line %d in %s: missing '='", lineNo, path)
		}
		key = strings.TrimSpace(key)
		if key == "" {
			return fmt.Errorf("invalid line %d in %s: empty key", lineNo, path)
		}
		val = strings.TrimSpace(val)
		if len(val) >= 2 && ((val[0] == '"' && val[len(val)-1] == '"') || (val[0] == '\'' && val[len(val)-1] == '\'')) {
			val = val[1 : len(val)-1]
		}
		// Never override already-set environment variables.
		if _, exists := os.LookupEnv(key); !exists {
			if err := os.Setenv(key, val); err != nil {
				return fmt.Errorf("setenv %s: %w", key, err)
			}
		}
	}
	return scanner.Err()
}

func getEnvString(key, fallback string) string {
	val, ok := os.LookupEnv(key)
	if !ok {
		return fallback
	}
	return strings.TrimSpace(val)
}

func getEnvInt(key string, fallback int) (int, error) {
	val, ok := os.LookupEnv(key)
	if !ok || strings.TrimSpace(val) == "" {
		return fallback, nil
	}
	n, err := strconv.Atoi(strings.TrimSpace(val))
	if err != nil {
		return 0, fmt.Errorf("invalid %s=%q: %w", key, val, err)
	}
	return n, nil
}

func getEnvFloat(key string, fallback float64) (float64, error) {
	val, ok := os.LookupEnv(key)
	if !ok || strings.TrimSpace(val) == "" {
		return fallback, nil
	}
	f, err := strconv.ParseFloat(strings.TrimSpace(val), 64)
	if err != nil {
		return 0, fmt.Errorf("invalid %s=%q: %w", key, val, err)
	}
	return f, nil
}

func parseCSV(raw string) []string {
	parts := strings.Split(raw, ",")
	out := make([]string, 0, len(parts))
	for _, p := range parts {
		p = strings.TrimSpace(p)
		if p != "" {
			out = append(out, p)
		}
	}
	return out
}
