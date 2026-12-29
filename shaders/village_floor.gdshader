shader_type spatial;
render_mode cull_disabled;

uniform sampler2D boards : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grain : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D contact : filter_linear, repeat_disable;
uniform vec2 room;
varying vec2 point;

void vertex() {
	point = VERTEX.xz;
}

void fragment() {
	vec2 inset = room * .5 - abs(point);
	float edge = 1. - smoothstep(.18, .94, min(inset.x, inset.y));
	float shade = max(texture(contact, point / room + .5).r, .68 * edge);
	vec3 wood = texture(boards, UV).rgb;
	vec3 relief = texture(grain, UV).rgb;
	// Dirt remains in the grain alongside the skirting, while the grain
	// along the clear path from the threshold has been worn smoother.
	float clear = (1. - shade) * (1. - smoothstep(.26, 2.1, abs(point.x)));
	float worn = clear * smoothstep(-1.6, 2.5, point.y);
	float dust = clamp(shade * (.24 + abs(relief.x - .5)) + .15 * worn, 0., .58);
	vec3 finish = mix(wood * vec3(1.46, 1.38, 1.24), vec3(.18, .13, .085), dust);
	ALBEDO = finish * (1. - shade * .69);
	NORMAL_MAP = relief;
	NORMAL_MAP_DEPTH = 1.12 - worn * .54;
	ROUGHNESS = clamp(.68 + shade * .24 + abs(relief.y - .5) - worn * .24, .38, .98);
	SPECULAR = .28;
}
