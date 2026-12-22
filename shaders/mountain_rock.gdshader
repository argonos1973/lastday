shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D leaf_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leaf_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leaf_roughness : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D granite_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_height : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D variation : filter_linear_mipmap, repeat_enable;
uniform float leaf_scale = 0.45;
uniform bool outcrop = false;
uniform bool island = false;
uniform sampler2D sand_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 sand_gain = vec3(1.14, 1.16, 1.10);

varying vec3 world_position;
varying vec3 world_normal;
varying vec4 ridge;

#include "res://shaders/forest_floor.gdshaderinc"

vec3 triplanar_rgb(sampler2D tex, vec3 p, vec3 w) {
	return texture(tex, p.zy).rgb * w.x
		+ texture(tex, p.xz).rgb * w.y
		+ texture(tex, p.xy).rgb * w.z;
}

float triplanar_r(sampler2D tex, vec3 p, vec3 w) {
	return texture(tex, p.zy).r * w.x
		+ texture(tex, p.xz).r * w.y
		+ texture(tex, p.xy).r * w.z;
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	ridge = COLOR;
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 weights = pow(abs(n), vec3(4.0));
	weights /= max(dot(weights, vec3(1.0)), 0.001);

	// 1) Suelo de bosque base (idéntico en y~0 a forest_ground.gdshader para fusión sin costura)
	vec2 uv = world_position.xz * leaf_scale;
	float patches = texture(variation, world_position.xz * 0.009).r;
	float detail = texture(variation, world_position.xz * 0.057 + vec2(0.31)).r;
	float macro_var = texture(variation, world_position.xz * 0.0032 + vec2(0.17, 0.73)).r;
	// Break up the tiles on open headlands, without shifting the mainland
	// UVs where the ridge fades into forest_ground.
	vec2 drift = island ? vec2(patches, macro_var) - vec2(0.5) : vec2(0.0);
	uv += drift * 0.78;

	vec3 leaves_a = texture(leaf_albedo, uv).rgb;
	vec3 leaves_b = texture(leaf_albedo, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.79 + vec2(0.37, 0.61)).rgb;
	vec3 leaves = mix(leaves_a, leaves_b, smoothstep(0.32, 0.68, detail) * 0.62);
	if (island) {
		// At sea and in flight the small leaf pattern reads as a grid. Use
		// only the low-frequency colour of the scan for distant headlands.
		vec2 turf_uv = world_position.xz * .031 + drift.yx * .43;
		vec3 turf = textureLod(leaf_albedo, turf_uv, 5.0).rgb;
		leaves = mix(leaves, turf, .86 * smoothstep(12.0, 65.0, length(VERTEX)));
	}

	vec3 p_soil = world_position * 0.32;
	p_soil.xz += drift.yx * 0.54;
	vec3 soil_raw = triplanar_rgb(soil_albedo, p_soil, weights);
	vec3 soil = soil_raw * vec3(0.65, 0.58, 0.47);

	float exposed = smoothstep(0.47, .69, patches + detail * 0.16);
	exposed = max(exposed * 0.8, 1.0 - smoothstep(0.50, 0.88, n.y));
	vec3 needles_tint = mix(vec3(0.65, 0.70, 0.58), vec3(0.78, 0.80, 0.67), smoothstep(0.25, 0.75, patches));
	vec3 forest_surface = mix(leaves * needles_tint, soil, exposed);
	float moss = smoothstep(0.48, 0.72, detail) * (1.0 - exposed) * 0.58;
	forest_surface = mix(forest_surface, forest_surface * vec3(0.69, 0.79, 0.55), moss);
	if (island) {
		float scrub = smoothstep(0.27, 0.69, macro_var * 0.44 + patches * 0.38 + detail * 0.18);
		forest_surface *= mix(vec3(0.97, 1.04, 0.96), vec3(0.56, 1.14, 0.74), scrub);
	}
	float micro_ao = mix(0.88, 1.03, smoothstep(0.22, 0.78, detail));
	forest_surface *= mix(0.88, 1.04, patches) * micro_ao;

	// 2) Roca granítica y pizarra de montaña (proyección triplanar multiescala)
	// Match each colour projection to its own relief. Coherent offsets break
	// the grid across a ridge and continue onto the embedded outcrops.
	vec3 face = world_position * vec3(1.0, -1.0, 1.0);
	vec3 joint = face * 0.077 + vec3(macro_var, patches, macro_var) * 0.32;
	// Tilt the seam of the large projection to avoid repeated horizontal bands.
	joint.y += dot(joint.xz, vec2(-0.33, 0.26));
	joint.xz += joint.y * vec2(0.33, -0.26);
	vec3 grain = face * 0.37 + vec3(1.7, 0.9, 2.3);
	vec3 rock_macro = triplanar_rgb(rock_albedo, joint, weights);
	vec3 rock_mid = triplanar_rgb(rock_albedo, grain, weights);
	float h_coarse = triplanar_r(rock_height, joint, weights);
	float h_fine = triplanar_r(rock_height, grain, weights);
	vec3 granite_fine = triplanar_rgb(granite_albedo, world_position * 0.48, weights);
	float distance_fade = 1.0 - smoothstep(25.0, 145.0, length(VERTEX));
	float grain_mix = mix(0.25, 0.52, distance_fade) + (detail - 0.5) * 0.23;
	vec3 rock_base = mix(rock_macro, rock_mid, grain_mix);
	// Keep the same slate / granite palette under Compatibility and Mobile.
	float stone_value = dot(rock_base, vec3(0.24, 0.68, 0.08));
	rock_base = mix(vec3(stone_value), rock_base, 0.19);

	// Irregular weathered rock: avoid periodic sine bands wrapping every peak.
	vec2 bedding_uv = world_position.xz * 0.016 + world_position.y * vec2(0.011, -0.014);
	bedding_uv += vec2(macro_var, patches) * 0.10;
	float strata_wave = texture(variation, bedding_uv).r;
	float wall = 1.0 - smoothstep(0.58, 0.90, n.y);
	float ledge_crevice = (1.0 - smoothstep(0.25, 0.59, mix(h_coarse, h_fine, 0.35))) * (0.6 + 0.4 * wall);
	vec3 strata_tint = mix(vec3(0.86, 0.91, 0.98), vec3(1.10, 1.08, 1.06), smoothstep(0.24, 0.78, strata_wave));
	float seepage_noise = texture(variation, vec2((world_position.x - world_position.z) * 0.021, world_position.y * 0.006)).r;
	float seepage = smoothstep(0.57, 0.82, seepage_noise) * wall;
	strata_tint *= (1.0 - 0.16 * seepage) * (1.0 - 0.36 * ledge_crevice);
	strata_tint *= mix(0.91, 1.11, macro_var);

	// Liquen alpino en caras rocosas soleadas de media/alta montaña
	float lichen_mask = smoothstep(0.58, 0.78, detail) * smoothstep(8.0, 28.0, world_position.y) * smoothstep(0.35, 0.75, n.y);
	strata_tint *= mix(vec3(1.0), vec3(0.83, 0.90, 0.63), lichen_mask);
	vec3 cliff_color = rock_base * (OUTPUT_IS_SRGB ? strata_tint : strata_tint * strata_tint);

	// 3) Pedregal subalpino (scree / grava fría) en pendientes medias y meseta alta
	vec3 scree_color = mix(soil_raw * vec3(0.68, 0.66, 0.62), granite_fine * vec3(0.76, 0.75, 0.72), 0.55);
	vec3 alpine_meadow = mix(forest_surface * vec3(0.88, 0.84, 0.74), scree_color, smoothstep(16.0, 44.0, world_position.y + (patches - 0.5) * 8.0) * 0.68);
	float plateau_gravel = smoothstep(48.0, 55.2, world_position.y) * smoothstep(0.86, 0.97, n.y);
	alpine_meadow = mix(alpine_meadow, scree_color * mix(0.82, 1.04, detail), plateau_gravel * 0.65);

	// 4) Mezcla de Roca Escarpada vs Suelo/Pradera según pendiente y altitud
	float alt_rock_boost = smoothstep(4.0, 38.0, world_position.y) * 0.20;
	float slope_rock = 1.0 - smoothstep(0.58 + alt_rock_boost * 0.55, 0.88 + alt_rock_boost * 0.25, n.y - (detail - 0.5) * 0.12);
	// En cumbres muy altas (> 57 m) la roca aflora incluso en pendientes moderadas
	float high_peak_rock = smoothstep(56.6, 63.0, world_position.y) * (1.0 - smoothstep(0.65, 0.92, n.y));
	float rock_weight = clamp(max(slope_rock, high_peak_rock), 0.0, 1.0);
	// Only the Terrain3D bake has zero vertex alpha. G is the painted
	// rock exposure and B the loose stone that collects in gullies.
	float painted = 1.0 - ridge.a;
	float talus = painted * ridge.b * smoothstep(0.36, 0.82, n.y);
	alpine_meadow = mix(alpine_meadow, scree_color, talus);
	float painted_rock = smoothstep(0.04, 0.93, ridge.g + (detail - 0.5) * 0.32);
	rock_weight = mix(rock_weight, painted_rock, painted * 0.78) * (1.0 - 0.7 * talus);
	// En la base misma (y < 1.2 m) suavizamos hacia el suelo del bosque para evitar cualquier corte
	float foot_blend = smoothstep(0.15, 2.4, world_position.y);
	rock_weight = outcrop ? 1.0 : rock_weight * mix(0.25, 1.0, foot_blend);

	vec3 mountain_col = mix(alpine_meadow, cliff_color, rock_weight);

	// Oclusión de barrancos / concavidades codificada opcionalmente en COLOR.r (por defecto 1.0)
	float valley_ao = mix(0.78, 1.02, ridge.r);
	valley_ao = mix(valley_ao, mix(0.43, 1.12, ridge.r), painted);
	ALBEDO = mountain_col * valley_ao;

	// 6) Relieve normal combinando hojarasca en llano y relieve pétreo triplanar en roca/montaña
	float h_rock = mix(h_coarse, h_fine, grain_mix * 0.55) - ledge_crevice * 0.12 + strata_wave * 0.025;

	vec3 dpdx = dFdx(VERTEX);
	vec3 dpdy = dFdy(VERTEX);
	vec3 r1 = cross(dpdy, NORMAL);
	vec3 r2 = cross(NORMAL, dpdx);
	float det = dot(dpdx, r1);
	float bump_strength = mix(0.018, 0.32, rock_weight) * mix(0.38, 1.0, distance_fade);
	vec3 rock_gradient = sign(det) * (dFdx(h_rock) * r1 + dFdy(h_rock) * r2);
	vec3 bumped_view_n = normalize(abs(det) * NORMAL - rock_gradient * bump_strength);

	vec3 leaf_n = texture(leaf_normal, uv).xyz * 2.0 - 1.0;
	vec3 relief_world = normalize(vec3(leaf_n.x * 0.68, max(leaf_n.z, 0.22), leaf_n.y * 0.68));
	vec3 forest_view_n = normalize((VIEW_MATRIX * vec4(normalize(mix(n, relief_world, weights.y * (1.0 - exposed * 0.65) * distance_fade)), 0.0)).xyz);

	NORMAL = normalize(mix(forest_view_n, bumped_view_n, clamp(rock_weight * 0.88 + foot_blend * 0.35, 0.0, 1.0)));

	float base_rough = mix(clamp(texture(leaf_roughness, uv).r, 0.68, 0.96), 0.96, exposed);
	float rock_rough = mix(0.88, 0.72, seepage * 0.6);
	ROUGHNESS = mix(base_rough, rock_rough, rock_weight);
	SPECULAR = mix(0.20, 0.28, rock_weight);
	// Continue the forest onto low slopes. Cliffs, talus and the island's
	// painted sand and footpaths retain their own surfaces.
	forest_floor(world_position.xz, length(VERTEX), (1.0 - rock_weight) * (1.0 - talus),
		leaves_a, n, mat3(VIEW_MATRIX), ALBEDO, NORMAL, ROUGHNESS);

	if (island) {
		// The Terrain3D controls use COLOR. UV carries the surveyed beach
		// fringe and wetness; UV2.x keeps paths and camp traffic in metres.
		vec2 p = world_position.xz;
		vec2 macro_uv = p / 27.0;
		vec2 ripple_uv = mat2(vec2(.8,.6),vec2(-.6,.8)) * p / 3.1;
		float fine = dot(texture(sand_texture, ripple_uv).rgb, vec3(.30,.55,.15));
		vec3 sand = texture(sand_texture, macro_uv).rgb * sand_gain * mix(.84,1.12,smoothstep(.25,.75,fine));
		float fringe = clamp(UV.x + (detail-.5)*.8*UV.x*(1.0-UV.x)*4.0, 0.0, 1.0);
		float wet = max(UV.y, 1.0-smoothstep(.29,.92,world_position.y+.16*(detail-.5)));
		vec2 track_uv = mat2(vec2(.93,.37),vec2(-.37,.93))*p*.32;
		vec3 track = mix(texture(soil_texture, track_uv).rgb, texture(soil_texture, track_uv*.37+vec2(.23,.71)).rgb, .32);
		float wear = clamp(UV2.x + (detail-.5)*.20, 0.0, 1.0);
		vec3 inland = mix(ALBEDO, track * mix(vec3(.68,.65,.57),vec3(.91,.87,.76),patches), wear);
		ALBEDO = mix(sand, inland, fringe) * mix(vec3(1.0),vec3(.45,.44,.42),wet);
		vec2 ripples = (texture(sand_normal,macro_uv).rg*2.0-1.0)*.55 + (texture(sand_normal,ripple_uv).rg*2.0-1.0)*.75;
		vec3 beach_n = normalize(n + vec3(ripples.x,0.0,-ripples.y)*.32*mix(1.0,.35,wet));
		NORMAL = normalize(mix((VIEW_MATRIX * vec4(beach_n,0.0)).xyz, NORMAL, fringe));
		ROUGHNESS = mix(mix(.95,.30,wet), ROUGHNESS, fringe);
		SPECULAR = mix(mix(.12,.55,wet), SPECULAR, fringe);
	}
}
