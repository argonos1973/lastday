shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D trunk : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D ridges : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 stem;
varying vec3 grain;
varying float light;

void vertex() {
	float scale = length(MODEL_MATRIX[2].xyz);
	stem = VERTEX * scale;
	stem.xy += fract(MODEL_MATRIX[3].xz * .314);
	grain = NORMAL;
	light = mix(.52, 1., smoothstep(-.025, .55, stem.z));
}

void fragment() {
	vec3 paint = texture(trunk, UV).rgb;
	float close = 1. - smoothstep(8., 25., length(VERTEX));
	if (close > .0) {
		// Cross the two vertical projections around the stem without a UV seam.
		vec3 p = stem * vec3(.96, .96, -.52);
		float face = smoothstep(.22, .88, abs(grain.x));
		vec3 scan = mix(texture(bark, p.xz).rgb, texture(bark, p.yz).rgb, face);
		vec2 a = texture(ridges, p.xz).xy * 2. - 1.;
		vec2 b = texture(ridges, p.yz).xy * 2. - 1.;
		vec3 relief = mix(vec3(a.x, 0., a.y), vec3(0., b.x, b.y), face);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * MODEL_NORMAL_MATRIX * relief * close * .86);
		paint = mix(paint, scan * vec3(2.18, 2.06, 1.95), close * .96);
	}
	ALBEDO = paint * light;
	ROUGHNESS = .93;
	SPECULAR = .14;
}
