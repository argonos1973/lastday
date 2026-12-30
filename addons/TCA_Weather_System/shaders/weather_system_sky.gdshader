shader_type sky;
render_mode use_debanding;

uniform vec4 sky_top_color : source_color = vec4(0.02,0.05,0.12,1);
uniform vec4 sky_mid_color : source_color = vec4(0.15,0.25,0.45,1);
uniform vec4 sky_horizon_color : source_color = vec4(0.55,0.65,0.85,1);
uniform float sky_curve = 0.3;
uniform float sky_energy = 1.0;

uniform vec4 ground_bottom_color : source_color = vec4(0.02,0.03,0.05,1);
uniform vec4 ground_mid_color : source_color = vec4(0.12,0.18,0.25,1);
uniform vec4 ground_horizon_color : source_color = vec4(0.35,0.45,0.55,1);
uniform float ground_curve = 0.2;
uniform float ground_energy = 0.9;

uniform float sun_glow_intensity = 0.0;
uniform float sunset_intensity = 0.8;
uniform float rayleigh_scatter = 1.0;
uniform float mie_scatter = 0.6;
uniform float mie_g = 0.8;
uniform vec3 sunset_color = vec3(1.0,0.4,0.2);
uniform float sun_disk_size = 0.3;
uniform float sun_glow_size = 9.0;

uniform bool stars_enabled = true;
uniform vec4 star_color = vec4(1,0.95,0.85,1);
uniform float star_density = 40.0;
uniform float star_uv_scale = 8.0;
uniform float star_twinkle_speed = 0.35;

uniform bool moon_enabled = true;
uniform vec4 moon_color = vec4(0.98,0.96,0.92,1);
uniform float moon_size = 0.05;
uniform float moon_glow = 0.4;
uniform float moon_angle = 0.0;
uniform float moon_altitude = 0.6;

// Last Day supplies the same ephemeris as the world clock. The addon
// preview can still use its own lights and procedural objects.
uniform bool astronomical_sky = false;
uniform vec3 sun_direction = vec3(0.0,1.0,0.0);
uniform vec4 sun_tint : source_color = vec4(1.0);
uniform float twilight = 0.0;
uniform sampler2D stellar_atlas : source_color, filter_linear_mipmap, repeat_enable;
uniform mat3 sky_to_j2000;
uniform float star_visibility = 0.0;
uniform sampler2D lunar_albedo : source_color, filter_linear_mipmap, repeat_disable;
uniform mat3 moon_frame;
uniform vec3 moon_light;
uniform float moon_radius = 0.0045;
uniform float moon_visibility = 0.0;

uniform sampler2D cloud_texture;
uniform sampler2D cloud_texture2;
uniform float cloud_uv_scale = 1.0;
uniform float cloud_uv_scale2 = 1.3;
uniform float small_cloud_cover = 0.45;
uniform float large_cloud_cover = 0.35;
uniform vec3 cloud_inner_colour = vec3(1,1,1);
uniform vec3 cloud_outer_colour = vec3(0.7,0.72,0.75);
uniform float cloud_speed = 0.008;
uniform float cloud_lighting = 0.7;

uniform bool volumetric_clouds = false;
uniform float volumetric_clouds_density = 0.3;
uniform float volcloud_min_steps = 8.0;
uniform float volcloud_max_steps = 28.0;

uniform float wind_direction = 0.0;
uniform float wind_strength = 0.4;
uniform float cloud_time = 0.0;
uniform vec3 cloud_displacement = vec3(0.0);
uniform float rain_intensity = 0.0;
uniform float lightning_intensity = 0.0;
uniform float fog_intensity = 0.0;
uniform vec3 season_tint = vec3(1,1,1);
uniform float atmosphere_depth = 1.0;
uniform bool output_reflection = false;

uniform float lod_factor = 0.0;
uniform float cloud_lod_factor = 0.5;
uniform float star_lod_factor = 0.3;
uniform float atmosphere_lod_factor = 0.6;

// === TCA 1.3 新增 ===
uniform float day_cycle : hint_range(0.0, 1.0) = 0.5;
uniform float cloud_shadow_strength = 0.4;
uniform float moon_cloud_illumination = 0.25;
uniform vec3 rain_sky_tint = vec3(0.25, 0.3, 0.4);
uniform vec3 rain_cloud_tint = vec3(0.4, 0.42, 0.46);
uniform float fog_depth_falloff = 0.4;
uniform float sunrise_haze = 0.3;
uniform float night_sky_brightness = 0.15;

float hash(vec2 p){return fract(sin(dot(p,vec2(127.1,311.7)))*43758.5453);}

float cloud_hash(vec3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

float cloud_noise_3d(vec3 p) {
    vec3 cell = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(mix(cloud_hash(cell), cloud_hash(cell + vec3(1,0,0)), f.x),
            mix(cloud_hash(cell + vec3(0,1,0)), cloud_hash(cell + vec3(1,1,0)), f.x), f.y),
        mix(mix(cloud_hash(cell + vec3(0,0,1)), cloud_hash(cell + vec3(1,0,1)), f.x),
            mix(cloud_hash(cell + vec3(0,1,1)), cloud_hash(cell + vec3(1,1,1)), f.x), f.y), f.z);
}

float cloud_fbm(vec3 p) {
    float value = 0.0;
    float weight = 0.5;
    for (int i = 0; i < 5; i++) {
        value += weight * cloud_noise_3d(p);
        p = p * 2.03 + vec3(11.3, 7.1, 3.7);
        weight *= 0.5;
    }
    return value;
}

float star_field(vec2 uv,float time){
    float stars=0.0;
    float density_adj = mix(star_density, star_density * star_lod_factor, lod_factor);
    vec2 grid=floor(uv*density_adj);
    vec2 fract_uv=fract(uv*density_adj);
    for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++){
        vec2 n=vec2(float(i), float(j));
        float rand=hash(grid+n);
        float size=0.002*(0.5+rand*1.5);
        float twinkle=0.5+0.5*sin(time*star_twinkle_speed+rand*100.0);
        vec2 diff=fract_uv-n-0.5;
        float dist=length(diff);
        if(dist<size){stars+=(1.0-smoothstep(0.0,size,dist))*(0.6+rand*0.6)*twinkle;}
    }
    return clamp(stars,0.0,1.0);
}

float rayleigh_phase(float cos_theta){return(3.0/(16.0*3.14159))*(1.0+cos_theta*cos_theta);}
float mie_phase(float cos_theta,float g){return(1.0-g*g)/(4.0*3.14159*pow(1.0+g*g-2.0*g*cos_theta,1.5));}

vec3 atmospheric_scattering(vec3 ray_dir,vec3 sun_dir,float sun_angle_deg){
    float rayleigh_adj = mix(rayleigh_scatter, rayleigh_scatter * atmosphere_lod_factor, lod_factor);
    float mie_adj = mix(mie_scatter, mie_scatter * atmosphere_lod_factor, lod_factor);
    float cos_theta=dot(ray_dir,sun_dir);
    float rayleigh=rayleigh_phase(cos_theta)*rayleigh_adj;
    float mie=mie_phase(cos_theta,mie_g)*mie_adj;
    float sunset_factor=clamp(1.0-abs(sun_angle_deg)/30.0,0.0,1.0);
    vec3 sun_set_col=sunset_color*sunset_factor*sunset_factor;
    return (rayleigh*vec3(0.95,0.82,0.68)+mie*vec3(0.98,0.94,0.85))*(1.0+sun_set_col);
}

vec3 volumetric_cloud(vec3 ray_dir,vec3 sun_dir,float time){
    if(!volumetric_clouds)return vec3(0.0);
    // Only render volumetric clouds high in the sky
    if(ray_dir.y <= 0.0) return vec3(0.0);
    float density=0.0;
    int steps = int(mix(volcloud_min_steps, volcloud_max_steps, 1.0 - lod_factor));
    for(int i=0;i<int(volcloud_max_steps);i++){
        if(i>=steps)break;
        float t=float(i)/float(steps);
        vec3 pos=ray_dir*t*80.0;
        vec3 cloud_pos=pos*0.15+vec3(time*0.04,0.0,time*0.02);
        float noise=sin(cloud_pos.x*0.7)*cos(cloud_pos.z*0.5);
        noise+=sin(cloud_pos.x*2.0)*cos(cloud_pos.z*1.8)*0.5;
        noise=clamp(noise*0.6+0.3,0.0,1.0);
        density+=noise*(1.0-t)*0.03;
    }
    density*=volumetric_clouds_density;
    float sun_facing=max(0.0,dot(ray_dir,sun_dir));
    vec3 cloud_color=vec3(0.95,0.92,0.88)*(0.6+0.5*sun_facing);
    return cloud_color*density*smoothstep(0.02, 0.25, ray_dir.y);
}

vec3 observed_sky(vec3 ray, vec3 daylight) {
    float horizon = exp(-5.0 * max(ray.y, 0.0));
    float facing = clamp(0.5 + 0.5 * dot(ray, sun_direction), 0.0, 1.0);
    float west_east = pow(facing, 7.0);
    float solar = smoothstep(-0.03, 0.12, sun_direction.y);
    vec3 airglow = mix(vec3(.0009,.0017,.0045), vec3(.005,.009,.016), horizon);
    airglow += vec3(.0025,.0045,.008) * moon_cloud_illumination;
    vec3 result = mix(airglow, daylight, day_cycle * mix(.18,1.0,solar));
    // Only the horizon in the direction of the Sun retains a warm afterglow.
    vec3 dusk = mix(vec3(.011,.028,.075), vec3(.12,.062,.064), horizon);
    result += twilight * (dusk + vec3(.72,.195,.047) * west_east * horizon);
    float angle = degrees(length(ray - sun_direction));
    if (sun_direction.y > -0.005 && ray.y > 0.0 && angle < sun_glow_size) {
        float disk = 1.0 - smoothstep(sun_disk_size-.035, sun_disk_size+.035, angle);
        float halo = pow(1.0 - angle / sun_glow_size, 4.0);
        result += sun_tint.rgb * (disk * 12.0 + halo * (.25 + solar));
    }
    vec3 stars = vec3(0.0);
    if (star_visibility > 0.0) {
        // Trace the apparent elevation back through standard refraction.
        // 1 arcminute * cot(altitude), flattening near the horizon.
        float h = max(0.0,ray.y);
        float bend = .00029 / (h + .030 / (1.0 + 15.0*h));
        vec3 eq = sky_to_j2000 * normalize(ray - vec3(0.0,bend,0.0));
        float ra = atan(eq.y,eq.x);
        float dec = atan(eq.z,length(eq.xy));
        vec2 uv = vec2(.5 - ra/TAU, .5 - dec/PI);
        // The map already stretches each source in RA by 1/cos(dec).
        // UV derivatives smear Polaris and the RA wrap into long streaks.
        // Filter by the angular footprint of a pixel on the unit sphere.
        float pixel = max(length(dFdx(eq)),length(dFdy(eq)));
        float lod = log2(max(1.0,pixel * float(textureSize(stellar_atlas,0).x) / TAU));
        stars = textureLod(stellar_atlas,uv,lod).rgb * star_visibility * smoothstep(.015,.30,ray.y);
    }
    if (moon_visibility > 0.0) {
        // Lunar east/north in disc radii. Light the facing hemisphere rather
        // than sliding a second opaque circle over a billboard.
        vec3 local = ray * moon_frame;
        vec2 p = local.xy / moon_radius;
        float r = length(p);
        float pixel = clamp(max(length(dFdx(p)),length(dFdy(p))), .002, 1.0);
        float transmission = moon_visibility * smoothstep(0.0,.001,ray.y);
        if (local.z < 0.0 && r < 28.0) {
            float phase = .5 + .5 * moon_light.z;
            float air = smoothstep(0.0,.28,-moon_frame[2].y);
            vec3 tint = mix(vec3(.77,.285,.09),vec3(.98,.965,.9),sqrt(air));
            float glow = exp(-r*.18)*.016 + exp(-max(r,1.0)*1.6)*.14;
            result += tint * transmission * glow * phase * phase * (1.0 - day_cycle);
            if (r < 1.0 + pixel) {
                vec3 normal = vec3(p, sqrt(max(0.0, 1.0-dot(p,p))));
                float incidence = dot(normal, moon_light);
                float edge = 1.0-smoothstep(1.0-.5*pixel,1.0+.5*pixel,r);
                stars *= 1.0-edge;
                float lit = smoothstep(-.45*pixel,.45*pixel,incidence);
                vec2 uv = .5 + vec2(.5,-.5)*p;
                vec3 albedo = textureLod(lunar_albedo,uv,max(0.0,log2(256.0*pixel))).rgb;
                float radiance = lit * (.28 + .72*sqrt(max(incidence,0.0)));
                float earthshine = .008 * (1.0-phase) * (1.0-day_cycle);
                result += albedo * tint * transmission * edge *
                    (radiance * mix(2.95,.80,day_cycle) + earthshine);
            }
        }
    }
    return result + stars;
}

void sky(){
    float v_angle=acos(clamp(EYEDIR.y,-1.0,1.0));
    float c=(1.0-v_angle/(3.14159*0.5));
    float t1=clamp(1.0-pow(1.0-c,1.0/sky_curve),0.0,1.0);
    float t2=clamp(c*2.0,0.0,1.0);
    vec3 sky=mix(sky_horizon_color.rgb,sky_mid_color.rgb,t2);
    sky=mix(sky,sky_top_color.rgb,t1);
    sky*=sky_energy;

    // === TCA 1.3 昼夜色温 ===
    float day = day_cycle;
    float night = 1.0 - day;
    if (!astronomical_sky) {
        sky = mix(sky, sky * 0.15 + vec3(0.0,0.01,0.03), night);
    }
    
    vec3 sun_dir=vec3(0.0);
    float sun_angle_deg=0.0;
    bool has_sun=false;
    float sun_alt = 0.0;
    
    if (astronomical_sky) {
        sun_dir = sun_direction;
        sky = observed_sky(EYEDIR,sky);
    } else if(LIGHT0_ENABLED){
        sun_dir=LIGHT0_DIRECTION;
        sun_angle_deg=degrees(acos(clamp(dot(sun_dir,EYEDIR), -1.0, 1.0)));
        sun_alt = clamp(sun_dir.y * 2.0 + 0.5, 0.0, 1.0);
        has_sun=true;
        
        // === 日出雾霭 ===
        float sunrise = smoothstep(0.0, 0.3, 1.0 - sun_alt);
        sky += sunset_color * sunrise * sunrise_haze;
        
        if(sun_angle_deg<sun_glow_size){
            float sun_falloff=pow(1.0-sun_angle_deg/sun_glow_size,3.0);
            sky+=LIGHT0_COLOR*LIGHT0_ENERGY*sun_falloff;
        }
        // Visible sun disk (dimmed by clouds later via cloud_shadow)
        if(sun_angle_deg < sun_disk_size){
            float disk = 1.0 - smoothstep(sun_disk_size * 0.6, sun_disk_size, sun_angle_deg);
            sky += LIGHT0_COLOR * LIGHT0_ENERGY * disk;
        }
    }
    if(has_sun){
        float scat_int=sun_glow_intensity*clamp(1.0-sun_angle_deg/60.0,0.0,1.0);
        sky+=atmospheric_scattering(EYEDIR,sun_dir,sun_angle_deg)*scat_int;
        if(sun_angle_deg>0.5&&sun_angle_deg<6.0){
            float sunset=1.0-abs(sun_angle_deg-3.0)/3.0;
            sky+=sunset_color*sunset*sunset_intensity*0.3;
        }
    }
    
    c=(v_angle-3.14159*0.5)/(3.14159*0.5);
    float gt1=clamp(1.0-pow(1.0-c,1.0/ground_curve),0.0,1.0);
    float gt2=clamp(c*1.5,0.0,1.0);
    vec3 ground=mix(ground_horizon_color.rgb,ground_mid_color.rgb,gt2);
    ground=mix(ground,ground_bottom_color.rgb,gt1);
    ground*=ground_energy;
    
    // Sample directions on a distant dome. No plane near the camera, no
    // division by elevation and no repeated texture strips at the horizon.
    vec3 cloud_offset = -cloud_displacement;
    vec3 cloud_offset2 = -cloud_displacement * 0.4 + vec3(31.7, 0.0, 17.3);
    float coverage = clamp((small_cloud_cover + large_cloud_cover) * 0.5, 0.0, 1.0);
    float cloud_noise = cloud_fbm(EYEDIR * cloud_uv_scale * 3.0 + cloud_offset);
    float cloud_noise2 = cloud_fbm(EYEDIR * cloud_uv_scale * 1.6 + cloud_offset2);
    cloud_noise = mix(cloud_noise, cloud_noise * 0.6 + cloud_noise2 * 0.4, 0.5);
    float threshold = mix(0.75, 0.24, coverage);
    float clouds = smoothstep(threshold - 0.08, threshold + 0.12, cloud_noise);
    clouds *= smoothstep(0.0, 0.15, coverage);
    // Fade at the horizon while keeping clouds visible from the player camera.
    float cloud_elevation = smoothstep(0.03, 0.32, max(EYEDIR.y, 0.0));
    clouds *= cloud_elevation;

    float sun_facing=max(0.0,dot(EYEDIR,sun_dir));
    float cloud_brightness=0.8+0.3*sun_facing*cloud_lighting;
    cloud_brightness *= mix(0.0, 1.0, day);
    
    // === TCA 1.3 云层阴影遮挡太阳 ===
    float cloud_shadow = 1.0 - clouds * cloud_shadow_strength * (1.0 - night);
    sky *= cloud_shadow;
    
    vec3 cloud_color=mix(cloud_inner_colour,cloud_outer_colour,smoothstep(0.3, 0.75, cloud_noise))*cloud_brightness;
    
    // === TCA 1.3 雨天云层变灰 ===
    cloud_color = mix(cloud_color, rain_cloud_tint * mix(0.0, 1.0, day) * mix(1.15, 0.65, cloud_noise), rain_intensity * 0.8);
    if (astronomical_sky) {
        float lunar = pow(max(0.0,dot(EYEDIR,-moon_frame[2])),12.0);
        float sheen = (.3 + lunar) * moon_cloud_illumination;
        vec3 night_cloud = vec3(.0014,.0026,.0045) + vec3(.015,.023,.04)*sheen;
        night_cloud *= mix(1.3,.45,smoothstep(.35,.82,cloud_noise));
        vec3 dusk_cloud = vec3(.034,.045,.085) + vec3(.21,.073,.024)*pow(sun_facing,4.0);
        cloud_color *= mix(.16,1.0,smoothstep(-.03,.12,sun_dir.y));
        cloud_color += night_cloud * night + dusk_cloud * twilight;
        clouds = max(clouds, smoothstep(.85,1.0,coverage)*cloud_elevation);
    }

    sky=mix(sky,cloud_color,clouds);
    sky+=volumetric_cloud(EYEDIR,sun_dir,TIME);
    
    // === TCA 1.3 雨天天空染色 ===
    sky = mix(sky, rain_sky_tint * mix(0.025, 1.0, day), rain_intensity * 0.3);
    
    // === TCA 1.3 雾深度融合 ===
    // Disabled: this was causing a gray layer near the horizon
    // float fog_fall = pow(1.0 - EYEDIR.y, fog_depth_falloff);
    // sky=mix(sky,vec3(0.6,0.65,0.7),fog_intensity * fog_fall);
    
    sky*=season_tint;
    ground*=season_tint;
    
    if(stars_enabled && !astronomical_sky){
        float star_vis=clamp((sun_angle_deg-5.0)/20.0,0.0,1.0);
        star_vis=1.0-star_vis;
        star_vis=0.2+0.8*star_vis;
        star_vis *= night;
        if(star_vis>0.05){
            vec2 star_uv = vec2(atan(EYEDIR.x, EYEDIR.z), asin(EYEDIR.y)) / (2.0 * 3.14159);
            star_uv.x = fract(star_uv.x + 0.5);
            star_uv.y = star_uv.y + 0.5;
            float stars=star_field(star_uv * star_uv_scale, TIME);
            sky+=star_color.rgb*stars*star_vis;
        }
    }
    
    if(moon_enabled && !astronomical_sky){
        float moon_vis = night;
        if(moon_vis > 0.05){
            vec2 moon_sphere = vec2(atan(EYEDIR.x, EYEDIR.z), asin(EYEDIR.y)) / 3.14159;
            moon_sphere.x = moon_sphere.x * 0.5 + 0.5;
            moon_sphere.y = moon_sphere.y * 0.5 + 0.5;
            
            vec2 moon_dir = vec2(cos(moon_angle), sin(moon_angle));
            vec2 moon_pos = moon_dir * (1.0 - moon_altitude);
            moon_pos = moon_pos * 0.5 + 0.5;
            
            float dist = distance(moon_sphere, moon_pos);
            float moon_val = 1.0 - smoothstep(0.0, moon_size, dist);
            float moon_glow_val = moon_glow * (1.0 - smoothstep(moon_size, moon_size * 3.0, dist));
            sky += moon_color.rgb * (moon_val + moon_glow_val) * moon_vis;
        }
    }
    
    // The sky must own the horizon. Ground colour only appears when looking
    // below it; mixing ground at y=0 produced a dark horizontal lid.
    float horizon_blend=smoothstep(-0.16, 0.025, EYEDIR.y);
    COLOR=mix(ground,sky,horizon_blend);
    COLOR += vec3(0.75, 0.82, 1.0) * lightning_intensity * 0.4;
    
    // Disabled atmosphere haze - was causing gray layer
    // float atmosphere_factor=clamp(1.0-EYEDIR.y,0.0,1.0);
    // float atmosphere_adj = mix(atmosphere_depth, atmosphere_depth * atmosphere_lod_factor, lod_factor);
    // vec3 atmosphere=vec3(0.55,0.65,0.78)*atmosphere_factor*atmosphere_adj*mix(0.05, 1.0, day);
    // COLOR.rgb=mix(COLOR.rgb,atmosphere,atmosphere_factor*0.12);
    
    if(output_reflection)COLOR.rgb=sky;
}
