shader_type spatial;
// The crossing projections cast one ground shadow, not shadows on each other.
render_mode cull_disabled, specular_disabled, shadows_disabled;

uniform sampler2D foliage : source_color, filter_linear_mipmap_anisotropic;

void vertex() {
	// Light the crown as one volume, not as intersecting side and top views.
	NORMAL = normalize(vec3(VERTEX.x, max(.48, VERTEX.y - .8), VERTEX.z));
}

void fragment() {
	vec4 leaf = texture(foliage, UV, -1.2);
	ALBEDO = leaf.rgb * vec3(.52, .59, .62);
	NORMAL = normalize((FRONT_FACING ? NORMAL : -NORMAL) + (VIEW_MATRIX * vec4(0., .53, 0., 0.)).xyz);
	BACKLIGHT = ALBEDO * .32;
	ROUGHNESS = .94;
	ALPHA = leaf.a;
	// Keep the gaps between branches near the handoff and the silhouette in flight.
	ALPHA_SCISSOR_THRESHOLD = mix(.76, .4, smoothstep(30., 165., length(VERTEX)));
}
