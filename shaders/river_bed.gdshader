shader_type spatial;
render_mode diffuse_burley;

// River bed under the channel: gravel scan tinted by depth (vertex RGB), turning
// into the beach's own sand (coast_ground.gdshader) where vertex alpha rises,
// so the estuary bed continues into the carved beach without a texture seam.
uniform sampler2D pebble_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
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
		ALBEDO = mix(gravel, sand*mix(vec3(1.0),vec3(.50,.47,.44),wet), sand_w);
		ROUGHNESS = mix(1.0, mix(.95,.30,wet), sand_w);
		SPECULAR = mix(.5, mix(.12,.55,wet), sand_w);
		vec2 n_macro = texture(sand_normal,macro_uv).rg*2.0-1.0;
		vec2 n_detail = texture(sand_normal,detail_uv).rg*2.0-1.0;
		vec2 bump = (n_macro*.55+n_detail*.75)*mix(1.0,.35,wet)*sand_w;
		vec3 n = normalize(world_normal + vec3(bump.x,0.0,-bump.y)*.32);
		NORMAL = normalize((VIEW_MATRIX*vec4(n,0.0)).xyz);
	}
}
