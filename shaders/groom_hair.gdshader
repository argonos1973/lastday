shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap;

// The imported atlas carries the strand cutouts. Its neutral value modulates
// each player's pigment, so blond and charcoal hair keep their own hue.
uniform sampler2D locks : filter_linear_mipmap, repeat_enable;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec4 pigment : source_color;
void fragment() {
	vec4 lock = texture(locks, UV);
	float fiber = texture(grain, UV * vec2(1.68, 0.083)).r;
	float value = dot(lock.rgb, vec3(0.45, 0.4, 0.15));
	float strand = clamp(0.52 + (value - 0.30) * 1.40 + 0.48 * (fiber - 0.5), 0.21, 1.45);
	ALBEDO = UV.y < 0.0 ? vec3(0.052,0.043,0.036) : pigment.rgb * strand + vec3(0.038,0.031,0.026)*smoothstep(0.56,0.9,fiber);
	ALPHA = UV.y < 0.0 ? 1.0 : lock.a;
	ALPHA_SCISSOR_THRESHOLD = 0.45 + (0.50 - fiber) * 0.19;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = 0.92 - fiber * 0.14;
	SPECULAR = 0.045 + 0.085 * fiber;
}
