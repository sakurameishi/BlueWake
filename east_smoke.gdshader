shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
global uniform bool bw_high_detail;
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
	if(bw_high_detail){
		// A fast, hot core rolls through a slower mantle. Fade at the
		// crown and the card edges before the next plume overlaps.
		vec2 advect=vec2(p.x+sin(h*7.+seed+TIME*.18)*h*.10,UV.y*1.61+TIME*.063+wave*.055);
		float billow=texture(grit,advect*.225+vec2(seed*.17,0.)).r-.5;
		float eddy=texture(grit,advect*.71+vec2(-TIME*.009,TIME*.017)).r-.5;
		float stream=texture(grit,advect.yx*2.36+vec2(eddy*.22,TIME*.039)).r-.5;
		float side=UV.x-.38-h*.21+(wave-.5)*.093+eddy*.088+stream*.028;
		float flank=1.-smoothstep(.013+.092*h,.095+.35*h+.12*billow,abs(side));
		float core=smoothstep(.21,.79,.51*curl+.49*wave+.46*billow+.34*eddy+.16*stream);
		float rim=flank*(1.-flank)*4.;
		float lit=(1.-smoothstep(-.21,.12,side))*rim;
		vec3 dark=mix(vec3(.049,.043,.036),vec3(.23,.213,.193),core);
		vec3 ash=mix(dark,vec3(.42,.39,.35),h*.64+.22*lit);
		ALBEDO=ash+vec3(.52,.167,.035)*core*(1.-smoothstep(.005,.15,h));
		ALPHA=clamp((.42+.76*core+.19*eddy)*flank*(1.-smoothstep(.23,1.,h)),0.,.87);
		ALPHA*=1.-smoothstep(.425,.5,abs(UV.x-.5));
	}
}
