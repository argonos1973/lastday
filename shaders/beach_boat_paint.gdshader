shader_type spatial;

uniform sampler2D wood : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform vec4 enamel : source_color;
varying vec3 hull;

void vertex() {
    hull = VERTEX;
}

void fragment() {
    vec3 timber = texture(wood, UV).rgb;
    float grain = dot(timber,vec3(.30,.59,.11));
    // The sheer rises at both ends. Stop short of the gunwale to leave
    // varnished timber there; let the grain show through the painted strakes.
    float course = hull.y - .017*hull.z*hull.z;
    float rail = smoothstep(.69,.73,course);
    float stripe = smoothstep(.51,.52,course)*(1.0-smoothstep(.552,.564,course));
    float worn = smoothstep(.22,.46,grain+.12*rail);
    vec3 coat = mix(enamel.rgb,vec3(.73,.65,.44),stripe)*(.59+1.6*grain);
    float wet = 1.0-smoothstep(.18,.29,course);
    ALBEDO = mix(coat,timber,max(rail,worn*.75))*(1.0-wet*.32);
    ROUGHNESS = mix(.31,.68,1.0-wet);
}
