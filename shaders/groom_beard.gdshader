shader_type spatial;
render_mode blend_mix, depth_draw_never, diffuse_lambert;

uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform vec4 pigment : source_color;
uniform float density;
uniform float length_factor;

void fragment() {
	float x = abs(UV2.x);
	float y = UV2.y;
	float z = COLOR.g * 0.6 - 0.3;
	// The same small mip chain supplies both the follicle pattern and the
	// lengthwise variation. Short stubble is finer and less directional.
	float roots = texture(grain, UV * vec2(0.21, 0.19)).r;
	vec2 flow = UV + vec2(0.014 * roots, 0.0);
	float fiber = texture(grain, flow * vec2(0.79, mix(1.25, 0.114, length_factor))).r;
	float tip = texture(grain, UV * vec2(1.13, 0.59)).r;
	float fuzz = (roots - 0.5) * 0.009 + (fiber - 0.5) * 0.009;
	float cheek = mix(3.338, 3.447, smoothstep(0.035, 0.155, x));
	float moustache = 3.387 - 0.005 * (1.0 - smoothstep(0.0, 0.008, x)) - 0.018 * smoothstep(0.015, 0.049, x);
	float upper = mix(moustache, cheek, smoothstep(0.035, 0.060, x));
	float top_mask = 1.0 - smoothstep(upper - 0.019, upper + 0.009, y + fuzz);
	float neck = mix(3.248, 3.298, smoothstep(0.025, 0.143, x));
	float bottom = smoothstep(neck - 0.012, neck + 0.015, y + fuzz);
	float neck_edge = smoothstep(0.033, 0.079, z + fuzz);
	float lips = length(vec2(x / 0.043, (y - 3.346) / 0.017));
	float mouth = smoothstep(0.85, 1.27, lips + fuzz * 12.0);
	float gap = 1.0 - 0.67 * smoothstep(0.009, 0.026, x) * (1.0 - smoothstep(0.026, 0.046, x))
		* (1.0 - smoothstep(0.002, 0.014, abs(y - 3.325)));
	float mask = top_mask * bottom * neck_edge * mouth * gap;
	float fibers = clamp(0.55 * fiber + 0.30 * tip + 0.15 * roots, 0.0, 1.0);
	float cover = mix(0.98*smoothstep(0.08, 0.80, fibers), 1.0, length_factor);
	ALBEDO = pigment.rgb * (0.22 + fibers * 0.96) * COLOR.r + vec3(0.047,0.041,0.035) * smoothstep(0.48,0.82,fibers);
	ROUGHNESS = 0.94 - fibers * 0.14;
	SPECULAR = 0.085;
	ALPHA = mask * density * cover;
}
