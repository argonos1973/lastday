shader_type spatial;
render_mode cull_disabled;

// Metre-scaled UVs keep the laid strands the same size as the painter stretches.
void fragment() {
	float lay = UV.y * 3.0 + UV.x * 19.0;
	float strand = .5 + .5 * sin(lay * TAU);
	float fibre = .5 + .5 * sin((UV.y * 54.0 + UV.x * 240.0) * TAU);
	ALBEDO = mix(vec3(.24,.16,.075), vec3(.57,.43,.24), strand) * mix(.88,1.08,fibre);
	ROUGHNESS = .94;
	SPECULAR = .16;
	NORMAL_MAP = vec3(.5, .5 + .18 * cos(lay * TAU), 1.0);
	NORMAL_MAP_DEPTH = .55;
}
