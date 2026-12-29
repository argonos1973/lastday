shader_type spatial;
render_mode specular_disabled;

uniform sampler2D print_ink : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D pin : source_color, filter_linear_mipmap, repeat_disable;
uniform vec2 here = vec2(-1.0);

void fragment() {
	vec3 paper = texture(print_ink, UV).rgb;
	vec2 pin_uv = (UV - here) * vec2(textureSize(print_ink, 0)) / 144.0 + 0.5;
	vec4 marker = texture(pin, pin_uv);
	ALBEDO = mix(paper, marker.rgb, marker.a);
	ROUGHNESS = 0.96;
}
