shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
global uniform bool bw_high_detail;
uniform vec2 bridge_center;
uniform vec2 bridge_axis;
varying vec2 p;
void vertex(){
	p=VERTEX.xz;
	// The water is 53 mm above the ground. At aerial distances that
	// projects to less than one depth step on a compatibility renderer.
	// Add three 24-bit steps in reversed Z without moving the shoreline.
	vec4 clip=PROJECTION_MATRIX*(MODELVIEW_MATRIX*vec4(VERTEX,1.));
	clip.z+=clip.w*smoothstep(150.,520.,clip.w)*0.00000036;
	POSITION=clip;
}
void fragment(){
	// The low deck spans 83 x 22.4 m. Leave a narrow overlap under the
	// parapets but never let the depth bias bring water above the roadway.
	vec2 offset=p-bridge_center;
	if(abs(dot(offset,bridge_axis))<41.4 && abs(dot(offset,vec2(-bridge_axis.y,bridge_axis.x)))<10.8)discard;
	vec2 q=vec2(p.x+p.y*.27,p.y-p.x*.26);
	float s=sin(q.x*2.4+q.y*.44+TIME*.73+sin(q.y*1.45));
	float t=sin(q.y*5.8+TIME*1.7+q.x*.21+s);
	float near=1.0-smoothstep(.1,1.7,length(fwidth(p)));
	float sparkle=pow(max(0.,t*s),6.0)*near;
	float swell=sin(q.x*.28+TIME*.17)*(1.-smoothstep(3.,11.,fwidth(q.x)));
	ALBEDO=mix(vec3(.036,.062,.062),vec3(.078,.115,.121),.43+.2*s*near+.15*swell)+sparkle*.082;
	if(bw_high_detail){
		// The camera can roll through 360 degrees. Keep reflected ripples
		// in river space so that their crests stay fixed to the current.
		float small=sin(q.x*13.4+q.y*6.7+s+TIME*2.3)*(1.-smoothstep(.03,.39,length(fwidth(p))));
		vec3 slope=vec3(.054*s+.02*small,0.,.07*t-.034*small);
		NORMAL=normalize(NORMAL+mat3(VIEW_MATRIX)*slope*near);
		float sheen=pow(1.-clamp(dot(NORMAL,VIEW),0.,1.),4.);
		ALBEDO+=vec3(.044,.055,.068)*sheen+vec3(.015,.018,.012)*(.5+.5*s*near);
		EMISSION=vec3(.012,.028,.030)+vec3(.028,.035,.041)*sheen;
	}else{
		NORMAL=normalize(NORMAL+vec3(s*.07,t*.08,s*t*.05)*near);
	}
	ROUGHNESS=.32;
	SPECULAR=.35;
	if(bw_high_detail){
		ROUGHNESS=.53+.065*t*near;
		SPECULAR=.11;
	}
}
