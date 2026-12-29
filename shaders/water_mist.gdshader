shader_type spatial;
render_mode depth_draw_never, cull_disabled, shadows_disabled;
uniform sampler2D field : filter_linear_mipmap, repeat_enable;
uniform bool droplets = false;
varying vec2 shift;

void vertex() {
	// Particle Y follows velocity. Keep its projected direction as the
	// drop arcs back down, instead of making every streak point skyward.
	float size = length(MODEL_MATRIX[0].xyz);
	vec2 travel = (VIEW_MATRIX * MODEL_MATRIX[1]).xy;
	float projection = length(travel);
	vec2 up = projection > .001 ? travel / projection : vec2(0.,1.);
	vec2 side = vec2(up.y,-up.x);
	shift = fract(float(INSTANCE_ID) * vec2(.75488,.56984));
	MODELVIEW_MATRIX = mat4(vec4(side*size,0.,0.),vec4(up*mix(size,projection,.62),0.,0.),
		vec4(0.,0.,size,0.),VIEW_MATRIX * MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV - .5;
	vec3 flow = texture(field,UV * vec2(.34,.12) + shift).rgb - .5;
	vec3 fine = texture(field,UV * vec2(1.54,.43) + shift + flow.xy * .12).rgb;
	float edge = 1. - smoothstep(.08,.49,length(p + flow.xy * .21));
	float flecks = smoothstep(.48,.8,fine.x * .56 + fine.z * .44 + flow.z * .65);
	float veil = edge * (.13 + .72 * flecks);
	if (droplets) {
		vec2 bead = vec2(p.x * 2.45, p.y + .07);
		veil = max(veil * .73, 1. - smoothstep(.052,.24,length(bead)));
	}
	NORMAL = normalize(vec3(flow.x,.68 + flow.y,1.));
	ALBEDO = COLOR.rgb * vec3(.81,.93,1.);
	BACKLIGHT = ALBEDO * .72;
	ROUGHNESS = .23 + .35 * flecks;
	ALPHA = COLOR.a * veil;
}
