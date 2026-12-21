shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D concrete : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D timber : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D stain : filter_linear_mipmap, repeat_enable;
uniform vec4 pools;
varying vec3 point;
varying vec3 axis;

void vertex() {
	point = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	axis = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 w = abs(axis);
	vec2 p = w.y > max(w.x,w.z) ? point.xz : (w.z>w.x ? point.xy : point.zy);
	float substrate = round(UV.x*8.);
	float q = texture(stain,p*.26).r;
	float runoff = texture(stain,p*vec2(.21,.021)).r;
	float brightness = .82+.22*q+.14*runoff;
	float water = point.x < pools.x ? pools.z : (point.x < pools.y ? pools.w : -40.);
	float wet = 1.-smoothstep(.09,1.52,point.y-water-1.4*(runoff-.5));
	float paint = texture(concrete,p*.31).g;
	vec3 colour = COLOR.rgb;
	float rough = .87;
	if (substrate < .5) {
		// Board-formed concrete. Joints follow each lift up the spillway.
		vec2 joint = abs(fract(p/vec2(4.,2.))-.5)*vec2(4.,2.);
		float seam = 1.-smoothstep(.008,.034+length(fwidth(p)),min(joint.x,joint.y));
		brightness *= (.61+paint*.96)*(1.-seam*.27);
		brightness *= mix(.62,1.,smoothstep(.04,.45,runoff+q*.23));
	} else if (substrate < 1.5) {
		vec2 grid = p/vec2(.58,.29);
		grid.x += .5*floor(grid.y);
		vec2 seam = abs(fract(grid)-.5);
		float mortar = smoothstep(.449,.5,max(seam.x,seam.y))*(1.-smoothstep(16.,55.,length(VERTEX)));
		brightness *= .69+paint*.86-mortar*.18;
	} else if (substrate < 2.5) {
		brightness *= .64+texture(timber,p*vec2(.39,.64)).r*1.33;
	} else if (substrate < 3.5) {
		vec3 oxide = texture(rust,p*.43).rgb;
		colour = mix(colour,oxide*vec3(.93,.74,.61),smoothstep(.49,.91,runoff+q*.21)*.8);
		rough = .48+q*.3;
		METALLIC = .32;
	} else if (substrate < 4.5) {
		float near = 1.-smoothstep(32.,99.,length(VERTEX));
		float roll = sin(p.y*28.)*.095+sin(p.x*15.)*.055;
		brightness *= .80+paint*.54+roll*near;
	} else {
		brightness = 1.;
	}
	colour *= brightness * mix(vec3(1.),vec3(.38,.47,.38),wet);
	ALBEDO = OUTPUT_IS_SRGB ? sqrt(max(vec3(0.),colour)) : colour;
	ROUGHNESS = mix(rough,.42,wet);
}
