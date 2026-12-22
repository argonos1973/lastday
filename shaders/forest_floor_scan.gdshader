shader_type spatial;
render_mode cull_disabled;

uniform bool conform_to_survey = false;
uniform sampler2D survey : filter_nearest, repeat_disable;
uniform vec2 survey_origin;
uniform float grid_step = 4.0;
uniform sampler2D wood : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic;
uniform float embed = 0.0;
uniform vec3 tone = vec3(1.0);
varying float gap;

void vertex() {
	gap = VERTEX.y - embed;
	// Sink into the surface before a walking cell leaves the stream.
	VERTEX.y = mix(gap, -.07, smoothstep(10., 15., length(MODELVIEW_MATRIX[3].xyz)));
	if (conform_to_survey) {
		vec2 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
		vec2 cells = (p - survey_origin) / grid_step;
		ivec2 base = clamp(ivec2(floor(cells)), ivec2(0), textureSize(survey, 0) - ivec2(2));
		vec2 t = clamp(cells - vec2(base), vec2(0.0), vec2(1.0));
		int s = 1;
		if (t.x + t.y > 1.0) {
			base += ivec2(1);
			t = 1.0 - t;
			s = -1;
		}
		float h = texelFetch(survey, base, 0).r;
		vec2 rise = vec2(
			texelFetch(survey, base + ivec2(s, 0), 0).r,
			texelFetch(survey, base + ivec2(0, s), 0).r
		) - h;
		float y = h + dot(t, rise);
		float object_scale = length(MODEL_MATRIX[1].xyz);
		VERTEX.y += (y - MODEL_MATRIX[3].y) / object_scale;
		vec3 incline = vec3(rise.x, 0.0, rise.y) * (float(s) / grid_step);
		NORMAL = normalize(NORMAL - transpose(mat3(MODEL_MATRIX)) * incline * (NORMAL.y / object_scale));
	}
}

void fragment() {
	vec3 c = texture(wood, UV).rgb;
	vec3 tint = tone * mix(0.50, 1.0, smoothstep(0.0, 0.032, gap));
	ALBEDO = c * (OUTPUT_IS_SRGB ? sqrt(tint) : tint);
	NORMAL_MAP = texture(relief, UV).rgb;
	NORMAL_MAP_DEPTH = 0.83;
	ROUGHNESS = 0.85;
	SPECULAR = 0.14;
}
