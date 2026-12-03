shader_type spatial;
render_mode diffuse_burley;

// Coast terrain: vertex colour blends beach sand (base) with forest floor (r)
// and rock/shingle (g); b marks wet sand. UV2.x is baked compound foot traffic.
uniform sampler2D sand_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D sand_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D variation : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
// Scales the scan (mean linear .28,.24,.20) to warm dry beach sand.
uniform vec3 sand_gain = vec3(1.14,1.16,1.10);
varying vec3 world_position;
varying vec3 world_normal;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL,0.0)).xyz);
}

void fragment() {
	vec2 p = world_position.xz;
	// The scan covers 30 m of real beach. Sampled once near true scale for
	// tidal streaks and drifts, and once rotated at 1:9 where its ripples
	// become the wind ripples under the feet; the two never line up, which
	// hides the repeat.
	vec2 macro_uv = p / 27.0;
	vec2 detail_uv = mat2(vec2(.8,.6),vec2(-.6,.8)) * p / 3.1;
	vec3 macro = texture(sand_texture,macro_uv).rgb;
	vec3 detail = texture(sand_texture,detail_uv).rgb;
	float fine = dot(detail,vec3(.30,.55,.15));
	vec3 sand = macro * sand_gain * mix(.84,1.12,smoothstep(.25,.75,fine));
	float patches = texture(variation,p*.009).r;
	float organic_detail = texture(variation,p*.057+vec2(.31)).r;
	vec2 forest_uv = p*.45;
	vec2 rotated_uv = mat2(vec2(.8,.6),vec2(-.6,.8))*forest_uv*.79+vec2(.37,.61);
	vec3 forest = mix(texture(forest_texture,forest_uv).rgb,
		texture(forest_texture,rotated_uv).rgb,smoothstep(.32,.68,organic_detail)*.72);
	forest *= mix(vec3(.72,.75,.65),vec3(.87,.85,.73),patches);
	vec2 soil_uv = mat2(vec2(.93,.37),vec2(-.37,.93))*p*.32;
	vec3 soil = mix(texture(soil_texture,soil_uv).rgb,
		texture(soil_texture,soil_uv*.37+vec2(.23,.71)).rgb,.32);
	soil *= mix(vec3(.68,.65,.57),vec3(.91,.87,.76),patches);
	float wear = clamp(UV2.x + (organic_detail-.5)*.20,0.0,1.0);
	float exposed = max(wear,smoothstep(.52,.76,patches+organic_detail*.12)*.32);
	forest = mix(forest,soil,exposed);
	vec3 rock = texture(rock_texture,p*.32).rgb*.85;
	// Shingle breaks through where the fine ripples are lowest, not as a blot.
	float shingle = smoothstep(.0,.55,COLOR.g*1.6 - fine*.6);
	// Preserve pure sand/forest at the ends; patchy intermediate weights
	// avoid a contour-line boundary between the strand and the undergrowth.
	float fringe = clamp(COLOR.r+(organic_detail-.5)*.8*COLOR.r*(1.0-COLOR.r)*4.0,0.0,1.0);
	vec3 surface = mix(sand,forest,fringe);
	surface = mix(surface,rock,mix(COLOR.g,shingle,step(COLOR.r,.01)));
	float wet = COLOR.b;
	ALBEDO = surface * mix(vec3(1.0),vec3(.50,.47,.44),wet);
	ROUGHNESS = mix(.95,.30,wet*(1.0-COLOR.r));
	SPECULAR = mix(.12,.55,wet);
	vec2 n_macro = texture(sand_normal,macro_uv).rg*2.0-1.0;
	vec2 n_detail = texture(sand_normal,detail_uv).rg*2.0-1.0;
	vec2 leaf_bump = texture(forest_normal,forest_uv).rg*2.0-1.0;
	vec2 soil_bump = texture(soil_normal,soil_uv).rg*2.0-1.0;
	vec2 bump = mix(n_macro*.55+n_detail*.75,mix(leaf_bump,soil_bump,exposed)*.7,fringe) * mix(1.0,.35,wet);
	vec3 n = normalize(world_normal + vec3(bump.x,0.0,-bump.y)*.32);
	NORMAL = normalize((VIEW_MATRIX*vec4(n,0.0)).xyz);
}
