shader_type spatial;
// Sailcloth for the sloop. The authored sail is a flat panel in its node's
// YZ plane with UV = (chord: 0 luff .. 1 leech, span: 0 foot .. 1 head).
// Shape comes from the boat's synced sail state: signed fullness (+X = the
// node's port side), flogging when the flow detaches, and hoist (the main
// drops onto the boom, the jib rolls onto its stay).
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;

uniform vec4 cloth : source_color = vec4(.93, .91, .85, 1.0);
uniform float fill = 0.0;        // -1..1 signed fullness
uniform float luff = 0.0;        // 0..1 flogging amount
uniform float hoist = 1.0;       // 0 stowed .. 1 hoisted
uniform float sail_time = 0.0;
uniform float chord_foot = 3.2;  // chord length (m) at the foot and at the head
uniform float chord_head = .25;
uniform float span = 7.2;        // luff length (m)
uniform float twist = .35;       // extra leeward opening aloft
uniform float jib = 0.0;         // 1 = roller-furling jib, 0 = mainsail on a boom
uniform float cruiser_stripes = 0.0; // 1 = red lower panels only on the large cruiser
uniform vec2 luff_y = vec2(.06, 7.3);  // node-space height of the luff at foot/head
uniform float luff_z = -.06;           // node-space depth of the luff line
uniform float burn = 0.0;
uniform float waterline;
uniform vec3 impact;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;

varying float stowed;
varying vec3 cloth_position;

float chord_at(float v) {
	return mix(chord_foot, chord_head, v);
}

// Offset (m) of the cloth along the panel normal at (u, v).
float offset_at(vec2 uv) {
	float u = clamp(uv.x, 0.0, 1.0);
	float v = clamp(uv.y, 0.0, 1.0);
	float c = chord_at(v);
	float flow = fill * (1.0 - .8 * luff);
	// Maximum draft ~40% aft and a little deeper at mid height; the head
	// opens to leeward (twist).
	float draft = 4.0 * u * (1.0 - u) * (1.0 - .32 * u) * (.105 + .035 * sin(3.14159 * v));
	float open = twist * v * u * u * .18;
	float d = flow * c * (draft + open);
	// Flogging: ripples run from the luff to the leech and grow aft.
	float wave = sin(sail_time * 13.0 + u * 9.0 - v * 2.6) + .45 * sin(sail_time * 21.0 + u * 17.0 + v * 4.0);
	d += luff * wave * (.12 + .88 * u) * min(c, 2.2) * .055;
	return d;
}

void vertex() {
	// Blender writes foot=0 in its UV editor. glTF exports V with the
	// top-left origin, so restore the authored span for shape AND colour.
	UV.y = 1.0 - UV.y;
	vec2 uv = UV;
	float e = .03;
	float d = offset_at(uv);
	float du = (offset_at(uv + vec2(e, 0.0)) - offset_at(uv - vec2(e, 0.0))) / (2.0 * e);
	float dv = (offset_at(uv + vec2(0.0, e)) - offset_at(uv - vec2(0.0, e))) / (2.0 * e);
	float c = max(chord_at(uv.y), .05);
	vec3 p = VERTEX + vec3(d, 0.0, 0.0);
	// Normal of x = d(u, v) over the panel whose u runs along -Z (chord c)
	// and v along +Y (span).
	vec3 n = normalize(vec3(span * c, -dv * c, du * span));
	float stow = 1.0 - clamp(hoist, 0.0, 1.0);
	if (stow > 0.0) {
		vec3 packed;
		if (jib > .5) {
			// Rolled onto the stay: every chord point spirals around the luff.
			float wrap = uv.x * 22.0;
			float r = .045 + .015 * (1.0 - uv.y);
			packed = vec3(sin(wrap) * r, mix(luff_y.x, luff_y.y, uv.y), luff_z - cos(wrap) * r * .6);
		} else {
			// Flaked onto the boom: the folds stack ~.3 m deep.
			float fold = fract(uv.y * 9.0);
			packed = vec3(sin(uv.y * 54.0) * .07 * (1.0 - uv.x * .5), .08 + .2 * uv.y + .04 * fold,
				VERTEX.z * (.96 + .04 * fold));
		}
		p = mix(p, packed, stow);
		n = normalize(mix(n, vec3(0.0, 1.0, 0.0), stow * .6));
	}
	VERTEX = p;
	cloth_position = p;
	NORMAL = n;
	stowed = stow;
}

void fragment() {
	vec3 col = cloth.rgb;
	// Physical dimensions let the tape and corner patches keep their true
	// width as each triangular panel tapers. Fade out sub-pixel stitching.
	float chord = chord_at(UV.y);
	vec2 edge = min(UV, 1.0 - UV) * vec2(chord, span);
	float rim = min(edge.x, edge.y);
	float panel = UV.y * span / .45;
	float pixel = max(.002, fwidth(panel) * .45);
	float visible_detail = 1.0 - smoothstep(.025, .11, pixel);
	float dist = abs(fract(panel + .5) - .5) * .45;
	float seam = 1.0 - smoothstep(.008, .008 + pixel, dist);
	float pocket = 0.0;
	if (jib < .5) {
		float batten = abs(fract(UV.y / .19 + .5) - .5) * span * .19;
		pocket = (1.0 - smoothstep(.035, .035 + pixel, batten)) * smoothstep(.54, .62, UV.x)
			* step(.12, UV.y) * step(UV.y, .83);
	}
	float corner = 1.0 - smoothstep(.30, .30 + pixel, length(edge));
	float binding = 1.0 - smoothstep(.034, .034 + pixel, rim);
	float wear = mix(.87, 1.0, smoothstep(0.0, .25, UV.y));
	float fabric = wear * (.94 + .026 * sin(panel * 3.14159)) * (1.0 - .10 * corner)
		* (1.0 - .16 * binding - visible_detail * (.09 * seam + .10 * pocket));
	if (cruiser_stripes > 0.5) {
		// Fotografía de referencia: paño blanco y banda roja inferior,
		// separada por dos filetes blancos. UV.y siempre es altura de vela,
		// incluso con el shader de curvatura, trimado y flameo activos.
		float red_lower = 1.0 - smoothstep(.205, .218, UV.y);
		float white_line_a = smoothstep(.105, .112, UV.y) - smoothstep(.122, .129, UV.y);
		float white_line_b = smoothstep(.185, .191, UV.y) - smoothstep(.197, .203, UV.y);
		col = mix(col, vec3(.64, .040, .053), red_lower * (1.0 - max(white_line_a, white_line_b)));
	}
	// Dark tape along Esperanza's foot complements the navy boot stripe.
	col = mix(col, vec3(.018, .05, .105), (1.0 - cruiser_stripes)
		* (1.0 - smoothstep(.014, .016, UV.y)));
	col *= fabric;
	ALBEDO = col * (1.0 - .25 * stowed);
	ROUGHNESS = .78;
	SPECULAR = .25;
	// Sunlight through the cloth.
	BACKLIGHT = col * .29 * (1.0 - stowed);
	if (burn > 0.) {
		// An impact high in the cloth burns outwards while the deck fire
		// climbs the sail from its foot. Leave a ragged, glowing hem.
		vec2 actual = UV * vec2(chord_at(UV.y),span);
		vec3 noise = texture(grain,actual * .22).rgb;
		float fibre = texture(grain,actual * 1.53 + noise.xy*.21).g;
		vec3 d = cloth_position - impact;
		float front = min(length(d * vec3(1.,.71,1.)),actual.y*.69+.29);
		float heat = burn*5.4 - front + noise.r*.96 + fibre*.43 - .96;
		if (heat > .23) { discard; }
		float charred = smoothstep(-.95,.09,heat);
		ALBEDO *= mix(vec3(1.),vec3(.036,.019,.011),charred);
		BACKLIGHT *= 1.-charred;
		float dry = smoothstep(.0,.24,(MODEL_MATRIX * vec4(cloth_position,1.)).y - waterline);
		EMISSION = vec3(3.,.42,.031)*smoothstep(.04,.21,heat)*fibre*dry;
	}
}
