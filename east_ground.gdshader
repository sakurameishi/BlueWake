shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform sampler2D grain : filter_linear_mipmap,repeat_enable;
uniform sampler2D paths : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform bool city=false;
uniform vec4 base0;
uniform vec4 base1;

vec3 runway(vec3 land,vec4 field,vec2 p,float grit,float aa){
	vec2 diff=p-field.xy;
	vec2 q=abs(vec2(dot(diff,field.zw),dot(diff,vec2(-field.w,field.z))));
	if(q.x>210.||q.y>590.) return land;
	float grass=smoothstep(190.,208.,q.x)+smoothstep(552.,588.,q.y);
	vec3 ground=mix(vec3(.308,.327,.211)*(.54+grit),land,clamp(grass,0.,1.));
	float edge=max(q.x-33.,q.y-538.);
	float track=1.-smoothstep(.6,2.7+aa,abs(q.x-1.7));
	float line=1.-smoothstep(.26,.36+aa,abs(q.x-31.7));
	float numbers=(1.-smoothstep(.35,.45+aa,abs(q.y-501.)))*step(q.x,28.);
	float bars=step(490.,q.y)*step(q.y,526.)*step(10.,q.x)*step(q.x,28.)*step(.43,fract(q.x/3.));
	float stripe=max(line,max(numbers,bars));
	vec3 pavement=mix(vec3(.424,.356,.267)*(.56+.9*grit-.13*track),vec3(.822,.796,.677),stripe);
	return mix(ground,pavement,1.-smoothstep(-1.,1.+aa,edge));
}
varying vec2 metres;

void vertex(){
	metres=VERTEX.xz;
}

void fragment(){
	vec2 p=metres;
	float aa=max(0.002,length(fwidth(p)));
	float grain_a=texture(grain,p/302.0).r;
	float grain_b=texture(grain,p.yx/35.0).r;
	float grit=texture(grain,p/5.35).r;
	float fleck=texture(grain,p.yx/1.26).r;
	float noise=0.4*grain_a+0.30*grain_b+0.30*grit;
	float road=texture(paths,(p+vec2(3840.,5376.))/vec2(7680.,9216.)).r;
	vec3 soil;
	vec3 surface;
	if(city){
		soil=mix(vec3(.22,.195,.16),vec3(.515,.451,.38),noise);
		soil*=.9+.14*step(.65,grit);
		vec2 stone=p*vec2(4.5,6.3);
		stone.x+=mod(floor(stone.y),2.0)*.5;
		vec2 f=abs(fract(stone)-.5);
		float seam=smoothstep(.38,.5,max(f.x,f.y))*(1.-smoothstep(.025,.17,aa));
		surface=vec3(.366,.35,.332)*(.7+.55*grit+.12*grain_a-.3*seam);
	}else{
		vec2 farm=vec2(p.x*.95+p.y*.30,p.y*.95-p.x*.30);
		vec2 plot=floor(farm/vec2(135.,87.));
		float crop=texture(grain,(plot+vec2(.5))/29.).r;
		float plough=sin(farm.y*8.6+grain_b*1.4)*(1.-smoothstep(.08,.43,aa));
		soil=mix(vec3(.315,.243,.165),vec3(.353,.392,.215),smoothstep(.28,.65,crop*.48+noise*.52));
		soil*=.56+.88*noise+.06*plough;
		float rut=(1.-smoothstep(.02,.13+aa*.05,abs(road-.68)));
		surface=vec3(.45,.376,.29)*(.45+.91*noise-.20*rut);
	}
	float wear=smoothstep(.30,.62,road+.18*(grain_b-.5));
	vec3 ground=mix(soil,surface,wear);
	ground=runway(ground,base0,p,noise,aa);
	ground=runway(ground,base1,p,noise,aa);
	float blast=smoothstep(.01,.55,UV2.x*(.65+.9*grit));
	vec3 spoil=vec3(.195,.142,.11)*(.43+.85*grit+.4*grain_b+.78*UV2.y);
	ALBEDO=mix(ground,spoil,blast)*(.58+.45*fleck+.39*grit);
	ROUGHNESS=.94;
}
