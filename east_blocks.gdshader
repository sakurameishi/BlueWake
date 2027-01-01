shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
global uniform bool bw_high_detail;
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
	if (bw_high_detail) {
		float near_wall=1.-smoothstep(.045,.23,max(d.x,d.y));
		float brick=fract(dot(fract(floor(grid)*vec2(.139,.251)),vec2(11.71,17.13)));
		float glass=window.x*window.y;
		vec2 frame=vec2(1.)-smoothstep(vec2(.004),vec2(.016)+d,pane);
		float mullion=max(frame.x,frame.y);
		float sill=1.-smoothstep(.012,.035+d.y,abs(fract(grid.y)-.201));
		float streak=sin(plane.x*4.23+sin(plane.x*.93));
		float band=1.-smoothstep(.0,.041+d.y,fract(grid.y));
		sides+=near_wall*(.24*mullion*glass+.19*sill*window.x-.15*band);
		sides-=.13*brick*glass;
		sides*=1.-.10*(.5+.5*streak)*(1.-glass)*near_wall;
		float ridge=abs(fract(plane.x*3.85)-.5);
		float slate=1.-smoothstep(.04,.1+3.*d.y,fract(plane.y*2.9));
		roof*=1.+(.31*(ridge-.25)-.14*slate)*(1.-smoothstep(.006,.045,max(d.x,d.y)));
		tint=mix(tint,tint*vec3(.78,.95,1.12),glass*(1.-pitch)*brick);
	}
	ALBEDO = tint * (pitch > .55 ? roof : sides);
	ROUGHNESS = .94;
}
