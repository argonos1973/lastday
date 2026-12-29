shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform sampler2D pigment : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
uniform sampler2D surface : filter_linear_mipmap;
uniform vec2 fade_range = vec2(45., 65.);

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float fade = smoothstep(fade_range.x, fade_range.y, distance(CAMERA_POSITION_WORLD.xz, root.xz));
	VERTEX.x += sin(TIME * 1.3 + root.x * .6 + root.z * .4) * .018 * max(VERTEX.y, 0.);
	VERTEX.y = mix(VERTEX.y, -.06, fade);
}

void fragment() {
	vec4 leaf = texture(pigment, UV);
	if (leaf.a < .42) { discard; }
	ALBEDO = leaf.rgb;
	NORMAL = FRONT_FACING ? NORMAL : -NORMAL;
	NORMAL_MAP = texture(relief, UV).rgb;
	ROUGHNESS = texture(surface, UV).g;
	SPECULAR = .16;
	BACKLIGHT = ALBEDO * .22;
}
