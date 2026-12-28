shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D concrete : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D oxidation : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D masonry : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D timber : source_color, filter_linear_mipmap_anisotropic, repeat_enable;

varying float elevation;
varying flat float patina;
varying vec3 paint;

void vertex() {
	elevation = VERTEX.y;
	patina = fract(dot(MODEL_MATRIX[3].xz, vec2(.374, .261)));
	paint = sqrt(COLOR.rgb);
}

// Work in display colours on both Compatibility and the linear renderers.
vec3 swatch(vec3 sample_rgb) {
	return OUTPUT_IS_SRGB ? sample_rgb : sqrt(sample_rgb);
}

void fragment() {
	// create_frontier_works.py packs metre UVs, finish and contact shading.
	float finish = round(UV2.x);
	vec2 p = UV + vec2(5.17 * patina, 0.);
	float near_detail = 1. - smoothstep(26., 80., length(VERTEX));
	float grit = swatch(texture(concrete, p * .345).rgb).g;
	vec3 oxide = swatch(texture(oxidation, p * vec2(.45, .16)).rgb);
	float drip = smoothstep(.16, .42, oxide.g);
	float damp = 1. - smoothstep(.04, 1.03, elevation + .56 * (grit - .34) + .32 * (drip - .5));
	vec3 pigment = paint;
	float rough = .87;
	float relief = grit * .015;
	if (finish < .5) {
		// Limewash and concrete: mineral flecks, rain streaks and rising damp.
		pigment *= .72 + .71 * grit + .11 * drip;
		pigment = mix(pigment, vec3(.24, .236, .174), damp * .53);
	} else if (finish < 2.5) {
		float metal = step(1.5, finish);
		float rust = smoothstep(.52, .79, .98 - oxide.g - .55 * grit + .17 * damp);
		pigment = mix(paint * (.86 + .36 * grit), oxide * vec3(.94, .78, .72), rust * (.20 + .52 * metal));
		METALLIC = (.09 + .46 * metal) * (1. - rust);
		rough = .37 + .3 * rust + grit * .23;
		relief *= .26;
	} else if (finish < 3.5) {
		vec3 clay = swatch(texture(masonry, UV * .62).rgb);
		pigment = mix(paint, clay, .78) * (.83 + .45 * grit + .16 * drip);
		pigment *= 1. - .39 * damp;
		relief += (1. - smoothstep(.34, .48, clay.g)) * .014;
	} else if (finish < 4.5) {
		float grain = swatch(texture(timber, p.yx * vec2(1.12, .34)).rgb).r;
		pigment *= (.43 + .88 * grain) * (.85 + grit * .47 - damp * .24);
		rough = .81 - grain * .24;
		relief = grain * .009;
	} else if (finish < 5.5) {
		// Closed upper storeys. A real opening uses a separate transparent surface.
		float sky = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.)).y;
		float light = smoothstep(-.14, .47, sky + .11 * (grit - .4));
		float room = fract(dot(floor(UV / vec2(3.56, 3.93) + .5), vec2(.71, .513)) + patina);
		pigment = mix(vec3(.095, .146, .179), vec3(.46, .62, .69), light);
		pigment += vec3(.16,.13,.084) * smoothstep(.72,.81,room);
		pigment *= .8 + .2 * drip + .19 * grit;
		rough = .17;
		relief = 0.;
	} else if (finish < 6.5) {
		float fold = smoothstep(.24,.39,abs(fract(UV.x / .286) - .5));
		pigment *= (.84 + .31 * grit + .135 * drip) * (1. - .24 * fold * near_detail);
		pigment = mix(pigment, oxide * .64, damp * .44);
		relief = .026 * (1. - fold);
		METALLIC = .28;
		rough = .54;
	} else if (finish < 7.5) {
		EMISSION = paint * 1.28;
		rough = .25;
		relief = 0.;
	} else if (finish < 8.5) {
		vec2 joint = abs(fract(UV / .89) - .5);
		float gap = smoothstep(.483, .498, max(joint.x, joint.y)) * near_detail;
		pigment *= (.78 + .51 * grit) * (1. - .37 * gap);
		rough = .53 + grit * .32;
		relief = .004 * (grit - gap);
	} else if (finish < 9.5) {
		float stripe = fract((UV.x + UV.y) * 1.69);
		float yellow = mix(.5, smoothstep(.47,.52,stripe), near_detail);
		pigment = mix(vec3(.115,.132,.127), paint, yellow) * (.72 + .63 * grit);
	} else {
		float field = texture(oxidation, p * .135).g + .34 * grit;
		vec2 weave = abs(fract(UV * 12.) - .5);
		float thread = smoothstep(.43,.49,max(weave.x,weave.y)) * near_detail;
		float blotch = smoothstep(.47,.51,field) + smoothstep(.63,.68,field);
		pigment *= (.67 + .18 * blotch + .27 * grit + .12 * thread) * (1. - damp * .41);
		relief = .005 * (grit + thread * .17);
		rough = .96;
	}
	// Derive close-up relief in view space, including on curved metal and logs.
	vec3 du = dFdx(VERTEX), dv = dFdy(VERTEX);
	vec3 u = cross(dv, NORMAL), v = cross(NORMAL, du);
	float area = dot(du, u);
	vec3 slope = (dFdx(relief)*u + dFdy(relief)*v) * sign(area) / max(abs(area), .000001);
	NORMAL = normalize(NORMAL - clamp(slope, vec3(-.49), vec3(.49)) * near_detail);
	pigment *= (.35 + .65 * UV2.y) * .93;
	ALBEDO = OUTPUT_IS_SRGB ? pigment : pigment * pigment;
	ROUGHNESS = rough;
	SPECULAR = .32;
}
