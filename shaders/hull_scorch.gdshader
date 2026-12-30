shader_type spatial;
render_mode depth_draw_never, shadows_disabled, cull_disabled;

// A thin soot layer shared across the deck, sides and cabin of this ship.
// Sample in hull metres so the char stays put as the ship rolls and floods.
uniform mat4 to_hull;
uniform sampler2D grain : repeat_enable, filter_linear_mipmap;
uniform vec3 impact;
uniform vec4 seat;
uniform vec4 upper;
uniform float age;
varying vec3 hull;

void vertex() {
	hull = (to_hull * MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
}

void fragment() {
	vec2 uv = (hull.xz + hull.y * vec2(.51,.86)) / seat.w;
	vec3 coarse = texture(grain,uv * .67).rgb;
	float fine = texture(grain,uv*5.4 + coarse.xy*.18).g;
	float radius = min(distance(hull,impact), distance(hull,seat.xyz)+.36) / seat.w;
	radius = min(radius, distance(hull,upper.xyz) / upper.w + 1. - smoothstep(.5,3.,age));
	float edge = radius + .38 * coarse.r + .17 * fine;
	float heat = .54 + .5 * (1. - exp(-age*.45)) - edge;
	float soot = smoothstep(-.24,.07,heat);
	ALBEDO = vec3(.019,.013,.009) * (.34 + fine);
	ROUGHNESS = .94;
	ALPHA = soot * (.78 + .22 * coarse.b);
}
