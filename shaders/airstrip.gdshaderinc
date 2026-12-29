// Paint directly on the graded strip. At flight distances a second plane
// 24 mm above it was below the precision of the depth buffer.
uniform vec4 runway;
uniform vec4 pasture;

float stripe(float d, float width, float aa) {
	return 1.-smoothstep(width-aa, width+aa,abs(d));
}

vec3 apron_paint(vec3 slab, vec2 p, float aa, float grit) {
	float yellow = 0.;
	float white = 0.;
	if (plains) {
		// Taxi lane along the terminal, the two turns and the transport stand.
		vec2 q = vec2(abs(p.x)-189.,p.y-109.);
		float route = q.x<0. ? abs(q.y+15.) : abs(length(q)-15.);
		yellow = stripe(route,.14,aa);
		white = stripe(route-8.,.1,aa);
		vec2 bay = abs(p-vec2(-123.,92.))-vec2(21.,19.);
		float frame = max(bay.x,bay.y);
		yellow *= smoothstep(1.,4.,frame);
		white = max(white*smoothstep(1.,4.,frame),stripe(frame,.16,aa));
		float x = min(min(abs(p.x+194.),abs(p.x+140.)),min(abs(p.x+86.),abs(p.x-130.)));
		x = min(x,abs(p.x-184.));
		yellow += stripe(x,.14,aa)*step(-47.,p.y)*step(p.y,-9.);
		white += stripe(x-10.,.15,aa)*step(-37.,p.y)*step(p.y,-10.);
		white += stripe(p.y+14.,.23,aa)*step(x,10.);
		// Walk from the public road to the terminal doors.
		white += step(abs(p.x-36.),3.)*step(abs(p.y-27.),13.)*stripe(mod(p.y,1.48)-.74,.37,aa);
	} else {
		vec2 pad = abs(p-vec2(-68.,0.));
		for (int i=-1; i<=1; i++) {
			vec2 d = abs(p-vec2(36.*float(i),0.));
			if (d.x<pad.x) pad = d;
		}
		float r = length(pad);
		slab *= 1.-.34*stripe(r-8.,1.15,aa);
		yellow = stripe(r-8.42,.16,aa);
		white = stripe(r-8.03,.10,aa);
		white += step(abs(p.y+24.),1.79)*step(abs(p.x+7.),16.)*stripe(mod(p.x,.92)-.46,.22,aa);
		// Lince's markings wear with the apron instead of floating above it.
		float gate = min(abs(p.x+56.),abs(p.x-32.));
		yellow += stripe(abs(p.y+32.)-4.6,.122,aa)*step(6.5,gate);
		white += stripe(p.y+32.,.08,aa)*step(abs(p.x),80.)*stripe(mod(p.x+3.,6.)-3.,1.7,aa);
		white += stripe(gate,.08,aa)*step(abs(p.y+50.),9.5)*stripe(mod(p.y,4.)-2.,1.2,aa);
		white += stripe(max(pad.x,pad.y)-10.,.08,aa);
		yellow += stripe(pad.x,.10,aa)*step(abs(pad.y-17.),7.);
		vec2 hatch = vec2(pad.x-11.5,p.y-18.7);
		yellow += step(-50.,p.x)*step(abs(hatch.x),1.)*step(abs(hatch.y),1.6)
			*stripe(mod(hatch.y-.48*hatch.x+.325,.65)-.325,.13,aa);
		float bay = abs(p.x-65.)-5.;
		white += stripe(abs(bay)-3.,.065,aa)*step(abs(p.y-24.),14.5);
		white += stripe(p.y-10.,.065,aa)*step(abs(abs(bay)-3.),.775);
		yellow += stripe(p.y-40.,.06,aa)*step(abs(bay),3.);
	}
	float wear = smoothstep(.24,.69,grit)*.75+.21;
	slab = mix(slab,vec3(.89,.84,.72),clamp(white,0.,1.)*wear);
	return mix(slab,vec3(.94,.48,.055),clamp(yellow,0.,1.)*wear);
}

void airstrip(vec2 world, vec3 grain, inout vec3 base) {
	vec2 grass = abs(world-pasture.xy);
	if (grass.x < pasture.z+8. && grass.y < pasture.w+6.) {
		// Mown swaths, tread wear and paired white threshold panels, no asphalt.
		vec2 edge = grass-pasture.zw;
		float trim = 1.-smoothstep(-1.,4.,max(edge.x,edge.y)+grain.g*2.);
		float swath = smoothstep(-.25,.25,cos(grass.y*1.53+grain.g*.26));
		float track = 1.-smoothstep(.1,1.2,abs(grass.y-1.32+sin(grass.x*.045)*.15));
		vec3 mown = mix(vec3(.13,.159,.063),vec3(.24,.19,.096),swath*.17+.43*track);
		vec3 turf = mown*(.74+grain*1.76);
		float boards = step(abs(edge.x+3.),2.)*step(abs(grass.y-8.),5.);
		boards += step(abs(mod(grass.x+2.,50.)-2.),1.8)*step(abs(edge.y+1.5),.6);
		base = mix(base,mix(turf,vec3(.77,.75,.63),min(boards,1.)),trim);
		return;
	}
	vec2 metres = world-runway.xy;
	vec2 half_span = runway.zw;
	vec2 p = abs(metres);
	float threshold = half_span.x-p.x;
	bool lane = abs(p.x-204.) < 10. && metres.y > -92. && metres.y < 0.;
	if (!lane && (threshold < -30. || p.y > half_span.y+10.)) return;
	float aa = max(.01,length(fwidth(metres))*.5);
	float wear = smoothstep(.06,.35,grain.r);
	float rubber = stripe(p.y-3.5,1.6,aa)*smoothstep(22.,142.,threshold)*(1.-smoothstep(165.,350.,threshold));
	rubber *= .72+.23*sin(p.y*9.+.033*p.x)+.16*sin(p.y*17.-.012*p.x);
	float paint = stripe(p.y-half_span.y,.24,aa)*step(0.,threshold);
	paint += stripe(p.y,.29,aa)*step(76.,threshold)*stripe(mod(p.x+12.,40.)-12.,9.,aa);
	paint += stripe(threshold,.65,aa)*step(p.y,half_span.y);
	paint += stripe(threshold-22.,15.,aa)*step(2.4,p.y)*step(p.y,18.)*stripe(mod(p.y,3.)-1.5,.92,aa);
	paint += stripe(threshold-154.,17.,aa)*stripe(p.y-11.,2.6,aa);
	paint += stripe(threshold-296.,11.,aa)*stripe(p.y-9.,.95,aa);
	paint += stripe(threshold-296.,11.,aa)*stripe(p.y-12.5,.95,aa);
	vec2 turn = vec2(abs(p.x-204.)-15.,metres.y+15.);
	float arc = turn.y<0. ? abs(p.x-204.) : abs(length(turn)-15.);
	float taxi = stripe(arc,.17,aa)*step(metres.y,0.)*step(turn.x,0.);
	taxi += stripe(abs(p.x-204.)-8.,.12,aa)*step(23.,-metres.y);
	taxi += stripe(abs(p.y-49.)-.57,.23,aa)*step(abs(p.x-204.),8.)*step(0.,-metres.y);
	float shoulder = step(half_span.y+1.,p.y)+step(threshold,-.4);
	vec3 asphalt = vec3(.062,.065,.068)*(.64+.52*grain.r+.53*min(shoulder,1.))*(1.-.46*rubber);
	asphalt *= 1.-.18*stripe(mod(p.y,5.),.06,aa);
	asphalt *= .95+.08*fract(sin(dot(floor(metres/vec2(18.,5.)),vec2(17.5,7.1)))*43.);
	base = mix(asphalt,vec3(.83,.81,.73),min(1.,paint)*(.6+.35*wear));
	base = mix(base,vec3(.9,.55,.055),min(1.,taxi)*.87);
}
