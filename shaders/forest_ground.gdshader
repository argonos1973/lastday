shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D leaf_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leaf_nhr : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D variation : filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float leaf_scale = 0.45;
uniform bool cut_water_channels = false;
uniform sampler2D water_channel_mask : filter_nearest, repeat_disable;
uniform sampler2D yard_mask : filter_linear, repeat_disable;
uniform sampler2D yard_gravel : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 yard_rect = vec4(0.);
uniform float terrain_extent = 500.0;
uniform bool coastal_transition = false;
uniform bool coastal_mesh = false;
uniform sampler2D beach_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D beach_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 world_position;
varying vec3 world_normal;

float forest_floor_noise(vec2 uv) {
	return texture(variation, uv).r;
}

#include "res://shaders/forest_floor.gdshaderinc"

#include "res://shaders/coastal_shore.gdshaderinc"

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec2 channel = vec2(0.);
	if (cut_water_channels) {
		// Extra rows extend the mask north, keeping the old pixels anchored at the south edge.
		vec2 size = vec2(textureSize(water_channel_mask,0));
		vec2 uv_mask = world_position.xz/(terrain_extent*2.0)+vec2(.5);
		uv_mask.y = 1.0-(1.0-uv_mask.y)*size.x/size.y;
		channel = texture(water_channel_mask,uv_mask).rg;
		if (channel.r > .5) { discard; }
	}
	vec3 n = normalize(world_normal);
	vec3 weights = pow(abs(n), vec3(4.0));
	weights /= max(dot(weights, vec3(1.0)), 0.001);
	vec2 uv = world_position.xz * leaf_scale;
	float patches = texture(variation, world_position.xz * 0.009).r;
	float detail = texture(variation, world_position.xz * 0.057 + vec2(0.31)).r;
	vec3 leaves_a = texture(leaf_albedo, uv).rgb;
	vec2 secondary = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.67 + vec2(0.37, 0.61);
	vec3 leaves_b = texture(leaf_albedo, secondary).rgb;
	float turn = smoothstep(.32,.68,detail+.35*(patches-.5));
	vec3 leaves = mix(leaves_a, leaves_b, turn);
	vec3 p = world_position * 0.32;
	vec3 soil = texture(soil_albedo, p.zy).rgb * weights.x;
	soil += texture(soil_albedo, p.xz).rgb * weights.y;
	soil += texture(soil_albedo, p.xy).rgb * weights.z;
	soil *= vec3(0.65, 0.58, 0.47);
	float exposed = smoothstep(.44,.70,patches*.74+detail*.41);
	exposed = max(exposed * 0.8, 1.0 - smoothstep(0.50, 0.88, n.y));
	vec3 needles_tint = mix(vec3(0.78, 0.78, 0.69), vec3(0.88, 0.87, 0.77), smoothstep(0.25, 0.75, patches));
	vec3 surface = mix(leaves * needles_tint, soil, exposed);
	float moss = smoothstep(0.48, 0.72, detail) * (1.0 - exposed) * 0.58;
	surface = mix(surface, surface * vec3(0.68, 0.80, 0.56), moss);
	// Micro-contraste de hojarasca y humedad en depresiones
	float micro_ao = mix(0.72, 1.05, smoothstep(0.22, 0.78, detail));
	// Embedded bedrock follows the slope; no floating decorative boulders.
	float bedrock = (1.0-smoothstep(.58,.86,n.y))*smoothstep(.25,.65,detail);
	vec3 rock_p = world_position*.55;
	vec3 rock = texture(rock_albedo,rock_p.zy).rgb*weights.x
		+ texture(rock_albedo,rock_p.xz).rgb*weights.y
		+ texture(rock_albedo,rock_p.xy).rgb*weights.z;
	surface = mix(surface,rock*.85,bedrock);
	float wet_bank = 0.0;
	if (cut_water_channels) {
		wet_bank = channel.g;
		wet_bank *= .35 + detail*.45;
	}
	ALBEDO = surface * mix(0.74, 1.02, patches) * micro_ao * (1.0-wet_bank*.24);
	vec4 leaf_pack = texture(leaf_nhr, uv);
	vec3 leaf_n = leaf_pack.xyz * 2.0 - 1.0;
	if (turn > .01 && length(VERTEX) < 55.) {
		vec3 other = texture(leaf_nhr,secondary).xyz*2.-1.;
		other.xy = mat2(vec2(.8,-.6),vec2(.6,.8))*other.xy;
		leaf_n = mix(leaf_n,other,turn*(1.-smoothstep(30.,55.,length(VERTEX))));
	}
	float relief_strength = mix(0.12, 0.48, 1.0 - smoothstep(12.0, 55.0, length(VERTEX)));
	vec3 relief = normalize(vec3(leaf_n.x * relief_strength, max(leaf_n.z, 0.4), -leaf_n.y * relief_strength));
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(mix(n, relief, weights.y * (1.0 - exposed * 0.65) * (1.0-bedrock))), 0.0)).xyz);
	ROUGHNESS = mix(clamp(leaf_pack.a, 0.68, 0.96), 0.98, exposed);
	forest_floor(world_position.xz, length(VERTEX), (1.0 - bedrock) * (1.0 - wet_bank),
		leaves_a, n, mat3(VIEW_MATRIX), ALBEDO, NORMAL, ROUGHNESS);
	ROUGHNESS = max(.65, ROUGHNESS-wet_bank*.18);
	SPECULAR = mix(.20,.28,wet_bank);
	vec2 yard = world_position.xz-yard_rect.xy;
	if (all(greaterThan(yard,vec2(0.))) && all(lessThan(yard,yard_rect.zw))) {
		vec3 use = texture(yard_mask,yard/yard_rect.zw).rgb;
		// Raised gravel pokes through the damp drip line and compacted path.
		if (use.r+use.g > .005) {
			vec2 q = world_position.xz;
			float breakup = texture(variation,q*.21).r-.5;
			vec3 bark_uv = vec3(q*.64+vec2(.23,.41),0.);
			vec4 bark = texture(floor_nhr,bark_uv);
			float edge = (detail-.5)*.55+breakup*.54+(bark.b-.5)*.62;
			float worn = smoothstep(.06,.77,use.g+edge*min(1.,use.g*5.));
			float verge = smoothstep(.02,.81,use.r+edge*min(1.,use.r*4.));
			vec3 mulch = texture(floor_albedo,bark_uv).rgb*vec3(.78,.85,.80);
			vec3 grit = texture(yard_gravel,q*.51+breakup*.018).rgb*vec3(.74,.63,.54);
			vec3 heavy = mix(mulch,grit,.13+.76*worn);
			float cover = max(verge*.88,worn)*(1.-wet_bank);
			ALBEDO = mix(ALBEDO,heavy,cover)*(1.-.53*use.b*(1.-.8*worn));
			vec2 bump = (bark.xy*2.-1.)*vec2(.72,-.72)*(1.-.64*worn);
			NORMAL = normalize(mix(NORMAL,mat3(VIEW_MATRIX)*normalize(n+vec3(bump.x,0.,bump.y)),cover));
			ROUGHNESS = mix(ROUGHNESS,.69+.19*worn+.09*bark.a,cover);
		}
	}
	if (coastal_transition && world_position.x > 460.0) {
		vec2 coast_p = world_position.xz;
		float inland = coast_p.x-500.0-coast_shore_shift(coast_p.y);
		float sand_weight = coastal_sand_weight(coast_p,inland);
		// Imported river-mouth cuts carry alpha 0. Their floor continues
		// the wet riverbed, including on the inland side of the beach berm.
		float channel_floor = coastal_mesh ? 1.0-COLOR.a : 0.0;
		sand_weight = max(sand_weight,channel_floor);
		vec2 macro_uv = coast_p/27.0;
		vec2 detail_uv = mat2(vec2(.8,.6),vec2(-.6,.8))*coast_p/3.1;
		vec3 sand = strand_color(beach_albedo,macro_uv,detail_uv);
		if (coastal_mesh) {
			sand = mix(sand,texture(rock_albedo,coast_p*.32).rgb*.85,COLOR.g);
		}
		// Low ground behind the berm is dry. Height alone used to paint
		// the whole inland overlap as wet sand, revealing the mesh boundary.
		float wet = (1.0-smoothstep(.30,.57,world_position.y))*smoothstep(-1.8,-.4,inland);
		wet = max(wet,COLOR.b*channel_floor);
		sand *= mix(vec3(1.0),vec3(.50,.47,.44),wet);
		ALBEDO = mix(ALBEDO,sand,sand_weight);
		vec2 bump = (texture(beach_normal,macro_uv).rg*2.0-1.0)*.55
			+(texture(beach_normal,detail_uv).rg*2.0-1.0)*.75;
		vec3 sand_n = normalize(world_normal+vec3(bump.x,0.0,-bump.y)*.32*mix(1.0,.35,wet));
		NORMAL = normalize(mix(NORMAL,(VIEW_MATRIX*vec4(sand_n,0.0)).xyz,sand_weight));
		ROUGHNESS = mix(ROUGHNESS,mix(.95,.30,wet),sand_weight);
		SPECULAR = mix(SPECULAR,mix(.12,.55,wet),sand_weight);
	}
}
