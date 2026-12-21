package config

import "testing"

func TestLoadWithEnvFile_RedisTLS(t *testing.T) {
	t.Run("defaults to false", func(t *testing.T) {
		t.Setenv("REDIS_TLS", "")
		cfg, err := LoadWithEnvFile("")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if cfg.RedisTLS {
			t.Fatalf("expected RedisTLS=false by default")
		}
	})

	t.Run("parses true", func(t *testing.T) {
		t.Setenv("REDIS_TLS", "true")
		cfg, err := LoadWithEnvFile("")
		if err != nil {
			t.Fatalf("unexpected error: %v", err)
		}
		if !cfg.RedisTLS {
			t.Fatalf("expected RedisTLS=true")
		}
	})

	t.Run("rejects invalid boolean", func(t *testing.T) {
		t.Setenv("REDIS_TLS", "not-a-bool")
		if _, err := LoadWithEnvFile(""); err == nil {
			t.Fatalf("expected error for invalid REDIS_TLS")
		}
	})
}
