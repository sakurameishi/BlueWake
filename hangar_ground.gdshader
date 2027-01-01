shader_type spatial;
render_mode diffuse_burley;

uniform bool paved;
uniform float track_half_width;
uniform float track_angle;
varying vec2 ground;

void vertex() {
	ground = VERTEX.xz;
}

float hash2(vec2 p) {
	vec3 v = fract(p.xyx * vec3(0.1031, 0.1030, 0.0973));
	v += dot(v, v.yzx + 33.33);
	return fract((v.x + v.y) * v.z);
}

float grain(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1., 0.)), f.x),
		mix(hash2(i + vec2(0., 1.)), hash2(i + 1.), f.x), f.y);
}

void fragment() {
	float span = length(fwidth(ground));
	float stain = grain(ground * 0.7);
	float grit = (grain(ground * 25.) - 0.5) * (1.0 - smoothstep(0.012, 0.065, span));
	float brightness = 0.83 + 0.22 * stain + 0.18 * grain(ground * 3.8) + 0.32 * grit;
	if (paved) {
		vec2 bricks = ground * vec2(3.5, 5.5);
		bricks.x += mod(floor(bricks.y), 2.0) * .5;
		vec2 edge = abs(fract(bricks) - .5);
		float joint = smoothstep(.404, .5, max(edge.x, edge.y));
		brightness += ((hash2(floor(bricks))-.5)*.24 - .27 * joint) * (1.0-smoothstep(.03, .16, span));
	}
	vec2 right = vec2(cos(track_angle), -sin(track_angle));
	float across = dot(ground, right);
	float behind = dot(ground, vec2(-right.y, right.x));
	float tracks = (1.0 - smoothstep(.16, .30, abs(abs(across) - track_half_width))) *
		smoothstep(-3., -1.8, behind) * (1.0 - smoothstep(8., 15., behind));
	brightness *= 1.0 - tracks * (.23 + .14 * sin(behind * 41. + abs(across)*2.));
	brightness *= .35 + .65 * smoothstep(.64, 1.12, length(vec2(across*.59, behind*.30)));
	ALBEDO = COLOR.rgb * brightness;
	ROUGHNESS = .78 + grit * .15;
}
