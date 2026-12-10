shader_type spatial;
render_mode diffuse_burley;

// River bed under the channel: gravel scan tinted by depth (vertex RGB), turning
// into the beach's own sand (coast_ground.gdshader) where vertex alpha rises,
// so the estuary bed continues into the carved beach without a texture seam.
uniform sampler2D pebble_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bank_soil : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bank_leaves : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bank_variation : filter_linear_mipmap, repeat_enable;
uniform sampler2D sand_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 sand_gain = vec3(1.14,1.16,1.10);
varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL,0.0)).xyz);
}

void fragment() {
	vec3 gravel = texture(pebble_texture, UV).rgb * COLOR.rgb;
	float sand_w = COLOR.a;
	ALBEDO = gravel;
	ROUGHNESS = 1.0;
	SPECULAR = .5;
	if (UV2.x < .99 && sand_w < 1.0) {
		// Exposed banks are earth and litter; coarse gravel no longer coats
		// their whole slope. World-space scales match the surrounding forest.
		vec2 p = world_position.xz;
		float patches = texture(bank_variation,p*.009).r;
		float detail = texture(bank_variation,p*.057+vec2(.31)).r;
		vec3 leaves = texture(bank_leaves,p*.45).rgb
			*mix(vec3(.78,.78,.69),vec3(.88,.87,.77),smoothstep(.25,.75,patches));
		vec3 soil = texture(bank_soil,p*.32).rgb*vec3(.65,.58,.47);
		float exposed = smoothstep(.47,.69,patches+detail*.16)*.8;
		vec3 ground = mix(leaves,soil,exposed)*mix(.74,1.02,patches)
			*mix(.72,1.05,smoothstep(.22,.78,detail));
		// Broad, fine alluvium on the low bank, broken up by soil and litter
		// toward the grass. Its scale is independent of the submerged bed.
		vec3 fine_gravel = texture(pebble_texture,p*1.7).rgb*vec3(.76,.74,.66);
		vec3 fine_sand = texture(sand_texture,p*.72).rgb*vec3(.70,.69,.61);
		vec3 alluvium = mix(fine_sand,fine_gravel,.55);
		float bar = smoothstep(.18,.74,UV2.y+(patches-.5)*.26);
		ground = mix(ground,alluvium,bar*.92);
		float earth = 1.0-smoothstep(.08,.92,UV2.x+(detail-.5)*.22);
		ALBEDO = mix(gravel,ground,earth);
		SPECULAR = mix(.5,.20,earth);
	}
	if (sand_w > .002) {
		vec2 p = world_position.xz;
		// Sandy banks break up into the forest floor in irregular drifts
		// instead of ending along a contour parallel to the water.
		float drift = texture(sand_texture, p*.071+vec2(.31,.17)).g*2.4-.55;
		if (UV2.y < clamp(drift, .2, .85)*sand_w) { discard; }
		vec2 macro_uv = p / 27.0;
		vec2 detail_uv = mat2(vec2(.8,.6),vec2(-.6,.8)) * p / 3.1;
		vec3 macro = texture(sand_texture,macro_uv).rgb;
		vec3 detail = texture(sand_texture,detail_uv).rgb;
		float fine = dot(detail,vec3(.30,.55,.15));
		vec3 sand = macro * sand_gain * mix(.84,1.12,smoothstep(.25,.75,fine));
		// Submerged and freshly washed sand is dark and glossy, like the beach;
		// UV2.x fades from the water's edge up the bank.
		float wet = UV2.x;
		ALBEDO = mix(ALBEDO, sand*mix(vec3(1.0),vec3(.50,.47,.44),wet), sand_w);
		ROUGHNESS = mix(1.0, mix(.95,.30,wet), sand_w);
		SPECULAR = mix(.5, mix(.12,.55,wet), sand_w);
		vec2 n_macro = texture(sand_normal,macro_uv).rg*2.0-1.0;
		vec2 n_detail = texture(sand_normal,detail_uv).rg*2.0-1.0;
		vec2 bump = (n_macro*.55+n_detail*.75)*mix(1.0,.35,wet)*sand_w;
		vec3 n = normalize(world_normal + vec3(bump.x,0.0,-bump.y)*.32);
		NORMAL = normalize((VIEW_MATRIX*vec4(n,0.0)).xyz);
	}
}
