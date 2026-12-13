@tool
extends RefCounted
## Shared cross section where the freshwater channel cuts the authored eastern beach.
const Z := -235.0
const WATER_Y := 0.265
const DEPTH := 2.4
# River half-width upstream of the estuary.
const HALF_WIDTH := 8.0
const SURFACE_SEAM_X := 498.3
const COAST_ORIGIN_X := 500.0
# The channel opens from FLARE_START_X and bells out at the shoreline, the way
# a sand-bar mouth widens, instead of crossing the beach as a straight trench.
const FLARE_START_X := 474.0
const FLARE_BELL_X := 492.0
const FLARE_END_X := 504.0
# Above the waterline the cut banks ease into the natural beach over this run.
const BANK_RUN := 5.0
const MAX_HALF_WIDTH := HALF_WIDTH + 7.0
# Outermost lateral reach of the cut, at the widest point of the mouth.
const BANK_WIDTH := MAX_HALF_WIDTH + BANK_RUN
# Include the neighbouring open-sea row (8 m spacing) on each bank.
const WAVE_SEAM := Vector3(SURFACE_SEAM_X, Z, MAX_HALF_WIDTH + 8.0)
# Where the bed turns from river gravel to the beach's wet sand.
const SAND_START_X := 452.0
const SAND_FULL_X := 482.0
# Inland edge of the imported beach; it covers the riverbed east of here.
const BEACH_COVER_X := 487.5

## Half-width of the water at `x` (the bed reaches WATER_Y there).
static func half_width_at(x: float) -> float:
	var funnel := smoothstep(FLARE_START_X, 499.0, x)
	var bell := smoothstep(FLARE_BELL_X, FLARE_END_X, x)
	return HALF_WIDTH + 3.0 * funnel + 4.0 * bell * bell

static func channel_depth(x: float, z: float) -> float:
	var half := half_width_at(x)
	return DEPTH * (1.0 - smoothstep(half * 0.5, half, absf(z - Z)))

static func cut_height(x: float, z: float, natural_height: float) -> float:
	var side := absf(z - Z)
	var half := half_width_at(x)
	if side < half:
		return minf(natural_height, WATER_Y - channel_depth(x, z))
	if natural_height <= WATER_Y or side >= half + BANK_RUN:
		return natural_height
	# The bank leaves the water's edge and eases into the beach surface.
	return lerpf(WATER_Y, natural_height, smoothstep(half, half + BANK_RUN, side))

## Lateral extent touched by the cut at `x`.
static func cut_extent(x: float) -> float:
	return half_width_at(x) + BANK_RUN

## 0 for the gravel bed upstream, 1 where the estuary bed is beach sand.
static func sand_weight(x: float, z: float) -> float:
	return smoothstep(SAND_START_X, SAND_FULL_X, x) * (1.0 - smoothstep(30.0, 45.0, absf(z - Z)))

## Damp sand at the waterline, shared by the procedural bed and imported beach.
static func bank_wetness(edge_distance: float) -> float:
	return 1.0 - smoothstep(-.3, 1.2, edge_distance)

## Shader `estuary` uniform: seam X, channel centre Z, water half-width at the
## seam and channel depth. Shared by the channel and sea surfaces.
static func estuary_uniform() -> Vector4:
	return Vector4(SURFACE_SEAM_X, Z, half_width_at(SURFACE_SEAM_X), DEPTH)
