package search

// SearchPlacesResponse is the JSON payload for GET /api/v1/search/places.
type SearchPlacesResponse struct {
	Places []PlaceDTO `json:"places"`
}

// PlaceDTO serializes a searchable stop or POI.
type PlaceDTO struct {
	ID       int64   `json:"id"`
	Source   string  `json:"source"`
	Name     string  `json:"name"`
	Category string  `json:"category"`
	Lat      float64 `json:"lat"`
	Lng      float64 `json:"lng"`
}

// SearchRoutesResponse is the JSON payload for GET /api/v1/search/routes.
type SearchRoutesResponse struct {
	Results []RouteSearchResultDTO `json:"results"`
}

// RouteSearchResultDTO serializes a matching route variant suggestion.
type RouteSearchResultDTO struct {
	VariantID             int64   `json:"variant_id"`
	RouteID               int64   `json:"route_id"`
	RouteCode             string  `json:"route_code"`
	RouteName             string  `json:"route_name"`
	ColorHex              string  `json:"color_hex"`
	Direction             string  `json:"direction"`
	Label                 string  `json:"label"`
	OriginWalkMeters      float64 `json:"origin_walk_meters"`
	DestinationWalkMeters float64 `json:"destination_walk_meters"`
	TotalWalkMeters       float64 `json:"total_walk_meters"`
	OriginFraction        float64 `json:"origin_fraction"`
	DestinationFraction   float64 `json:"destination_fraction"`
}

func toSearchPlacesResponse(items []Place) SearchPlacesResponse {
	out := make([]PlaceDTO, 0, len(items))
	for _, p := range items {
		out = append(out, PlaceDTO{
			ID:       p.ID,
			Source:   p.Source,
			Name:     p.Name,
			Category: p.Category,
			Lat:      p.Lat,
			Lng:      p.Lng,
		})
	}
	return SearchPlacesResponse{Places: out}
}

func toSearchRoutesResponse(items []RouteSearchResult) SearchRoutesResponse {
	out := make([]RouteSearchResultDTO, 0, len(items))
	for _, r := range items {
		out = append(out, RouteSearchResultDTO{
			VariantID:             r.VariantID,
			RouteID:               r.RouteID,
			RouteCode:             r.RouteCode,
			RouteName:             r.RouteName,
			ColorHex:              r.ColorHex,
			Direction:             r.Direction,
			Label:                 r.Label,
			OriginWalkMeters:      r.OriginWalkMeters,
			DestinationWalkMeters: r.DestinationWalkMeters,
			TotalWalkMeters:       r.TotalWalkMeters,
			OriginFraction:        r.OriginFraction,
			DestinationFraction:   r.DestinationFraction,
		})
	}
	return SearchRoutesResponse{Results: out}
}
