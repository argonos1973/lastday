shader_type spatial;
// Each side follows the immersed sections, from the breaking entry wave
// along the waterline to the shoulder of the wake.
render_mode cull_disabled, depth_draw_never, diffuse_burley, specular_schlick_ggx;

uniform vec3 entry;
uniform vec3 shoulder;
uniform vec3 beam;
uniform vec3 quarter;
uniform vec3 exit_point;
uniform float side;
uniform float beam_scale;
uniform float pressure;
uniform float flow;
uniform sampler2D foam_cells : repeat_enable, filter_linear_mipmap;

varying vec2 drift_uv;

vec3 arc(vec3 a, vec3 mid, vec3 b, float t) {
	return mix(a, b, t) + 4.0 * t * (1.0-t) * (mid - .5*(a+b));
}

void vertex() {
	float u = UV.x;
	float t = UV.y;
	vec3 root = t < .5 ? arc(entry, shoulder, beam, t*2.0)
		: arc(beam, quarter, exit_point, t*2.0-1.0);
	// Flow is integrated by the boat. Acceleration changes the drift rate,
	// without moving the entire pattern abruptly as TIME * speed would.
	float phase = abs(root.z - entry.z) - flow;
	float chop = sin(phase * 9.0 + side * 4.0) * .17 + sin(phase * 16.0 - u * 5.0) * .11;
	// A displacement hull does not throw sheets sideways in proportion to
	// its beam. Let the outer edge stream aft into the two quarter waves.
	float ship = smoothstep(2., 5., beam_scale);
	float scale = mix(beam_scale, 2.1, ship);
	float width = (.30 + 1.48 * sqrt(t) + .28 * smoothstep(.72, 1., t))
		* scale * (.40 + .60 * pressure);
	float curl = (1.0 - smoothstep(.10, .52, t)) * smoothstep(.0, .12, t);
	curl += .30 * smoothstep(.64, .92, t);
	float crest = sin(PI * pow(u, .7));
	float lift = curl * (.065 + .30 * pressure) * sqrt(scale) * (.92 + chop) * crest * crest;
	root.x += side * (width * u * (1.0 + chop * .45) - .10 * scale);
	root.z -= sign(entry.z) * ship * width * u * (1.25 + .69 * t);
	root.y += .022 + lift;
	VERTEX = root;
	NORMAL = normalize(vec3(side * (u - .36) * 2.0 * curl, 1.0, .25 * curl * sign(entry.z)));
	drift_uv = vec2((u * 1.8 - t * 2.) * side, phase);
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
	float waist = smoothstep(.18, .54, UV.y) * (1. - smoothstep(.62, .96, UV.y));
	float mask = 1.0 - smoothstep(.32, 1., UV.x * (1. + waist) + (.5 - clump) * .44);
	float edge = smoothstep(0., .065, UV.y) * (1. - smoothstep(.86, 1., UV.y));
	edge *= 1.0 - smoothstep(2., 5., beam_scale) * smoothstep(.69, .98, UV.y + .1 * UV.x);
	float white = smoothstep(.17, .76, bubbles + mask * .16 - .10 * waist);
	ALBEDO = mix(vec3(.20, .52, .55), vec3(.97, .99, 1.), white);
	BACKLIGHT = ALBEDO * .26;
	ROUGHNESS = .35 + .5 * white;
	SPECULAR = .32;
	ALPHA = mask * edge * smoothstep(0., .42, pressure) * (.12 + .86 * white)
		* smoothstep(.0, .105, UV.x) * (1.0 - smoothstep(.85, 1.0, UV.x));
}
