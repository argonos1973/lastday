shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D atlas : source_color, filter_linear, repeat_disable;
varying float visibility;

void vertex() {
	// The gunner's camera sits just beyond the barrel. Don't fill the sight.
	visibility = smoothstep(.21,.63,length(MODELVIEW_MATRIX[3].xyz));
}

void fragment() {
	vec4 flame = texture(atlas,UV);
	ALBEDO = flame.rgb * vec3(2.5,1.54,.84);
	ALPHA = visibility * flame.a * .84;
}
