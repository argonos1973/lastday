shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D rock_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D granite_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	// Keep the painted mineral beds, but use the wall scan's fissures and
	// displacement across the broken edges as well as the front of the slab.
	vec3 p = local_pos * vec3(.39, -.45, .39);
	p.y += .23 * p.x - .12 * p.z;
	vec3 w = pow(abs(normalize(local_normal)), vec3(3.0));
	w /= max(.001, dot(w, vec3(1.0)));
	vec4 face = texture(rock_albedo, p.zy) * w.x + texture(rock_albedo, p.xz) * w.y
		+ texture(rock_albedo, p.xy) * w.z;
	vec3 grit = texture(granite_albedo, (p.xy + p.z * vec2(.33, .72)) * 2.4).rgb;
	vec3 rock = mix(face.rgb, grit, .22);
	rock = OUTPUT_IS_SRGB ? rock : sqrt(rock);
	vec3 pigment = sqrt(COLOR.rgb);
	float quartz = smoothstep(.49, .84, pigment.g);
	float cracks = smoothstep(.23, .60, face.a);
	vec3 tint = mix(vec3(1.09, 1.01, .93), pigment * 2.1, .56 + .35 * quartz);
	vec3 colour = rock * tint * mix(.56, 1.17, cracks) * (.37 + .63 * UV2.y);
	float relief = face.a + .12 * grit.g;
	vec3 du = dFdx(VERTEX), dv = dFdy(VERTEX);
	vec3 u = cross(dv, NORMAL), v = cross(NORMAL, du);
	float area = dot(du, u);
	vec3 slope = (dFdx(relief) * u + dFdy(relief) * v) * sign(area) / max(abs(area), .000001);
	NORMAL = normalize(NORMAL - slope * .084);
	ALBEDO = OUTPUT_IS_SRGB ? colour : colour * colour;
	ROUGHNESS = .89 - quartz * cracks * .43;
	SPECULAR = .19 + quartz * .20;
}
