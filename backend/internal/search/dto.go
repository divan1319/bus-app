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
	Results   []RouteSearchResultDTO `json:"results"`
	Transfers []TransferRouteDTO     `json:"transfers"`
}

// TransferPointDTO serializes the transfer location between two route legs.
type TransferPointDTO struct {
	Name string  `json:"name"`
	Lat  float64 `json:"lat"`
	Lng  float64 `json:"lng"`
}

// TransferRouteDTO serializes a 1-transfer itinerary suggestion.
type TransferRouteDTO struct {
	FirstLeg              RouteSearchResultDTO `json:"first_leg"`
	SecondLeg             RouteSearchResultDTO `json:"second_leg"`
	TransferPoint         TransferPointDTO     `json:"transfer_point"`
	OriginWalkMeters      float64              `json:"origin_walk_meters"`
	TransferWalkMeters    float64              `json:"transfer_walk_meters"`
	DestinationWalkMeters float64              `json:"destination_walk_meters"`
	TotalWalkMeters       float64              `json:"total_walk_meters"`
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

func toRouteSearchResultDTO(r RouteSearchResult) RouteSearchResultDTO {
	return RouteSearchResultDTO{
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
	}
}

func toSearchRoutesResponse(items []RouteSearchResult, transfers []TransferRouteResult) SearchRoutesResponse {
	out := make([]RouteSearchResultDTO, 0, len(items))
	for _, r := range items {
		out = append(out, toRouteSearchResultDTO(r))
	}
	txOut := make([]TransferRouteDTO, 0, len(transfers))
	for _, t := range transfers {
		txOut = append(txOut, TransferRouteDTO{
			FirstLeg:  toRouteSearchResultDTO(t.FirstLeg),
			SecondLeg: toRouteSearchResultDTO(t.SecondLeg),
			TransferPoint: TransferPointDTO{
				Name: t.TransferPoint.Name,
				Lat:  t.TransferPoint.Lat,
				Lng:  t.TransferPoint.Lng,
			},
			OriginWalkMeters:      t.OriginWalkMeters,
			TransferWalkMeters:    t.TransferWalkMeters,
			DestinationWalkMeters: t.DestinationWalkMeters,
			TotalWalkMeters:       t.TotalWalkMeters,
		})
	}
	return SearchRoutesResponse{
		Results:   out,
		Transfers: txOut,
	}
}
