shader_type spatial;
render_mode cull_disabled;

uniform bool farm_track = false;
uniform float paved_length = 0.0;
uniform vec4 junctions = vec4(0.);
uniform sampler2D aggregate : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D asphalt_scan : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weathering : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

vec3 scan(vec3 c) {
	return OUTPUT_IS_SRGB ? c*c : c;
}

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float erosion(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

float fbm(vec2 p) {
	return erosion(p) * 0.55 + erosion(p * 2.13 + vec2(1.7, 3.2)) * 0.30 + erosion(p * 4.7 - vec2(2.4, 1.1)) * 0.15;
}

void fragment() {
	// UV2.x: across road (-1..+1), UV2.y: distance along road
	// COLOR.r: river bank transition (0 = dry road, 1 = water edge/ford)
	// COLOR.g: submerged factor inside river channel
	float across = UV2.x;
	float distance_along = UV2.y;
	if (paved_length > 0.0 && (distance_along < 0.0 || distance_along > paved_length)) {
		discard;
	}
	float river_prox = clamp(COLOR.r, 0.0, 1.0);
	float submerged = clamp(COLOR.g, 0.0, 1.0);

	float breakup_noise = fbm(UV * 1.85);
	float fine_noise = erosion(UV * 11.5);
	// Break only the outer gravel lip; keep the traffic surface and collision.
	float worn_edge = .95 + breakup_noise * .045 + fine_noise * .015;
	if (farm_track) {
		worn_edge = .81 + .24 * breakup_noise + .14 * (fine_noise - .5);
	}
	if (abs(across) > worn_edge) {
		discard;
	}

	// Inside the river channel, dissolve the road edge organically into stones
	// instead of leaving a straight polygon cut across the water.
	if (submerged > 0.02) {
		float cutout = submerged + (breakup_noise - 0.48) * 0.55 + (fine_noise - 0.5) * 0.20 + abs(across) * 0.18;
		if (cutout > 0.62) {
			discard;
		}
	}

	// The metre-scale aggregate and the broad survey stay fixed in world
	// space, including where two ribbons meet. Only paint follows the turn.
	vec2 metres = UV * 2.;
	vec3 gravel = scan(texture(aggregate, metres / 3.).rgb);
	vec3 pavement = scan(texture(asphalt_scan, metres / 3.).rgb);
	vec3 repairs = scan(texture(weathering, mat2(vec2(.8,.6),vec2(-.6,.8))*metres / 30.).rgb);
	float detail = dot(pavement, vec3(.299,.587,.114));
	float pebbles = dot(gravel, vec3(.333));
	float chips = clamp(fine_noise * .65 + detail * 2., 0., 1.);
	float rut = 1.-smoothstep(.025,.14,abs(abs(abs(across)-.46)-.205));
	vec3 asphalt = mix(pavement,repairs,mix(.32,.78,breakup_noise)) * vec3(.83,.85,.82);
	asphalt *= 1.0 - rut*.095;
	float shoulder = smoothstep(.80,.97,abs(across)+(breakup_noise-.5)*.17+(chips-.5)*.11);
	shoulder *= 1.-COLOR.b;
	gravel *= vec3(.82,.81,.76);

	// Center line & faded urban crosswalk bars near street intersections
	float aa = max(fwidth(across), 0.0005);
	float center = 1.0 - smoothstep(0.012 - aa, 0.012 + aa, abs(across));
	float dash = 1.0 - smoothstep(3.0, 3.05, mod(distance_along, 7.0));
	float paint_wear = smoothstep(.12,.55,breakup_noise) * smoothstep(.14,.54,chips);
	float paint = center * dash * paint_wear * .53 * (1.0 - river_prox);
	if (junctions.x != 0.0 && !farm_track) {
		vec2 town = abs(UV*2. - junctions.xy);
		vec2 airport = abs(UV*2. - junctions.zw);
		float crossing = max(step(abs(max(town.x,town.y)-9.),1.75),
			step(abs(airport.x-36.),1.75)*step(airport.y,4.25));
		float bar = 1.-smoothstep(.22,.25+aa*4.,abs(fract(across*4.)-.5));
		float edge = 1.-smoothstep(.012,.021+aa,abs(abs(across)-.79));
		float marking = mix(max(edge,center*dash),bar*step(abs(across),.89),crossing);
		paint = marking*(.14+.22*chips+.34*paint_wear);
	}
	paint *= (1.-COLOR.b)*(1.-smoothstep(.02,.13,aa));

	vec3 road_col = mix(mix(asphalt, gravel, shoulder), vec3(0.68, 0.65, 0.54), paint);

	// Natural river crossing / bank erosion: broken asphalt chunks -> river shingle & wet mud
	float bank_break = smoothstep(0.14, 0.68, river_prox + (breakup_noise - 0.5) * 0.48 + (chips - 0.5) * 0.22 + shoulder * 0.25);
	vec3 river_shingle = mix(
		vec3(0.20, 0.17, 0.13) * (0.55 + pebbles * 1.15),
		vec3(0.12, 0.105, 0.085) * (0.60 + detail * 0.9),
		smoothstep(0.35, 0.85, river_prox)
	);
	// Wet darkening near water edge
	float wetness = smoothstep(0.42, 0.95, river_prox + (breakup_noise - 0.5) * 0.2);
	river_shingle *= mix(1.0, 0.58, wetness);
	road_col = mix(road_col, river_shingle, bank_break);

	if (farm_track) {
		float track = 1.0-smoothstep(.05,.24,abs(abs(across)-.43+(.5-breakup_noise)*.14));
		vec3 earth = gravel*vec3(.95,.77,.62);
		road_col = earth*(.81+.34*breakup_noise)*(1.-track*(.21+.21*fine_noise));
		paint = 0.;
	}
	float relief = mix(detail, pebbles, farm_track ? 1. : max(shoulder,bank_break));
	vec3 micro = vec3(-dFdx(relief), -dFdy(relief), 0.);
	NORMAL = normalize(NORMAL+micro*(1.-smoothstep(6.,35.,length(VERTEX))));
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(max(road_col,vec3(0.))) : road_col;
	float base_rough = mix(0.92, 0.78, rut * 0.5 + paint * 0.6);
	ROUGHNESS = mix(base_rough, 0.26, wetness * 0.85);
	SPECULAR = mix(0.18, 0.48, wetness);
}
