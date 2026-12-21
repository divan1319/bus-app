package realtime

import (
	"math"
	"sort"
	"time"
)

const (
	earthRadiusMeters     = 6371000.0
	minSpeedForHeadingMPS = 1.5
)

// Confidence levels returned on clustered/reported BusPosition records.
const (
	ConfidenceLow    = "low"
	ConfidenceMedium = "medium"
	ConfidenceHigh   = "high"
)

// ConfidenceForCount maps the number of corroborating reports to a confidence tier.
func ConfidenceForCount(count int) string {
	switch {
	case count >= 3:
		return ConfidenceHigh
	case count == 2:
		return ConfidenceMedium
	default:
		return ConfidenceLow
	}
}

// Clusterer aggregates raw active bus positions into fused bus estimates.
type Clusterer interface {
	Cluster(positions []BusPosition) []BusPosition
}

// ProximityClusterer groups nearby sessions moving at compatible speed and heading
// into single corroborated bus positions using connected-component clustering.
type ProximityClusterer struct {
	MaxDistanceMeters     float64
	MaxHeadingDiffDegrees float64
	MaxSpeedDiffMPS       float64
	MinSpeedForHeadingMPS float64
}

// NewProximityClusterer returns a ProximityClusterer with positive defaults.
func NewProximityClusterer(maxDistanceMeters, maxHeadingDiffDegrees, maxSpeedDiffMPS float64) *ProximityClusterer {
	if maxDistanceMeters <= 0 {
		maxDistanceMeters = 60.0
	}
	if maxHeadingDiffDegrees <= 0 {
		maxHeadingDiffDegrees = 45.0
	}
	if maxSpeedDiffMPS <= 0 {
		maxSpeedDiffMPS = 5.0
	}
	return &ProximityClusterer{
		MaxDistanceMeters:     maxDistanceMeters,
		MaxHeadingDiffDegrees: maxHeadingDiffDegrees,
		MaxSpeedDiffMPS:       maxSpeedDiffMPS,
		MinSpeedForHeadingMPS: minSpeedForHeadingMPS,
	}
}

// Cluster merges compatible raw positions into deterministic clustered BusPositions
// sorted by SessionID.
func (c *ProximityClusterer) Cluster(positions []BusPosition) []BusPosition {
	n := len(positions)
	if n == 0 {
		return []BusPosition{}
	}

	// Copy and sort deterministically by SessionID before clustering so union order is reproducible.
	sorted := make([]BusPosition, n)
	copy(sorted, positions)
	sort.Slice(sorted, func(i, j int) bool {
		return sorted[i].SessionID < sorted[j].SessionID
	})

	parent := make([]int, n)
	for i := range parent {
		parent[i] = i
	}
	var find func(int) int
	find = func(x int) int {
		for parent[x] != x {
			parent[x] = parent[parent[x]]
			x = parent[x]
		}
		return x
	}
	union := func(a, b int) {
		ra, rb := find(a), find(b)
		if ra == rb {
			return
		}
		if ra < rb {
			parent[rb] = ra
		} else {
			parent[ra] = rb
		}
	}

	for i := 0; i < n; i++ {
		for j := i + 1; j < n; j++ {
			if c.compatible(sorted[i], sorted[j]) {
				union(i, j)
			}
		}
	}

	groups := make(map[int][]BusPosition, n)
	for i := 0; i < n; i++ {
		root := find(i)
		groups[root] = append(groups[root], sorted[i])
	}

	out := make([]BusPosition, 0, len(groups))
	for _, members := range groups {
		out = append(out, aggregateCluster(members))
	}

	sort.Slice(out, func(i, j int) bool {
		return out[i].SessionID < out[j].SessionID
	})
	return out
}

func (c *ProximityClusterer) compatible(a, b BusPosition) bool {
	if haversineMeters(a.Lat, a.Lng, b.Lat, b.Lng) > c.MaxDistanceMeters {
		return false
	}
	if math.Abs(a.Speed-b.Speed) > c.MaxSpeedDiffMPS {
		return false
	}
	minSpeed := c.MinSpeedForHeadingMPS
	if minSpeed <= 0 {
		minSpeed = minSpeedForHeadingMPS
	}
	if a.Speed >= minSpeed && b.Speed >= minSpeed {
		if circularHeadingDiff(a.Heading, b.Heading) > c.MaxHeadingDiffDegrees {
			return false
		}
	}
	return true
}

func aggregateCluster(members []BusPosition) BusPosition {
	if len(members) == 1 {
		b := members[0]
		b.UpdatedAt = b.UpdatedAt.UTC()
		if b.ReportCount < 1 {
			b.ReportCount = 1
		}
		b.Confidence = ConfidenceForCount(b.ReportCount)
		return b
	}

	// members are already sorted by SessionID ascending, so members[0].SessionID is lexically smallest.
	minID := members[0].SessionID
	prefix := minID
	if len(prefix) > 8 {
		prefix = prefix[:8]
	}

	var sumLat, sumLng, sumSpeed, sumSin, sumCos float64
	var latest time.Time
	totalReports := 0

	for _, m := range members {
		weight := 1
		if m.ReportCount > 1 {
			weight = m.ReportCount
		}
		totalReports += weight
		sumLat += m.Lat * float64(weight)
		sumLng += m.Lng * float64(weight)
		sumSpeed += m.Speed * float64(weight)
		rad := m.Heading * math.Pi / 180
		sumSin += math.Sin(rad) * float64(weight)
		sumCos += math.Cos(rad) * float64(weight)
		if m.UpdatedAt.After(latest) {
			latest = m.UpdatedAt
		}
	}

	meanHeading := math.Atan2(sumSin, sumCos) * 180 / math.Pi
	meanHeading = math.Mod(meanHeading+360, 360)
	// Avoid negative zero or rounding to 360.0.
	if meanHeading >= 360 || meanHeading == 0 {
		meanHeading = 0
	}

	count := float64(totalReports)
	return BusPosition{
		SessionID:   "cluster-" + prefix,
		Lat:         sumLat / count,
		Lng:         sumLng / count,
		Speed:       sumSpeed / count,
		Heading:     meanHeading,
		UpdatedAt:   latest.UTC(),
		ReportCount: totalReports,
		Confidence:  ConfidenceForCount(totalReports),
	}
}

func circularHeadingDiff(a, b float64) float64 {
	diff := math.Abs(math.Mod(a-b+360, 360))
	if diff > 180 {
		diff = 360 - diff
	}
	return diff
}

func haversineMeters(lat1, lng1, lat2, lng2 float64) float64 {
	rLat1 := lat1 * math.Pi / 180
	rLat2 := lat2 * math.Pi / 180
	dLat := (lat2 - lat1) * math.Pi / 180
	dLng := (lng2 - lng1) * math.Pi / 180

	sinLat := math.Sin(dLat / 2)
	sinLng := math.Sin(dLng / 2)
	h := sinLat*sinLat + math.Cos(rLat1)*math.Cos(rLat2)*sinLng*sinLng
	if h > 1 {
		h = 1
	}
	c := 2 * math.Atan2(math.Sqrt(h), math.Sqrt(1-h))
	return earthRadiusMeters * c
}
