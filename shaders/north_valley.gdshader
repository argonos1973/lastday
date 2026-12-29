shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D survey : filter_linear, repeat_disable;
uniform sampler2D leaves : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D variation : filter_linear_mipmap, repeat_enable;
uniform vec2 survey_origin;
uniform vec4 mine = vec4(0.);
uniform vec2 portal;
uniform vec4 airbase = vec4(0.);
uniform float grid_step;
uniform float shore_cut = 0.0;
uniform bool plains = false;
uniform vec4 industrial = vec4(0.);
varying vec3 place;
varying vec3 slope;
varying vec2 mask_uv;
varying float apron;

float north_tex_noise(vec2 uv) {
	return texture(variation,uv).r;
}

float forest_floor_noise(vec2 uv) {
	return north_tex_noise(uv);
}

#include "res://shaders/coastal_shore.gdshaderinc"
#include "res://shaders/survey_rim.gdshaderinc"
#include "res://shaders/forest_floor.gdshaderinc"
#include "res://shaders/airstrip.gdshaderinc"

float ground(ivec2 cell) {
	return texelFetch(survey, clamp(cell, ivec2(0), textureSize(survey,0)-ivec2(1)), 0).r;
}

void vertex() {
	vec2 p = (MODEL_MATRIX * vec4(VERTEX,1.)).xz;
	vec2 grid = (p-survey_origin)/grid_step;
	ivec2 cell = ivec2(round(grid));
	vec2 size = vec2(textureSize(survey,0));
	mask_uv = (grid+.5)/size;
	float headland = VERTEX.y;
	VERTEX.y = ground(cell);
	// The outer rim continues beyond the playable wall as a broken massif.
	// It is a backdrop only: all physical access ends at the surveyed rim.
	float outer = length(grid-clamp(grid, vec2(0.), size-1.))*grid_step;
	apron = smoothstep(0.,300.,outer);
	if (outer > 0.) {
		float rise = plains ? smoothstep(0.,430.,500.-p.x) : 1.;
		VERTEX.y = mix(VERTEX.y, rise*survey_rim(p,outer), apron);
		if (shore_cut > .5)
			VERTEX.y = mix(VERTEX.y, headland, smoothstep(0.,64.,p.x-survey_origin.x));
	} else if (shore_cut > .5 || plains) {
		// Tuck the last survey cell under the imported berm. Clipping on
		// the exact sine left cracks against its two-metre chords.
		float overlap = p.x - 488. - coast_shore_shift(p.y);
		VERTEX.y -= .22*smoothstep(0.,4.,overlap);
	}
	vec2 rise = vec2(ground(cell+ivec2(1,0))-ground(cell-ivec2(1,0)),
		ground(cell+ivec2(0,1))-ground(cell-ivec2(0,1)));
	slope = normalize(vec3(-rise.x, 2.*grid_step, -rise.y));
	NORMAL = slope;
	place = vec3(p.x,VERTEX.y,p.y);
}

void fragment() {
	vec2 p = place.xz;
	// Excavate the first incline only. Beyond it the mountain is intact.
	if (p.x>mine.x && p.x<mine.z && p.y>mine.y && p.y<mine.w)
		discard;
	if (shore_cut > .5 && place.z >= survey_origin.y && place.x > 492.+coast_shore_shift(place.z))
		discard;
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
	// The plains carry a separate sealed or gravel ribbon. Don't paint a
	// second, wider dirt road outside it, especially on the narrow spurs.
	float trail = (1.-smoothstep(.11,plains ? .18 : .34,track.g + .055*(fine-.5))) * (1.-apron);
	float above_water = (0.5-track.b)*5.;
	float shore = 1.-smoothstep(.10,2.15,above_water+.90*(fine-.5));
	float forest = track.r;
	float crag = smoothstep(.18,.45,1.-n.y + .12*(grass-.4));
	float surface_crag = crag;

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
	stone *= mix(vec3(.83,.86,.90),vec3(.40,.56,.31),moss);

	// Open ground is living meadow, not bare alpine dust: green dominates
	// with only noisy straw patches, while closed canopy keeps brown duff.
	vec3 meadow = mix(vec3(.070,.132,.040),vec3(.146,.205,.068),smoothstep(.25,.78,grass));
	meadow = mix(meadow,vec3(.205,.190,.082),smoothstep(.72,.96,fine)*.18);
	meadow *= mix(.78,1.15,light) * (.80+fine*.30);
	vec3 floor_color = mix(floor_linear(litter)*vec3(.76,.82,.59),earth*vec3(.60,.56,.43),grass);
	vec3 base = mix(floor_color,meadow,(.30+.62*smoothstep(0.,48.,eye))*(1.-forest*.78));
	base *= mix(1.,.66,forest);
	base = mix(base,stone*vec3(.86,.84,.79),surface_crag*.97);
	base = mix(base,mix(earth,grit,.52)*vec3(.72,.70,.63),shore);

	float rut = 1.-smoothstep(.012,.060,abs(track.g-.10));
	base = mix(base,mix(earth,grit,.24)*vec3(.91,.82,.68)*(.90+rut*.18),trail);
	vec2 pit = p-portal;
	float drift = length(vec2(pit.x, pit.y - clamp(pit.y,-8.,15.)));
	float ballast = step(1.,mine.w-mine.y) * (1.-smoothstep(3.,6.,drift+fine));
	if (ballast > 0.) {
		// Crushed stone gives way to packed earth before the rail bed
		// passes from the outdoor survey to the underground mesh.
		float dust = 1.-smoothstep(1.,7.,p.y-mine.w + 1.6*(fine-.5)-.65*abs(pit.x));
		vec3 bed = mix(grit,earth,.29+.55*dust);
		bed *= mix(vec3(.57,.52,.48),vec3(.21,.15,.11),dust);
		base = mix(base,bed,ballast);
	}
	trail = max(trail,ballast);
	// The apron is paint on the surveyed terrain, not a second floor.
	vec2 yard = p - airbase.xy;
	vec2 edge = abs(yard) - airbase.zw;
	bool works = false;
	if (plains) {
		vec2 block = abs(p - industrial.xy) - industrial.zw;
		if (max(block.x,block.y) < max(edge.x,edge.y)) {
			works = true;
			edge = block;
			yard = p - industrial.xy;
		}
	}
	if (airbase.z > 0. && max(edge.x,edge.y) < 4.) {
		float border = max(edge.x,edge.y);
		if (plains) {
			border += light*17.+grass*7.+fine*1.7;
			if (!works && abs(yard.x)<216. && yard.y>70.) {
				border = min(border,yard.y-115.+fine);
			}
			if (works && yard.x > 7.) {
				// Grass in the residential courtyards, worn walks along the shops.
				vec2 lawn = abs(yard-vec2(73.,-51.))-vec2(54.,8.);
				vec2 trees = abs(yard-vec2(76.,32.))-vec2(60.,8.);
				float green = min(max(lawn.x,lawn.y),max(trees.x,trees.y));
				green = max(green,14.-length(yard-vec2(84.,48.)));
				border = max(border,-green+fine*2.);
			}
		}
		vec2 joint = abs(fract(yard/5.4+.5)-.5)*5.4;
		float aa = max(.005,length(fwidth(yard))*.5);
		float seam = 1.-smoothstep(.008,.026+aa,min(joint.x,joint.y));
		vec3 slab = vec3(.158,.165,.153)*(.65+.36*fine+.15*light+grit.g*.26);
		slab *= 1.-.54*seam*(1.-smoothstep(.08,.86,aa));
		slab *= 1.-.20*(1.-smoothstep(5.3,6.,abs(yard.y+32.)));
		if (plains) {
			slab *= .76+.44*grass+.17*earth;
			float stalls = stripe(mod(yard.x,3.1),.12,aa)*step(abs(yard.y-14.),3.);
			stalls += stripe(yard.y-17.,.11,aa);
			float row = step(33.,yard.x)*step(yard.x,76.);
			slab = mix(slab,vec3(.92,.68,.25),row*min(stalls,1.)*fine);
		}
		if (!works) slab = apron_paint(slab,yard,aa,fine);
		float hard = 1.-smoothstep(.2,3.1,border+fine);
		base = mix(base,slab,hard);
		trail = max(trail,hard);
	}
	if (plains) airstrip(p,earth,base);
	base *= mix(.50,1.,smoothstep(-1.2,.8,above_water));
	vec3 backdrop_tint = vec3(.54,.63,.58)*(.68+.26*light+.18*grass);
	base *= mix(vec3(1.),backdrop_tint,apron*.35);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(max(vec3(0.),base)) : base;
	ROUGHNESS = .92-.27*shore;
	SPECULAR = .20;

	// The same scanned litter as the old forest crosses the seam underneath
	// real crowns. It never paints open rock, the trail or the shore.
	forest_floor(p, eye, (1.-trail)*(1.-shore)*(1.-surface_crag)*(1.-apron),
		litter, n, mat3(VIEW_MATRIX), ALBEDO, NORMAL, ROUGHNESS);
	if ((shore_cut > .5 || plains) && place.y < 10. && p.x > 452.) {
		// Continue the imported beach, including its exact wet fringe. The
		// coast reuses the upland gravel slot for sand on 16-sampler GPUs.
		float d = max(0.,survey_origin.y-p.y);
		float bend = smoothstep(0.,340.,d)*(-84.+62.*sin(d*.009)+26.*sin(d*.024));
		float inland = p.x-500.-coast_shore_shift(p.y)-bend;
		float strand = coastal_sand_weight(p,inland)*(1.-smoothstep(4.,10.,place.y));
		vec3 sand = strand_color(gravel,p/27.,mat2(vec2(.8,.6),vec2(-.6,.8))*p/3.1);
		float wet = (1.-smoothstep(.30,.57,place.y))*smoothstep(-1.8,-.4,inland);
		ALBEDO = mix(ALBEDO,sand*mix(vec3(1.),vec3(.50,.47,.44),wet),strand);
		ROUGHNESS = mix(ROUGHNESS,mix(.95,.30,wet),strand);
		SPECULAR = mix(SPECULAR,mix(.12,.55,wet),strand);
	}
}
