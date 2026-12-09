shader_type spatial;
// Opens the old GLB's continuous cockpit forward coaming without changing
// other cabin faces. The scripted walkway and the newer Blender authoring
// share this passage x=-.05..1.15 at z=-.85.
render_mode cull_back, depth_draw_opaque, diffuse_burley;
varying vec3 local_point;
void vertex() {
	local_point = VERTEX;
}
void fragment() {
	bool doorway_x = local_point.x > -.07 && local_point.x < 1.16;
	bool coaming_z = local_point.z > -.915 && local_point.z < -.785;
	bool coaming_y = local_point.y > .59 && local_point.y < 1.70;
	if (doorway_x && coaming_z && coaming_y) {
		discard;
	}
	ALBEDO = vec3(.96, .96, .94);
	ROUGHNESS = .46;
	SPECULAR = .32;
}
