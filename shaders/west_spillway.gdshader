shader_type spatial;
render_mode depth_draw_never, cull_disabled;

// Three photographic masks in RGB: stream, breaking wave, aerated pool.
uniform sampler2D rapids : filter_linear_mipmap, repeat_enable;
varying float phase;

void vertex() {
	phase = step(0.0, VERTEX.z) * .37;
}

vec4 chute(vec2 uv) {
	// V is distance down the fitted chute. At V=1 the lip turns into the
	// stilling basin, where the water spreads out and slows down.
	float pool = smoothstep(.94, 1.12, uv.y);
	float run = min(uv.y, 1.) + 1.85 * max(0., uv.y - 1.);
	vec2 p = vec2(uv.x + phase, run * 2.8 - TIME * (.64 + phase * .22));
	vec3 surge = texture(rapids, p).rgb;
	vec3 fine = texture(rapids, p * vec2(2.81, 2.14) + vec2(surge.r * .082, TIME * .24)).rgb;
	float wake = texture(rapids, vec2(uv.x * 1.48, run * 3.8 - TIME * .32) + surge.bg * .16).b;
	float chop = mix(surge.r * .6 + fine.g * .4, wake * .7 + fine.b * .3, pool);
	float rim = abs(uv.x * 2. - 1.) + (surge.g - .5) * .29 + (fine.b - .5) * .11;
	float tail = smoothstep(1.06, 1.77, uv.y + rim * .21 + (.5 - wake) * .41);
	float foam = smoothstep(.24, .88, chop + uv.y * .21 - tail * .55);
	float mask = (1. - smoothstep(.68, 1., rim)) * (1. - tail);
	return vec4(foam, chop, pool, mask * mix(.64, .99, foam));
}

void fragment() {
	if (UV.x > 1.5) {
		// The spray fans occupy their own UV islands in the same draw.
		float height = mod(UV.y, 2.);
		vec2 p = vec2(UV.x + UV.y * .31, height - TIME * .88 + phase);
		float droplets = texture(rapids, p).g + texture(rapids, p * 2.8 + vec2(0.,TIME)).b * .37;
		float edge = abs(UV.x - 2.5) * 2.;
		ALBEDO = vec3(.74, .84, .85);
		ROUGHNESS = .95;
		NORMAL = mat3(VIEW_MATRIX) * vec3(0., 1., 0.);
		ALPHA = .62 * (1. - smoothstep(.12, 1., height + edge * edge)) *
			smoothstep(.18, .96, droplets - height * .41);
	} else {
		vec4 flow = chute(UV);
		ALBEDO = mix(vec3(.046, .143, .153), vec3(.81, .885, .87), flow.r);
		ROUGHNESS = mix(.32, .85, flow.r);
		NORMAL = normalize(NORMAL + mat3(VIEW_MATRIX) * vec3(.13, .21, 0.) * (flow.g - .5));
		ALPHA = flow.a;
	}
}
