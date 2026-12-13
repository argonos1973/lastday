shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D concrete : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec2 pad_position;
void vertex() {
	pad_position = VERTEX.xz;
}

// Signed distances in metres. Keep thin markings readable on approach.
float ink(float d, float aa) {
	return 1.0 - smoothstep(-aa, aa, d);
}

void fragment() {
	vec2 p = pad_position;
	vec2 a = abs(p);
	float aa = max(0.004, 0.55 * length(fwidth(p)));
	float border = max(a.x, a.y);
	vec3 slab = texture(concrete, p / 4.5).rgb;
	vec3 stain = texture(concrete, p.yx / 16.0 + vec2(0.32, 0.71)).rgb;
	vec3 soil = texture(dirt, p / 3.2).rgb;
	float grain = texture(dirt, p / 0.95).g;
	float wear = 0.42 * slab.g + 0.30 * stain.g + 0.28 * grain;
	float grit = OUTPUT_IS_SRGB ? wear : sqrt(wear);
	float chips = smoothstep(0.32, 0.44, grit);

	// Expansion joints separate the poured slabs. Soil and crumbling edges
	// obscure the joints around the unpaved perimeter.
	vec2 joint = abs(fract(p / 2.64) - 0.5) * 2.64;
	float gap = ink(min(joint.x, joint.y) - 0.017, aa);
	float outline = max(border, (a.x + a.y) * 0.707 + 0.31);
	float edge = outline + 0.19 * (grit - 0.38);
	if (edge > 6.60) { discard; }
	vec3 surface = mix(vec3(slab.g), slab, 0.45) * vec3(0.90, 0.91, 0.98) * (0.73 + 0.8 * stain.g);
	float white = min(max(abs(a.x - 1.88) - 0.45, a.y - 3.35), max(a.x - 1.82, a.y - 0.45));
	float bars = max(abs(border - 6.10) - 0.085, min(a.x, a.y) - 2.18);
	float ring = abs(length(p) - 5.55) - 0.22;
	float paint = mix(0.08, 0.82, chips);
	surface = mix(surface, vec3(0.85, 0.84, 0.78), ink(min(white, bars), aa) * paint);
	surface = mix(surface, vec3(0.82, 0.52, 0.11), ink(ring, aa) * paint);
	surface *= 1.0 - 0.58 * gap;
	surface = mix(surface, soil * vec3(0.68, 0.69, 0.52), smoothstep(6.23, 6.65, edge + 1.9 * (grit - 0.38)));

	// Flush perimeter lights, no extra geometry, lights or shadow passes.
	float lens = length(vec2(border - 6.10, abs(min(a.x,a.y) - 1.16) - 1.16));
	surface = mix(surface, vec3(0.042, 0.048, 0.05), ink(lens - 0.14, aa));
	EMISSION = vec3(0.075, 0.66, 0.36) * ink(lens - 0.07, aa);
	ALBEDO = surface;
	ROUGHNESS = 0.84 + 0.1 * edge;
}
