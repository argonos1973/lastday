shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;

void vertex() {
	vec3 p = MODELVIEW_MATRIX[3].xyz;
	float d = length(p);
	// Resolve the inset lens from the approach, but keep the ground and
	// any buildings between the eye and the light in the depth test.
	float width = .94 + min(d * .023, 24.);
	POSITION = PROJECTION_MATRIX * vec4(p + vec3(VERTEX.xy * width, .14), 1.);
	COLOR.a = 1. - smoothstep(1050.,1650.,d);
}

void fragment() {
	float r = length(UV - .5) * 2.;
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a * (1.92 * exp(-104.*r*r) + .65 * exp(-5.*r)) * (1.-smoothstep(.7,1.,r));
}
