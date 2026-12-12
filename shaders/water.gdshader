shader_type spatial;
// Do not write the water plane into the depth buffer: fish and the riverbed
// must remain visible through the transparent surface.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
#include "boat_water_mask.gdshaderinc"

uniform sampler2D water_noise_1 : repeat_enable, filter_linear_mipmap;
uniform sampler2D water_noise_2 : repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_texture : repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_detail_texture : repeat_enable, filter_linear_mipmap;
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform float refraction_strength = .018;
uniform float caustic_strength = .38;
// One optical response for the sea, lake and river. Only flow/wind change.
uniform vec3 water_color : source_color = vec3(.026,.075,.085);
uniform vec3 night_water_color : source_color = vec3(.009,.018,.025);
uniform float night_amount = 0.0;
uniform float normal_scale = .28;
uniform float roughness_scale = .16;
uniform float beers_law = 1.0;
uniform bool use_vertex_waves = true;
uniform float wave_height = .026;
// Legacy: every mesh of this material is a river segment whose local +X axis
// points downstream. Otherwise only generated channel meshes (vertex alpha 0,
// downstream direction in RG, metres along/across in UV.x/UV2.x) flow.
// Generated lake vertices have alpha .5; both encode depth/4 in COLOR.b.
uniform bool use_river_flow = true;
uniform vec4 lake_cutout = vec4(0.0); // XZ centre and radii; enabled for connected river reaches.
uniform float flow_speed = .35;
uniform float flow_direction_multiplier = -1.0;
uniform bool use_foam = true;
uniform vec3 foam_color : source_color = vec3(.55,.57,.50);
uniform float mirror_strength = .36;
uniform vec3 mirror_color : source_color = vec3(.62,.78,.97);
uniform float mirror_fresnel_power = 5.0;
// Clear shallows over the actual bed, including the lake's open connections.
uniform float shallow_strength = 1.0;
// XZ position and half-span of the river/sea mesh seam (zero disables it).
uniform vec3 river_mouth_seam = vec3(0.0);
uniform vec4 sea_wave_a;
uniform vec4 sea_wave_b;
uniform float sea_seconds = 0.0;
uniform float sea_state = 0.0;
uniform vec2 sea_wind = vec2(1.0, 0.0);
uniform vec3 shallow_color : source_color = vec3(.14,.46,.44);
// Running-water motion, using the same palette and reflective response.
uniform float river_normal_scale = .40;
uniform float river_flow_speed = .48;
// Estuary shared by the channel and the sea: x = seam X, y = channel centre Z,
// z = water half-width at the seam (0 disables), w = channel depth.
uniform vec4 estuary = vec4(0.0);
uniform float estuary_blend_length = 34.0;
varying vec3 world_pos;
varying flat vec2 model_direction;
varying vec2 channel_direction;
varying float channel_mesh;
varying vec2 channel_lateral;
varying float surface_depth;

// Same phase and height gradient as SeaSwell.pose on the rendered hull.
vec2 sea_phase(vec2 p) {
    return vec2(dot(p,sea_wave_a.xy)+sea_seconds*sea_wave_a.z,
                dot(p,sea_wave_b.xy)+sea_seconds*sea_wave_b.z);
}

// 1 upstream, 0 where the channel reaches the sea seam.
float estuary_current(vec2 p) {
    if (estuary.z <= 0.0 || abs(p.y-estuary.y) > estuary.z+40.0) { return 1.0; }
    return 1.0-smoothstep(estuary.x-estuary_blend_length, estuary.x-1.5, p.x);
}

// Signed metres from the lake rim; both surfaces must agree at its openings.
float lake_edge(vec2 p) {
    if (lake_cutout.z <= 0.0) { return 10000.0; }
    return (length((p-lake_cutout.xy)/lake_cutout.zw)-1.0)*min(lake_cutout.z,lake_cutout.w);
}

void vertex() {
    model_direction = normalize(MODEL_MATRIX[0].xz + vec2(.000001, 0.0));
    // Leave room for RGBA8 quantisation: lake alpha .5 becomes 127/255.
    channel_mesh = use_river_flow ? 1.0 : 1.0-step(.25, COLOR.a);
    channel_direction = COLOR.rg*2.0-1.0;
    channel_lateral = vec2(UV.x, UV2.x);
    surface_depth = COLOR.a < .75 ? COLOR.b*4.0 : -1.0;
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
        // The lake fan and channel grid have different spacing. Keep their
        // boundary triangles at mean level while their micro-ripples continue.
        wave_weight *= smoothstep(8.0,16.0,abs(lake_edge(world_pos.xz)));
        VERTEX.y += (wave*.65 + swell*.35) * wave_height * wave_weight;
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

// Depth reconstruction also supports Compatibility's [-1, 1] clip-space Z.
vec3 scene_view_position(vec2 uv, float depth, mat4 inverse_projection) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
    vec3 ndc = vec3(uv, depth) * 2.0 - 1.0;
#else
    vec3 ndc = vec3(uv * 2.0 - 1.0, depth);
#endif
    vec4 point = inverse_projection * vec4(ndc, 1.0);
    return point.xyz / max(point.w, .000001);
}

void fragment() {
    if (channel_mesh > .5 && lake_cutout.z > 0.0 && length((world_pos.xz-lake_cutout.xy)/lake_cutout.zw) < .9997) { discard; }
    if (inside_boat(world_pos)) { discard; }
    vec2 p = world_pos.xz;
    bool channel = channel_mesh > .5;
    bool generated = channel && !use_river_flow;
    // How much of the surface still reads as running water.
    float riv = channel ? estuary_current(p)*smoothstep(0.0,18.0,lake_edge(p)) : 0.0;
    // Legacy meshes and the sea shelf encode a depth approximation in UVs.
    // Generated inland water uses the bed's sampled depth, so the lake's
    // circular rim cannot paint a false shallow shelf across the deep outlet.
    float uv_depth = channel
        ? min(UV.y, 1.0-UV.y)*2.0
        : 1.0 - clamp(length(UV-vec2(.5))*2.0, 0.0, 1.0);
    float edge_dist = surface_depth >= 0.0 ? clamp(surface_depth/2.6,0.0,1.0) : uv_depth;
    float shore_coverage = smoothstep(0.0,.045,uv_depth);
    if (surface_depth >= 0.0) {
        shore_coverage = max(shore_coverage,smoothstep(.18,.60,surface_depth));
    }
    if (estuary.z > 0.0) {
        // Both meshes read the same analytic cross section along the seam.
        float side = abs(p.y-estuary.y);
        float seam_depth = estuary.w*(1.0-smoothstep(estuary.z*.5, estuary.z, side))/2.6;
        float band = (1.0-smoothstep(1.5, 5.0, abs(p.x-estuary.x)))*(1.0-smoothstep(estuary.z+2.0, estuary.z+6.0, side));
        edge_dist = mix(edge_dist, clamp(seam_depth, 0.0, 1.0), band);
    }
    float distant = smoothstep(12.0,90.0,length(VERTEX));
    vec3 broad = texture(water_noise_1,p*.17+vec2(-TIME*.027,TIME*.035)).rgb*2.0-1.0;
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
        river_slopes = (primary+micro.xy*.24)*(1.0-distant*.72)+broad.xy*.42;
        vec2 lane = vec2(fp.x*.16, fp.y*.55) - vec2(run*.48,0.0);
        river_patch = texture(foam_texture,lane).r;
        river_broken = texture(foam_texture,(fp-vec2(run*.48*.73,0.0))*1.37+vec2(.21,.61)).r;
        river_flecks = smoothstep(.48,.73,river_patch*.6+river_broken*.4);
    }
    // ---- Still water: isotropic ripples drifting with a light breeze.
    vec2 still_slopes = vec2(0.0);
    float still_patch = 0.0;
    float still_broken = 0.0;
    float still_flecks = 0.0;
    if (riv < .999) {
        mat2 turn = mat2(vec2(.6,.8),vec2(-.8,.6));
        vec2 breeze = vec2(.14,.09)*TIME;
        vec3 n1 = texture(water_noise_1,p*.48 - breeze*.46).rgb*2.0-1.0;
        vec3 n2 = texture(water_noise_2,turn*(p*.79) - breeze*.29+vec2(.37,.19)).rgb*2.0-1.0;
        vec3 micro = texture(water_noise_2,p*2.15+vec2(TIME*.075,-TIME*.052)).rgb*2.0-1.0;
        vec2 primary = n1.xy + transpose(turn)*n2.xy*.65;
        still_slopes = (primary+micro.xy*.28)*(1.0-distant*.60)+broad.xy*.56;
        vec2 drift = vec2(TIME*.11,TIME*.07);
        still_patch = texture(foam_texture,(p-drift)*.42).r;
        still_broken = texture(foam_texture,(p-drift*.73)*1.37+vec2(.21,.61)).r;
        still_flecks = smoothstep(.48,.74,still_patch*.6+still_broken*.4);
    }
    vec2 slopes = mix(still_slopes, river_slopes, riv);
    vec3 ripple = normalize(vec3(slopes,1.0));
    // Procedural river/lake meshes have no tangent arrays. World-space
    // normals keep the animated ripples visible on those meshes as well.
    float n_scale = mix(normal_scale, use_river_flow ? normal_scale : river_normal_scale, riv);
    vec3 world_normal = normalize(vec3(-ripple.x*n_scale,ripple.z,-ripple.y*n_scale));
    float sea_ridge = 0.0;
    float shallow = shallow_strength;
    float open_water = smoothstep(.02,.85,edge_dist);
    float offshore = estuary.z > 0.0 ? smoothstep(estuary.x-estuary_blend_length,estuary.x+12.0,p.x) : 1.0;
    if (shallow > 0.0 && offshore > .001) {
        vec2 phase = sea_phase(p);
        vec2 slope = sea_wave_a.xy*sea_wave_a.w*cos(phase.x)
                   + sea_wave_b.xy*sea_wave_b.w*cos(phase.y);
        float resolved = 1.0-smoothstep(85.,340.,length(VERTEX));
        vec2 wind_dir = normalize(sea_wind+vec2(.0001));
        vec2 cross_wind = vec2(-wind_dir.y,wind_dir.x);
        vec2 chop_uv = vec2(dot(p,wind_dir)*.26-sea_seconds*.7,dot(p,cross_wind)*.65);
        vec2 chop = texture(water_noise_2,chop_uv).xy*2.0-1.0;
        slope += (wind_dir*chop.x+cross_wind*chop.y*.35)*sea_state*.16;
        float sea_w = resolved*open_water*(1.0-riv)*offshore;
        world_normal = normalize(world_normal-sea_w*vec3(slope.x,0.,slope.y));
        sea_ridge = sea_w*smoothstep(mix(.82,.42,sea_state),.96,
            sin(phase.x)*.70+sin(phase.y)*.30)*smoothstep(.08,.8,sea_state);
    }
    vec3 eye = normalize(INV_VIEW_MATRIX[3].xyz-world_pos);
    // Subpixel slopes at the horizon otherwise reflect the unlit underside
    // of the sky as black stripes. Preserve broad waves, filter their normals.
    float grazing = smoothstep(.008,.14,abs(eye.y));
    world_normal = normalize(mix(vec3(0.,1.,0.),world_normal,.16+.84*grazing));
    NORMAL = normalize((VIEW_MATRIX*vec4(world_normal,0.0)).xyz);
    // Ripple normals can face away at grazing angles. Flipping those normals
    // turns lit water black; choose the surface side from the camera height.
    bool below_water = INV_VIEW_MATRIX[3].y < world_pos.y;
    if (below_water) { NORMAL = -NORMAL; }
    float fresnel = pow(1.0-clamp(dot(normalize(NORMAL),normalize(VIEW)),0.0,1.0),mirror_fresnel_power);
    vec3 behind = scene_view_position(SCREEN_UV,textureLod(scene_depth,SCREEN_UV,0.0).r,INV_PROJECTION_MATRIX);
    vec3 bed = (INV_VIEW_MATRIX*vec4(behind,1.0)).xyz;
    float water_depth = clamp(world_pos.y-bed.y,0.0,40.0);
    float optical_depth = below_water ? length(VERTEX) : max(length(behind-VERTEX),.0);
    optical_depth = min(optical_depth,40.0);
    vec3 transmission = exp(-optical_depth*beers_law*vec3(.56,.25,.19));
    float absorption = 1.0-exp(-water_depth*beers_law*.65);
    vec3 tint = mix(water_color,night_water_color,night_amount);
    vec3 shallow_tint = mix(shallow_color*.38,night_water_color,night_amount);
    vec3 body_tint = mix(shallow_tint,tint,absorption)*(1.0+broad.y*.06);
    ALBEDO = body_tint*(vec3(1.0)-transmission);
    ALBEDO = mix(ALBEDO,mirror_color,fresnel*mirror_strength*.045);
    // Only nearby clear water needs a refracted scene sample. Check the
    // displaced depth before sampling colour so a bank, hull or character
    // above water cannot smear into the submerged image.
    float clarity = max(transmission.r,max(transmission.g,transmission.b))*(1.0-fresnel);
    vec3 transmitted = vec3(0.0);
    if (clarity > .003) {
        vec2 distortion = (VIEW_MATRIX*vec4(world_normal-vec3(0.,1.,0.),0.)).xy
            *refraction_strength*min(water_depth,2.0)*(1.0-fresnel)/max(1.0,-VERTEX.z*.15);
        vec2 refracted_uv = clamp(SCREEN_UV+distortion,vec2(.001),vec2(.999));
        vec3 refracted = scene_view_position(refracted_uv,textureLod(scene_depth,refracted_uv,0.0).r,INV_PROJECTION_MATRIX);
        if (refracted.z > VERTEX.z-.025) { refracted_uv = SCREEN_UV; }
        transmitted = textureLod(scene_color,refracted_uv,0.0).rgb*transmission*(1.0-fresnel);
        // Sunlight patterns follow the submerged bed, not the water plane.
        // The existing reflected-sky colour also supplies the weather fade.
        float sun = (1.0-night_amount)*clamp(dot(mirror_color,vec3(.2126,.7152,.0722))*2.4,0.0,1.0);
        float caustic_mask = sun*smoothstep(.04,.24,water_depth)
            *(1.0-smoothstep(1.5,3.8,water_depth))*(1.0-smoothstep(18.0,55.0,length(VERTEX)));
        if (caustic_mask > .01 && !below_water) {
            float cells = texture(foam_detail_texture,bed.xz*.065+vec2(TIME*.009,-TIME*.006)+broad.xy*.035).r;
            float caustic = 1.0-smoothstep(.025,.17,cells);
            transmitted *= 1.0+caustic*caustic_mask*caustic_strength;
        }
    }
    // Broken strands collect at banks and shallow runs. Open-water whitecaps
    // still follow the same wind-driven swell that moves the hulls.
    float patch = mix(still_patch, river_patch, riv);
    float broken = mix(still_broken, river_broken, riv);
    float contact = (1.0-smoothstep(.10,.55,water_depth))*smoothstep(.012,.065,water_depth);
    float bank_foam = contact*mix(still_flecks*.20,river_flecks*.65,riv);
    float stream_foam = riv*(1.0-smoothstep(.35,1.2,water_depth))
        *smoothstep(.56,.80,patch)*smoothstep(.42,.70,broken)*.28;
    float sea_foam = sea_ridge*smoothstep(.34,.65,patch)*(.40+.45*broken);
    float foam_on = mix(use_foam ? 1.0 : 0.0,1.0,riv*(use_river_flow ? 0.0 : 1.0));
    float foam = clamp(max(sea_foam,bank_foam+stream_foam)*foam_on,0.0,1.0);
    if (foam > .005) {
        float cells = texture(foam_detail_texture,p*.14+vec2(TIME*.012,-TIME*.008)).r;
        float lace = 1.0-smoothstep(.045,.24,cells);
        foam *= .35+.65*lace;
    }
    ALBEDO = mix(ALBEDO,foam_color,foam);
    EMISSION = transmitted*(1.0-foam);
    // Distant tiny ripples blend together instead of producing glittering aliasing.
    // Filter unresolved wave normals into roughness: sun highlights broaden
    // at distance rather than flickering as isolated white pixels.
    vec3 dx_normal = dFdx(world_normal);
    vec3 dy_normal = dFdy(world_normal);
    float normal_variance = min(.12, (dot(dx_normal,dx_normal)+dot(dy_normal,dy_normal))*.5);
    float base_roughness = roughness_scale + distant*.08;
    ROUGHNESS = clamp(sqrt(base_roughness*base_roughness+normal_variance), .08, .5);
    ROUGHNESS = mix(ROUGHNESS,.70,foam);
    METALLIC = 0.0;
    // Water IOR ~1.33: dielectric normal-incidence reflectance is about 2%.
    SPECULAR = mix(.25,.12,foam);
    float coverage = below_water ? shore_coverage : shore_coverage*smoothstep(.0,.075,water_depth);
    // Transmission is already composited with the opaque scene above; alpha
    // only feathers the actual waterline and preserves hull cutouts.
    ALPHA = max(coverage,foam*.9);
}
