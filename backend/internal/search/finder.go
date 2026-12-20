package search

import "context"

// RouteFinder defines the Strategy interface for finding candidate transit routes
// between an origin and destination (e.g., direct routes now, transfers later).
type RouteFinder interface {
	FindRoutes(ctx context.Context, query RouteSearchQuery) ([]RouteSearchResult, error)
}
