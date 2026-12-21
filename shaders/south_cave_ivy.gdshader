shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

void vertex() {
	bool woody = UV.x > .75 && UV.y > .75;
	float tip = woody ? 0.0 : 1.0 - fract(UV.y * 4.0);
	float breeze = sin(TIME * 1.2 + VERTEX.x * .87 + VERTEX.z * .58);
	VERTEX.x += .018 * tip * breeze * smoothstep(.01, .6, VERTEX.y);
}

void fragment() {
	vec4 leaf = texture(atlas, UV);
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = mix(.44, .19, smoothstep(8., 58., length(VERTEX)));
	ALBEDO = leaf.rgb * COLOR.rgb * vec3(1.24, 1.16, .98);
	vec3 up = VIEW_MATRIX[1].xyz;
	NORMAL = normalize((FRONT_FACING ? NORMAL : -NORMAL) + up * .46);
	ROUGHNESS = .87;
	SPECULAR = .07;
}
