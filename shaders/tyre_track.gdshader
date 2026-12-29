shader_type spatial;
render_mode depth_draw_never, cull_disabled, specular_disabled;
uniform sampler2D grain : filter_linear_mipmap, repeat_enable;
uniform float expires = -18.;
varying vec2 road;
varying vec2 skid;

void vertex() {
	vec3 eye = (MODELVIEW_MATRIX * vec4(VERTEX, 1.)).xyz;
	float away = length(eye);
	// The rendered road crown can be a few cm above its flat collider.
	POSITION = PROJECTION_MATRIX * vec4(eye * (1. - .075 / max(away, .2)), 1.);
	COLOR.a = smoothstep(0., 6., INSTANCE_CUSTOM.x - expires) * (1. - smoothstep(34., 65., away));
	road = (MODEL_MATRIX * vec4(VERTEX, 1.)).xz;
	skid = INSTANCE_CUSTOM.zw;
	UV.y *= INSTANCE_CUSTOM.y;
}

void fragment() {
	vec3 grit = texture(grain, road * .54).rgb;
	float x = abs(UV.x - .5);
	float tread = smoothstep(.05, .22, abs(fract(UV.y * 7. + x * .54) - .5));
	float groove = smoothstep(.015, .04, abs(x - .19));
	float drag = mix(tread * groove, .75 + groove * .25, skid.x);
	float edge = 1. - smoothstep(.34, .50, x + (grit.r - .5) * .18);
	ALBEDO = mix(vec3(.038,.018,.008),vec3(.007,.008,.01),skid.y);
	ROUGHNESS = 1.;
	ALPHA = COLOR.a * edge * (.22 + drag * .78) * (.5 + grit.b * .5) * (.43 + .54 * skid.x);
}
