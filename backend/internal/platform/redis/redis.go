package redis

import (
	"context"
	"crypto/tls"
	"fmt"
	"time"

	goredis "github.com/redis/go-redis/v9"
)

// NewClient constructs a configured go-redis client without TLS.
// Call Health to verify reachability.
func NewClient(addr, password string, db int) *goredis.Client {
	return NewClientWithTLS(addr, password, db, false)
}

// NewClientWithTLS constructs a configured go-redis client with optional TLS.
// Call Health to verify reachability.
func NewClientWithTLS(addr, password string, db int, useTLS bool) *goredis.Client {
	opts := &goredis.Options{
		Addr:         addr,
		Password:     password,
		DB:           db,
		DialTimeout:  5 * time.Second,
		ReadTimeout:  3 * time.Second,
		WriteTimeout: 3 * time.Second,
		PoolSize:     20,
	}
	if useTLS {
		opts.TLSConfig = &tls.Config{
			MinVersion: tls.VersionTLS12,
		}
	}
	return goredis.NewClient(opts)
}

// Health verifies connectivity to Redis via PING.
func Health(ctx context.Context, client *goredis.Client) error {
	if client == nil {
		return fmt.Errorf("redis client is nil")
	}
	pingCtx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	if err := client.Ping(pingCtx).Err(); err != nil {
		return fmt.Errorf("redis ping: %w", err)
	}
	return nil
}
