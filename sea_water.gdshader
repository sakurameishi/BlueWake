shader_type spatial;
render_mode cull_disabled, diffuse_lambert, ambient_light_disabled, specular_disabled, fog_disabled;
global uniform bool bw_high_detail;

uniform sampler2D cloud_map : source_color, filter_linear_mipmap, repeat_enable;
// RG is the wave gradient, B is the signed height remapped to [0, 1],
// A breaks up the short-lived crests.  Keep this texture in linear space.
uniform sampler2D swell : filter_linear_mipmap, repeat_enable;
uniform vec3 toward_sun;
uniform float elapsed;
uniform bool economy = false;
// The radial grid follows the eye. Use simulation coordinates for the wave
// phase so that the water keeps moving under the ship as the origin shifts.
uniform vec3 simulation_eye;
varying vec3 point_at_sea;

void vertex() {
	vec2 p = VERTEX.xz + simulation_eye.xz;
	float range_xz = length(VERTEX.xz);
	float a = sin(dot(vec2(0.043, -0.112), p) + elapsed * 0.944);
	float b = sin(dot(vec2(-0.112, -0.184), p) + elapsed * 1.344);
	float c = textureLod(swell, p / 76.0 + elapsed * vec2(-0.009, 0.032), 1.0).b;
	// The coarse grid is deliberately flat outside the near patch.
	float height = (a * 0.24 + b * 0.13) * (1.0 - smoothstep(140.0, 420.0, range_xz));
	height += (c - 0.33) * 0.81 * (1.0 - smoothstep(45.0, 200.0, range_xz));
	VERTEX.y = height;
	point_at_sea = vec3(p.x, height, p.y);
}

void fragment() {
	vec3 to_eye = simulation_eye - point_at_sea;
	float dist = max(length(to_eye), 0.01);
	vec3 eye = to_eye / dist;
	vec2 p = point_at_sea.xz;
	vec2 t = elapsed * vec2(-0.009, 0.032);
	// The full wave stack remains under the aircraft and along the
	// ship. Use filtered swell and a broad sky reflection offshore.
	float offshore = economy ? smoothstep(80.0, 175.0, dist) : 0.0;
	vec4 ground_swell = texture(swell, p / 282.0 + t * 0.62);
	vec4 main_wind = texture(swell, p / 76.0 + t);
	vec4 chop = vec4(0.5, 0.5, 0.35, 0.5);
	vec4 ripple = vec4(0.5);
	vec4 long_wind = vec4(0.5, 0.5, 0.33, 0.5);
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);
	if (offshore < 1.0) {
		chop = mix(textureGrad(swell, p.yx / 17.5 + t.yx * 1.89,dx.yx/17.5,dy.yx/17.5),chop,offshore);
		ripple = mix(textureGrad(swell, p / 3.64 + t * 3.37,dx/3.64,dy/3.64),ripple,offshore);
		long_wind = mix(textureGrad(swell, p.yx / 1210.0 + t.yx * 0.16,dx.yx/1210.0,dy.yx/1210.0),long_wind,offshore);
	}

	vec2 slope = (ground_swell.rg - 0.5) * 0.30 + (main_wind.rg - 0.5) * 0.56;
	slope += (chop.gr - 0.5) * 0.53 + (ripple.rg - 0.5) * 0.42;
	slope += (long_wind.gr - 0.5) * 0.19;
	float spray=0.0;
	if(bw_high_detail){
		// Optical-scale capillaries disappear into the mip chain before
		// they can alias at low grazing angles or during a fast roll.
		vec2 capillary=vec2(p.x*.82+p.y*.42,p.y*.82-p.x*.42);
		vec4 cap=texture(swell,capillary/1.42+elapsed*vec2(.074,-.083));
		float detail=1.0-smoothstep(.018,.21,max(length(dx),length(dy)));
		slope+=(cap.rg-.5)*.26*detail;
		spray=(cap.a-.5)*detail;
	}
	vec3 n = normalize(vec3(slope.x, 1.0, slope.y));
	float facing = clamp(dot(eye, n), 0.0, 1.0);
	float fresnel = 0.056 + 0.80 * pow(1.0 - facing, 4.35);
	vec3 reflected = reflect(-eye, n);
	float u = 0.5 + atan(reflected.x, -reflected.z + 0.000001) / TAU;
	float v = 1.0 - (2.0 / PI) * asin(clamp(abs(reflected.y), 0.016, 0.992));
	vec3 sky = textureLod(cloud_map, vec2(u, clamp(v, 0.025, 0.979)), 4.0).rgb;
	float ridges = ground_swell.b * 0.25 + main_wind.b * 0.40 + chop.b * 0.15 + long_wind.b * 0.20;
	vec3 deep = vec3(0.018, 0.117, 0.202);
	vec3 lit = vec3(0.038, 0.310, 0.397);
	float scattering = clamp(ridges + dot(n, toward_sun) * 0.48 - 0.078, 0.0, 1.0);
	vec3 base = mix(deep, lit, scattering);
	base += (long_wind.b - 0.33) * vec3(0.004, 0.036, 0.046);
	vec3 water = mix(base, sky * vec3(0.78, 0.88, 0.955), fresnel);

	// Whitecaps ride only the steepest overlapping crests.
	float peak = main_wind.b + 0.43 * (chop.b - 0.35) + 0.21 * (ripple.a - 0.5);
	float foam = smoothstep(0.812, 1.035, peak) * (0.32 + 0.65 * chop.a);
	if(bw_high_detail){
		float broken=smoothstep(.74,1.04,peak+spray*.29);
		foam=max(foam,broken*(.36+.50*ripple.a));
		float backlight=pow(max(0.,dot(-eye,toward_sun)),3.);
		water+=vec3(.018,.13,.102)*backlight*smoothstep(.38,.73,ridges);
	}
	water = mix(water, vec3(0.80, 0.89, 0.91), foam);
	float alignment = clamp(dot(reflected, toward_sun), 0.0, 1.0);
	float sun_path = pow(alignment, 68.0) * 0.23 + pow(alignment, 640.0) * 1.52;
	if(bw_high_detail){
		float fade=1.-smoothstep(170.,820.,dist);
		sun_path+=pow(alignment,1340.)*.43*fade*(1.-foam);
	}
	water += vec3(1.0, 0.875, 0.645) * sun_path;

	// Give close passes a crisp dark-blue surface and blend distant water
	// into the same layer of salt haze as the ship silhouettes.
	float fog = 1.0 - exp(-dist * (bw_high_detail ? 0.000048 : 0.000058));
	fog = mix(fog, 1.0, smoothstep(17500.0, 30500.0, dist));
	float halo = max(dot(-eye, toward_sun), 0.0);
	vec3 haze = vec3(0.741, 0.816, 0.851) + vec3(0.063, 0.031, 0.012) * halo * halo;
	water = mix(water, haze, fog);
	// Split light between sea scatter and direct sun to receive vessel
	// shadows while preserving blue light below the shadowed hull.
	ALBEDO = water * 0.64;
	EMISSION = water * vec3(0.635, 0.657, 0.685);
	ROUGHNESS = 1.0;
}
