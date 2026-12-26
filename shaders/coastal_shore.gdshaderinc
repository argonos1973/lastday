// Same profile as CoastLandscape.shore_shift and the Blender shoreline.
float coast_shore_shift(float z) {
	float w = 5.2*sin(z*.011+1.3) + 3.1*sin(z*.024+4.2) + 1.8*sin(z*.047+.6);
	float outer_beach = smoothstep(1140.,1180.,z)+smoothstep(1408.,1540.,-z);
	return ((.7-.3*outer_beach)*w+3.0+300.0*smoothstep(0.0,908.0,-500.0-z))*smoothstep(18.0,55.0,abs(z-690.0));
}

float coastal_sand_weight(vec2 p, float inland) {
	float edge = -18.0 + 4.0*sin(p.y*.037+.8) + 2.5*sin(p.y*.109+2.4);
	float fingers = 1.2*sin(p.x*.43+p.y*.19)*sin(p.y*.31-p.x*.17);
	return smoothstep(-8.0,7.0,inland-edge+fingers);
}

vec3 strand_color(sampler2D albedo, vec2 macro_uv, vec2 detail_uv) {
	vec3 detail = texture(albedo,detail_uv).rgb;
	float fine = dot(detail,vec3(.30,.55,.15));
	return texture(albedo,macro_uv).rgb*vec3(1.14,1.16,1.10)
		*mix(.84,1.12,smoothstep(.25,.75,fine));
}
