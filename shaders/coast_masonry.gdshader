shader_type spatial;
render_mode diffuse_burley;

uniform sampler2D plaster : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D weathering : repeat_enable, filter_linear_mipmap;
varying vec3 local;

void vertex() {
	local = VERTEX;
	// Each band was authored as separate masonry courses. Smooth only the
	// curved faces, keeping the reveals, jambs and hut walls square.
	float r = length(VERTEX.xz);
	if (r > 2.85 && r < 3.45 && abs(NORMAL.y) < .02) {
		vec2 radial = VERTEX.xz / r;
		float facing = dot(NORMAL.xz, radial);
		if (abs(facing) > .96) {
			NORMAL = vec3(radial.x, 0.0, radial.y) * sign(facing);
		}
	}
}

void fragment() {
	// Both painted bands use identical object-space wear. Vertical streaks
	// collect under the projecting balcony and the keeper's eaves.
	vec2 surface = vec2(local.x + local.z * .73, local.y);
	float flakes = texture(weathering, surface * vec2(.24, .17)).r;
	float drip = texture(weathering, surface * vec2(.43, .021) + .29).r;
	float stain = smoothstep(.49,.76,drip*.72 + flakes*.28);
	float roof = local.x < -5.0 ? 2.82 : 21.60;
	float runoff = exp(-max(0.0, roof-local.y)*.65);
	float damp = 1.0-smoothstep(.15,1.58,local.y+.58*(flakes-.5));
	vec3 base = texture(plaster, UV).rgb;
	base *= mix(.88,1.06,flakes);
	base *= 1.0-stain*(.16+.42*runoff)-.11*runoff;
	base *= mix(vec3(1.0),vec3(.52,.56,.47),damp*(.56+.44*stain));
	ALBEDO = base;
	ROUGHNESS = .91;
	SPECULAR = .16;
}
