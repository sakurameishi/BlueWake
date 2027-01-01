shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
varying vec2 p;
void vertex(){
	p=VERTEX.xz;
}
void fragment(){
	vec2 q=vec2(p.x+p.y*.27,p.y-p.x*.26);
	float s=sin(q.x*2.4+q.y*.44+TIME*.73+sin(q.y*1.45));
	float t=sin(q.y*5.8+TIME*1.7+q.x*.21+s);
	float near=1.0-smoothstep(.1,1.7,length(fwidth(p)));
	float sparkle=pow(max(0.,t*s),6.0)*near;
	ALBEDO=mix(vec3(.036,.062,.062),vec3(.078,.115,.121),.43+.2*s*near+.15*sin(q.x*.28+TIME*.17))+sparkle*.082;
	NORMAL=normalize(NORMAL+vec3(s*.07,t*.08,s*t*.05)*near);
	ROUGHNESS=.32;
	SPECULAR=.35;
}
