package routes

import "encoding/json"

// ListRoutesResponse is the JSON payload for GET /api/v1/routes.
type ListRoutesResponse struct {
	Routes []RouteDTO `json:"routes"`
}

// RouteDTO serializes a route and its variants without geometry.
type RouteDTO struct {
	ID          int64               `json:"id"`
	Code        string              `json:"code"`
	Name        string              `json:"name"`
	Description string              `json:"description"`
	ColorHex    string              `json:"color_hex"`
	IsActive    bool                `json:"is_active"`
	Variants    []VariantSummaryDTO `json:"variants"`
}

// VariantSummaryDTO serializes a route variant summary.
type VariantSummaryDTO struct {
	ID        int64  `json:"id"`
	RouteID   int64  `json:"route_id"`
	Direction string `json:"direction"`
	Label     string `json:"label"`
	IsActive  bool   `json:"is_active"`
}

// VariantDetailDTO is the JSON payload for GET /api/v1/routes/{variantId}.
type VariantDetailDTO struct {
	ID        int64           `json:"id"`
	RouteID   int64           `json:"route_id"`
	RouteCode string          `json:"route_code"`
	RouteName string          `json:"route_name"`
	ColorHex  string          `json:"color_hex"`
	Direction string          `json:"direction"`
	Label     string          `json:"label"`
	IsActive  bool            `json:"is_active"`
	Geometry  json.RawMessage `json:"geometry"`
	Stops     []StopDTO       `json:"stops"`
}

// StopDTO serializes a stop on a route variant.
type StopDTO struct {
	ID            int64   `json:"id"`
	SequenceOrder int     `json:"sequence_order"`
	Name          string  `json:"name"`
	ReferenceNote string  `json:"reference_note"`
	Lat           float64 `json:"lat"`
	Lng           float64 `json:"lng"`
}

func toListRoutesResponse(items []Route) ListRoutesResponse {
	out := make([]RouteDTO, 0, len(items))
	for _, r := range items {
		variants := make([]VariantSummaryDTO, 0, len(r.Variants))
		for _, v := range r.Variants {
			variants = append(variants, VariantSummaryDTO{
				ID:        v.ID,
				RouteID:   v.RouteID,
				Direction: v.Direction,
				Label:     v.Label,
				IsActive:  v.IsActive,
			})
		}
		out = append(out, RouteDTO{
			ID:          r.ID,
			Code:        r.Code,
			Name:        r.Name,
			Description: r.Description,
			ColorHex:    r.ColorHex,
			IsActive:    r.IsActive,
			Variants:    variants,
		})
	}
	return ListRoutesResponse{Routes: out}
}

func toVariantDetailDTO(d *VariantDetail) VariantDetailDTO {
	stops := make([]StopDTO, 0, len(d.Stops))
	for _, s := range d.Stops {
		stops = append(stops, StopDTO{
			ID:            s.ID,
			SequenceOrder: s.SequenceOrder,
			Name:          s.Name,
			ReferenceNote: s.ReferenceNote,
			Lat:           s.Lat,
			Lng:           s.Lng,
		})
	}
	return VariantDetailDTO{
		ID:        d.ID,
		RouteID:   d.RouteID,
		RouteCode: d.RouteCode,
		RouteName: d.RouteName,
		ColorHex:  d.ColorHex,
		Direction: d.Direction,
		Label:     d.Label,
		IsActive:  d.IsActive,
		Geometry:  d.Geometry,
		Stops:     stops,
	}
}
