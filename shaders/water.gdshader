shader_type spatial;
// Do not write the water plane into the depth buffer: fish and the riverbed
// must remain visible through the transparent surface.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
#include "boat_water_mask.gdshaderinc"

// Linear data. RG = slope, B = wave height, A = refracted light density.
uniform sampler2D wave_field : repeat_enable, filter_linear_mipmap;
uniform sampler2D water_noise_2 : repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_texture : repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_detail_texture : repeat_enable, filter_linear_mipmap;
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform float refraction_strength = .043;
uniform float caustic_strength = .82;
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
uniform int rotor_count = 0;
uniform vec4 rotor_wash[6]; // XZ centre, footprint radius, thrust at the surface
uniform vec2 sea_wind = vec2(1.0, 0.0);
// Wind travel in metres, wrapped at 100 m. Scale only by whole hundredths
// in repeating UVs, without rotating the travel vector or multiplying by TIME.
uniform vec2 sea_drift = vec2(0.0);
// World X/Z minimum and maximum of the open sea; set from SeaSwell.BOUNDS.
uniform vec4 sea_bounds = vec4(500.0, -500.0, 2250.0, 1180.0);
uniform vec3 shallow_color : source_color = vec3(.23,.56,.395);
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
varying float reflection_weight;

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
        float ripple_height = (wave*.65 + swell*.35) * wave_height;
        if (channel_mesh < .5 && surface_depth < 0.0 && sea_wave_a.w > 0.0) {
            // The horizon skirt touches the north, south and east edges of the
            // sea but has no intermediate vertices. Pin even the fine waves
            // on those three edges. The western beach has no horizon skirt.
            float skirt = min(sea_bounds.z-world_pos.x,
                min(world_pos.z-sea_bounds.y,sea_bounds.w-world_pos.z));
            ripple_height *= smoothstep(0.,24.,skirt);
            if (shallow_strength > 0.0) {
                vec2 phase = sea_phase(world_pos.xz);
                float deep = smoothstep(.02,.85,1.0-length(UV-vec2(.5))*2.0);
                // Large-wave amplitude must match SeaSwell.SurfaceSampler.
                float edge = min(world_pos.x-sea_bounds.x,skirt);
                VERTEX.y += deep*smoothstep(0.,24.,edge)*dot(sin(phase),vec2(sea_wave_a.w,sea_wave_b.w))*wave_weight;
            }
        }
        VERTEX.y += ripple_height * wave_weight;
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
    float hull_shade = hull_occlusion(world_pos);
    if (hull_shade < 0.0) { discard; }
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
    float offshore = estuary.z > 0.0 ? smoothstep(estuary.x-estuary_blend_length,estuary.x+12.0,p.x) : 1.0;
    bool sea = sea_wave_a.w > 0.0 && offshore > .001;
    // A slower, longer system modulates the shorter crests. Keep it
    // resolved past the distance where the small ripples average out.
    vec3 broad = texture(wave_field,p*.042+vec2(-TIME*.017,TIME*.012)).rgb*2.0-1.0;
    float fs = use_river_flow ? flow_speed : river_flow_speed;
    // ---- Running water: samples stretched along the current so ripples read
    // as elongated flow streaks instead of isotropic boiling noise.
    vec2 river_slopes = vec2(0.0);
    float river_patch = 0.0;
    float river_broken = 0.0;
    float river_flecks = 0.0;
    vec2 river_foam_uv = vec2(0.0);
    if (riv > .001) {
        vec2 fdir = normalize((generated ? channel_direction : model_direction) + vec2(1e-4));
        vec2 fperp = vec2(-fdir.y, fdir.x);
        // Generated reaches carry continuous metres along/across the bed, so
        // bends and joints do not restart the pattern.
        vec2 fp = generated ? channel_lateral : vec2(dot(p,fdir), dot(p,fperp));
        float run = fs*flow_direction_multiplier*TIME;
        // A slowly deforming current carries narrow rafts and capillary waves
        // through bends. Use bounded offsets so lanes never shear with uptime.
        vec2 carried = fp - vec2(run*1.65,0.0);
        float eddy = texture(foam_texture,carried*vec2(.054,.13)+broad.xy*.018).r-.5;
        carried += vec2(eddy*.72,eddy*.43) + broad.xy*.066;
        vec3 n1 = texture(wave_field, carried*vec2(.18,.22)).rgb*2.0-1.0;
        vec2 n2 = texture(wave_field, carried.yx*vec2(.46,.26)+vec2(.37,.19+run*.083)).yx*2.0-1.0;
        vec2 micro = texture(water_noise_2,carried*vec2(.54,1.08)+vec2(run*.16,-TIME*.035)).xy*2.0-1.0;
        vec2 local = n1.xy*(.78+.22*n1.z)+n2*.50+micro*.38;
        // Gravel beds split the current into broken, steeper standing waves.
        // The carried detail travels through the stationary disturbance.
        float riffle = (1.0-smoothstep(.16,.55,edge_dist))*smoothstep(-.24,.65,broad.z);
        river_slopes = (fdir*local.x + fperp*local.y)*(1.0-distant*.54)
            *(.82+eddy*.67+riffle*.51)+broad.xy*.26;
        vec2 lane = carried*vec2(.14,.57);
        river_patch = texture(foam_texture,lane).r;
        river_broken = texture(foam_texture,carried*vec2(.61,1.37)+vec2(.21+run*.09,.61)).r;
        river_flecks = smoothstep(.49,.69,river_patch*.57+river_broken*.43+eddy*.17+riffle*.11);
        river_foam_uv = carried*vec2(.17,.24);
    }
    // ---- Lake breeze or coastal wind. Offset adjacent wavelengths slightly
    // to break up regular texture repeats, even at grazing angles.
    vec2 still_slopes = vec2(0.0);
    float still_patch = 0.0;
    float still_broken = 0.0;
    float still_flecks = 0.0;
    if (riv < .999) {
        mat2 turn = mat2(vec2(.6,.8),vec2(-.8,.6));
        vec2 drift = sea ? sea_drift : vec2(TIME*.14,TIME*.09);
        vec3 n1 = texture(wave_field,p*(sea ? .095 : .16) - drift*(sea ? .10 : .21)+broad.xy*.022).rgb*2.0-1.0;
        // The rotation is a 3-4-5 triangle, so .25 preserves wrapped UVs.
        vec2 n2 = texture(wave_field,turn*(p*(sea ? .28 : .34) - drift*.25)+n1.xy*.023).xy*2.0-1.0;
        vec2 micro = texture(water_noise_2,p*.68-drift*.46).xy*2.0-1.0;
        vec2 primary = n1.xy*(1.0+n1.z*.32) + transpose(turn)*n2*.58;
        still_slopes = ((primary+micro*.49)*(1.0-distant*.53)+broad.xy*.50)
            *(sea ? .92+.37*sea_state : .78);
        still_patch = texture(foam_texture,p*(sea ? .17 : .42)-drift*.07+broad.xy*.045).r;
        still_broken = texture(foam_texture,p*.87-drift*.31+vec2(.21,.61)).r;
        still_flecks = smoothstep(.48,.74,still_patch*.6+still_broken*.4);
    }
    vec2 slopes = mix(still_slopes, river_slopes, riv);
    // Procedural river/lake meshes have no tangent arrays. World-space
    // normals keep the animated ripples visible on those meshes as well.
    float n_scale = mix(normal_scale, use_river_flow ? normal_scale : river_normal_scale, riv);
    vec3 world_normal = normalize(vec3(-slopes.x*n_scale,1.0,-slopes.y*n_scale));
    float sea_ridge = 0.0;
    float sea_lift = 0.0;
    float shallow = shallow_strength;
    float open_water = smoothstep(.02,.85,edge_dist);
    if (shallow > 0.0 && sea) {
        vec2 phase = sea_phase(p);
        vec2 slope = sea_wave_a.xy*sea_wave_a.w*cos(phase.x)
                   + sea_wave_b.xy*sea_wave_b.w*cos(phase.y);
        float resolved = 1.0-smoothstep(85.,340.,length(VERTEX));
        vec2 wind_dir = normalize(sea_wind+vec2(.0001));
        // Advect fixed world coordinates. Project slopes, not positions, onto
        // the wind so a change of heading cannot spin the texture around (0,0).
        vec2 chop = texture(wave_field,p*.041-sea_drift*.06+broad.xy*.023).xy*2.0-1.0;
        float crest = dot(sin(phase),vec2(.70,.30));
        float steepness = smoothstep(.05,.96,crest+still_patch-.5);
        slope += mix(chop,wind_dir*dot(wind_dir,chop),.66)
            *(.17+.24*sea_state)*(.8+.65*steepness);
        float sea_w = resolved*open_water*(1.0-riv)*offshore;
        world_normal = normalize(world_normal-sea_w*vec3(slope.x,0.,slope.y));
        sea_lift = sea_w*steepness;
        // Only the steepest parts spill. Leave the bright, dense foam for
        // breakers and the boat wake, especially in a light breeze.
        sea_ridge = sea_w*smoothstep(mix(.75,.49,sea_state),1.0,crest+(still_patch-.5)*1.18)
            *smoothstep(.035,.69,sea_state);
    }
    // Short radial waves are finer than the sea's 8 m triangles. Perturb
    // the refracting surface itself, without lifting boats or the shoreline.
    float rotor_foam = 0.0;
    for (int i = 0; i < rotor_count; i++) {
        vec4 source = rotor_wash[i];
        vec2 offset = p - source.xy;
        float d2 = dot(offset,offset);
        if (d2 > 9.0*source.z*source.z) { continue; }
        float d = sqrt(d2);
        vec2 outward = offset / max(.01,d);
        float r = d / source.z;
        float swirl = dot(broad.xy,outward)+.36*dot(slopes,outward.yx);
        float ring = r+.082*swirl;
        float power = source.w*(1.0-smoothstep(1.03,2.94,r))*smoothstep(.04,.5,r);
        float wash = 1.0-smoothstep(.08,.58,abs(ring-.93));
        float phase = d*2.95 - TIME*8.8 + swirl*1.55;
        float wave = sin(phase)+.37*sin(phase*1.83+.76*broad.z);
        vec2 push = outward*wave*(.23+.23*wash)+slopes*wash*.56;
        world_normal = normalize(world_normal-vec3(push.x,0.,push.y)*power);
        float crest = smoothstep(.41,1.1,wave);
        float bubbles = smoothstep(.19,.73,mix(still_patch,river_patch,riv)+.26*broad.z);
        rotor_foam = max(rotor_foam,power*(wash*(.37+.73*bubbles)+crest*(.38+.46*bubbles)));
    }
    vec3 eye = normalize(INV_VIEW_MATRIX[3].xyz-world_pos);
    // Subpixel slopes at the horizon otherwise reflect the unlit underside
    // of the sky as black stripes. Preserve broad waves, filter their normals.
    float grazing = smoothstep(.002,.059,abs(eye.y));
    world_normal = normalize(mix(vec3(0.,1.,0.),world_normal,.43+.57*grazing));
    // Only steep tributary rows carry turbulence in UV2.y. A boat looking
    // up at falling water sees the front of the sheet, not an underwater sky.
    float cascade = generated ? UV2.y : 0.0;
    vec3 surface_plane = vec3(0.,1.,0.);
    if (cascade > .001) {
        vec3 face = normalize(cross(dFdy(world_pos),dFdx(world_pos)));
        surface_plane = face*sign(face.y);
        world_normal = normalize(world_normal + surface_plane-vec3(0.,1.,0.));
    }
    NORMAL = normalize((VIEW_MATRIX*vec4(world_normal,0.0)).xyz);
    // Ripple normals can face away at grazing angles. Flipping those normals
    // turns lit water black; choose the surface side from the camera height.
    bool below_water = cascade > .001 ? !FRONT_FACING : INV_VIEW_MATRIX[3].y < world_pos.y;
    if (below_water) { NORMAL = -NORMAL; }
    float view_cos = clamp(abs(dot(world_normal,eye)),0.0,1.0);
    float fresnel = .02+.98*pow(1.0-view_cos,mirror_fresnel_power);
    float sky_facing = smoothstep(-.19,.33,reflect(-eye,world_normal).y);
    vec3 behind = scene_view_position(SCREEN_UV,textureLod(scene_depth,SCREEN_UV,0.0).r,INV_PROJECTION_MATRIX);
    vec3 bed = (INV_VIEW_MATRIX*vec4(behind,1.0)).xyz;
    // A boat looking upstream can see rock *above* the water sample but
    // behind the inclined surface. Vertical depth would cut a dry band there.
    float water_depth = clamp(dot(world_pos-bed,surface_plane),0.0,40.0);
    float optical_depth = below_water ? length(VERTEX) : max(length(behind-VERTEX),.0);
    optical_depth = min(optical_depth,40.0);
    // Green light travels further through the shallows. Absorption follows
    // the ray length so sand, stones and fish remain visible at close range.
    vec3 extinction = mix(vec3(.61,.235,.31),vec3(.62,.205,.39),riv);
    vec3 transmission = exp(-optical_depth*beers_law*extinction);
    float absorption = 1.0-exp(-water_depth*beers_law*.73);
    vec3 tint = mix(water_color,night_water_color,night_amount);
    vec3 shallow_tint = mix(shallow_color*.57,night_water_color,night_amount);
    float silt = riv*(1.-smoothstep(.4,1.6,water_depth))*(.48+.27*broad.z);
    shallow_tint = mix(shallow_tint,shallow_tint*vec3(1.72,.88,.76),silt);
    vec3 body_tint = mix(shallow_tint,tint,absorption)*(1.0+broad.y*.09);
    // Thin crests scatter more light than troughs, following the hull swell.
    body_tint = mix(body_tint,shallow_tint,sea_lift*(.42+.30*sea_state));
    ALBEDO = body_tint*(vec3(1.0)-transmission);
    // At low viewing angles the sky dominates the surface. Keep this term
    // lit by the scene so crests darken under cloud, shadow and at night.
    float sky = fresnel*(.16+.48*fresnel)*(.08+.92*sky_facing);
    ALBEDO = mix(ALBEDO,mirror_color,sky*mirror_strength);
    // Only nearby clear water needs a refracted scene sample. Check the
    // displaced depth before sampling colour so a bank, hull or character
    // above water cannot smear into the submerged image.
    float clarity = transmission.g*(1.0-fresnel);
    vec3 transmitted = vec3(0.0);
    if (!below_water && clarity > .003) {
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
        if (caustic_mask > .01) {
            // Only part of a caustic web is focused at once. Let the moving
            // slopes distort the network and soften the obvious cell grid.
            vec2 focus = bed.xz*.125+vec2(TIME*.013,-TIME*.009)+broad.xy*.016;
            float light_a = texture(wave_field,focus).a;
            float light_b = texture(wave_field,focus.yx*1.34+vec2(.03,-.014)*TIME).a;
            float caustic = light_a+light_b-.44 + 1.4*light_a*light_b;
            transmitted *= 1.0+caustic*caustic_mask*caustic_strength;
        }
    }
    if (below_water) {
        // Snell's window opens towards the sky and closes on the sloping
        // facets around it. The grazing ring reflects the green water column.
        float window = smoothstep(.57,.75,view_cos);
        vec2 offset = (VIEW_MATRIX*vec4(world_normal-vec3(0.,1.,0.),0.)).xy;
        vec2 sky_uv = clamp(SCREEN_UV-offset*.11,vec2(.001),vec2(.999));
        vec3 ceiling = textureLod(scene_color,sky_uv,0.0).rgb;
        vec3 scatter = mix(tint,shallow_tint,.40+.20*broad.z);
        scatter += mirror_color * vec3(.34,.24,.086) * (.74+.39*broad.z);
        transmission = exp(-optical_depth*beers_law*vec3(.24,.17,.23));
        transmitted = mix(scatter,ceiling*vec3(.96,.96,.78),window)*transmission;
        ALBEDO = scatter*(1.0-transmission)+shallow_tint*(.16+.2*window);
    }
    // Broken strands collect at banks and shallow runs. Open-water whitecaps
    // still follow the same wind-driven swell that moves the hulls.
    float patch = mix(still_patch, river_patch, riv);
    float broken = mix(still_broken, river_broken, riv);
    float contact = (1.0-smoothstep(.045,.32,water_depth))*smoothstep(.008,.055,water_depth);
    float bank_foam = contact*mix(still_flecks*.42,river_flecks*.86,riv);
    // The thin, aerated lip stays on the actual waterline, even around
    // emergent rocks. Leave breaks in it rather than outlining every object.
    float lip = 1.0-smoothstep(.008,.07,abs(water_depth-.064-.033*broad.z));
    bank_foam += lip*smoothstep(.37,.64,patch*.68+broken*.32)*.5;
    float shoal = 1.0-smoothstep(.35,1.35,water_depth);
    float stream_foam = riv*(1.0-distant)*smoothstep(.04,.18,water_depth)
        *river_flecks*smoothstep(.42,.62,patch)*smoothstep(.34,.60,broken)*(.22+shoal*.58);
    float sea_foam = sea_ridge*smoothstep(.41,.64,patch)*smoothstep(.34,.58,broken)*.68;
    float foam_on = mix(use_foam ? 1.0 : 0.0,1.0,riv*(use_river_flow ? 0.0 : 1.0));
    float foam = clamp(max(rotor_foam,max(sea_foam,bank_foam+stream_foam))*foam_on,0.0,1.0);
    if (foam > .005) {
        vec2 still_foam_uv = sea ? p*.21-sea_drift*.09+broad.xy*.052 : p*.14+vec2(TIME*.012,-TIME*.008);
        float cells = riv > .999 ? 0.0 : texture(foam_detail_texture,still_foam_uv).r;
        if (riv > .001) { cells = mix(cells,texture(foam_detail_texture,river_foam_uv).r,riv); }
        float lace = 1.0-smoothstep(.045,.24,cells);
        foam *= .29+.71*lace;
    }
    if (cascade > .001) {
        // Metres along the actual drop, not just the horizontal distance.
        vec2 run = channel_lateral-vec2(7.2*TIME,0.);
        float braid = texture(foam_texture,run*vec2(.032,.38)+broad.xy*.026).r;
        float air = texture(foam_texture,run*vec2(.13,1.17)+vec2(-.16*TIME,0.)).r;
        float spray = smoothstep(.36,.66,.55*braid+.45*air+.04*river_broken);
        float splash = smoothstep(.44,.99,surface_plane.y);
        // Streams split around the rock ribs. Their beds stay fixed while
        // the fine, aerated strands run over them at different speeds.
        float sweep = texture(foam_texture,world_pos.xy*vec2(.11,.037)+.52).r;
        float lane = world_pos.x + (sweep-.5)*1.13 + (air-.5)*.22;
        float strands = texture(foam_texture,vec2(lane*.20,.41)+broad.xy*.027).r;
        float edge = smoothstep(.0,.28,surface_depth);
        float aeration = mix(.07+.93*spray, .46+.51*river_flecks, splash);
        foam = max(foam,cascade*edge*aeration*smoothstep(.28,.57,strands+.36*splash));
    }
    ALBEDO = mix(ALBEDO*(1.0-.38*hull_shade),foam_color,foam);
    EMISSION = transmitted*(1.0-foam)*(1.0-.33*hull_shade);
    // Distant tiny ripples blend together instead of producing glittering aliasing.
    // Filter unresolved wave normals into roughness: sun highlights broaden
    // at distance rather than flickering as isolated white pixels.
    vec3 dx_normal = dFdx(world_normal);
    vec3 dy_normal = dFdy(world_normal);
    float normal_variance = min(.12, (dot(dx_normal,dx_normal)+dot(dy_normal,dy_normal))*.5);
    float base_roughness = roughness_scale + distant*.07;
    ROUGHNESS = clamp(sqrt(base_roughness*base_roughness+normal_variance), .08, .5);
    ROUGHNESS = mix(ROUGHNESS,.70,foam);
    reflection_weight = below_water ? -1.0 : (1.0-foam)*(1.0-.48*hull_shade)*smoothstep(.0,.10,dot(eye,world_normal));
    METALLIC = 0.0;
    // Water IOR ~1.33: dielectric normal-incidence reflectance is about 2%.
    SPECULAR = mix(.25,.12,foam);
    float coverage = below_water ? shore_coverage : shore_coverage*smoothstep(.0,.075,water_depth);
    // Transmission is already composited with the opaque scene above; alpha
    // only feathers the actual waterline and preserves hull cutouts.
    ALPHA = max(coverage,foam*.9);
}

// Two angular scales: small glints on resolved facets and a soft halo from
// unresolved capillary waves. Use actual light colour, shadows and weather.
void light() {
    if (reflection_weight < 0.0) {
        float toward_sun = max(dot(-VIEW, LIGHT), 0.0);
        float beam = smoothstep(.70, 1.0, toward_sun);
        float facets = smoothstep(.04,.62,dot(-NORMAL, LIGHT));
        SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * beam*beam * (.04+1.32*facets*facets);
    }
    float facing = max(dot(NORMAL, LIGHT), 0.0);
    DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * (ATTENUATION * facing / PI);
    float error = max(0.0, 1.0 - dot(reflect(-VIEW,NORMAL), LIGHT));
    float spread = .00095 + .034*ROUGHNESS*ROUGHNESS;
    float glint = spread/(spread+error);
    float haze = .019/(.019+error);
    // Mobile uses a linear target before tone mapping. Keep reflections
    // resolved there, even after the 30 Hz stream is downsampled to 4:2:0.
    float flash = glint*glint;
    float shine = flash*(3.05+4.0*flash) + haze*haze*.21;
    if (!OUTPUT_IS_SRGB) { shine *= 1.65; }
    // Only the brightest, sunlit parts of a crest approach white.
    float peak = max(LIGHT_COLOR.r, max(LIGHT_COLOR.g, LIGHT_COLOR.b));
    vec3 highlights = mix(LIGHT_COLOR, vec3(peak), .42*glint);
    SPECULAR_LIGHT += highlights * (ATTENUATION * max(reflection_weight, 0.0)
        * smoothstep(.0,.13,facing) * shine);
}
