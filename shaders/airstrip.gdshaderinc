// Paint directly on the graded strip. At flight distances a second plane
// 24 mm above it was below the precision of the depth buffer.
uniform vec4 runway;

float stripe(float d, float width, float aa) {
	return 1.-smoothstep(width-aa, width+aa,abs(d));
}

void airstrip(vec2 world, vec3 grain, inout vec3 base) {
	vec2 metres = world-runway.xy;
	vec2 half_span = runway.zw;
	vec2 p = abs(metres);
	float threshold = half_span.x-p.x;
	bool lane = abs(p.x-204.) < 10. && metres.y > -112. && metres.y < 0.;
	if (!lane && (threshold < -30. || p.y > half_span.y+10.)) return;
	float aa = max(.01,length(fwidth(metres))*.5);
	float wear = smoothstep(.06,.35,grain.r);
	float rubber = stripe(p.y-3.5,1.6,aa)*smoothstep(22.,142.,threshold)*(1.-smoothstep(165.,350.,threshold));
	float paint = stripe(p.y-half_span.y,.24,aa);
	paint += stripe(p.y,.29,aa)*step(76.,threshold)*stripe(mod(p.x+12.,40.)-12.,9.,aa);
	paint += stripe(threshold,.65,aa)*step(p.y,half_span.y);
	paint += stripe(threshold-22.,15.,aa)*step(2.4,p.y)*step(p.y,18.)*stripe(mod(p.y,3.)-1.5,.92,aa);
	paint += stripe(threshold-154.,17.,aa)*stripe(p.y-11.,2.6,aa);
	float taxi = stripe(p.x-204.,.21,aa)*smoothstep(12.,30.,-metres.y);
	float shoulder = step(half_span.y+1.,p.y)+step(threshold,-.4);
	vec3 asphalt = vec3(.062,.065,.068)*(.64+.52*grain.r+.53*min(shoulder,1.))*(1.-.46*rubber);
	base = mix(asphalt,vec3(.83,.81,.73),min(1.,paint)*(.6+.35*wear));
	base = mix(base,vec3(.9,.55,.055),taxi*.87);
}
