shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;

uniform bool halo = false;
uniform float power = 0.0;
uniform float beam_length = 165.0;
varying float along;
varying float alignment;

void vertex() {
	along = 0.5 - VERTEX.y / beam_length;
	alignment = 0.0;
	if (halo) {
		vec3 eye = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
		alignment = smoothstep(0.96, 0.999, dot(normalize(eye), -MODEL_MATRIX[2].xyz));
		// Subtle glint seen from offshore. Keep its centre depth-tested
		// against the gallery and terrain, just in front of the glass.
		float diameter = 6.0 + min(length(eye) * 0.018, 29.0);
		vec3 centre = MODELVIEW_MATRIX[3].xyz;
		POSITION = PROJECTION_MATRIX * vec4(centre + vec3(VERTEX.xy * diameter, 0.65), 1.0);
	} else {
		POSITION = PROJECTION_MATRIX * MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	}
}

void fragment() {
	float opacity;
	if (halo) {
		float r = length(UV - 0.5) * 2.0;
		opacity = (exp(-6.0*r) + 0.42*exp(-4.0*r*r)) * (1.0-smoothstep(0.64,1.0,r));
		opacity *= 0.40 + 0.86 * alignment;
	} else {
		float edge = smoothstep(0.0, 0.92, abs(dot(NORMAL, VIEW)));
		opacity = edge * smoothstep(0.0, 0.015, along) * (1.0 - smoothstep(0.04, 1.0, along));
		opacity *= 0.19 / (1.0 + 1.7 * along);
	}
	ALBEDO = vec3(1.0, 0.83, 0.54);
	ALPHA = opacity * power;
}
