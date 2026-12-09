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

varying float stowed;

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
	NORMAL = n;
	stowed = stow;
}

void fragment() {
	vec3 col = cloth.rgb;
	// Cross-cut panels: thin darker seams every ~45 cm of span.
	float seam_phase = abs(fract(UV.y * span / .45) - .5) * 2.0;
	col *= 1.0 - .07 * smoothstep(.93, .97, seam_phase);
	// Batten pockets on the leech of the main.
	if (jib < .5) {
		for (int i = 1; i <= 4; i++) {
			float pocket = (1.0 - smoothstep(.006, .012, abs(UV.y - float(i) * .19))) * smoothstep(.72, .78, UV.x);
			col *= 1.0 - .12 * pocket;
		}
	}
	// Reinforced corners and a faint grime toward the foot.
	float corner = max(max(1.0 - smoothstep(.0, .10, length(UV)),
		1.0 - smoothstep(.0, .10, length(UV - vec2(1.0, 0.0)))), 1.0 - smoothstep(.0, .06, length(UV - vec2(0.0, 1.0))));
	col *= 1.0 - .06 * corner;
	col *= mix(.92, 1.0, smoothstep(0.0, .25, UV.y));
	if (cruiser_stripes > 0.5) {
		// Fotografía de referencia: paño blanco y banda roja inferior,
		// separada por dos filetes blancos. UV.y siempre es altura de vela,
		// incluso con el shader de curvatura, trimado y flameo activos.
		float red_lower = 1.0 - smoothstep(.205, .218, UV.y);
		float white_line_a = smoothstep(.105, .112, UV.y) - smoothstep(.122, .129, UV.y);
		float white_line_b = smoothstep(.185, .191, UV.y) - smoothstep(.197, .203, UV.y);
		col = mix(col, vec3(.64, .040, .053), red_lower * (1.0 - max(white_line_a, white_line_b)));
	}
	ALBEDO = col * (1.0 - .25 * stowed);
	ROUGHNESS = .78;
	SPECULAR = .25;
	// Sunlight through the cloth.
	BACKLIGHT = col * .45 * (1.0 - stowed);
}
