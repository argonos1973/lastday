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
	float canopy = texture(variation,p*.0027+vec2(.15,.83)).r;
	vec2 drift = vec2(patches,canopy) - .5;
	vec2 forest_uv = p*.45 + .48*drift;
	vec2 rotated_uv = mat2(vec2(.8,.6),vec2(-.6,.8))*forest_uv*.79+vec2(.37,.61);
	vec3 forest = mix(texture(forest_texture,forest_uv).rgb,
		texture(forest_texture,rotated_uv).rgb,smoothstep(.32,.68,organic_detail)*.72);
	// Windward headlands have cool moss between the ochre leaf patches.
	float moss = smoothstep(.29,.70,canopy*.42+patches*.43+organic_detail*.15);
	forest *= mix(vec3(.63,.71,.64),vec3(.38,.77,.50),moss);
	forest *= mix(.72,1.10,smoothstep(.22,.74,patches));
	vec2 soil_uv = mat2(vec2(.93,.37),vec2(-.37,.93))*p*.32;
	vec3 soil = mix(texture(soil_texture,soil_uv).rgb,
		texture(soil_texture,soil_uv*.37+vec2(.23,.71)).rgb,.32);
	soil *= mix(vec3(.68,.65,.57),vec3(.91,.87,.76),patches);
	float wear = clamp(UV2.x + (organic_detail-.5)*.20,0.0,1.0);
	float exposed = max(wear,smoothstep(.52,.76,patches+organic_detail*.12)*.32);
	forest = mix(forest,soil,exposed);
	// Keep the grain on steep faces and vary its scale across the slope.
	// Fade the small repeating pattern into broader strata at a distance.
	vec2 shelf = mat2(vec2(.63,.78),vec2(-.78,.63)) * p;
	vec2 stratum = shelf*vec2(.072,.10) + vec2(.021,-.088)*world_position.y + drift*.46;
	float far_rock = smoothstep(25.0,155.0,distance(CAMERA_POSITION_WORLD,world_position));
	vec3 blocks = texture(rock_texture,stratum).rgb;
	vec3 grain = texture(rock_texture,p*.30+drift+vec2(.07,.19)*world_position.y).rgb;
	vec3 rock = mix(grain,blocks,.35+.42*far_rock+.18*(organic_detail-.5));
	rock *= mix(vec3(.50,.57,.60),vec3(.98,1.0,.96),smoothstep(.20,.76,patches));
	// Shingle breaks through where the fine ripples are lowest, not as a blot.
	float shingle = smoothstep(.0,.55,COLOR.g*1.6 - fine*.6);
	// Preserve pure sand/forest at the ends; patchy intermediate weights
	// avoid a contour-line boundary between the strand and the undergrowth.
	float fringe = clamp(COLOR.r+(organic_detail-.5)*.8*COLOR.r*(1.0-COLOR.r)*4.0,0.0,1.0);
	vec3 surface = mix(sand,forest,fringe);
	float stone = mix(COLOR.g,shingle,step(COLOR.r,.01));
	stone = smoothstep(.01,.91,stone + (organic_detail-.5)*stone*(1.0-stone)*2.3);
	surface = mix(surface,rock,stone);
	float wet = max(COLOR.b,1.0-smoothstep(.29,.92,world_position.y+.16*(organic_detail-.5)));
	ALBEDO = surface * mix(vec3(1.0),vec3(.45,.44,.42),wet);
	ROUGHNESS = mix(.95,.30,wet*(1.0-COLOR.r));
	SPECULAR = mix(.12,.55,wet);
	vec2 n_macro = texture(sand_normal,macro_uv).rg*2.0-1.0;
	vec2 n_detail = texture(sand_normal,detail_uv).rg*2.0-1.0;
	vec2 leaf_bump = texture(forest_normal,forest_uv).rg*2.0-1.0;
	vec2 soil_bump = texture(soil_normal,soil_uv).rg*2.0-1.0;
	vec2 bump = mix(n_macro*.55+n_detail*.75,mix(leaf_bump,soil_bump,exposed)*.7,fringe) * mix(1.0,.35,wet);
	bump = mix(bump,soil_bump*.68,stone);
	vec3 n = normalize(world_normal + vec3(bump.x,0.0,-bump.y)*.32);
	NORMAL = normalize((VIEW_MATRIX*vec4(n,0.0)).xyz);
}
