@tool
extends RefCounted
## Shared cross section where the freshwater channel cuts the authored eastern beach.
const Z := -235.0
const WATER_Y := 0.265
const DEPTH := 2.4
const HALF_WIDTH := 8.0
const SURFACE_SEAM_X := 498.3
const COAST_ORIGIN_X := 500.0
const BANK_WIDTH := HALF_WIDTH + 2.0
# Include the neighbouring open-sea row (8 m spacing) on each bank.
const WAVE_SEAM := Vector3(SURFACE_SEAM_X, Z, HALF_WIDTH + 8.0)

static func channel_depth(z: float) -> float:
	return DEPTH * (1.0 - smoothstep(HALF_WIDTH * 0.5, HALF_WIDTH, absf(z - Z)))

static func cut_height(z: float, natural_height: float) -> float:
	var side := absf(z - Z)
	if side >= BANK_WIDTH:
		return natural_height
	# Feather the final two metres into the berm above the actual waterline.
	var lip := smoothstep(HALF_WIDTH, BANK_WIDTH, side)
	return minf(natural_height, WATER_Y - channel_depth(z) + lip)
