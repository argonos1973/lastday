shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform vec4 leaf : source_color;
uniform sampler2D shoots : source_color, filter_linear_mipmap;
varying vec3 pigment;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float tip = clamp(VERTEX.y, 0.0, 1.0);
	float warmth = fract(dot(root.xz, vec2(.713,.409)));
	float wind = dot(root.xz, vec2(.41,.27)) + TIME*1.3;
	VERTEX.x += (.074*sin(wind)+.025*sin(TIME*3.5+VERTEX.z*8.0)) * tip*tip;
	VERTEX.y *= 1.0-smoothstep(55.0,95.0,distance(root,CAMERA_POSITION_WORLD));
	vec3 tint = mix(vec3(1.0), leaf.rgb / leaf.g, .32);
	pigment = tint * mix(vec3(.93,1.02,1.09),vec3(1.14,1.0,.79),warmth) * mix(.55,1.07,tip);
}

void fragment() {
	vec4 blade = texture(shoots,UV);
	if (blade.a < .36) { discard; }
	ALBEDO = blade.rgb * pigment;
	NORMAL = normalize((FRONT_FACING ? NORMAL : -NORMAL) + (VIEW_MATRIX * vec4(0.0,.58,0.0,0.0)).xyz);
	ROUGHNESS = .93;
	SPECULAR = .14;
	BACKLIGHT = ALBEDO*.24;
}
