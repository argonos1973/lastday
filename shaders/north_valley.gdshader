shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D survey : filter_linear, repeat_disable;
uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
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

float north_tex_noise(vec2 uv) {
	return texture(variation,uv).r;
}

float north_tex_noise_vertex(vec2 uv, float lod) {
	return textureLod(variation, uv, lod).r;
}

float forest_floor_noise(vec2 uv) {
	return north_tex_noise(uv);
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
	VERTEX.y = ground(cell);
	// The outer rim continues beyond the playable wall as a broken massif.
	// It is a backdrop only: all physical access ends at the surveyed rim.
	float outer = length(grid-clamp(grid, vec2(0.), size-1.))*grid_step;
	apron = smoothstep(0.,300.,outer);
	if (outer > 0.) {
		float crest = north_tex_noise_vertex(p*.00091,1.);
		float ridges = .72*north_tex_noise_vertex(p*.0016,1.)+.28*north_tex_noise_vertex(p*.005,2.);
		VERTEX.y += apron*(30.+78.*crest+44.*ridges+min(outer*.16,105.));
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
		vec3 facet = normalize(cross(dFdy(place), dFdx(place)));
		facet *= sign(facet.y);
		n = normalize(mix(n,facet,.42));
		NORMAL = mat3(VIEW_MATRIX)*n;
	}
	vec3 track = texture(survey,mask_uv).gba;
	float light = north_tex_noise(p*.0037);
	float grass = north_tex_noise(p*.013+.5);
	float fine = north_tex_noise(p*.071);
	float eye = length(VERTEX);
	float trail = (1.-smoothstep(.15,.34,track.g + .055*(fine-.5))) * (1.-apron);
	float above_water = (0.5-track.b)*5.;
	float shore = 1.-smoothstep(.10,2.15,above_water+.90*(fine-.5));
	float forest = track.r;
	float crag = smoothstep(.18,.45,1.-n.y + .12*(grass-.4));
	float surface_crag = max(crag,smoothstep(72.,125.,place.y+(grass-.5)*18.)*.78);

	vec3 litter = texture(leaves,p*.43).rgb;
	vec3 grit = floor_linear(texture(gravel,p*.47).rgb);
	vec3 earth = floor_linear(texture(soil,p*.29).rgb);
	vec2 scarp = abs(n.z)>abs(n.x) ? place.xy : place.zy;
	vec3 stone = floor_linear(texture(rock,scarp*.135).rgb);
	vec2 turned = mat2(vec2(.707,.707),vec2(-.707,.707))*scarp*.083+vec2(.19,.43);
	vec3 stone_alt = floor_linear(texture(rock,turned).rgb);
	float stone_flip = smoothstep(.25,.75,north_tex_noise(scarp*.017+vec2(.31,.07)));
	stone = mix(stone,stone_alt,stone_flip*.62*smoothstep(15.,80.,eye));
	float gray = dot(stone,vec3(.24,.68,.08));
	stone = mix(vec3(gray),stone,.28)*mix(.60,1.08,light);
	stone *= mix(.74,1.18,north_tex_noise(scarp*.018));
	float moss = smoothstep(.30,.72,grass+.18*(fine-.5))*smoothstep(.08,.82,n.y);
	moss *= 1.-smoothstep(58.,96.,place.y+(fine-.5)*10.);
	stone *= mix(vec3(.83,.86,.90),vec3(.40,.56,.31),moss);

	// Open ground is cold meadow; closed canopy keeps brown duff and soil.
	vec3 meadow = mix(vec3(.090,.126,.052),vec3(.172,.170,.092),smoothstep(.25,.78,grass));
	meadow *= mix(.84,1.08,light) * (.82+fine*.26);
	vec3 floor_color = mix(floor_linear(litter)*vec3(.76,.82,.59),earth*vec3(.60,.56,.43),grass);
	vec3 base = mix(floor_color,meadow,(.30+.62*smoothstep(0.,48.,eye))*(1.-forest*.78));
	base *= mix(1.,.66,forest);
	base = mix(base,stone*vec3(.86,.84,.79),surface_crag*.97);
	base = mix(base,mix(earth,grit,.52)*vec3(.72,.70,.63),shore);

	// Broken snowfields settle first in shaded hollows and on open shoulders;
	// wind exposes the steepest rock and the foot route stays trampled.
	float snow_noise = .62*north_tex_noise(p*.010+.17)+.38*fine;
	float snow = smoothstep(104.,143.,place.y+(snow_noise-.5)*24.);
	snow *= smoothstep(.26,.60,n.y+.18*(snow_noise-.5))*(1.-crag*.58)*(1.-trail)*(1.-shore);
	snow = max(snow,apron*smoothstep(82.,125.,place.y+(snow_noise-.5)*28.)*smoothstep(.15,.50,n.y+.15*(snow_noise-.5))*(1.-crag*.35));
	vec3 snow_col = mix(vec3(.61,.66,.69),vec3(.91,.94,.95),smoothstep(.25,.82,fine));
	snow_col *= .74+.30*light;

	float rut = 1.-smoothstep(.012,.060,abs(track.g-.10));
	base = mix(base,mix(earth,grit,.24)*vec3(.91,.82,.68)*(.90+rut*.18),trail);
	base *= mix(.50,1.,smoothstep(-1.2,.8,above_water));
	base = mix(base,snow_col,snow);
	vec3 backdrop_tint = vec3(.54,.63,.58)*(.68+.26*light+.18*grass);
	base *= mix(vec3(1.),backdrop_tint,apron*(1.-snow)*.35);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(max(vec3(0.),base)) : base;
	ROUGHNESS = .92-.27*shore-.08*snow;
	SPECULAR = .20;

	// The same scanned litter as the old forest crosses the seam underneath
	// real crowns. It never paints snow, open rock, the trail or the shore.
	forest_floor(p, eye, (1.-trail)*(1.-shore)*(1.-surface_crag)*(1.-apron)*(1.-snow),
		litter, n, mat3(VIEW_MATRIX), ALBEDO, NORMAL, ROUGHNESS);
}
