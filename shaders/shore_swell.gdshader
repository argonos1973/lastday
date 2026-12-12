shader_type spatial;
// Morphing swell patch (shore_waves.glb) laid over the flat sea plane: only
// the water raised above the surface is drawn, crests carry foam, and the
// square outline fades out so neighbouring patches merge into one surf zone.
render_mode blend_mix, depth_draw_never, cull_back, specular_schlick_ggx;
#include "boat_water_mask.gdshaderinc"

uniform sampler2D foam_texture : repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_detail_texture : repeat_enable, filter_linear_mipmap;
uniform vec3 water_color : source_color = vec3(.026,.075,.085);
uniform vec3 foam_color : source_color = vec3(.88,.90,.88);
uniform float half_size = 2.82;
uniform float crest_low = .02;
uniform float crest_high = .15;

varying float height;
varying vec2 local_xz;
varying vec3 world_pos;

void vertex() {
    height = VERTEX.y;
    local_xz = VERTEX.xz / half_size;
    world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}

void fragment() {
    if (inside_boat(world_pos)) { discard; }
    vec2 a = abs(local_xz);
    float fade = (1.0 - smoothstep(.45,.97,a.x)) * (1.0 - smoothstep(.45,.97,a.y));
    float body = smoothstep(crest_low, crest_high, height);
    float n = texture(foam_texture, world_pos.xz*.31 + vec2(TIME*.03, -TIME*.02)).r;
    float cells = texture(foam_detail_texture,world_pos.xz*.18+vec2(TIME*.014,-TIME*.009)).r;
    float lace = 1.0-smoothstep(.045,.25,cells);
    float foam = smoothstep(crest_high*.75, crest_high*1.5, height) * smoothstep(.30,.58, n + body*.22)*(.35+.65*lace);
    ALBEDO = mix(water_color, foam_color, foam);
    ALPHA = fade * clamp(body*.22 + foam*.90, 0.0, 1.0);
    SPECULAR = .25;
    ROUGHNESS = mix(.12,.70,foam);
}
