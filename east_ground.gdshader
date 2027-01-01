shader_type spatial;
render_mode diffuse_lambert, specular_schlick_ggx;
global uniform bool bw_high_detail;
uniform sampler2D grain : filter_linear_mipmap_anisotropic,repeat_enable;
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
		soil*=.82+.14*smoothstep(.46,.76,grit);
		// Tiergarten, interrupted by the east-west axis and fire scars.
		float axis=p.y+.065*p.x;
		float boundary=(grain_b-.5)*23.+(grain_a-.5)*72.;
		float park=max(smoothstep(99.,145.,axis+boundary)*(1.-smoothstep(48.,88.,p.x-boundary)),
			(1.-smoothstep(-494.,-446.,p.x+boundary))*smoothstep(-88.,-34.,axis+boundary));
		float slope=smoothstep(.26,.64,grain_b*.36+grain_a*.44+grit*.20);
		vec3 verge=mix(vec3(.155,.143,.104),vec3(.31,.337,.201),slope);
		park*=smoothstep(15.,23.,abs(axis-249.)+grit*3.);
		soil=mix(soil,verge*(.57+.78*grit),park*(.61+.38*slope));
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
	float relief=0.;
	float wet=0.;
	float close=1.-smoothstep(.025,.19,aa);
	if(bw_high_detail){
		// Project stone courses and dirt into the same metric frame as
		// the road mask. Filter out details smaller than a screen pixel.
		float chips=texture(grain,(p.yx+vec2(.42,-.37))/.54).r;
		float grit_mask=smoothstep(.50,.75,fleck*.64+chips*.36);
		float fine=(chips-.5)*close;
		vec2 slab=p*vec2(4.5,6.3)+vec2(.21,.13)*(fleck-.5);
		slab.x+=mod(floor(slab.y),2.)*.5;
		vec2 stone=abs(fract(slab)-.5);
		float joint=smoothstep(.37,.495,max(stone.x,stone.y)+.19*fine)*close;
		float mineral=fract(dot(fract(floor(slab)*vec2(.311,.173)),vec2(27.17,19.41)));
		float wheel=1.-smoothstep(.022,.105+aa*.09,abs(road-.69+.06*(grit-.5)));
		float damp=smoothstep(.51,.71,grain_b*.38+grit*.42+grain_a*.20);
		wet=damp*wear*(.39+.55*wheel+.12*joint);
		ground*=1.+fine*.72+grit_mask*.16-.17*wheel*wear;
		relief=.007*fine+.012*(fleck-.5)-.019*wheel*wear;
		if(city){
			float broken=smoothstep(.54,.67,grit*.50+grain_b*.30+fleck*.20);
			vec3 debris=vec3(.465,.325,.244)*(.60+.87*chips);
			float exposed=wear*(1.-broken);
			ground*=1.+exposed*((mineral-.5)*close*.29-joint*.18);
			ground=mix(ground,debris,broken*(.3+.34*grit_mask));
			relief+=exposed*(.004*(mineral-.5)*close-.011*joint)+.021*grit_mask*broken;
		}else{
			// Thin grassy verges and irregular clods along raised wheel ruts.
			float verge=(1.-wear)*smoothstep(.05,.26,road)*smoothstep(.34,.70,grit);
			ground=mix(ground,vec3(.27,.298,.15)*(.63+fleck),verge*.6);
			relief+=(.025*grit_mask+.012*fine)*(1.-.65*wear);
		}
		ground*=mix(vec3(1.),vec3(.65,.70,.77),wet);
	}
	ground=runway(ground,base0,p,noise,aa);
	ground=runway(ground,base1,p,noise,aa);
	float blast=smoothstep(.01,.55,UV2.x*(.65+.9*grit));
	vec3 spoil=vec3(.195,.142,.11)*(.43+.85*grit+.4*grain_b+.78*UV2.y);
	ALBEDO=mix(ground,spoil,blast)*(.61+.31*fleck+.38*grit);
	ROUGHNESS=.94;
	SPECULAR=0.;
	if(bw_high_detail){
		// Terrain tiles have no tangents. Recover the surface gradient
		// from the view-space derivatives without displacing collisions.
		float height=mix(relief,.027*(grit+fleck-.9),blast);
		vec3 dx=dFdx(VERTEX);
		vec3 dy=dFdy(VERTEX);
		vec3 a=cross(dy,NORMAL);
		vec3 b=cross(NORMAL,dx);
		float det=dot(dx,a);
		vec3 grad=(a*dFdx(height)+b*dFdy(height))*sign(det)/max(.0000001,abs(det));
		NORMAL=normalize(NORMAL-grad/max(1.65,length(grad)*3.25));
		ROUGHNESS=mix(.92,.63,wet*(1.-blast));
		SPECULAR=.048+.14*wet;
	}
}
