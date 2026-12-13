shader_type spatial;
// Shoreline surf drawn on a ribbon that follows the wet berm and the first
// metres of sea. UV.x is the signed distance to the waterline in metres
// (negative up the sand), so every effect is authored in real units:
//  - foam fronts roll in from offshore and steepen near the beach,
//  - each front that reaches the waterline rushes up the sand as a thin film
//    with a foam lip, then drains back,
//  - the sand it covered stays dark and glossy until the next wave.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;
#include "boat_water_mask.gdshaderinc"

uniform sampler2D foam_texture : repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_detail_texture : repeat_enable, filter_linear_mipmap;
uniform vec3 foam_color : source_color = vec3(.88,.90,.88);
uniform vec3 film_color : source_color = vec3(.055,.16,.17);
uniform vec3 wet_sand_color : source_color = vec3(.15,.12,.08);
uniform float wave_rate = .15;     // waves per second
uniform float wave_density = .21;  // fronts per metre offshore
uniform float runup = 1.6;         // metres the film climbs past the waterline
uniform float reach = 11.0;        // metres offshore where fronts appear

varying vec3 world_pos;
varying float mask;

void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
    mask = COLOR.a;
}

void fragment() {
    if (inside_boat(world_pos)) { discard; }
    float s = UV.x;
    // UV2 holds the XZ waterline anchor. Even east-west stretches of an
    // island vary along the shore, with no phase change across the swash.
    float set = texture(foam_texture, UV2*.009+vec2(TIME*.004,.37)).r;
    float curl = texture(foam_texture, UV2*.046+vec2(.81,-TIME*.013)).r;
    float warp = set*1.45 + curl*.47;
    float lace = texture(foam_texture, world_pos.xz*.19 + vec2(TIME*.02, TIME*.013)).r;
    float cells = texture(foam_detail_texture, world_pos.xz*.18 - vec2(TIME*.023, TIME*.008)).r;
    float fine = texture(foam_detail_texture, world_pos.xz*.67 + vec2(TIME*.011,-TIME*.019)).r;
    float rafts = 1.0-smoothstep(.035,.25,cells);
    float bubbles = mix(1.0-smoothstep(.04,.29,fine),1.0,rafts*.72);

    // Incoming fronts: the phase grows with time, so a crest of constant
    // phase slides toward smaller s — onto the beach. The sharp side of the
    // sawtooth is the leading (shoreward) edge, the trail lies offshore.
    float fr = fract(s*wave_density + TIME*wave_rate + warp + (lace-.5)*.16);
    float front = smoothstep(0.0,.025,fr) * (1.0 - smoothstep(.08+lace*.09,.48,fr));
    float env = (1.0-smoothstep(reach*.55,reach,s)) * mix(.3, 1.0, 1.0-smoothstep(1.0,reach*.6,s))
        * smoothstep(-.1,.5,s);
    float sea_foam = front * env * (.16 + .84*bubbles) * smoothstep(.24,.57,lace)
        *mix(.36,1.0,smoothstep(.29,.64,curl));

    // Swash: the same phase at s=0 tells when a front lands on the sand.
    float u = fract(TIME*wave_rate + warp);
    float rise = smoothstep(0.0,.22,u) * (1.0 - smoothstep(.28,.95,u));
    float extent = runup*mix(.58,1.19,smoothstep(.29,.71,set*.65+curl*.35));
    float edge = -.12 - extent*rise*(.84+.32*lace);
    float d = s - edge;
    float covered = smoothstep(-.05,.05,d);
    float film = covered * (1.0 - smoothstep(.2,.9,s));
    float lip = covered * (1.0 - smoothstep(.04,.32+lace*.18,d));
    float film_foam = clamp(lip*(.5+.5*bubbles) + bubbles*.36*(1.0 - smoothstep(0.0,1.6,d)), 0.0, 1.0) * film;
    float top = -.12 - extent;
    float wet = (1.0 - covered) * smoothstep(top-.15, top+.45, s);

    float foam = clamp(max(sea_foam, film_foam), 0.0, 1.0);
    ALBEDO = mix(mix(wet_sand_color, film_color, covered), foam_color, foam);
    ALPHA = clamp(max(max(film*.16, wet*.23), foam*.90), 0.0, 1.0) * mask;
    SPECULAR = mix(.25,.12,foam);
    ROUGHNESS = mix(.13,.72,foam);
}
