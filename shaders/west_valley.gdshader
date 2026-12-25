shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D survey : filter_linear, repeat_disable;
uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D leaf_nhr : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D variation : filter_linear_mipmap, repeat_enable;
uniform vec2 survey_origin;
uniform float grid_step;
varying vec3 place;
varying vec3 slope;
varying vec2 mask_uv;
varying float apron;
varying float pass_distance;

float west_tex_noise(vec2 uv) {
	return texture(variation, uv).r;
}

float west_tex_noise_vertex(vec2 uv, float lod) {
	return textureLod(variation, uv, lod).r;
}

float forest_floor_noise(vec2 uv) {
	return west_tex_noise(uv);
}

#include "res://shaders/forest_floor.gdshaderinc"

float ground(ivec2 cell) {
	return texelFetch(survey, clamp(cell, ivec2(0), textureSize(survey,0)-ivec2(1)), 0).r;
}

void vertex() {
	vec2 p = (MODEL_MATRIX * vec4(VERTEX,1.)).xz;
	vec2 grid = (p-survey_origin)/grid_step;
	ivec2 cell = ivec2(round(grid));
	vec2 size = vec2(textureSize(survey,0));
	mask_uv = (grid+.5)/size;
	pass_distance = (size.x-1.-grid.x)*grid_step;
	VERTEX.y = ground(cell);
	// Beyond the last walking row continue the rim, not a flat cut into the sky.
	float outer = length(grid-clamp(grid, vec2(0.), size-1.))*grid_step;
	apron = smoothstep(0., 340., outer);
	if (outer > 0.) {
		float crest = west_tex_noise_vertex(p*.00084,1.);
		float ridges = west_tex_noise_vertex(p*.0038,2.);
		float profile = 44.+140.*crest+59.*ridges+min(outer*.042,115.);
		VERTEX.y = mix(VERTEX.y, profile * smoothstep(0.,230.,-grid.x*grid_step+size.x*grid_step), apron);
	}
	vec2 rise = vec2(ground(cell+ivec2(1,0))-ground(cell-ivec2(1,0)),
		ground(cell+ivec2(0,1))-ground(cell-ivec2(0,1)));
	slope = normalize(vec3(-rise.x, 2.*grid_step, -rise.y));
	NORMAL = slope;
	place = vec3(p.x,VERTEX.y,p.y);
}

void fragment() {
	vec2 p = place.xz;
	vec3 n = normalize(slope);
	if (apron > .01) {
		n = normalize(cross(dFdy(place), dFdx(place)));
		n *= sign(n.y);
		NORMAL = mat3(VIEW_MATRIX)*n;
	}
	vec3 track = texture(survey,mask_uv).gba;
	float light = west_tex_noise(p*.0038);
	float grass = west_tex_noise(p*.014+.5);
	float fine = west_tex_noise(p*.075);
	float eye = length(VERTEX);
	float road = (1.-smoothstep(.17,.30,track.g + .062*(fine-.5))) * (1.-apron);
	float above_water = (0.5-track.b)*5.;
	float shore = 1.-smoothstep(.12,2.3,above_water+.93*(fine-.5));
	float forest = track.r;
	float crag = smoothstep(.16,.42,1.-n.y + .13*(grass-.4));
	vec3 litter = texture(leaves,p*.45).rgb;
	vec3 grit = floor_linear(texture(gravel,p*.46).rgb);
	vec3 earth = floor_linear(texture(soil,p*.28).rgb);
	vec2 scarp = abs(n.z)>abs(n.x) ? place.xy : place.zy;
	vec3 stone = floor_linear(texture(rock,scarp*.14).rgb);
	float gray = dot(stone,vec3(.24,.68,.08));
	stone = mix(vec3(gray),stone,.24)*mix(.63,1.06,light);
	float moss = smoothstep(.32,.73,grass+.18*(fine-.5))*smoothstep(.06,.8,n.y);
	stone *= mix(vec3(.82,.86,.89),vec3(.43,.58,.32),moss);
	vec3 meadow = mix(vec3(.082,.131,.047),vec3(.244,.23,.116),smoothstep(.3,.78,grass));
	meadow *= mix(.55,1.32,light) * (.56+fine*.62);
	vec3 floor_color = mix(floor_linear(litter)*vec3(.81,.87,.63),earth*vec3(.64,.60,.45),grass);
	vec3 base = mix(floor_color, meadow, (.27+.66*smoothstep(0.,51.,eye))*(1.-forest*.79));
	base *= mix(1.,.67,forest);
	base = mix(base,stone*vec3(.87,.85,.79),crag*.97);
	base = mix(base,mix(earth,grit,.48)*vec3(.75,.72,.64),shore);
	float rut = 1.-smoothstep(.015,.064,abs(track.g-.11));
	base = mix(base,mix(earth,grit,.19)*vec3(1.04,.94,.81)*(.90+rut*.21),road);
	base *= mix(.51,1.,smoothstep(-1.3,.8,above_water));
	base = mix(base,vec3(.053,.079,.071)*(.51+light+grass*.33),apron);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(max(vec3(0.),base)) : base;
	ROUGHNESS = .92-.27*shore;
	SPECULAR = .21;
	// Continue the original apron litter and its world-space patches. The
	// first part of the road here is the same mesh as the summit trail.
	if (pass_distance < 95.) {
		float patches = west_tex_noise(p*.009);
		float detail = west_tex_noise(p*.057+.31);
		vec3 other = texture(leaves, mat2(vec2(.8,.6),vec2(-.6,.8)) * (p*.45)*.79+vec2(.37,.61)).rgb;
		vec3 leaf_mix = mix(litter,other,smoothstep(.32,.68,detail)*.62);
		vec3 duff = leaf_mix * mix(vec3(.78,.78,.69),vec3(.88,.87,.77),smoothstep(.25,.75,patches));
		float exposed = smoothstep(.47,.69,patches+detail*.16)*.8;
		vec3 soil_edge = texture(soil,p*.32).rgb*vec3(.65,.58,.47);
		duff = mix(duff,soil_edge,exposed);
		duff *= mix(vec3(1.),vec3(.68,.8,.56),smoothstep(.48,.72,detail)*(1.-exposed)*.58);
		duff *= mix(.74,1.02,patches)*mix(.72,1.05,smoothstep(.22,.78,detail));
		float fade = smoothstep(0.,72.,pass_distance*(.70+.65*grass));
		vec3 pebbles = texture(gravel,p).rgb * vec3(.58,.56,.44);
		duff = mix(duff,pebbles,smoothstep(.30,.53,track.b));
		ALBEDO = mix(duff,ALBEDO,fade);
		vec4 leaf_pack = texture(leaf_nhr,p*.45);
		vec3 leaf_n = leaf_pack.xyz*2.-1.;
		float strength = mix(.12,.48,1.-smoothstep(12.,55.,eye));
		vec3 relief = normalize(vec3(leaf_n.x*strength,max(leaf_n.z,.4),leaf_n.y*strength));
		float weight = (1.-fade)*(1.-shore)*(1.-road);
		NORMAL = mat3(VIEW_MATRIX)*normalize(mix(n,relief,weight*(1.-exposed*.65)));
		float rough = clamp(leaf_pack.a,.68,.96);
		ROUGHNESS = mix(ROUGHNESS,mix(rough,.98,exposed),weight);
	}
	// Blend the survey and mainland first. A single world-space layer then
	// crosses the join, without painting over the track or the riverbank.
	forest_floor(p, eye, (1.-road)*(1.-shore)*(1.-crag)*(1.-apron),
		litter, n, mat3(VIEW_MATRIX), ALBEDO, NORMAL, ROUGHNESS);
}
