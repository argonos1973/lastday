shader_type spatial;
render_mode cull_disabled,diffuse_burley;

uniform sampler2D leaf_card : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

void vertex() {
	VERTEX.y = mix(VERTEX.y, -.045, smoothstep(10., 15., length(MODELVIEW_MATRIX[3].xyz)));
}

void fragment() {
	vec4 c = texture(leaf_card, UV);
	if (c.a < 0.38) {
		discard;
	}
	ALBEDO = c.rgb * (OUTPUT_IS_SRGB ? sqrt(COLOR.rgb) : COLOR.rgb);
	ROUGHNESS = 0.86;
	SPECULAR = 0.12;
	BACKLIGHT = ALBEDO * 0.22;
}
