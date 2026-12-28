// Match the launch's authored cross sections (coast_boatyard.hull). Cut only
// inside the planking; the surrounding water still reaches the outside hull.
uniform int boat_count = 0;
uniform vec4 boat_rows[30];
uniform float boat_kinds[10];

// Negative inside a dry volume. Just outside it, the overhanging hull
// screens part of the sky. Reuse the mask loop for this contact shading.
float hull_occlusion(vec3 world_point) {
	float shade = 0.0;
	vec4 p = vec4(world_point, 1.0);
	for (int i = 0; i < boat_count; i++) {
		vec3 local = vec3(dot(boat_rows[i*3], p), dot(boat_rows[i*3+1], p),
			dot(boat_rows[i*3+2], p));
		float kind = boat_kinds[i];
		if (kind > 3.5) {
			// Gelliswick: dry working deck, narrow entry at the bow and a
			// rounded transom. Never cut the water around the boarding ladders.
			if (abs(local.x) > 7.6 || abs(local.z) > 19.6 || local.y > 2.3 || local.y < -.8) { continue; }
			vec2 q = local.xz / vec2(7.6, 19.6);
			shade = max(shade, 1.0 - smoothstep(.42, 1.0, dot(q, q)));
			float width = 5.8 - .54 * max(0.0, local.z - 9.0) - .64 * max(0.0, -local.z - 14.0);
			if (local.z > -17.4 && local.z < 17.9 && abs(local.x) < width && local.y > .02) { return -1.0; }
			continue;
		}
		if (abs(local.x) > 2.65 || abs(local.z) > 7.95 || local.y > 1.65 || local.y < -.32) { continue; }
		vec2 radius = kind > 2.5 ? vec2(2.58, 7.92) : (kind > 1.5 ? vec2(1.62, 3.94) : vec2(1.34, 3.05));
		vec2 d = local.xz / radius;
		shade = max(shade, 1.0 - smoothstep(.33, 1.0, dot(d, d)));
		if (kind > 2.5) {
			// Actual Aurora well and cabin, in metres, including the tapered
			// bunks. The side decks must not cut holes in the surrounding sea.
			float cabin = 1.40 - .63 * smoothstep(2.8, 5.2, local.z);
			float sole = local.z < 1.01 ? .68 : .60;
			if (local.z > -5.8 && local.z < 5.15 && local.y > sole - .035 &&
					abs(local.x) < cabin) { return -1.0; }
			continue;
		}
		if (kind > 1.5) {
			// Dry cockpit above the sole. The benches and foredeck occlude
			// the lower water outside the footwell themselves.
			float cockpit_width = mix(.58,1.08,smoothstep(.68,.86,local.y));
			if (local.z > -3.38 && local.z < 1.1 && local.y > .37 &&
					local.y < 1.18 && abs(local.x) < cockpit_width) { return -1.0; }
			continue;
		}
		if (abs(local.x) > 1.1 || abs(local.z) > 2.8 || local.y < -.25 || local.y > .92) {
			continue;
		}
		float width;
		if (kind > .5) {
			float f = (2.34-local.z)/4.48;
			if (f < .012 || f > .988) { continue; }
			float sheer = .66+.23*pow(1.0-f,4.0)+.13*pow(f,4.0);
			float keel = -.215+.41*pow(1.0-f,4.0)+.19*pow(f,4.0);
			if (local.y < keel || local.y > sheer) { continue; }
			float t = clamp((local.y-keel)/(sheer-keel),0.0,1.0);
			width = (.024+.90*pow(sin(f*3.14159265*.76),.80))
				*(.028+.972*pow(sin(t*3.14159265*.47),.72))-.028;
		} else {
			float f = (local.z+2.48)/(4.72+.43*smoothstep(.18,.58,local.y));
			if (f < 0.0 || f > 1.0 || local.y > .72 || local.y < .02) { continue; }
			width = mix(.68,.87,smoothstep(0.0,.32,f)) * sqrt(1.0-smoothstep(.55,1.0,f));
			width *= mix(.72,1.0,smoothstep(.02,.6,local.y));
		}
		if (abs(local.x) < width) { return -1.0; }
	}
	return shade;
}

bool inside_boat(vec3 world_point) {
	return hull_occlusion(world_point) < 0.0;
}
