package routes

import "encoding/json"

// Route represents a transit route with its active directional variants.
type Route struct {
	ID          int64
	Code        string
	Name        string
	Description string
	ColorHex    string
	IsActive    bool
	Variants    []VariantSummary
}

// VariantSummary represents a route variant without heavy geometry.
type VariantSummary struct {
	ID        int64
	RouteID   int64
	Direction string
	Label     string
	IsActive  bool
}

// Stop represents an ordered stop along a route variant.
type Stop struct {
	ID            int64
	SequenceOrder int
	Name          string
	ReferenceNote string
	Lat           float64
	Lng           float64
}

// VariantDetail represents full route variant metadata, GeoJSON geometry, and ordered stops.
type VariantDetail struct {
	ID        int64
	RouteID   int64
	RouteCode string
	RouteName string
	ColorHex  string
	Direction string
	Label     string
	IsActive  bool
	Geometry  json.RawMessage
	Stops     []Stop
}
