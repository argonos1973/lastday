shader_type spatial;
render_mode diffuse_burley, depth_draw_never;

uniform sampler2D dirt : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D turf : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D variation : filter_linear_mipmap, repeat_enable;
uniform vec4 lane;
uniform float gate_width;
uniform float meadow_radius;
uniform bool mainland;
uniform bool outpost;

// Faded canvas rolls laced together, with a reinforced strip at the door.
vec3 groundsheet(vec2 p, float aa, float wear, vec3 dust) {
	vec2 edge = vec2(4.36,5.225) - abs(p+vec2(0.0,1.225));
	float hem = min(edge.x,edge.y);
	float seam = abs(fract(p.x/1.744+.5)-.5)*1.744;
	float binding = 1.0-smoothstep(.018,.024+aa,seam);
	float thread = 1.0-smoothstep(.001,.003+aa,abs(seam-.014));
	float fold = .5+.5*cos(9.0*p.y+sin(p.x*4.5)+wear*3.0);
	vec3 cloth = vec3(.195,.178,.112)*(.66+.74*wear+.11*fold);
	cloth *= 1.0-.61*binding+.42*thread;
	float runner = 1.0-smoothstep(.81,.83+aa,abs(p.x));
	float ribs = (1.0-smoothstep(.008,.022,aa))*cos(p.y*159.0);
	cloth *= mix(vec3(1.0),vec3(.46,.59,.59)*(.91+.13*ribs),runner);
	cloth = mix(cloth,dust,.12+runner*smoothstep(-3.0,4.0,p.y)*wear*.85);
	cloth *= mix(.24,1.0,smoothstep(.07,.09+aa,hem));
	float line = 1.0-smoothstep(.013,.018+aa,abs(hem-.135));
	cloth = mix(cloth,vec3(.61,.43,.14),line*smoothstep(.22,.60,wear));
	return cloth*mix(.46,1.0,smoothstep(.0,.85,hem));
}

void fragment() {
	// One through-lane or dead end in site coordinates. UV2 contains signed
	// perimeter distance and distance to the actual door / stair approaches.
	vec2 p = UV;
	bool alpine = meadow_radius > 0.0;
	vec2 axis = normalize(lane.zw - lane.xy);
	float run = length(lane.zw - lane.xy);
	float along = dot(p-lane.xy, axis);
	float across = dot(p-lane.xy, vec2(-axis.y,axis.x));
	float end = max(-along, along-run);
	float road = length(vec2(across, max(0.0,end)));
	float aa = clamp(length(fwidth(p)), .004, .22);
	float patches = texture(variation, p*.021).r;
	float rough = texture(variation, p*.114+vec2(.23,.72)).r;
	vec2 uv = mat2(vec2(.86,.51),vec2(-.51,.86))*p*.46;
	vec3 earth = texture(dirt, uv).rgb;
	vec3 dust = texture(dirt, p.yx*.12+vec2(.43,.1)).rgb;
	vec3 stones = texture(gravel, p*1.43).rgb;
	vec3 grass = texture(turf, p*.21+vec2(.017,.491)).rgb;
	float specks = OUTPUT_IS_SRGB ? earth.g : sqrt(earth.g);
	float noise = (patches-.5)*1.9 + (rough-.5) + (specks-.5)*.71;
	float foot = 1.0-smoothstep(.52,2.36,UV2.y+noise);
	float width = clamp(gate_width-.25,1.6,3.35);
	float track = outpost ? 0.0 : 1.0-smoothstep(width-.86,width+.79,road+noise);
	float traffic = max(track,foot*.84);
	float rim = smoothstep(-5.2,.4,UV2.x+2.1*noise);
	float pebbles = smoothstep(.24,.7,rough + .43*(patches-.5) - traffic*.29);
	vec3 soil = mix(earth, dust, .25) * vec3(.90,.82,.66);
	vec3 ballast = mix(vec3(stones.g),stones,.68) * (alpine ? vec3(.91,.97,1.04) : vec3(.91,.86,.73));
	vec3 surface = mix(soil, ballast, .14+.68*pebbles);
	float growth = smoothstep(.015,.62,COLOR.g + noise*.14);
	float broken = smoothstep(.14,.74,patches + noise*.35);
	vec3 verge = vec3(.25,.33,.12) + broken*vec3(.36,.28,.27);
	surface *= mix(verge,vec3(1.0),max(traffic,(1.0-growth)*(.5+.5*broken)));
	surface *= mix(vec3(.47,.48,.32),vec3(1.0),1.0-rim*(1.0-traffic));
	surface *= (.54+.71*patches+.24*rough) * (.78+.44*traffic);
	vec3 sod = grass * mix(vec3(1.16,.91,.74),vec3(.65,.87,.63),growth);
	surface = mix(surface,sod,(1.0-traffic)*growth*(.64+.23*rough));
	// Double ruts meander together, breaking into tread prints in loose dirt.
	float offset = across+.12*sin(along*.46)+.07*sin(along*.82)+.043*(rough-.5);
	float rut = abs(abs(offset)-.93);
	float wheels = (1.0-smoothstep(.13,.37,rut+.08*noise)) * track * (1.0-smoothstep(-2.0,1.0,end));
	float tread = abs(fract(along*5.1+rut*2.7)-.5);
	float print = (1.0-smoothstep(.095,.16,tread)) * (1.0-smoothstep(.015,.06,aa));
	surface *= 1.0 - wheels*(.16+.22*rough+.13*print);
	// Remnants of poured slabs and a worn margin at the checkpoint.
	float gate = alpine ? 5.45 : 2.0;
	float gate_d = abs((run>60.0 ? min(along,run-along) : along) - gate);
	float apron = (1.0-smoothstep(2.9,3.55,gate_d+noise*.66)) * track;
	vec3 slab = texture(concrete,p*.29).rgb;
	vec2 joint = abs(fract(vec2(across,along-gate)/2.14)-.5)*2.14;
	float seam = 1.0-smoothstep(.009,.019+aa,min(joint.x,joint.y));
	vec3 cement = mix(vec3(slab.g),slab,.38)*vec3(1.26,1.31,1.35) + earth*.24;
	surface = mix(surface,cement*(1.0-seam*.48),apron*(.7+.23*rough));
	float paint = 1.0-smoothstep(.05-aa,.085+aa,abs(abs(across)-min(2.54,width-.36)));
	surface = mix(surface,vec3(.72,.46,.09),paint*apron*smoothstep(.39,.58,specks)*.89);
	surface *= 1.0-.51*COLOR.r*(1.0-traffic);
	vec2 bump = texture(relief, uv).rg*2.0-1.0;
	bump *= mix(.43,.14,apron) * (1.0-.52*wheels);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * MODEL_MATRIX * vec4(bump.x,0.0,-bump.y,0.0)).xyz);
	ROUGHNESS = .95-.12*wheels;
	SPECULAR = .17;
	float yard = 1.0-smoothstep(-3.8,1.46,UV2.x + 2.54*noise);
	// The last tarmac slice is angled. Scatter gravel across the seam rather
	// than fading to bare turf just short of the road.
	float lip = alpine ? 1.4 : 0.0;
	float worn = max(yard, track*(1.0-smoothstep(lip-1.1,lip+.2,end+noise*.57)));
	if (alpine) {
		worn = max(worn, foot*.85);
	}
	float approach = foot * (1.0-smoothstep(2.0,4.6,UV2.x+noise));
	float cover = outpost ? max(yard*.61, approach) : worn;
	if (outpost) {
		surface = mix(surface,soil*1.18+ballast*.28,approach*.84);
	}
	if (alpine || mainland) {
		// Colour the shelf between the alpine scree and the walls. COLOR.b
		// comes from the actual road verge, including the bend at the summit.
		float bank = alpine ? COLOR.b*(1.0-smoothstep(meadow_radius-4.5,meadow_radius-.3,length(p)))
			: 1.0-smoothstep(2.65,4.94,UV2.x);
		vec3 fringe = mix(sod,ballast,.05+.18*broken*(1.0-growth));
		surface = mix(fringe,surface,cover);
		cover = max(cover,bank*(.46+.29*growth+.22*patches));
	}
	bool sheet = COLOR.a < .5;
	ALBEDO = sheet ? groundsheet(p,aa,specks,earth) : surface;
	ALPHA = sheet ? 1.0 : cover;
}
