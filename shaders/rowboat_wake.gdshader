shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;
#include "boat_water_mask.gdshaderinc"
uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_cells : repeat_enable, filter_linear_mipmap;
// 0 for a boat, 1 for a hull whose churn spans several texture repeats.
uniform float breadth = 0.0;
varying vec4 tint;
varying vec3 water_position;

void vertex() {
	// R separates side crests from centre churn, G is age, B is speed.
	tint = COLOR;
	water_position = VERTEX;
}

void fragment() {
	if (inside_boat(water_position)) { discard; }
	// Sample in world space so the froth stays on the water as the boat turns.
	vec2 p = water_position.xz;
	vec3 eddy = texture(turbulence, p * .095 + vec2(.021, -.016) * TIME).rgb - .5;
	vec2 swirl = p + eddy.xy * (.42 + tint.g * .75);
	vec4 fine = texture(turbulence, swirl * .31 + vec2(-.017, .024) * TIME);
	float cells = texture(foam_cells, swirl * .45 + fine.xy * .024).r;
	if (breadth > 0.0) {
		// Cross both patterns with turned, larger copies to hide the grid.
		vec2 turned = mat2(vec2(.79, .61), vec2(-.61, .79)) * swirl;
		vec4 broad = texture(turbulence, turned * .043 + vec2(.006, -.004) * TIME);
		float weight = breadth * smoothstep(.36, .64, broad.r);
		cells = mix(cells, texture(foam_cells, turned * .23 + broad.gb * .3).r, weight);
		fine = mix(fine, texture(turbulence, turned * .137 + broad.bg * .2), weight);
	}
	float lace = 1.0 - smoothstep(.05, .32, cells);
	float across = UV.x * 2.0 - 1.0;
	float crest = 1.0 - smoothstep(.16, .96, abs(across + eddy.x * .82 + (fine.y - .5) * .52));
	float churn = 1.0 - smoothstep(.32, .97, abs(across));
	float shape = mix(churn, crest, tint.r) * (1.0 - smoothstep(.75, 1.0, abs(across)));
	// Bubbles break into islands as the crests expand and lose energy.
	float streak = texture(turbulence, vec2(across * .89, UV.y * .095) + eddy.xy * .23).g;
	float density = eddy.z * .45 + fine.b * .46 + fine.a * .24 + lace * .29 + streak * .21;
	float bubbles = smoothstep(.22, .71, density + tint.b * .12 - tint.g * .31);
	if (breadth > 0.0) {
		// Stretch bubbles along the track, with torn, irregular margins.
		vec2 trail = vec2(across * .57, UV.y * .047) + .14 * eddy.yz;
		float lane = texture(turbulence, trail).b;
		float scatter = eddy.x * .85 + (lane - .5) * .70 + (fine.a - .5) * .48;
		float arm = smoothstep(.04, .97, 1.0 - abs(across + scatter));
		float broken = smoothstep(.23, .83, density + lane * .32 - tint.g * .34);
		bubbles = mix(bubbles, broken, breadth);
		shape = mix(shape, arm * (1.0 - smoothstep(.68, 1.0, abs(across))), breadth * .82);
		shape *= mix(1., smoothstep(.10, .61, lane + eddy.z * .38 + (1.-abs(across)) * .25), breadth);
	}
	// A thin pressure wave precedes each foamy wake arm. The two slopes
	// face opposite sides of the trail, catching light as the hull turns.
	float front = across + eddy.y * .55 + (fine.r - .5) * .31;
	float ridge = 1. - smoothstep(.02, .23, abs(front));
	float live = (1. - smoothstep(.1,.83,tint.g)) * tint.r * tint.b;
	vec3 across_dir = normalize(dFdx(water_position) * dFdy(UV.y) - dFdy(water_position) * dFdx(UV.y) + vec3(.000001));
	vec3 slope = across_dir * front * ridge * live * 3.5 + vec3(fine.x-.5, 0., fine.y-.5) * .33;
	NORMAL = mat3(VIEW_MATRIX) * normalize(vec3(0.,1.,0.) + slope);
	bubbles = min(1., bubbles * (.73 + .52 * lace) + ridge * live * (.34 + fine.z * .32));
	ALBEDO = mix(vec3(.12, .34, .36), vec3(.95, 1.04, 1.06), bubbles);
	BACKLIGHT = ALBEDO * .19;
	ROUGHNESS = mix(.22, .62, bubbles);
	SPECULAR = .36;
	ALPHA = shape * tint.a * (.10 + .90 * bubbles);
}
