shader_type spatial;
render_mode blend_mix, depth_draw_never, diffuse_lambert;

uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec4 pigment : source_color;

void fragment() {
	// Unposed coordinates stay attached to the scalp through bone animation.
	float x = abs(UV2.x);
	float y = UV2.y;
	float z = COLOR.g * 0.6 - 0.3;
	float temple = smoothstep(0.065, 0.148, x);
	float rear = mix(3.355, 3.506, smoothstep(-0.174, -0.045, z));
	float forehead = 3.568 + temple * 0.038;
	float edge = mix(rear, forehead, smoothstep(-0.037, 0.178, z));
	float grain_fine = texture(grain, UV * 1.95).r;
	float roots = texture(grain, UV * 0.61).r;
	float fade = smoothstep(-0.012, 0.036, y - edge + (roots - 0.5) * 0.012);
	ALBEDO = pigment.rgb * (0.49 + 0.69 * grain_fine);
	ROUGHNESS = 0.95;
	SPECULAR = 0.09;
	ALPHA = fade * clamp(0.48 + 0.66 * grain_fine + 0.06 * (roots - 0.5), 0.0, 0.98);
}
