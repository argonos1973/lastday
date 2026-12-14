shader_type spatial;
// Only drawn while submerged. Blend on top of the water and opaque bed
// without copying the scene colour or sampling an earlier video frame.
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never, depth_test_disabled;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D wave_field : repeat_enable, filter_linear_mipmap;
uniform vec3 sun_direction;
uniform float daylight;
uniform float submersion;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	vec3 ndc = vec3(SCREEN_UV * 2.0 - 1.0, textureLod(scene_depth, SCREEN_UV, 0.0).r);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ndc.z = ndc.z * 2.0 - 1.0;
#endif
	vec4 point = INV_PROJECTION_MATRIX * vec4(ndc, 1.0);
	vec3 ray = (INV_VIEW_MATRIX * vec4(point.xyz / max(point.w, .00001), 0.0)).xyz;
	float distance_to_bed = length(ray);
	float distance_in_water = min(distance_to_bed, 32.0);
	vec3 dir = normalize(ray);
	// A ray looking up exits the water at the surface, even with no opaque
	// geometry behind it. Don't veil the light seen through that window.
	distance_in_water = min(distance_in_water, submersion / max(dir.y, .001));
	vec3 sample_pos = CAMERA_POSITION_WORLD + dir * (distance_in_water * .48);
	// Project into the light after it bends toward the normal at the surface.
	vec3 refracted = -refract(-sun_direction, vec3(0.,1.,0.), .75);
	vec2 surface = sample_pos.xz + refracted.xz / max(.5, refracted.y)
			* (CAMERA_POSITION_WORLD.y + submersion - sample_pos.y);
	vec4 wave = texture(wave_field, surface * .055 + TIME * vec2(.012, -.008));
	float beam = smoothstep(.34, .86, wave.b + wave.a * .27);
	float forward = max(0., dot(dir, refracted));
	float sun = forward * forward * (.08 + beam * .43);
	// A second, sharper focus where the view ray reaches shallow geometry.
	float light = 0.0;
	if (distance_to_bed < 10.0 && distance_to_bed <= distance_in_water) {
		vec2 bed = CAMERA_POSITION_WORLD.xz + ray.xz;
		vec2 focus = bed * .125 + TIME * vec2(.013, -.009);
		float pattern = texture(wave_field, focus + wave.xy * .021).a;
		pattern += texture(wave_field, focus.yx * 1.34 + TIME * vec2(.03, -.014)).a;
		light = smoothstep(.38, 1.58, pattern) * (1.0 - smoothstep(3., 10., distance_to_bed));
	}
	float fog = 1.0 - exp(-distance_in_water * .17);
	vec3 haze = vec3(.068, .155, .126) + vec3(.82, .88, .54) * (sun + light * .51);
	ALBEDO = mix(vec3(.002,.008,.01), haze, daylight);
	ALPHA = min(1., fog + .11 * light * daylight) * smoothstep(.005, .11, submersion);
}
