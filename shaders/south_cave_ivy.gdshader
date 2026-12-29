shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

void vertex() {
	bool ivy = UV.x > .5 && UV.y > .5;
	float breeze = sin(TIME * 1.2 + VERTEX.x * .87 + VERTEX.z * .58);
	float flex = ivy ? 1.0 - smoothstep(1.6, 3.3, VERTEX.y) : smoothstep(.02, .9, VERTEX.y);
	VERTEX.x += .015 * breeze * flex;
}

void fragment() {
	vec4 leaf = texture(atlas, UV);
	ALPHA = leaf.a;
	ALPHA_SCISSOR_THRESHOLD = mix(.44, .19, smoothstep(8., 58., length(VERTEX)));
	ALBEDO = leaf.rgb * COLOR.rgb;
	BACKLIGHT = ALBEDO * .18;
	vec3 up = VIEW_MATRIX[1].xyz;
	NORMAL = normalize((FRONT_FACING ? NORMAL : -NORMAL) + up * .46);
	ROUGHNESS = .87;
	SPECULAR = .07;
}
