shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D atlas : source_color, filter_linear, repeat_disable;
uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
instance uniform float age = 0.;
instance uniform float scale_m = 1.;
instance uniform vec3 drift;
instance uniform float density = 1.;
varying float opacity;
varying float lift;
varying vec2 atlas_cell;
varying vec2 roll;

// Twenty-four overlapping billows in one draw. Each is born at the fire,
// rises rapidly in the hot core, then spreads and bends with the wind.
void vertex() {
	float id = float(INSTANCE_ID);
	float seed = dot(MODEL_MATRIX[3].xz,vec2(.79,.31));
	float birth = age/10. - id/24.;
	float t = fract(birth);
	float spin = seed + id*2.4 + floor(birth)*1.58;
	float w = sin(spin*3.7);
	lift = t;
	float height = t*(48.-t*11.);
	vec2 curl = vec2(cos(spin+t*6.),sin(spin+t*6.))*(.31+2.34*t);
	curl += vec2(sin(height*.28+seed),cos(height*.45+seed))*(.19+t*.86);
	vec3 offset = vec3(curl.x,height,curl.y)*scale_m + drift*t*t*scale_m;
	vec3 eye = (VIEW_MATRIX*vec4(MODEL_MATRIX[3].xyz+offset,1.)).xyz;
	float diameter = (4.7+13.5*t)*(.94+.17*w)*scale_m;
	float angle = spin + (.35+w)*t*3.2;
	vec2 card = mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle))) * VERTEX.xy;
	opacity = density*smoothstep(0.,.033,t)*(1.-smoothstep(.59,1.,t));
	opacity *= smoothstep(.36,1.13,-eye.z/diameter);
	float frame = 32. + mod(id*7.,16.);
	atlas_cell = vec2(mod(frame,8.),floor(frame/8.));
	roll = vec2(spin*.16,t*.83+w);
	POSITION = PROJECTION_MATRIX * vec4(eye+vec3(card*(birth<0. ? 0. : diameter),0.),1.);
}

void fragment() {
	vec4 plume = texture(atlas,(atlas_cell+UV)/vec2(8.,6.));
	float billow = texture(turbulence,UV*.85+roll).r;
	float light = smoothstep(.02,.24,plume.r);
	vec3 soot = mix(vec3(.012,.011,.010),vec3(.104,.101,.099),light);
	soot += vec3(.042,.045,.048)*lift + (billow-.5)*.032;
	ALBEDO = soot + vec3(.19,.042,.005)*(1.-smoothstep(0.,.14,lift));
	ALPHA = opacity*plume.a*(.55+.4*billow);
}
