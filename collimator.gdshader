shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

// A real aperture clips an angular graticule. Rays are measured at the eye,
// so leaning towards the combiner moves the glass but not infinity focus.
uniform int mode = 0;
uniform bool aided = true;
uniform bool valid = true;
uniform bool ocular = false;
uniform float side_trim = 0.0;
uniform float span = 0.036;
uniform float trim = 0.0;
uniform float zoom_scale = 1.0;
uniform vec2 solution = vec2(0.0);
uniform vec2 entry = vec2(0.0);
uniform vec2 course = vec2(0.0);
uniform bool has_mark = false;
uniform bool has_course = false;
uniform sampler2D scope : source_color, filter_linear, repeat_disable;
uniform vec3 lamp : source_color = vec3(1.0,0.69,0.19);

float stroke(float dist, float width, float aa) {
	return 1.0-smoothstep(width-aa*0.45,width+aa*0.75,abs(dist));
}
float seg(vec2 p,vec2 a,vec2 b) {
	vec2 v = b-a;
	return length(p-a-v*clamp(dot(p-a,v)/max(dot(v,v),0.00000001),0.0,1.0));
}

void fragment() {
	vec2 lens = UV*2.0-1.0;
	vec2 ray = VERTEX.xy / max(-VERTEX.z,0.01);
	vec2 q = ocular ? vec2(lens.x,-lens.y)*zoom_scale : ray;
	vec2 p = q-vec2(side_trim,trim);
	float aa = max(fwidth(p.x),fwidth(p.y));
	float w = max(0.00063,aa*0.74);
	float r = length(p);
	float ink = stroke(r,w*1.52,aa);
	float r0 = mode==0 ? span : 0.029;
	if(mode<=1){
		ink = max(ink,stroke(r-r0,w,aa));
		ink = max(ink,stroke(seg(vec2(abs(p.x),p.y),vec2(r0-0.007,0.0),vec2(r0+0.021,0.0)),w,aa));
		ink = max(ink,stroke(seg(vec2(p.x,abs(p.y)),vec2(0.0,r0-0.006),vec2(0.0,r0+0.015)),w,aa));
		if(mode==0){
			ink=max(ink,stroke(length(abs(p)-vec2(0.015)),w,aa));
		}else{
			for(int i=1;i<=5;i++){
				float k = float(i);
				float width = (i==3 || i==5) ? 0.018 : 0.009;
				ink = max(ink,stroke(seg(p,vec2(-width,-0.016*k),vec2(width,-0.016*k)),w*0.88,aa));
			}
		}
	} else if(mode==2) {
		ink = max(ink,stroke(r-0.014,w,aa));
		ink = max(ink,stroke(seg(vec2(abs(p.x),p.y),vec2(0.023,0.0),vec2(0.40,0.0)),w,aa));
		ink = max(ink,stroke(seg(vec2(p.x,abs(p.y)),vec2(0.0,0.022),vec2(0.0,0.42)),w,aa));
		for(int i=-5;i<=5;i++){
			if(i!=0){
				float at = float(i)*0.024;
				float dx = abs(i)==3 ? 0.024 : 0.011;
				ink = max(ink,stroke(seg(p,vec2(-dx,at),vec2(dx,at)),w,aa));
			}
		}
	} else {
		ink = max(ink,stroke(seg(p,vec2(0,0.036),vec2(0,-0.082)),w,aa));
		ink = max(ink,stroke(seg(p,vec2(-0.15,0),vec2(0.15,0)),w,aa));
		for(int i=1;i<=6;i++){
			float x=float(i)*0.018;
			float h=i%3==0 ? 0.022 : 0.010;
			ink=max(ink,stroke(seg(vec2(abs(p.x),p.y),vec2(x,-h),vec2(x,h)),w,aa));
		}
	}
	float assist = 0.0;
	if(aided && has_mark){
		vec2 m = q-solution;
		assist=stroke((abs(m.x)+abs(m.y)-0.011)*0.7071,w*1.19,aa);
		if(mode==3 && has_course){
			assist=max(assist,stroke(seg(q,course,solution),w*0.76,aa));
			assist=max(assist,stroke(seg(q,entry,course),w,aa));
			assist=max(assist,stroke(length(q-entry)-0.007,w,aa));
			assist=max(assist,stroke(length(q-course)-0.005,w,aa));
		}
	}
	vec3 light = lamp;
	if(mode==3 && !valid) light=vec3(1.0,0.27,0.085);
	float rim=clamp(dot(lens,lens)*0.42,0.0,1.0);
	float sheen=pow(max(0.0,1.0-abs(lens.y-0.39*lens.x+0.79)*2.6),3.0);
	vec3 plate=mix(vec3(0.065,0.19,0.21),vec3(0.41,0.74,0.76),sheen);
	float alpha=0.105+0.11*rim+0.12*sheen;
	if(ocular){
		vec3 image=texture(scope,UV).rgb;
		plate=image*mix(1.02,0.48,smoothstep(0.63,1.0,length(lens)))+vec3(0.008,0.012,0.008);
		alpha=1.0;
	}
	ALBEDO=mix(mix(plate,light,ink),valid ? vec3(0.38,1.0,0.81) : vec3(1.0,0.24,0.07),assist);
	ALPHA=max(alpha,max(ink,assist));
}

