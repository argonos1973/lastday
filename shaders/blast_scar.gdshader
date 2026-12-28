shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back;
// One atlas for every lasting scar. A flat quad has to cover boards, joints
// and collision boxes a few centimetres off the wall, so bring it forward in
// view space instead of floating it away from the surface.
uniform sampler2D albedo_atlas : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_atlas : hint_normal, filter_linear_mipmap_anisotropic;
uniform float reach = 330.0;

void vertex() {
	float kind = floor(INSTANCE_CUSTOM.x + .5);
	UV = (UV + vec2(mod(kind, 2.0), floor(kind * .5))) * .5;
	vec3 eye = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float away = length(eye);
	COLOR.a = 1.0 - smoothstep(reach * .8, reach, away);
	POSITION = PROJECTION_MATRIX * vec4(eye * (1.0 - min(.13 / away, .45)), 1.0);
}

void fragment() {
	vec4 scar = texture(albedo_atlas, UV);
	ALBEDO = scar.rgb;
	ALPHA = scar.a * COLOR.a;
	NORMAL_MAP = texture(normal_atlas, UV).xyz;
	NORMAL_MAP_DEPTH = 1.3;
	ROUGHNESS = .94;
	SPECULAR = .12;
}
