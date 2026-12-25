shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool distant = false;
// Only the original forest pack is Z-up and measured in metres.
uniform float pack_height = 0.0;
varying float needles;
varying vec3 tint;
varying float shelter;
varying vec2 tile;
varying float facing;

void vertex() {
	tile = step(vec2(.5), UV2);
	needles = distant ? 1.0 : max(tile.x, tile.y);
	vec2 root = MODEL_MATRIX[3].xz;
	float warmth = fract(sin(dot(root, vec2(.1271, .3117))) * 437.585);
	vec3 tree = pack_height > 0.0 ? vec3(VERTEX.x, VERTEX.z, -VERTEX.y) / pack_height : VERTEX;
	float tip = smoothstep(.16, .96, tree.y);
	vec3 foliage = mix(vec3(.72, .90, 1.01), vec3(.96, 1.01, .81), warmth);
	tint = mix(vec3(.97, .93, .90), foliage, needles);
	shelter = distant ? 1.0 : mix(.59, 1.09, clamp(length(VERTEX.xz) * 2.2 + tip * .67, 0., 1.));
	facing = 1.0;
	if (distant) {
		vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
		vec3 axis = normalize(mat3(MODEL_MATRIX) * NORMAL);
		facing = abs(dot(axis, normalize(CAMERA_POSITION_WORLD - world)));
	}
	vec3 canopy = normalize(vec3(tree.x, .14 + tip * .20, tree.z));
	if (pack_height > 0.) {
		canopy = vec3(canopy.x, -canopy.z, canopy.y);
	}
	// Keep a component perpendicular to the card. A tangent-only normal
	// produces black streaks and glints along its centre on mobile GPUs.
	NORMAL = distant ? normalize(canopy + NORMAL * .38) : normalize(mix(NORMAL, canopy, needles * .69));
	float gust = sin(TIME * 1.35 + dot(root, vec2(.13, .23))) + .26 * sin(TIME * 3.5 + VERTEX.z * 11.);
	VERTEX.x += .008 * gust * tip * tip;
}

void fragment() {
	// Bark UVs repeat within their own quadrant. Take gradients before the wrap.
	vec2 uv = distant ? UV : (tile + clamp(fract(UV), vec2(.006), vec2(.994))) * .5;
	vec2 dx = dFdx(UV) * (distant ? 1.0 : .5);
	vec2 dy = dFdy(UV) * (distant ? 1.0 : .5);
	vec4 tex = textureGrad(atlas, uv, dx, dy);
	vec3 pigment = tint * shelter;
	ALBEDO = tex.rgb * (OUTPUT_IS_SRGB ? pigment : pigment * pigment);
	ALPHA = tex.a * smoothstep(.34, .86, facing);
	ALPHA_SCISSOR_THRESHOLD = distant ? mix(.48, .22, smoothstep(38., 148., length(VERTEX)))
		: mix(.42, .28, smoothstep(7., 54., length(VERTEX)));
	NORMAL_MAP = distant ? vec3(.5, .5, 1.) : textureGrad(relief, uv, dx, dy).rgb;
	NORMAL_MAP_DEPTH = mix(.76, .32, needles);
	ROUGHNESS = .91;
	SPECULAR = .17;
	BACKLIGHT = ALBEDO * .28 * needles;
}
