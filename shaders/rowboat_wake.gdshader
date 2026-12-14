shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_cells : repeat_enable, filter_linear_mipmap;
varying vec4 tint;
varying vec3 water_position;

void vertex() {
	// R separates side crests from centre churn, G is age, B is speed.
	tint = COLOR;
	water_position = VERTEX;
}

void fragment() {
	// Sample in world space so the froth stays on the water as the boat turns.
	vec2 p = water_position.xz;
	vec3 eddy = texture(turbulence, p * .095 + vec2(.021, -.016) * TIME).rgb - .5;
	vec2 swirl = p + eddy.xy * (.42 + tint.g * .75);
	vec4 fine = texture(turbulence, swirl * .31 + vec2(-.017, .024) * TIME);
	float cells = texture(foam_cells, swirl * .45 + fine.xy * .024).r;
	float lace = 1.0 - smoothstep(.05, .32, cells);
	float across = UV.x * 2.0 - 1.0;
	float crest = 1.0 - smoothstep(.08, .91, abs(across + eddy.x * 1.4 + (fine.y - .5) * .52));
	float churn = 1.0 - smoothstep(.19, .97, abs(across));
	float shape = mix(churn, crest, tint.r) * (1.0 - smoothstep(.75, 1.0, abs(across)));
	// Bubbles break into islands as the crests expand and lose energy.
	float density = eddy.z * .55 + fine.b * .54 + fine.a * .33 + lace * .22;
	float bubbles = smoothstep(.32, .74, density + tint.b * .09 - tint.g * .32);
	ALBEDO = mix(vec3(.15, .32, .31), vec3(1.05, 1.11, 1.12), bubbles);
	ROUGHNESS = mix(.22, .62, bubbles);
	SPECULAR = .36;
	ALPHA = shape * tint.a * (.06 + .92 * bubbles);
}
