shader_type spatial;
render_mode cull_disabled, depth_draw_never;
uniform sampler2D field : filter_linear_mipmap, repeat_enable;
uniform sampler2D cells : filter_linear_mipmap, repeat_enable;
uniform float age;
uniform float height;
uniform vec2 seed_offset;
varying float wall;
varying vec2 local;

void vertex() {
	// A hollow crown rises before the capillary fronts overtake it.
	float radius = .17 + age * (.99 - .18 * age);
	VERTEX.xz *= radius;
	local = VERTEX.xz;
	float d = length(local);
	float a = atan(local.y, local.x + .00001);
	float rim = .083 + .74 * age;
	float edge = sin(a * 5. + seed_offset.x) * .26 + sin(a * 13. - seed_offset.y) * .23;
	wall = (1. - smoothstep(.005,.051,abs(d - rim + edge * .035)));
	wall *= (1. - smoothstep(.02,.18,age)) * (.58 + edge) * step(.001,height);
	VERTEX.y += height * wall * .66;
	VERTEX.xz += local * wall * .64;
}

void fragment() {
	vec3 wind = texture(field, local * .52 + seed_offset + vec2(age * .13,0.)).rgb - .5;
	float r = length(local + wind.xy * (.052 + age * .136));
	float lead = .11 + age * (.99 - .18 * age);
	float x = lead - r;
	float front = 1. - smoothstep(.0,.033,abs(x));
	float echo = (1. - smoothstep(.0,.023,abs(x - .086))) * .68;
	echo += (1. - smoothstep(.0,.019,abs(x - .176))) * .36;
	float rings = (front + echo) * smoothstep(.04,.16,r) * (.66 + wind.z * 1.05);
	// A swimmer leaves two bow waves at the shoulders, not a string of
	// closed concentric circles along the centre of the body.
	if (height < .001) {
		rings *= smoothstep(.14,.76,abs(local.x)/max(.035,r)) * 1.48;
	}
	float air = 1. - smoothstep(.06,.45,texture(cells,local * 1.62 + seed_offset + wind.xy * .086).r);
	float churn = (1. - smoothstep(.02,.23 + age * .44,r)) * (1. - smoothstep(.07,.57,age));
	float spray = texture(field,local * 3.7 + wind.xy * .17 + seed_offset).a;
	float foam = max(wall * (.16 + air + spray), churn * (.16 + .78 * air + .38 * spray));
	float fade = (1. - smoothstep(.06,1.,age)) * (1. - smoothstep(.92,1.,length(UV * 2. - 1.)));
	vec2 slope = local / max(.035,r) * sin(x * 76.) * rings + wind.xy * foam;
	NORMAL = mat3(VIEW_MATRIX) * normalize(vec3(slope.x, 1., slope.y));
	ALBEDO = mix(vec3(.22,.41,.44),vec3(.89,.96,1.),min(1.,foam * 1.6 + rings * .54));
	BACKLIGHT = ALBEDO * .39;
	ROUGHNESS = .105 + .36 * foam;
	SPECULAR = .54;
	ALPHA = clamp(rings * .44 + foam * 1.12, 0., .88) * fade;
}
