shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D grit : filter_linear_mipmap,repeat_enable;
uniform float seed;
void vertex(){
	vec3 anchor=(MODELVIEW_MATRIX*vec4(0.,0.,0.,1.)).xyz;
	vec2 v=VERTEX.xy;
	float height=1.-UV.y;
	// Rotate the plume about its seat. The foot stays on the ground even
	// when viewed from the tactical overview.
	vec3 view=anchor+VIEW_MATRIX[1].xyz*v.y;
	view.x+=v.x+sin(height*9.+TIME*.29+seed)*height*8.;
	POSITION=PROJECTION_MATRIX*vec4(view,1.);
}
void fragment(){
	float h=1.-UV.y;
	vec2 p=vec2(UV.x+seed,UV.y+TIME*.045);
	float wave=texture(grit,p*.53).r;
	float curl=texture(grit,p*.28+wave*.13).r;
	float plume=smoothstep(.24,.78,curl*.63+wave*.37);
	float x=abs(UV.x-.38-h*.21+(wave-.5)*.18);
	float density=1.-smoothstep(.014+.09*h,.095+.34*h,x);
	ALBEDO=mix(vec3(.038,.032,.028),vec3(.143,.132,.115),plume);
	ALPHA=clamp((.32+plume)*density*(1.-smoothstep(.17,1.,h)),0.,.88);
}
