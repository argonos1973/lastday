shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D granite_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D soil_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_height : filter_linear_mipmap, repeat_enable;
uniform sampler2D variation : filter_linear_mipmap, repeat_enable;
uniform vec2 spring;

varying vec3 p;
varying vec3 n;

vec3 stone(sampler2D tex, vec3 pos, vec3 weights) {
	return texture(tex, pos.zy).rgb * weights.x + texture(tex, pos.xz).rgb * weights.y
		+ texture(tex, pos.xy).rgb * weights.z;
}

void vertex() {
	p = VERTEX;
	n = NORMAL;
}

void fragment() {
	// Red measures overburden, green opens out of crevices, blue is scree.
	vec3 weights = pow(abs(normalize(n)), vec3(4.0));
	weights /= max(dot(weights, vec3(1.0)), .001);
	vec3 face = vec3(p.x, -p.y, p.z);
	face.y += .14 * face.x - .08 * face.z;
	float patches = texture(variation, p.xz * .044 + p.y * .013).r;
	vec3 bedding = face * vec3(.131, .18, .131) + .22 * patches;
	vec3 detail = face * .55;
	vec3 coarse = stone(rock_albedo, bedding, weights);
	vec3 fine = stone(granite_albedo, detail, weights);
	float height = dot(vec3(texture(rock_height, bedding.zy).r, texture(rock_height, bedding.xz).r,
		texture(rock_height, bedding.xy).r), weights);
	float cavities = smoothstep(.14, .63, height);
	vec3 slate = mix(coarse, fine, .18 + .24 * patches);
	slate = mix(vec3(dot(slate, vec3(.23,.67,.1))), slate, .4);
	vec3 col = slate * mix(vec3(.74,.84,.89), vec3(1.17,1.04,.91), patches);
	col *= mix(.5, 1.12, cavities);
	float seepage = texture(variation, vec2((p.x - p.z) * .19, p.y * .031)).r;
	float damp = smoothstep(.54,.78,seepage) * (1.0 - smoothstep(.48,.91,n.y));
	float moss = smoothstep(.47,.71, patches) * (1.0 - COLOR.r) * smoothstep(-.2,.95,n.y);
	col *= mix(vec3(1), vec3(.51,.68,.32), moss);
	if (COLOR.b > .5) {
		// Keep the pebble relief of the valley floor, not the green turf.
		// Only the runoff by the pump should reflect the sky like wet stone.
		vec3 soil = texture(soil_albedo, p.xz * .195).rgb;
		float gravel = dot(soil, vec3(.46,.37,.17));
		float silt = texture(variation, p.xz * .024).r;
		vec3 dust = gravel * mix(vec3(.93,.84,.76), vec3(1.36,1.10,.81), silt);
		col = mix(dust, fine, .26 + .22 * patches);
		col *= mix(.76, 1.12, cavities);
		height = gravel + height * .16;
		float runoff = 1.0 - smoothstep(.8, 3.9, length((p.xz - spring) * vec2(.95,1.35)) + patches);
		damp = (.09 + .14 * silt + .63 * runoff) * COLOR.r;
	}
	vec3 r1 = cross(dFdy(VERTEX), NORMAL);
	vec3 r2 = cross(NORMAL, dFdx(VERTEX));
	float det = dot(dFdx(VERTEX), r1);
	vec3 slope = sign(det) * (dFdx(height) * r1 + dFdy(height) * r2);
	NORMAL = normalize(abs(det) * NORMAL - slope * mix(.26, .038, COLOR.b));
	ALBEDO = col * (1.0 - .25 * damp) * mix(.42, 1.0, COLOR.g);
	AO = mix(1.0, .14, COLOR.r);
	AO_LIGHT_AFFECT = 0.0;
	ROUGHNESS = mix(.93, .43, damp);
	SPECULAR = mix(.18, .46, damp);
}
