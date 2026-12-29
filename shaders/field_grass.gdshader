shader_type spatial;
render_mode cull_disabled, diffuse_burley, world_vertex_coords;

uniform sampler2D shoots : source_color, filter_linear_mipmap;
uniform vec2 fade_range = vec2(48.0, 68.0);
varying float cutoff;
varying float light_at_tip;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float range = distance(root.xz, CAMERA_POSITION_WORLD.xz);
	float fade = smoothstep(fade_range.x, fade_range.y, range);
	// UVs belong to the photographed shoots, not to a root-to-tip gradient.
	float height = max(VERTEX.y - root.y, 0.0);
	light_at_tip = smoothstep(0.0, 0.65 * length(MODEL_MATRIX[1].xyz), height);
	float phase = dot(root.xz, vec2(0.8, 0.54)) + TIME * 1.8;
	float gust = sin(phase) + 0.35 * sin(phase * 0.43 + TIME * 0.7);
	VERTEX.xz += vec2(0.12, 0.054) * (gust * height * light_at_tip);
	VERTEX.y = mix(VERTEX.y, root.y - 0.06, fade);
	cutoff = mix(0.40, 0.22, smoothstep(5.0, 28.0, range));
	// The instance pigment now tints the photograph rather than replacing it.
	COLOR.rgb = clamp(COLOR.rgb / vec3(0.14, 0.17, 0.08), vec3(0.52), vec3(1.65));
	if (OUTPUT_IS_SRGB) {
		COLOR.rgb = sqrt(COLOR.rgb);
	}
}

void fragment() {
	vec4 shoot = texture(shoots, UV);
	if (shoot.a < cutoff) { discard; }
	ALBEDO = shoot.rgb * COLOR.rgb * mix(0.65, 1.0, light_at_tip);
	NORMAL = normalize((FRONT_FACING ? NORMAL : -NORMAL) + (VIEW_MATRIX * vec4(0.0, 0.58, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.94;
	SPECULAR = 0.12;
	BACKLIGHT = ALBEDO * 0.22 * light_at_tip;
}
