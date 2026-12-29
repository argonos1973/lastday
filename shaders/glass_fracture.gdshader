shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// UV is measured in metres on the struck plane, relative to the bullet.
uniform float radius = 1.;
uniform float age = 0.;

float noise_at(vec2 cell) {
	return fract(52.982 * fract(dot(cell,vec2(.06711,.00584))));
}

void fragment() {
	float distance_m = length(UV);
	float r = distance_m / radius;
	float width = clamp(fwidth(distance_m),.0014,.009);
	float angle = atan(UV.y,UV.x) + PI;
	// Short straight runs between changes of direction, with finer
	// secondary cracks near the centre of the impact.
	float spoke = angle * (21. / TAU) + .29 * sin(5. * angle) + .13 * cos(11. * angle);
	float run = sqrt(r) * 14.;
	vec2 joint = vec2(floor(spoke + .5), floor(run));
	float bend = mix(noise_at(joint), noise_at(joint + vec2(0.,1.)), fract(run));
	float sector = spoke + .18 * (bend - .5);
	float ring = run * .72 + .32 * sin(7. * angle) + .28 * abs(fract(spoke) - .5);
	vec2 cell = floor(vec2(sector,ring));
	float shard = noise_at(cell);
	float radial = abs(fract(sector + .5) - .5) * distance_m * (TAU / 21.);
	float cross_cut = abs(fract(ring + .5) - .5) * radius * sqrt(r) * .22;
	float web = min(radial, mix(cross_cut,1.,step(.62,shard)));
	float line = 1. - smoothstep(.00025,.0005 + width * .85,web);
	float chip = 1. - smoothstep(.012,.08,distance_m);
	float front = smoothstep(r,r+.12,age * 9.);
	float gap = smoothstep(.18 + .39 * shard,.57 + .42 * shard,age);
	float rim = smoothstep(.004,.012,distance_m - radius * gap);
	ALBEDO = mix(vec3(.11,.19,.24),vec3(1.32,1.56,1.67),max(chip,line) * (.48 + .52 * shard));
	ALPHA = rim * (.11 + front * (.16 * shard + .58 * line + .46 * chip)) * (1. - smoothstep(.7,1.,age));
}
