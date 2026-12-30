shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, cull_disabled;

uniform sampler2D atlas : source_color, filter_linear, repeat_disable;
instance uniform float envelope = 1.0;
varying float phase;

void vertex() {
	// Marker scale is flame height in metres. Keep each base inside the
	// torn panel while facing the viewer, including from a passing aircraft.
	float height = length(MODEL_MATRIX[0].xyz);
	phase = mod(TIME * (22.0 + height) + height * 53.0, 40.0);
	height *= envelope;
	vec4 base = MODEL_MATRIX[3] + vec4(0., height*.36, 0., 0.);
	vec3 centre = (VIEW_MATRIX * base).xyz;
	VERTEX.x *= .74;
	VERTEX.x += .06 * sin(TIME*5.3+height*16.) * (1.-UV.y);
	POSITION = PROJECTION_MATRIX * vec4(centre + VERTEX*height, 1.);
}

vec4 flame(float frame, vec2 uv) {
	vec2 tile = vec2(mod(frame,8.),floor(frame/8.));
	vec4 fire = texture(atlas,(tile+uv)/vec2(8.,5.));
	fire.rgb *= fire.a;
	return fire;
}

void fragment() {
	float idx = floor(phase);
	vec4 f = mix(flame(idx,UV),flame(mod(idx+1.,40.),UV),fract(phase));
	vec3 fuel = f.rgb / max(f.a,.001);
	float core = smoothstep(.13,.41,fuel.g);
	ALBEDO = fuel * vec3(2.7,1.7,.85) + vec3(.8,.51,.1)*core;
	ALPHA = f.a;
}
