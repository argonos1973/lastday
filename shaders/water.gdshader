shader_type spatial;
// Do not write the water plane into the depth buffer: fish and the riverbed
// must remain visible through the transparent surface.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
#include "boat_water_mask.gdshaderinc"

uniform sampler2D water_noise_1 : repeat_enable, filter_linear_mipmap;
uniform sampler2D water_noise_2 : repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_texture : repeat_enable, filter_linear_mipmap;
uniform vec3 water_color : source_color = vec3(.055,.105,.085);
uniform vec3 night_water_color : source_color = vec3(.009,.018,.025);
uniform float night_amount = 0.0;
uniform float normal_scale = .22;
uniform float roughness_scale = .18;
uniform float beers_law = .8;
uniform bool use_vertex_waves = true;
uniform float wave_height = .025;
uniform bool use_river_flow = true;
// All reaches share one material. Their local +X axis always points downstream.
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
varying vec3 world_pos;
varying flat vec2 current_direction;

// Same phase and height gradient as SeaSwell.pose on the rendered hull.
vec2 sea_phase(vec2 p) {
    return vec2(dot(p,sea_wave_a.xy)+sea_seconds*sea_wave_a.z,
                dot(p,sea_wave_b.xy)+sea_seconds*sea_wave_b.z);
}

void vertex() {
    current_direction = normalize(MODEL_MATRIX[0].xz + vec2(.000001, 0.0));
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
        VERTEX.y += (wave*.65 + swell*.35) * wave_height * wave_weight;
        if (shallow_strength > 0.0) {
            vec2 phase = sea_phase(world_pos.xz);
            float deep = smoothstep(.02,.85,1.0-length(UV-vec2(.5))*2.0);
            // The coarse horizon skirt shares these edges, not the grid's subdivisions.
            vec2 edge = min(world_pos.xz-vec2(500.,-500.),vec2(1050.,900.)-world_pos.xz);
            VERTEX.y += deep*smoothstep(0.,24.,min(edge.x,edge.y))*dot(sin(phase),vec2(sea_wave_a.w,sea_wave_b.w));
        }
    }
    world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}

void fragment() {
    if (lake_cutout.z > 0.0 && length((world_pos.xz-lake_cutout.xy)/lake_cutout.zw) < .999) { discard; }
    if (inside_boat(world_pos)) { discard; }
    vec2 flow = current_direction * flow_speed * flow_direction_multiplier;
    if (!use_river_flow) { flow = vec2(.14,.09); }
    vec2 p = world_pos.xz;
    // River samples are stretched along the current so ripples read as
    // elongated flow streaks instead of isotropic boiling noise.
    vec2 fdir = normalize(current_direction + vec2(1e-4));
    vec2 fperp = vec2(-fdir.y, fdir.x);
    vec2 fp = vec2(dot(p,fdir), dot(p,fperp));
    vec2 adv = use_river_flow ? vec2(flow_speed*flow_direction_multiplier*TIME, 0.0) : flow*TIME;
    vec2 n1p = use_river_flow ? vec2(fp.x*.21, fp.y*.60) : p*.48;
    vec3 n1 = texture(water_noise_1,n1p - adv*.46).rgb*2.0-1.0;
    mat2 turn = mat2(vec2(.6,.8),vec2(-.8,.6));
    vec2 n2p = use_river_flow ? vec2(fp.x*.33, fp.y*.95) : turn*(p*.79);
    vec3 n2 = texture(water_noise_2,n2p - adv*.29+vec2(.37,.19)).rgb*2.0-1.0;
    vec3 n3 = texture(water_noise_1,p*1.35+vec2(TIME*.052,-TIME*.041)).rgb*2.0-1.0;
    vec3 broad = texture(water_noise_1,p*.17+vec2(-TIME*.027,TIME*.035)).rgb*2.0-1.0;
    // Small cross-current ripples give the lake visible motion without making
    // the whole surface look like parallel sine-wave stripes.
    vec2 micro_flow = use_river_flow
        ? vec2(flow_speed*flow_direction_multiplier*TIME*.21,-TIME*.035)
        : vec2(TIME*.075,-TIME*.052);
    vec3 micro = texture(water_noise_2,p*2.15+micro_flow).rgb*2.0-1.0;
    float distant = smoothstep(12.0,90.0,length(VERTEX));
    float fade = use_river_flow ? .72 : .30;
    vec2 primary_slopes = use_river_flow
        ? fdir * (n1.x + n2.x*.65) + fperp * (n1.y + n2.y*.65)
        : n1.xy + transpose(turn)*n2.xy*.65;
    vec2 slopes = (primary_slopes+n3.xy*.35+micro.xy*(use_river_flow ? .20 : .28))*(1.0-distant*fade)+broad.xy*(use_river_flow ? .34 : .50);
    vec3 ripple = normalize(vec3(slopes,1.0));
    // Procedural river/lake meshes have no tangent arrays. World-space
    // normals keep the animated ripples visible on those meshes as well.
    vec3 world_normal = normalize(vec3(-ripple.x*normal_scale,ripple.z,-ripple.y*normal_scale));
    float sea_ridge = 0.0;
    if (shallow_strength > 0.0) {
        vec2 phase = sea_phase(p);
        vec2 slope = sea_wave_a.xy*sea_wave_a.w*cos(phase.x)
                   + sea_wave_b.xy*sea_wave_b.w*cos(phase.y);
        float resolved = 1.0-smoothstep(85.,340.,length(VERTEX));
        float open_water = smoothstep(.02,.85,1.0-length(UV-vec2(.5))*2.0);
        vec2 wind_dir = normalize(sea_wind+vec2(.0001));
        vec2 cross_wind = vec2(-wind_dir.y,wind_dir.x);
        vec2 chop_uv = vec2(dot(p,wind_dir)*.36-sea_seconds*.7,dot(p,cross_wind)*.82);
        vec2 chop = texture(water_noise_2,chop_uv).xy*2.0-1.0;
        slope += (wind_dir*chop.x+cross_wind*chop.y*.35)*sea_state*.16;
        world_normal = normalize(world_normal-resolved*open_water*vec3(slope.x,0.,slope.y));
        sea_ridge = resolved*open_water*smoothstep(mix(.82,.42,sea_state),.96,
            sin(phase.x)*.70+sin(phase.y)*.30)*smoothstep(.08,.8,sea_state);
    }
    NORMAL = normalize((VIEW_MATRIX*vec4(world_normal,0.0)).xyz);
    // Ripple normals can face away at grazing angles. Flipping those normals
    // turns lit water black; choose the surface side from the camera height.
    if (INV_VIEW_MATRIX[3].y < world_pos.y) { NORMAL = -NORMAL; }
    // Depth approximation from mesh UVs: the river crosses the channel on
    // UV.y 0..1 and the lake runs from center (.5,.5) to the rim, so the
    // shoreline needs no depth texture (unavailable in Compatibility).
    float edge_dist = use_river_flow
        ? min(UV.y, 1.0-UV.y)*2.0
        : 1.0 - clamp(length(UV-vec2(.5))*2.0, 0.0, 1.0);
    float absorption = 1.0-exp(-edge_dist*beers_law*4.5);
    float fresnel = pow(1.0-clamp(dot(normalize(NORMAL),normalize(VIEW)),0.0,1.0),mirror_fresnel_power);
    vec3 tint = mix(water_color,night_water_color,night_amount);
    vec3 shallow_tint = tint * vec3(1.45, 1.55, 1.25);
    vec3 body_tint = use_river_flow ? tint : mix(shallow_tint, tint, absorption) * (1.0 + (n1.x + broad.y) * .05);
    // Reflection probes and the sky supply the actual reflected light. Keep
    // the colour fallback subtle so it does not paint a blue glow on the water.
    ALBEDO = mix(body_tint, mirror_color, fresnel * mirror_strength * .12);
    // Sparse advected highlights make the current readable even in diffuse
    // lighting, where moving reflection normals alone are nearly invisible.
    vec2 drift = use_river_flow ? current_direction*flow_direction_multiplier*TIME*.48 : vec2(TIME*.11,TIME*.07);
    // Stretched along the current so the highlights become flow lanes.
    vec2 dp = use_river_flow ? vec2(fp.x*.16, fp.y*.55) - vec2(flow_speed*flow_direction_multiplier*TIME*.48,0.0) : (p-drift)*.42;
    float patch = texture(foam_texture,dp).r;
    float broken = texture(foam_texture,(p-drift*.73)*1.37+vec2(.21,.61)).r;
    float crests = smoothstep(.60,.82,patch)*smoothstep(.56,.78,broken);
    ALBEDO = mix(ALBEDO,foam_color,crests*(use_river_flow ? .15 : .07));
    ALBEDO = mix(ALBEDO,foam_color,sea_ridge*smoothstep(.36,.67,patch)*(.32+.36*broken));
    // Distant tiny ripples blend together instead of producing glittering aliasing.
    // Filter unresolved wave normals into roughness: sun highlights broaden
    // at distance rather than flickering as isolated white pixels.
    vec3 dx_normal = dFdx(world_normal);
    vec3 dy_normal = dFdy(world_normal);
    float normal_variance = min(.12, (dot(dx_normal,dx_normal)+dot(dy_normal,dy_normal))*.5);
    float base_roughness = roughness_scale + distant*(use_river_flow ? .10 : .06);
    ROUGHNESS = clamp(sqrt(base_roughness*base_roughness+normal_variance), .08, .5);
    METALLIC = 0.0;
    // Water IOR ~1.33: dielectric normal-incidence reflectance is about 2%.
    SPECULAR = .25;
    ALPHA = clamp(.12+absorption*(use_river_flow ? .57 : .74),.12,.88);
    if (shallow_strength > 0.0) {
        // Over the beach shelf the water stays clear enough to show the
        // sand, takes a green-blue cast and thins out to nothing at the
        // waterline instead of ending in an opaque mirror edge.
        float thin = pow(1.0-absorption, 1.6) * shallow_strength;
        ALBEDO = mix(ALBEDO, shallow_color, thin*.85);
        ALPHA = mix(ALPHA, .98, fresnel*(1.0-thin*.6)) * smoothstep(0.0,.045,edge_dist);
    } else {
        ALPHA = mix(ALPHA, .98, fresnel);
    }
    if (use_foam) {
        float contact = (1.0-smoothstep(.02,.16,edge_dist))*smoothstep(.001,.03,edge_dist);
        float flecks = smoothstep(.62,.82,texture(foam_texture,p*.9-flow*TIME*.12).r);
        float foam = contact*flecks*.35;
        ALBEDO = mix(ALBEDO,foam_color,foam);
        ROUGHNESS = mix(ROUGHNESS,.75,foam);
    } else {
        float shore_lap = (1.0-smoothstep(.01,.09,edge_dist))*smoothstep(.001,.02,edge_dist);
        float lap_flecks = smoothstep(.64,.84,texture(foam_texture,p*1.1-flow*TIME*.15).r);
        float lap = shore_lap*lap_flecks*.22;
        ALBEDO = mix(ALBEDO,foam_color,lap);
        ROUGHNESS = mix(ROUGHNESS,.65,lap);
    }
}
