shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D sand_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D forest_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 world_position;

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}

void fragment() {
	vec2 p = world_position.xz;
	vec3 sand = texture(sand_texture,p*.65).rgb;
	float grain = dot(sand,vec3(.30,.55,.15));
	sand = mix(vec3(.20,.16,.105),vec3(.62,.53,.36),smoothstep(.04,.60,grain));
	vec3 forest = texture(forest_texture,p*.45).rgb*vec3(.78,.78,.69);
	vec3 rock = texture(rock_texture,p*.32).rgb*.85;
	vec3 surface = mix(sand,forest,COLOR.r);
	surface = mix(surface,rock,COLOR.g);
	ALBEDO = surface * mix(1.0,.48,COLOR.b);
	ROUGHNESS = mix(.94,.63,COLOR.b);
}
