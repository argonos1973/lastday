shader_type spatial;
render_mode cull_disabled, specular_disabled;

uniform sampler2D face : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 tint : source_color = vec4(1.);
uniform vec4 mapping = vec4(1.,1.,0.,0.);
uniform bool painted = false;

// Project the original (not yet falling) mesh into the same fracture frame
// for the roof, the trim and the walls, even across separate GLB nodes.
instance uniform vec4 along;
instance uniform vec4 across;
instance uniform vec4 level;
instance uniform float section;
instance uniform float grade;
varying vec3 cut;
varying float above;

void vertex() {
	vec4 p = vec4(VERTEX,1.);
	cut = vec3(dot(along,p),dot(across,p),dot(level,p));
	above = (MODEL_MATRIX*p).y - grade;
	UV = UV*mapping.xy + mapping.zw;
}

float fault(float a) {
	return abs(fract(a*.36)-.5) + .39*abs(fract(a*1.61)-.5) - .35;
}

void fragment() {
	float joint = cut.x + .19*cut.y + fault(cut.z+cut.y*.27)*1.42;
	float floor_line = cut.z + .51*fault(cut.y+cut.x*.49);
	float part = step(joint,0.) + 2.*step(0.,floor_line);
	if (above < .035 || abs(part-section) > .1) {
		discard;
	}
	vec4 tile = texture(face,UV);
	if (tile.a < .38) {
		discard;
	}
	float edge = smoothstep(0.,.56,min(abs(joint),abs(floor_line)));
	ALBEDO = tile.rgb*tint.rgb*(painted ? COLOR.rgb : vec3(1.))*
		mix(.28,1.,edge)*(FRONT_FACING ? 1. : .42);
	ROUGHNESS = .92;
}
