shader_type canvas_item;
render_mode unshaded;

uniform bool single;

void fragment() {
	vec2 p = (SCREEN_UV - 0.5) / SCREEN_PIXEL_SIZE;
	float radius = min(0.445 / SCREEN_PIXEL_SIZE.y, (single ? 0.48 : 0.30) / SCREEN_PIXEL_SIZE.x);
	vec2 q = p / radius;
	q.x = abs(q.x) - (single ? 0.0 : 0.57);
	float r = length(q);
	float edge = smoothstep(0.97, 1.0, r);
	float rim = exp(-abs(r - 0.987) * 120.0);
	vec2 axis = abs(p);
	float hair = (1.0 - smoothstep(0.4, 1.3, min(axis.x,axis.y))) *
		step(5.0, length(p)) * (1.0 - smoothstep(0.06, 0.11, length(p) / radius));
	COLOR = vec4(vec3(0.008, 0.012, 0.013) + rim * vec3(0.10, 0.14, 0.13),
		max(max(edge, 0.47 * smoothstep(0.68,1.0,r)), hair * 0.77));
}
