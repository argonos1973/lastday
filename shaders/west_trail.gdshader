shader_type spatial;
render_mode cull_disabled;
uniform sampler2D dirt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stain : filter_linear_mipmap, repeat_enable;

void fragment() {
	vec2 p = vec2(UV.x, UV.y*.5);
	vec3 earth = texture(dirt, p).rgb;
	float patches = texture(stain,p*vec2(.9,.16)).r;
	float flecks = texture(stain,p*vec2(4.,1.)).r;
	float fade = smoothstep(18.,70.,UV2.x);
	if (abs(UV.x-.5) + fade*.68 > .18+.24*patches+.11*flecks) { discard; }
	ALBEDO = earth * vec3(.75,.62,.45) * (.56+.57*patches);
	ROUGHNESS = .95;
}
