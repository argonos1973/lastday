shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D concrete : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D oxidation : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grain : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D moss : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D plates : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float first_plate;

varying vec3 local;
varying float patina;
varying flat float code;

void vertex() {
	local = VERTEX;
	patina = fract(dot(MODEL_MATRIX[3].xz, vec2(.5134, .7318)));
	code = first_plate + (VERTEX.y > 3.0 ? float(INSTANCE_ID) + 1.0 : 0.0);
}

void fragment() {
	// Metre UVs and the two finish channels come from create_field_camp.py.
	float kind = round(UV2.x);
	float h = local.y;
	vec2 uv = UV + vec2(patina * 7.53, 0.0);
	vec3 base = texture(concrete, uv * .48).rgb;
	vec3 rust = texture(oxidation, uv * .6).rgb;
	float grit = OUTPUT_IS_SRGB ? base.g : sqrt(base.g);
	float chip = smoothstep(.21, .35, grit);
	float age = OUTPUT_IS_SRGB ? rust.r : sqrt(rust.r);
	float rough = .91;
	vec3 pigment;
	if (kind < .5) {
		float slab = texture(concrete, uv.yx * .17).g;
		vec3 stone = mix(vec3(base.g), base, .31) * vec3(1.31,1.36,1.40) + vec3(.21,.22,.215) * slab;
		float foot = 1.0-smoothstep(.22,.91,h+.45*(grit-.4));
		float cap = 1.0-smoothstep(.0,.24,abs(h-1.75));
		float drip = texture(oxidation, vec2(uv.x*2.7, h*.22)).g;
		float bleed = smoothstep(.29,.48,drip) * smoothstep(.4,1.8,h);
		float rail = 1.0-smoothstep(.08,.23,abs(abs(local.x)-1.82));
		stone *= (.82+.34*patina) * (1.0 - .44*foot - .27*cap - .32*bleed - .24*rail);
		stone = mix(stone, rust * .37, rail * .4);
		// Faded olive paint, worn off the projecting corners of each pour.
		float band = (1.0-smoothstep(.103,.116,abs(h-1.41))) * smoothstep(.11,.24,abs(local.z));
		stone = mix(stone, stone*vec3(.34,.46,.22), band * chip);
		vec4 growth = texture(moss, vec2(uv.x*.36, .985-clamp(h*.64,0.0,.98)));
		stone = mix(stone, growth.rgb * .88, growth.a * (.44+.48*patina));
		// Form-tie recesses, restricted to the vertical faces.
		vec2 bolt = vec2(abs(abs(local.x)-1.27), abs(abs(h-1.12)-.31));
		float hole = 1.0-smoothstep(.018,.038,length(bolt));
		pigment = stone * (1.0 - .81 * hole) * UV2.y;
		NORMAL_MAP = texture(relief, uv*.62).rgb;
		NORMAL_MAP_DEPTH = .72;
	} else if (kind < 2.5) {
		vec3 metal = kind < 1.5 ? vec3(.075,.088,.082) : vec3(.34,.32,.27);
		pigment = mix(metal, rust * vec3(.56,.43,.34), (1.0-smoothstep(.33,.55,age))*.82);
		METALLIC = .58;
		rough = .57;
	} else if (kind < 3.5 || (kind > 5.5 && kind < 6.5)) {
		bool porch = h > 3.0;
		pigment = porch ? vec3(.94,.73,.39) : vec3(1.0,.35,.028);
		EMISSION = pigment * (kind < 3.5 ? .085 : (porch ? .83 : 1.16));
		rough = .29;
	} else if (kind < 4.5) {
		float stripe = abs(fract((h + UV.x*.84)*1.87)-.5);
		float aa = min(.2, fwidth(stripe));
		float amber = smoothstep(.23-aa, .26+aa, stripe);
		pigment = mix(rust*.47, mix(vec3(.029,.033,.032), vec3(.76,.44,.054), amber), chip*.94);
	} else if (kind < 5.5) {
		vec2 cell = vec2(mod(code,4.0), floor(code/4.0));
		vec2 plate_uv = (cell*vec2(256,128) + vec2(5,18) + vec2(UV.x,1.0-UV.y)*vec2(246,92))/1024.0;
		vec3 enamel = texture(plates, plate_uv).rgb;
		pigment = mix(enamel, base, .03+.16*(1.0-chip));
		rough = .61;
	} else if (kind < 7.5) {
		float rings = texture(grain, uv.yx*vec2(1.87,.38)).r;
		pigment = mix(vec3(.084,.058,.036), vec3(.42,.32,.20), rings) * UV2.y * (.66+grit);
	} else if (kind > 9.5) {
		// Two folded sheets from the unused part of the plate atlas.
		vec2 page = vec2(fract(UV.x*2.0),1.0-UV.y);
		float coast = abs(step(.5, UV.x)-step(16.0, first_plate));
		vec2 atlas = (vec2(518.5+coast*256.0,262.5)+page*243.0)/1024.0;
		vec2 edge = min(page,1.0-page);
		vec3 ink = texture(plates,atlas).rgb;
		vec3 paper = mix(vec3(.83,.76,.58),ink,step(.039,min(edge.x,edge.y)));
		vec2 fold = abs(fract(page*vec2(4.0,2.0)+.5)-.5);
		pigment = paper * (.86+.34*grit) * (.73+.27*smoothstep(.0,.073,min(fold.x,fold.y)));
		pigment *= .42+.58*smoothstep(.0,.009,edge.x);
	} else if (kind > 8.5) {
		pigment = mix(vec3(base.g),base,.28) * vec3(1.31,1.36,1.45) * UV2.y * (.67+.48*patina);
	} else {
		pigment = mix(vec3(.023,.025,.022), base * .62, step(1.94,abs(local.x)));
	}
	ALBEDO = pigment;
	ROUGHNESS = rough;
	SPECULAR = .24;
}
