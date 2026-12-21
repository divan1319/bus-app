package search

// Place represents a searchable stop or point of interest.
type Place struct {
	ID       int64
	Source   string // "stop" or "poi"
	Name     string
	Category string
	Lat      float64
	Lng      float64
}

// RouteSearchQuery holds origin/destination coordinates and search radius in meters.
type RouteSearchQuery struct {
	OrigLat          float64
	OrigLng          float64
	DestLat          float64
	DestLng          float64
	RadiusMeters     float64
	IncludeTransfers bool
}

// RouteSearchResult represents a matching directional route variant for a trip query.
type RouteSearchResult struct {
	VariantID             int64
	RouteID               int64
	RouteCode             string
	RouteName             string
	ColorHex              string
	Direction             string
	Label                 string
	OriginWalkMeters      float64
	DestinationWalkMeters float64
	TotalWalkMeters       float64
	OriginFraction        float64
	DestinationFraction   float64
}

// TransferPoint identifies where a rider transfers between two route legs.
type TransferPoint struct {
	Name string
	Lat  float64
	Lng  float64
}

// TransferRouteResult represents a 1-transfer itinerary across two distinct routes.
type TransferRouteResult struct {
	FirstLeg              RouteSearchResult
	SecondLeg             RouteSearchResult
	TransferPoint         TransferPoint
	OriginWalkMeters      float64
	TransferWalkMeters    float64
	DestinationWalkMeters float64
	TotalWalkMeters       float64
}
