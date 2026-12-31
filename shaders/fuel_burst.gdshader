shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;

uniform sampler2D atlas : source_color, repeat_disable, filter_linear;
uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
instance uniform float progress : hint_range(0.0, 1.0);

void vertex() {
    MODELVIEW_MATRIX = mat4(vec4(1.,0.,0.,0.), vec4(0.,1.,0.,0.),
        vec4(0.,0.,1.,0.), VIEW_MATRIX * MODEL_MATRIX[3]);
}

vec4 sample_cloud(float index, vec2 uv) {
    vec2 tile = vec2(mod(index,8.),floor(index/8.));
    vec4 volume = texture(atlas,(tile+uv)/vec2(8.,6.));
    volume.rgb *= volume.a;
    return volume;
}

void fragment() {
    // Interpolate in premultiplied space so a hot edge fading to empty
    // space doesn't acquire a dark outline between animation frames.
    float frame = progress*47.;
    vec4 cloud = mix(sample_cloud(floor(frame),UV),sample_cloud(ceil(frame),UV),fract(frame));
    vec3 color = cloud.rgb/max(.001,cloud.a);
    float heat = smoothstep(.24,.82,color.r) * (1.-smoothstep(.40,.79,progress));
    ALBEDO = color*(vec3(.82)+vec3(1.55,.27,.08)*heat);
    float depth = texture(scene_depth,SCREEN_UV).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
    vec3 ndc = vec3(SCREEN_UV,depth)*2.-1.;
#else
    vec3 ndc = vec3(SCREEN_UV*2.-1.,depth);
#endif
    vec4 solid = INV_PROJECTION_MATRIX*vec4(ndc,1.);
    ALPHA = cloud.a*smoothstep(0.,.8,VERTEX.z-solid.z/max(solid.w,.000001));
}
