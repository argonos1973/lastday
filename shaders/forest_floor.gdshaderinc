// Each scan repeats in its own layer, including its mip chain. NHR is linear:
// OpenGL normal XY, displacement and roughness from the same photograph.
uniform sampler2DArray floor_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2DArray floor_nhr : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool canopy_enabled = false;
uniform sampler2D canopy_mask : filter_linear, repeat_disable;
uniform vec2 canopy_minimum;
uniform vec2 canopy_span;

vec3 floor_linear(vec3 sample_colour) {
	// Compatibility reads source_color textures in display space.
	return OUTPUT_IS_SRGB ? sample_colour * sample_colour : sample_colour;
}

void forest_floor(vec2 p, float eye, float land, vec3 moss, vec3 ground_up, mat3 view,
		inout vec3 colour, inout vec3 normal, inout float roughness) {
	// Allow for third-person orbit and travel between mask updates. Never
	// stretch a clamped edge texel across the rest of the landscape.
	if (!canopy_enabled || eye >= 26.0 || land <= 0.0) { return; }
	vec2 uv = (p - canopy_minimum) / canopy_span;
	if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) { return; }
	vec4 crown = texture(canopy_mask, uv);
	float weight = land * smoothstep(.015, .34, crown.a) * (1.0 - smoothstep(12.0, 26.0, eye));
	if (weight < .001) { return; }

	float damp = forest_floor_noise(p * .014 + .5);
	float scatter = forest_floor_noise(p * .075);
	float fleck = forest_floor_noise(p * .21 + vec2(.73, .51));
	mat2 spin = mat2(vec2(.8, .6), vec2(-.6, .8));
	vec2 bend = p + vec2(scatter, fleck) * .058;
	vec3 soil_uv = vec3(spin * bend / 1.53, 0.0);
	vec3 leaf_uv = vec3(bend / 2.23, 1.0);
	vec4 soil_pack = texture(floor_nhr, soil_uv);
	vec4 leaf_pack = texture(floor_nhr, leaf_uv);

	// A broadleaf crown favours drifts, not a solid sheet. Raised leaves
	// break through the soil at the edges, with more needles under pines.
	float drift = (crown.r * .21 - crown.g * .34) * crown.a;
	drift += .88 * (scatter - .5) + .58 * (fleck - .5) - .16 - crown.b * .22;
	float dry = smoothstep(-.105, .105, drift + (leaf_pack.b - soil_pack.b) * .71);
	float green = smoothstep(.50, .66, .50 * damp + .30 * (1.0 - scatter) + .20 * fleck
		+ .22 * (soil_pack.b - .5) - .11 * crown.b);
	vec3 bark = floor_linear(texture(floor_albedo, soil_uv).rgb);
	vec3 loose = floor_linear(texture(floor_albedo, leaf_uv).rgb);
	vec3 top = mix(bark * vec3(.69, .76, .84), loose * vec3(1.49, 1.49, 1.34), dry);
	top = mix(top, floor_linear(moss) * vec3(.39, .64, .53), green);
	top *= (.76 + damp * .53) * (1.0 - .46 * crown.b);
	colour = mix(colour, OUTPUT_IS_SRGB ? sqrt(top) : top, weight);

	vec2 soil_xy = transpose(spin) * ((soil_pack.rg * 2.0 - 1.0) * vec2(1.0, -1.0));
	vec2 leaf_xy = (leaf_pack.rg * 2.0 - 1.0) * vec2(1.0, -1.0);
	// Moss can reuse the scanned leaf normal already fetched for the drift.
	// Keeping a second moss sampler here pushes the northern terrain past the
	// 16-image-unit limit of the compatibility renderer.
	vec2 moss_xy = vec2(-leaf_xy.y, leaf_xy.x);
	vec2 bump = mix(mix(soil_xy, leaf_xy, dry), moss_xy, green);
	vec3 tilted = normalize(ground_up + vec3(bump.x, 0.0, bump.y) * (1.0 - smoothstep(3.0, 18.0, eye)));
	normal = normalize(mix(normal, view * tilted, weight));
	roughness = mix(roughness, mix(clamp(mix(soil_pack.a, leaf_pack.a, dry), .67, .97), .88, green), weight);
}
