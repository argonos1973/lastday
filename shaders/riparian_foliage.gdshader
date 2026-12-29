shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform sampler2D pigment : source_color, filter_linear_mipmap_anisotropic;
varying float blade_height;
void vertex() {
	blade_height = max(VERTEX.y, 0.0);
	vec3 world = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	float movement = sin(TIME*1.4+world.x*.32+world.z*.23);
	VERTEX.x += movement*.065*pow(blade_height,1.6);
	VERTEX.z += cos(TIME*.9+world.x*.25)*.035*blade_height;
}
void fragment() {
	vec4 leaf = texture(pigment, UV);
	if (leaf.a < .38) { discard; }
	ALBEDO = leaf.rgb * COLOR.rgb * mix(.62,1.0,smoothstep(0.,.95,blade_height));
	NORMAL = normalize((FRONT_FACING ? NORMAL : -NORMAL) + (VIEW_MATRIX * vec4(0.0,.65,0.0,0.0)).xyz);
	ROUGHNESS = .95;
	SPECULAR = .12;
	BACKLIGHT = ALBEDO * .22;
}
