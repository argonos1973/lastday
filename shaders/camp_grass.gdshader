shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform vec4 leaf : source_color;
varying vec3 pigment;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float tip = clamp(VERTEX.y, 0.0, 1.0);
	float warmth = fract(dot(root.xz, vec2(.713,.409)));
	float wind = dot(root.xz, vec2(.41,.27)) + TIME*1.3;
	VERTEX.x += (.074*sin(wind)+.025*sin(TIME*3.5+VERTEX.z*8.0)) * tip*tip;
	VERTEX.y *= 1.0-smoothstep(55.0,95.0,distance(root,CAMERA_POSITION_WORLD));
	vec3 blade = mix(leaf.rgb*vec3(.61,.86,1.04), leaf.rgb*vec3(1.73,1.15,.76), warmth);
	pigment = mix(blade*UV2.y, vec3(.51,.34,.095), UV2.x) * mix(.32,1.35,tip);
	NORMAL = normalize(vec3(VERTEX.x,.52,VERTEX.z));
}

void fragment() {
	ALBEDO = pigment;
	ROUGHNESS = .93;
	SPECULAR = .14;
	BACKLIGHT = pigment*.30;
}
