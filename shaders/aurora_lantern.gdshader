shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color;
uniform vec2 mount = vec2(0.0);
uniform float lens_radius = 0.102;
varying float sector;

void vertex() {
	// Bearings from the hull centre, not the individual lenses: both
	// sidelights are visible head-on even a few metres off the bow.
	vec3 eye = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
	sector = 1.0; // All-round masthead and pier beacons have no bearing mask.
	if (dot(mount, mount) > 0.0) {
		vec2 local = vec2(dot(eye, MODEL_MATRIX[0].xyz), dot(eye, MODEL_MATRIX[2].xyz)) + mount;
		float angle = atan(local.x, local.y);
		float ahead = 1.0 - smoothstep(radians(110.5), radians(114.5), abs(angle));
		sector = mount.y < 0.0 ? 1.0 - ahead : ahead * smoothstep(-0.055, 0.0, angle * sign(mount.x));
	}
	// Resolve to a small point offshore. Depth testing still hides the
	// light behind the hull, a wave or a pier.
	float diameter = 1.05 + min(length(eye) * 0.038, 12.0);
	vec3 centre = MODELVIEW_MATRIX[3].xyz;
	POSITION = PROJECTION_MATRIX * vec4(centre + vec3(VERTEX.xy * diameter, lens_radius), 1.0);
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	float core = 1.35 * exp(-125.0 * r * r);
	float halo = 0.62 * exp(-5.0 * r);
	ALBEDO = tint.rgb;
	ALPHA = (core + halo) * (1.0 - smoothstep(0.72, 1.0, r)) * sector;
}
