shader_type sky;

// A low sun on the parked aircraft only. The flight environment keeps
// its original sky, exposure, reflections and visibility.
uniform sampler2D cloud_map : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 toward_sun;

void sky() {
	vec3 d = EYEDIR;
	float u = 0.5 + atan(d.x, -d.z + 0.000001) / TAU;
	float v = 1.0 - asin(clamp(d.y, 0.0, 1.0)) * (2.0 / PI);
	vec3 air = textureLod(cloud_map, vec2(u, clamp(v, 0.001, 0.999)), 0.0).rgb;
	float height = smoothstep(0.0,0.34,d.y);
	float r = length(d - toward_sun);
	float glare = exp(-r * 4.7);
	float highlight = smoothstep(0.38,1.0,air.r);
	vec3 cool = air * vec3(0.43,0.54,0.63);
	vec3 haze = mix(vec3(0.39,0.47,0.53),vec3(1.0,0.67,0.39),glare);
	vec3 sky_light = mix(haze, cool, 0.44 + 0.56 * height);
	sky_light += vec3(1.0,0.69,0.41)*highlight*(0.13+0.50*glare);
	float disc = 1.0-smoothstep(0.011,0.012,r);
	float bloom = 0.44*glare + 0.5*exp(-r*22.0) + disc*2.0;
	COLOR = sky_light + vec3(1.0,0.73,0.44)*bloom;
}
