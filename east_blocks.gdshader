shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
// Distant blocks share a mesh. Generate windows in metres and filter them
// over their pixel footprint instead of submitting a quad per pane.
varying vec2 plane;
varying float pitch;
void vertex() {
	vec3 n = abs(NORMAL);
	pitch = n.y;
	plane = n.y > .55 ? VERTEX.xz : vec2(n.x > n.z ? VERTEX.z : VERTEX.x, VERTEX.y - 35.);
}
void fragment() {
	vec3 tint = COLOR.rgb;
	if(!OUTPUT_IS_SRGB) { tint = pow(tint, vec3(2.2)); }
	vec2 grid = plane / vec2(3.65, 3.48);
	vec2 d = clamp(fwidth(grid),vec2(.005),vec2(.45));
	vec2 pane = abs(fract(grid)-.5);
	vec2 window = vec2(1.) - smoothstep(vec2(.19,.27)-d,vec2(.19,.27)+d,pane);
	float soot = fract(dot(floor(grid),vec2(.217,.783)));
	float trim = 1.-smoothstep(.0,.065+d.y,.5-pane.y);
	float sides = 1.04 + trim*.11 - window.x*window.y*(.40+.29*soot);
	float tile = fract(plane.x*.23 + plane.y*.08);
	float roof = .82 + .16*pitch + .10*tile*(1.-smoothstep(.09,.34,d.x));
	ALBEDO = tint * (pitch > .55 ? roof : sides);
	ROUGHNESS = .94;
}
