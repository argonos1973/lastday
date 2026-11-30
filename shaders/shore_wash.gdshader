shader_type spatial;
// Shoreline surf wash: a foam band conforming to the wet berm. The foam reads
// the same noise texture as the sea but scrolled shoreward, so foam lines
// crawl onto the sand instead of boiling in place.
render_mode blend_mix, depth_draw_never, cull_disabled, specular_schlick_ggx;

uniform sampler2D foam_texture : repeat_enable, filter_linear_mipmap;
uniform vec3 foam_color : source_color = vec3(.72,.74,.70);
uniform float wash_strength = 0.8;

varying vec3 world_pos;

void vertex() {
    world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
}

void fragment() {
    float across = UV.x; // 0 on the sand edge, 1 over open water
    float f1 = texture(foam_texture, world_pos.xz*.085 + vec2(-TIME*.055, TIME*.012)).r;
    float f2 = texture(foam_texture, world_pos.xz*.21 + vec2(-TIME*.09, -TIME*.03)).r;
    // Crawl term: sampling the noise with an across-coordinate advected by
    // TIME slides the foam pattern shoreward like successive washes.
    float crawl = texture(foam_texture, vec2(world_pos.z*.02, across*.8 + TIME*.16)).r;
    float foam = smoothstep(.38,.75, f1*.55 + f2*.45);
    float edge = sin(across*PI);
    ALPHA = foam * (.30 + .70*crawl) * edge * wash_strength;
    ALBEDO = foam_color;
    SPECULAR = .45;
    ROUGHNESS = .38;
}
