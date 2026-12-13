shader_type spatial;
// A low breaking crest, anchored to three water samples on the same side of
// the moving hull. A subdivided plane is shared by the two sides.
render_mode cull_disabled, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform vec3 entry;
uniform vec3 middle;
uniform vec3 beam;
uniform float side;
uniform float beam_scale;
uniform float pressure;
uniform float flow;
uniform sampler2D foam_cells : repeat_enable, filter_linear_mipmap;

varying vec2 drift_uv;

void vertex() {
	float u = UV.x;
	float t = UV.y;
	float ramp = smoothstep(0.0, .20, t);
	vec3 root = mix(mix(entry, middle, min(2.0 * t, 1.0)), beam, max(2.0 * t - 1.0, 0.0));
	// Flow is integrated by the boat. Acceleration changes the drift rate,
	// without moving the entire pattern abruptly as TIME * speed would.
	float phase = t * abs(beam.z - entry.z) - flow;
	float chop = sin(phase * 9.0 + side * 4.0) * .17 + sin(phase * 16.0 - u * 5.0) * .11;
	float width = (.16 + 1.5 * sqrt(t)) * sqrt(beam_scale) * (.36 + .64 * pressure);
	float curl = (1.0 - smoothstep(.16, .95, t)) * ramp;
	float crest = sin(PI * pow(u, .7));
	float lift = curl * (.07 + .24 * pressure) * (.90 + chop) * crest * crest;
	root.x += side * (width * u * (1.0 + chop * .4) - .07);
	root.y += .026 + lift;
	VERTEX = root;
	NORMAL = normalize(vec3(side * (u - .36) * 2.0 * curl, 1.0, .25 * curl));
	drift_uv = vec2((u * 1.8 - t) * side, phase);
}

float hash(vec2 p) {
	vec3 q = fract(p.xyx * vec3(.1031, .1030, .0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float noise_at(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1., 0.)), f.x),
		mix(hash(i + vec2(0., 1.)), hash(i + vec2(1., 1.)), f.x), f.y);
}

void fragment() {
	float clump = noise_at(drift_uv * vec2(6.5, 3.8));
	float fleck = noise_at(drift_uv * vec2(24., 13.) + clump);
	float cell = texture(foam_cells, drift_uv * vec2(.37, .25) + .023 * clump).r;
	float lace = 1.0 - smoothstep(.055, .38, cell);
	float bubbles = .26 * clump + .30 * fleck + .44 * lace;
	float mask = 1.0 - smoothstep(.48, 1., UV.x + (.5 - clump) * .32);
	float edge = smoothstep(0., .12, UV.y) * (1. - smoothstep(.32, .98, UV.y));
	float white = smoothstep(.20, .79, bubbles + mask * .11);
	ALBEDO = mix(vec3(.20, .52, .55), vec3(.97, .99, 1.), white);
	BACKLIGHT = ALBEDO * .26;
	ROUGHNESS = .35 + .5 * white;
	SPECULAR = .32;
	ALPHA = mask * edge * smoothstep(0., .5, pressure) * (.22 + .76 * white)
		* smoothstep(.0, .23, UV.x) * (1.0 - smoothstep(.85, 1.0, UV.x));
}
