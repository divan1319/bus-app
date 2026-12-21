package pipeline

import (
	"context"
	"errors"
	"fmt"
	"time"
)

// Ping holds telemetry fields flowing through the ingestion pipeline.
type Ping struct {
	SessionID string
	VariantID int64
	Lat       float64
	Lng       float64
	Speed     float64
	Heading   float64
	TS        time.Time
}

// Sentinel errors returned (directly or wrapped) by pipeline stages.
var (
	ErrValidation      = errors.New("validation failed")
	ErrRateLimited     = errors.New("rate limited")
	ErrVariantNotFound = errors.New("variant not found")
	ErrOffRoute        = errors.New("off route")
	ErrImmobile        = errors.New("immobile")
)

// ValidationError carries a human-readable validation failure reason.
type ValidationError struct {
	Message string
}

func (e *ValidationError) Error() string {
	return e.Message
}

func (e *ValidationError) Unwrap() error {
	return ErrValidation
}

// RateLimitedError carries the retry backoff duration in whole seconds.
type RateLimitedError struct {
	RetryAfterSeconds int
}

func (e *RateLimitedError) Error() string {
	return fmt.Sprintf("rate limited: retry after %d seconds", e.RetryAfterSeconds)
}

func (e *RateLimitedError) Unwrap() error {
	return ErrRateLimited
}

// OffRouteError carries the measured geodesic distance from the route corridor.
type OffRouteError struct {
	DistanceMeters float64
}

func (e *OffRouteError) Error() string {
	return fmt.Sprintf("off route: %.1f meters from corridor", e.DistanceMeters)
}

func (e *OffRouteError) Unwrap() error {
	return ErrOffRoute
}

// ImmobileError indicates a session remained stationary beyond the allowed duration.
type ImmobileError struct {
	StationarySeconds int
	DistanceMeters    float64
}

func (e *ImmobileError) Error() string {
	return fmt.Sprintf("immobile: stationary for %d seconds (moved %.1f meters)", e.StationarySeconds, e.DistanceMeters)
}

func (e *ImmobileError) Unwrap() error {
	return ErrImmobile
}

// Stage executes a single validation, enforcement, or persistence step on a Ping.
type Stage interface {
	Process(ctx context.Context, ping *Ping) error
}

// Pipeline runs a sequence of stages in order, halting on the first error.
type Pipeline struct {
	stages []Stage
}

// New constructs a Pipeline executing stages sequentially.
func New(stages ...Stage) *Pipeline {
	return &Pipeline{stages: stages}
}

// Run executes each stage in order against ping.
func (p *Pipeline) Run(ctx context.Context, ping *Ping) error {
	if ping == nil {
		return &ValidationError{Message: "ping payload is required"}
	}
	for _, stage := range p.stages {
		if stage == nil {
			continue
		}
		if err := stage.Process(ctx, ping); err != nil {
			return err
		}
	}
	return nil
}
