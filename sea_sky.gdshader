shader_type sky;

// A pre-integrated, upper-hemisphere cloud panorama.  Only the solar disc
// is shaded at run time, so the sky's reflection map stays cacheable.
uniform sampler2D cloud_map : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 toward_sun;
uniform bool high_detail=false;
uniform bool inland=false;
uniform vec4 horizon : source_color;

void sky() {
	vec3 d = EYEDIR;
	float u = 0.5 + atan(d.x, -d.z + 0.000001) / TAU;
	float v = 1.0 - asin(clamp(d.y, 0.0, 1.0)) * (2.0 / PI);
	vec3 air = textureLod(cloud_map, vec2(u, clamp(v, 0.001, 0.999)), 0.0).rgb;
	// Match the nautical horizon when the camera can see beyond the water.
	float below = smoothstep(0.0, 0.48, -d.y);
	air *= mix(vec3(1.0), vec3(0.14, 0.28, 0.38), below);
	float radius = length(d - toward_sun);
	float disc = 1.0 - smoothstep(0.006, 0.008, radius);
	if(high_detail){
		float zenith=smoothstep(.10,.84,d.y);
		float clear_air=1.-smoothstep(.74,.94,air.r);
		air*=mix(vec3(1.),vec3(.86,.945,1.04),clear_air*zenith);
		float aureole=exp(-radius*7.6)*.15+exp(-radius*24.)*.20;
		air+=vec3(1.,.846,.63)*aureole;
	}
	COLOR = air + vec3(1.0, 0.96, 0.81) * (disc * 2.4 + 0.075 * exp(-radius * 58.0));
	if(inland){
		COLOR=mix(horizon.rgb,COLOR,smoothstep(.012,.245,d.y));
	}
}
