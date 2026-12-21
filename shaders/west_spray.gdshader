shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled;

uniform sampler2D mist : filter_linear_mipmap, repeat_enable;
varying vec2 phase;
varying float opacity;

void vertex() {
	vec4 seed = INSTANCE_CUSTOM;
	float t = fract(seed.x+TIME*(.47+.58*seed.y));
	vec3 center = MODEL_MATRIX[3].xyz;
	center += vec3((seed.z-.5)*1.8, (1.4+seed.w*2.1)*(1.5-t), 1.+seed.z*2.)*t;
	MODELVIEW_MATRIX = mat4(vec4(1.,0.,0.,0.), vec4(0.,1.,0.,0.), vec4(0.,0.,1.,0.),
		VIEW_MATRIX*vec4(center,1.));
	VERTEX.xy *= (.81+t*2.7)*vec2(1.4,.98);
	phase = seed.zx-vec2(t*.07,t*.16);
	opacity = (1.-smoothstep(.04,.99,t)) * smoothstep(0.,.08,t)
		* (1.-smoothstep(90.,175.,distance(center,CAMERA_POSITION_WORLD)));
}

void fragment() {
	vec2 d = UV*2.-1.;
	float air = texture(mist,UV*.35+phase).r;
	float wisps = texture(mist,UV*.81-phase).r;
	float cloud = smoothstep(.24,.86,air*.58+wisps*.42);
	NORMAL = mat3(VIEW_MATRIX)*normalize(vec3(0.,1.,.37));
	ROUGHNESS = 1.;
	ALBEDO = vec3(.82,.91,.9);
	ALPHA = opacity * (1.-smoothstep(.03,.97,dot(d,d))) * (.15+.63*cloud);
}
