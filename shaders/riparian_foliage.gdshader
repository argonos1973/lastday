shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform vec4 leaf_color : source_color = vec4(.18,.29,.07,1.0);
varying float blade_height;
void vertex() {
	blade_height = VERTEX.y;
	vec3 world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	float movement = sin(TIME*1.4+world.x*.32+world.z*.23);
	VERTEX.x += movement*.065*pow(clamp(VERTEX.y,0.0,1.6),1.6);
	VERTEX.z += cos(TIME*.9+world.x*.25)*.035*VERTEX.y;
}
void fragment() {
	vec3 foliage_color = leaf_color.rgb * COLOR.rgb;
	ALBEDO = foliage_color * mix(.72,1.12,clamp(blade_height,0.0,1.3));
	NORMAL = normalize(NORMAL * .55 + (VIEW_MATRIX * vec4(0.0,1.0,0.0,0.0)).xyz * .45);
	ROUGHNESS = .95;
	SPECULAR = .12;
	BACKLIGHT = foliage_color * .22;
}
