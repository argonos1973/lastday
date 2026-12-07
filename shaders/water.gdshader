shader_type spatial;
// Do not write the water plane into the depth buffer: fish and the riverbed
// must remain visible through the transparent surface.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
#include "boat_water_mask.gdshaderinc"

uniform sampler2D water_noise_1 : repeat_enable, filter_linear_mipmap;
uniform sampler2D water_noise_2 : repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_texture : repeat_enable, filter_linear_mipmap;
// Still-water look (lake, sea). Legacy river materials (use_river_flow) also
// mirror their values here.
uniform vec3 water_color : source_color = vec3(.055,.105,.085);
uniform vec3 night_water_color : source_color = vec3(.009,.018,.025);
uniform float night_amount = 0.0;
uniform float normal_scale = .22;
uniform float roughness_scale = .18;
uniform float beers_law = .8;
uniform bool use_vertex_waves = true;
uniform float wave_height = .025;
// Legacy: every mesh of this material is a river segment whose local +X axis
// points downstream. Otherwise only generated channel meshes (vertex alpha 0,
// downstream direction in RG, metres along/across in UV.x/UV2.x) flow.
uniform bool use_river_flow = true;
uniform vec4 lake_cutout = vec4(0.0); // XZ centre and radii; enabled for connected river reaches.
uniform float flow_speed = .35;
uniform float flow_direction_multiplier = -1.0;
uniform bool use_foam = true;
uniform vec3 foam_color : source_color = vec3(.55,.57,.50);
uniform float mirror_strength = .35;
uniform vec3 mirror_color : source_color = vec3(.62,.78,.97);
uniform float mirror_fresnel_power = 5.0;
// Sea only: clear tinted shallows over the beach shelf (0 keeps lake/river).
uniform float shallow_strength = 0.0;
// XZ position and half-span of the river/sea mesh seam (zero disables it).
uniform vec3 river_mouth_seam = vec3(0.0);
uniform vec4 sea_wave_a;
uniform vec4 sea_wave_b;
uniform float sea_seconds = 0.0;
uniform float sea_state = 0.0;
uniform vec2 sea_wind = vec2(1.0, 0.0);
uniform vec3 shallow_color : source_color = vec3(.14,.46,.44);
// Running-water look, used by river meshes.
uniform vec3 river_water_color : source_color = vec3(.042,.088,.078);
uniform float river_normal_scale = .48;
uniform float river_roughness_scale = .14;
uniform float river_wave_height = .045;
uniform float river_flow_speed = .48;
uniform float river_mirror_strength = .35;
// Estuary shared by the channel and the sea: x = seam X, y = channel centre Z,
// z = water half-width at the seam (0 disables), w = channel depth.
uniform vec4 estuary = vec4(0.0);
// x = metres upstream where the current fades into the sea surface,
// y = plume reach offshore, z = river tint left at the seam.
uniform vec3 estuary_shape = vec3(34.0, 48.0, .5);
varying vec3 world_pos;
varying flat vec2 model_direction;
varying vec2 channel_direction;
varying float channel_mesh;
varying vec2 channel_lateral;

// Same phase and height gradient as SeaSwell.pose on the rendered hull.
vec2 sea_phase(vec2 p) {
    return vec2(dot(p,sea_wave_a.xy)+sea_seconds*sea_wave_a.z,
                dot(p,sea_wave_b.xy)+sea_seconds*sea_wave_b.z);
}

// 1 upstream, 0 where the channel reaches the sea seam.
float estuary_current(vec2 p) {
    if (estuary.z <= 0.0 || abs(p.y-estuary.y) > estuary.z+40.0) { return 1.0; }
    return 1.0-smoothstep(estuary.x-estuary_shape.x, estuary.x-1.5, p.x);
}

// River colour weight shared by both meshes: identical at the seam, then a
// fading plume that spreads offshore.
float estuary_tint(vec2 p, bool channel) {
    if (estuary.z <= 0.0) { return channel ? 1.0 : 0.0; }
    float side = abs(p.y-estuary.y);
    float offshore = max(p.x-estuary.x, 0.0);
    float spread = estuary.z+offshore*.9;
    float plume = estuary_shape.z*(1.0-smoothstep(spread*.55, spread, side))
        *(1.0-smoothstep(0.0, estuary_shape.y, offshore));
    if (!channel) { return plume; }
    return mix(plume, 1.0, 1.0-smoothstep(estuary.x-estuary_shape.x, estuary.x, p.x));
}

void vertex() {
    model_direction = normalize(MODEL_MATRIX[0].xz + vec2(.000001, 0.0));
    channel_mesh = use_river_flow ? 1.0 : 1.0-step(.5, COLOR.a);
    channel_direction = COLOR.rg*2.0-1.0;
    channel_lateral = vec2(UV.x, UV2.x);
    world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
    if (use_vertex_waves) {
        // Low-frequency noise avoids the long parallel ridges of sine waves.
        float wave = textureLod(foam_texture,world_pos.xz*.043+vec2(TIME*.018,-TIME*.013),0.0).r-.5;
        float swell = textureLod(foam_texture,world_pos.xz*.019+vec2(-TIME*.011,TIME*.015),0.0).r-.5;
        float wave_weight = 1.0;
        if (river_mouth_seam.z > 0.0) {
            // The sea and channel have different vertex spacing. Pin both
            // edge rows to mean level so the displaced surfaces stay joined.
            vec2 d = abs(world_pos.xz - river_mouth_seam.xy);
            wave_weight = smoothstep(.05, 4.0, max(d.x, d.y - river_mouth_seam.z));
        }
        float flowing = channel_mesh*estuary_current(world_pos.xz);
        VERTEX.y += (wave*.65 + swell*.35) * mix(wave_height, use_river_flow ? wave_height : river_wave_height, flowing) * wave_weight;
        if (shallow_strength > 0.0 && channel_mesh < .5) {
            vec2 phase = sea_phase(world_pos.xz);
            float deep = smoothstep(.02,.85,1.0-length(UV-vec2(.5))*2.0);
            // The coarse horizon skirt shares these edges, not the grid's subdivisions.
            vec2 edge = min(world_pos.xz-vec2(500.,-500.),vec2(1050.,900.)-world_pos.xz);
            VERTEX.y += deep*smoothstep(0.,24.,min(edge.x,edge.y))*dot(sin(phase),vec2(sea_wave_a.w,sea_wave_b.w))*wave_weight;
        }
    }
    world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}

void fragment() {
    if (lake_cutout.z > 0.0 && length((world_pos.xz-lake_cutout.xy)/lake_cutout.zw) < .999) { discard; }
    if (inside_boat(world_pos)) { discard; }
    vec2 p = world_pos.xz;
    bool channel = channel_mesh > .5;
    bool generated = channel && !use_river_flow;
    // How much of the surface still reads as running water.
    float riv = channel ? estuary_current(p) : 0.0;
    float tint_mix = estuary_tint(p, channel);
    // Depth approximation from mesh UVs: the river crosses the channel on
    // UV.y 0..1 and still water runs from center (.5,.5) to the rim, so the
    // shoreline needs no depth texture (unavailable in Compatibility).
    float edge_dist = channel
        ? min(UV.y, 1.0-UV.y)*2.0
        : 1.0 - clamp(length(UV-vec2(.5))*2.0, 0.0, 1.0);
    if (estuary.z > 0.0) {
        // Both meshes read the same analytic cross section along the seam.
        float side = abs(p.y-estuary.y);
        float seam_depth = estuary.w*(1.0-smoothstep(estuary.z*.5, estuary.z, side))/2.6;
        float band = (1.0-smoothstep(1.5, 5.0, abs(p.x-estuary.x)))*(1.0-smoothstep(estuary.z+2.0, estuary.z+6.0, side));
        edge_dist = mix(edge_dist, clamp(seam_depth, 0.0, 1.0), band);
    }
    float distant = smoothstep(12.0,90.0,length(VERTEX));
    vec3 broad = texture(water_noise_1,p*.17+vec2(-TIME*.027,TIME*.035)).rgb*2.0-1.0;
    vec3 n3 = texture(water_noise_1,p*1.35+vec2(TIME*.052,-TIME*.041)).rgb*2.0-1.0;
    float fs = use_river_flow ? flow_speed : river_flow_speed;
    // ---- Running water: samples stretched along the current so ripples read
    // as elongated flow streaks instead of isotropic boiling noise.
    vec2 river_slopes = vec2(0.0);
    float river_patch = 0.0;
    float river_broken = 0.0;
    float river_flecks = 0.0;
    if (riv > .001) {
        vec2 fdir = normalize((generated ? channel_direction : model_direction) + vec2(1e-4));
        vec2 fperp = vec2(-fdir.y, fdir.x);
        // Generated reaches carry continuous metres along/across the bed, so
        // bends and joints do not restart the pattern.
        vec2 fp = generated ? channel_lateral : vec2(dot(p,fdir), dot(p,fperp));
        float run = fs*flow_direction_multiplier*TIME;
        vec3 n1 = texture(water_noise_1,vec2(fp.x*.21, fp.y*.60) - vec2(run*.46,0.0)).rgb*2.0-1.0;
        vec3 n2 = texture(water_noise_2,vec2(fp.x*.33, fp.y*.95) - vec2(run*.29,0.0)+vec2(.37,.19)).rgb*2.0-1.0;
        vec3 micro = texture(water_noise_2,p*2.15+vec2(run*.21,-TIME*.035)).rgb*2.0-1.0;
        vec2 primary = fdir * (n1.x + n2.x*.65) + fperp * (n1.y + n2.y*.65);
        river_slopes = (primary+n3.xy*.35+micro.xy*.20)*(1.0-distant*.72)+broad.xy*.34;
        vec2 lane = vec2(fp.x*.16, fp.y*.55) - vec2(run*.48,0.0);
        river_patch = texture(foam_texture,lane).r;
        river_broken = texture(foam_texture,(fp-vec2(run*.48*.73,0.0))*1.37+vec2(.21,.61)).r;
        river_flecks = smoothstep(.62,.82,texture(foam_texture,vec2(fp.x*.9-run*.12, fp.y*.9)).r);
    }
    // ---- Still water: isotropic ripples drifting with a light breeze.
    vec2 still_slopes = vec2(0.0);
    float still_patch = 0.0;
    float still_broken = 0.0;
    float still_flecks = 0.0;
    float still_tone = 0.0;
    if (riv < .999) {
        mat2 turn = mat2(vec2(.6,.8),vec2(-.8,.6));
        vec2 breeze = vec2(.14,.09)*TIME;
        vec3 n1 = texture(water_noise_1,p*.48 - breeze*.46).rgb*2.0-1.0;
        vec3 n2 = texture(water_noise_2,turn*(p*.79) - breeze*.29+vec2(.37,.19)).rgb*2.0-1.0;
        vec3 micro = texture(water_noise_2,p*2.15+vec2(TIME*.075,-TIME*.052)).rgb*2.0-1.0;
        vec2 primary = n1.xy + transpose(turn)*n2.xy*.65;
        still_slopes = (primary+n3.xy*.35+micro.xy*.28)*(1.0-distant*.30)+broad.xy*.50;
        vec2 drift = vec2(TIME*.11,TIME*.07);
        still_patch = texture(foam_texture,(p-drift)*.42).r;
        still_broken = texture(foam_texture,(p-drift*.73)*1.37+vec2(.21,.61)).r;
        still_flecks = smoothstep(.64,.84,texture(foam_texture,p*1.1-breeze*.15).r);
        still_tone = n1.x;
    }
    vec2 slopes = mix(still_slopes, river_slopes, riv);
    vec3 ripple = normalize(vec3(slopes,1.0));
    // Procedural river/lake meshes have no tangent arrays. World-space
    // normals keep the animated ripples visible on those meshes as well.
    float n_scale = mix(normal_scale, use_river_flow ? normal_scale : river_normal_scale, riv);
    vec3 world_normal = normalize(vec3(-ripple.x*n_scale,ripple.z,-ripple.y*n_scale));
    float sea_ridge = 0.0;
    float shallow = shallow_strength*(1.0-riv);
    float open_water = smoothstep(.02,.85,edge_dist);
    if (shallow > 0.0) {
        vec2 phase = sea_phase(p);
        vec2 slope = sea_wave_a.xy*sea_wave_a.w*cos(phase.x)
                   + sea_wave_b.xy*sea_wave_b.w*cos(phase.y);
        float resolved = 1.0-smoothstep(85.,340.,length(VERTEX));
        vec2 wind_dir = normalize(sea_wind+vec2(.0001));
        vec2 cross_wind = vec2(-wind_dir.y,wind_dir.x);
        vec2 chop_uv = vec2(dot(p,wind_dir)*.36-sea_seconds*.7,dot(p,cross_wind)*.82);
        vec2 chop = texture(water_noise_2,chop_uv).xy*2.0-1.0;
        slope += (wind_dir*chop.x+cross_wind*chop.y*.35)*sea_state*.16;
        float sea_w = resolved*open_water*(1.0-riv);
        world_normal = normalize(world_normal-sea_w*vec3(slope.x,0.,slope.y));
        sea_ridge = sea_w*smoothstep(mix(.82,.42,sea_state),.96,
            sin(phase.x)*.70+sin(phase.y)*.30)*smoothstep(.08,.8,sea_state);
    }
    NORMAL = normalize((VIEW_MATRIX*vec4(world_normal,0.0)).xyz);
    // Ripple normals can face away at grazing angles. Flipping those normals
    // turns lit water black; choose the surface side from the camera height.
    if (INV_VIEW_MATRIX[3].y < world_pos.y) { NORMAL = -NORMAL; }
    float absorption = 1.0-exp(-edge_dist*beers_law*4.5);
    float fresnel = pow(1.0-clamp(dot(normalize(NORMAL),normalize(VIEW)),0.0,1.0),mirror_fresnel_power);
    vec3 river_col = use_river_flow ? water_color : river_water_color;
    vec3 tint = mix(mix(water_color, river_col, tint_mix),night_water_color,night_amount);
    vec3 shallow_tint = tint * vec3(1.45, 1.55, 1.25);
    vec3 still_body = mix(shallow_tint, tint, absorption) * (1.0 + (still_tone + broad.y) * .05);
    vec3 body_tint = mix(still_body, tint, riv);
    // Reflection probes and the sky supply the actual reflected light. Keep
    // the colour fallback subtle so it does not paint a blue glow on the water.
    float mirror = mix(mirror_strength, use_river_flow ? mirror_strength : river_mirror_strength, riv);
    ALBEDO = mix(body_tint, mirror_color, fresnel * mirror * .12);
    // Sparse advected highlights make the current readable even in diffuse
    // lighting, where moving reflection normals alone are nearly invisible.
    float patch = mix(still_patch, river_patch, riv);
    float broken = mix(still_broken, river_broken, riv);
    float crests = smoothstep(.60,.82,patch)*smoothstep(.56,.78,broken);
    ALBEDO = mix(ALBEDO,foam_color,crests*mix(.07,.15,riv));
    ALBEDO = mix(ALBEDO,foam_color,sea_ridge*smoothstep(.36,.67,patch)*(.32+.36*broken));
    // Distant tiny ripples blend together instead of producing glittering aliasing.
    // Filter unresolved wave normals into roughness: sun highlights broaden
    // at distance rather than flickering as isolated white pixels.
    vec3 dx_normal = dFdx(world_normal);
    vec3 dy_normal = dFdy(world_normal);
    float normal_variance = min(.12, (dot(dx_normal,dx_normal)+dot(dy_normal,dy_normal))*.5);
    float r_scale = mix(roughness_scale, use_river_flow ? roughness_scale : river_roughness_scale, riv);
    float base_roughness = r_scale + distant*mix(.06,.10,riv);
    ROUGHNESS = clamp(sqrt(base_roughness*base_roughness+normal_variance), .08, .5);
    METALLIC = 0.0;
    // Water IOR ~1.33: dielectric normal-incidence reflectance is about 2%.
    SPECULAR = .25;
    float alpha = clamp(.12+absorption*mix(.74,.57,riv),.12,.88);
    if (shallow > 0.0) {
        // Over the beach shelf the water stays clear enough to show the
        // sand, takes a green-blue cast and thins out to nothing at the
        // waterline instead of ending in an opaque mirror edge.
        float thin = pow(1.0-absorption, 1.6) * shallow;
        ALBEDO = mix(ALBEDO, shallow_color, thin*.85);
        float shelf = mix(alpha, .98, fresnel*(1.0-thin*.6)) * smoothstep(0.0,.045,edge_dist);
        ALPHA = mix(mix(alpha, .98, fresnel), shelf, shallow/max(shallow_strength, .0001));
    } else {
        ALPHA = mix(alpha, .98, fresnel);
    }
    // Contact foam along running banks; a sparse lap on still shores.
    float foam_on = mix(use_foam ? 1.0 : 0.0, 1.0, riv*(use_river_flow ? 0.0 : 1.0));
    float contact = (1.0-smoothstep(.02,.16,edge_dist))*smoothstep(.001,.03,edge_dist);
    float foam = contact*mix(still_flecks, river_flecks, riv)*.35;
    float shore_lap = (1.0-smoothstep(.01,.09,edge_dist))*smoothstep(.001,.02,edge_dist);
    float lap = shore_lap*still_flecks*.22;
    ALBEDO = mix(ALBEDO,foam_color,mix(lap,foam,foam_on));
    ROUGHNESS = mix(ROUGHNESS,mix(.65,.75,foam_on),mix(lap,foam,foam_on));
}
