shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
global uniform bool bw_high_detail;

uniform sampler2D grain : filter_linear_mipmap,repeat_enable;
uniform sampler2D earthworks : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform bool okinawa=false;
uniform sampler2D paths : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform vec4 strip_0;
uniform vec4 strip_1;
uniform vec4 size_0;
uniform vec4 size_1;
varying vec3 island_p;
varying float rock_face;

void vertex(){
	island_p=VERTEX;
	rock_face=1.0-NORMAL.y;
}

float slab(vec2 p,vec2 span,float feather){
	vec2 d=abs(p)-span;
	return 1.0-smoothstep(-feather,feather,max(d.x,d.y));
}

vec3 volcanic(vec2 p,float d,float grass,float bluff,float broad,float rough,float m,float sand,float chips,float strata,float aa){
	float cone=1.0-smoothstep(290.0,667.0,length(p-vec2(-2476.0,3107.0))+m*92.0);
	vec3 earth=mix(vec3(0.312,0.31,0.292),vec3(0.519,0.487,0.418),broad);
	vec3 stone=mix(vec3(0.22,0.216,0.204),vec3(0.50,0.424,0.32),strata);
	vec3 scrub=mix(vec3(0.206,0.285,0.213),vec3(0.334,0.386,0.224),rough);
	vec3 cinder=mix(vec3(0.158,0.163,0.177),vec3(0.366,0.346,0.324),rough);
	vec3 terrain=mix(earth,scrub,grass);
	terrain=mix(terrain,mix(cinder,earth,0.23),cone);
	terrain=mix(terrain,stone,bluff);
	// Volcanic sand above the tide line, with a much darker damp edge.
	float beach=1.0-smoothstep(65.0,184.0,d+34.0*(m-0.5));
	terrain=mix(terrain,cinder,beach*(1.0-bluff));
	terrain*=0.57+0.43*smoothstep(1.0,16.0,d+sand*4.0);
	terrain*=0.695+0.23*m+0.14*sand+0.22*chips;

	return terrain;
}

vec3 limestone(vec2 p,float d,float grass,float bluff,float broad,float rough,float m,float sand,float chips,float strata,float aa){
	vec3 earth=mix(vec3(0.313,0.268,0.209),vec3(0.492,0.427,0.346),broad);
	vec3 stone=mix(vec3(0.29,0.281,0.241),vec3(0.74,0.687,0.56),strata);
	vec3 scrub=mix(vec3(0.147,0.243,0.177),vec3(0.327,0.401,0.236),rough);
	vec3 terrain=mix(earth,scrub,0.29+0.71*grass);
	// Cultivation follows the Bishi valley and low coastal basins.
	// Individual tenants have strips of unequal width on different axes.
	float farm=1.0-smoothstep(28.0,45.0,island_p.y+13.0*(broad-0.5));
	farm*=smoothstep(76.0,209.0,d)*(1.0-smoothstep(0.0027,0.012,rock_face));
	farm*=smoothstep(0.26,0.46,broad+0.16*(m-0.5));
	if(farm>0.001){
		vec2 bend=vec2(11.5*sin(p.y*0.009)+6.3*sin(p.x*0.021),17.2*sin(p.x*0.008)+4.5*sin(p.y*0.029));
		vec2 land=p+bend;
		// Follow river bends and spur contours, with fallow banks between
		// catchments to prevent field lines carrying across open valleys.
		float catchment=sin(land.x*0.003+land.y*0.0023)+0.28*sin(land.y*0.0083);
		float slope=catchment>0.0?0.61:-0.37;
		vec2 row=vec2(land.x+slope*land.y,land.y-slope*land.x);
		float partition=(row.y+13.0*sin(row.y*0.025))*0.0122;
		float terrace=floor(partition);
		float seed=fract(sin(mod(terrace,53.0)*18.211)*733.13);
		float width=mix(76.0,191.0,seed);
		float column=(row.x+seed*36.0*sin(row.y*0.0028)+453.0*seed)/width;
		float crop=fract(sin(dot(mod(vec2(floor(column),terrace),31.0),vec2(13.17,8.35)))*731.5);
		float edge=min((0.5-abs(fract(partition)-0.5))*82.0,(0.5-abs(fract(column)-0.5))*width);
		float furrows=sin((crop<0.44?row.x:row.y)*3.2)*(1.0-smoothstep(0.12,0.63,aa));
		vec3 plants=mix(vec3(0.213,0.317,0.164),vec3(0.385,0.387,0.242),crop);
		if(crop<0.13){plants=earth;}
		plants*=0.94+0.13*broad+0.024*furrows;
		plants=mix(scrub*0.81,plants,smoothstep(0.6,2.8+aa,edge+1.4*(sand-0.5)));
		plants=mix(earth*1.04,plants,smoothstep(0.34,0.92+aa*0.3,edge+0.53*(chips-0.5)));
		farm*=smoothstep(0.06,0.34,abs(catchment))*(1.0-smoothstep(0.82,0.95,crop));
		terrain=mix(terrain,plants,farm);
	}
	float crest=smoothstep(56.0,112.0,island_p.y);
	terrain=mix(terrain,mix(earth,scrub,grass),crest*0.59);
	bluff=max(bluff,crest*0.71*smoothstep(0.008,0.073,rock_face+0.052*(sand-0.5)));
	terrain=mix(terrain,stone,bluff);
	vec3 coral=mix(vec3(0.586,0.493,0.332),vec3(0.87,0.811,0.66),rough);
	float beach=1.0-smoothstep(34.0,98.0,d+42.0*(m-0.5));
	terrain=mix(terrain,coral,beach*(1.0-bluff));
	terrain*=0.67+0.33*smoothstep(1.0,18.0,d+3.0*sand);
	return terrain*(0.66+0.19*m+0.18*sand+0.30*chips);
}

// The red channel follows the ground columns and connecting supply roads.
// Green is an auxiliary strip or taxiway. No. 3 is still being graded.
vec3 routes(vec3 terrain,vec2 p,float grit,float d,float aa,out float runway){
	vec2 uv=(p+vec2(3840.0,5376.0))/vec2(7680.0,9216.0);
	vec2 roads=texture(paths,uv).rg;
	runway=roads.g;
	float worn=smoothstep(0.22,0.59,roads.r+0.21*(grit-0.5))*smoothstep(17.0,60.0,d);
	float ruts=(1.0-smoothstep(0.015,0.12+aa*0.1,abs(roads.r-0.64)))*(1.0-smoothstep(0.63,3.0,aa));
	vec3 soil=vec3(0.464,0.396,0.321)*(0.71+0.48*grit-0.21*ruts);
	terrain=mix(terrain,soil,worn);
	if(okinawa){
		float t=p.x+1510.0;
		float bank=abs(p.y+2490.0-sin(t*0.011)*24.0-sin(t*0.0045)*42.0+0.041*t);
		float river=(1.0-smoothstep(10.0,17.0+aa,bank+7.4*(grit-0.5)))*(1.0-smoothstep(-580.0,-170.0,p.x));
		river*=smoothstep(22.0,38.0,abs(t));
		terrain=mix(terrain,vec3(0.159,0.251,0.227)*(0.64+0.61*grit),river);
	}else{
		float unfinished=1.0-smoothstep(-1120.0,-990.0,p.y);
		vec3 gravel=mix(vec3(0.274,0.271,0.258),vec3(0.58,0.432,0.289),unfinished);
		gravel+=vec3(0.18,0.146,0.108)*(1.0-smoothstep(0.5,0.97,roads.g));
		terrain=mix(terrain,gravel*(0.61+0.68*grit),roads.g*(1.0-0.26*unfinished));
	}
	return terrain;
}

// Segmented paint stencils. Read the reciprocal designation when landing
// from the opposite end, e.g. 05 and 23 at Motoyama No. 1.
float numeral(vec2 p,int digit,float aa){
	float left=slab(p+vec2(4.1,0.0),vec2(0.98,9.0),aa);
	float right=slab(p-vec2(4.1,0.0),vec2(0.98,9.0),aa);
	float top=slab(p+vec2(0.0,8.7),vec2(5.0,0.94),aa);
	float mid=slab(p,vec2(5.0,0.94),aa);
	float bottom=slab(p-vec2(0.0,8.7),vec2(5.0,0.94),aa);
	float lower=smoothstep(-0.7,0.7,p.y);
	if(digit==0){mid=0.0;}
	if(digit==2){left*=lower;right*=1.0-lower;}
	if(digit==3){left=0.0;}
	if(digit==4){top=0.0;bottom=0.0;left*=1.0-lower;}
	if(digit==5){left*=1.0-lower;right*=lower;}
	if(digit==6){right*=lower;}
	if(digit==7){bottom=0.0;mid=0.0;left=0.0;}
	return max(max(top,bottom),max(mid,max(left,right)));
}

vec3 airfield(vec3 terrain,vec2 p,float rough,float chips,float aa,vec4 field,vec4 dims,float runway){
	vec2 offset=p-field.xy;
	vec2 local=vec2(dot(offset,field.zw),dot(offset,vec2(-field.w,field.z)));
	vec2 a=abs(local);
	float end_m=dims.y;
	if(a.x>237.0||a.y>end_m+54.0){return terrain;}
	float shoulder=slab(local,vec2(dims.x+17.0,end_m+30.0),aa+6.0);
	float bay_index=a.y<230.0?0.0:(a.y<400.0?1.0:2.0);
	float shift=bay_index+(local.x<0.0?6.0:0.0)+(local.y<0.0?3.0:0.0);
	float occupied=mod(floor(dims.w/exp2(shift)+0.0001),2.0);
	float zbay=a.y-(bay_index==0.0?150.0:(bay_index==1.0?310.0:480.0));
	float apron=occupied*slab(vec2(a.x-141.0,zbay),vec2(54.0,54.0),aa+4.0);
	float lane=slab(a-vec2(88.0,0.0),vec2(10.5,568.0),aa+1.7);
	float exit_lane=min(abs(a.y-556.0),abs(a.y-226.0));
	lane=max(lane,slab(vec2(a.x-82.0,exit_lane),vec2(62.0,10.5),aa+1.4));
	float joints=abs(fract(local.y/8.4)-0.5);
	float joint=(1.0-smoothstep(0.002,0.017+aa*0.08,joints))*(1.0-smoothstep(0.12,0.86,aa));
	vec3 gravel=vec3(0.502,0.491,0.429)*(0.64+0.48*rough+0.15*chips);
	terrain=mix(terrain,gravel,shoulder*(1.0-runway));
	terrain=mix(terrain,vec3(0.386,0.378,0.349)*(0.806+0.24*rough+0.11*chips-0.14*joint),max(apron,lane)*(1.0-runway));
	// Earth berms separate the dispersals. Painted parking spurs and
	// dark tyre arcs mark the line of aircraft in front of each hangar.
	zbay=abs(zbay);
	float r=length(vec2(a.x-113.0,zbay-9.5));
	float stains=(1.0-smoothstep(3.0,10.0+aa,r))*rough;
	float arc=(1.0-smoothstep(0.5,2.5+aa,abs(r-13.0)))*(1.0-smoothstep(8.0,12.0,a.x-113.0));
	terrain*=1.0-occupied*(0.47*stains+0.13*arc);
	float bays=slab(vec2(a.x-113.0,zbay-18.0),vec2(10.0,0.29),aa);
	bays=max(bays,slab(vec2(a.x-123.0,zbay-9.0),vec2(0.3,9.0),aa));
	terrain=mix(terrain,vec3(0.758,0.703,0.59),bays*occupied*(1.0-smoothstep(0.33,1.75,aa)));
	float taxi=slab(a-vec2(88.0,0.0),vec2(0.32,556.0),aa);
	taxi=max(taxi,slab(vec2(a.x-62.0,exit_lane),vec2(25.7,0.35),aa));
	terrain=mix(terrain,vec3(0.85,0.65,0.28),taxi*(1.0-runway)*(1.0-smoothstep(0.38,2.3,aa)));
	float strip=slab(local,dims.xy,aa);
	float skid=1.0-smoothstep(0.26,1.78+aa,abs(a.x-2.6-0.8*rough));
	float touchdown=1.0-smoothstep(38.0,186.0,abs(a.y-(end_m-215.0)));
	float tyre=skid*(0.15+0.46*touchdown)*(1.0-smoothstep(0.4,3.0,aa));
	vec3 pavement=vec3(0.338,0.338,0.316)*(0.71+0.41*rough+0.14*chips-tyre-0.1*joint);
	terrain=mix(terrain,pavement,strip);
	float centre=slab(vec2(a.x,mod(a.y+19.0,38.0)-19.0),vec2(0.61,10.0),aa);
	centre*=1.0-smoothstep(end_m-130.0,end_m-109.0,a.y);
	float edges=slab(a-vec2(dims.x-1.9,0.0),vec2(0.47,end_m-15.0),aa);
	float bars=slab(vec2(mod(a.x-0.72,5.6)-2.8,a.y-(end_m-24.0)),vec2(1.39,12.3),aa);
	bars*=1.0-smoothstep(27.0,28.0,a.x);
	float aim=slab(a-vec2(14.7,end_m-207.0),vec2(3.1,18.0),aa);
	float threshold=slab(a-vec2(0.0,end_m-7.0),vec2(34.0,0.9),aa);
	float nums=0.0;
	if(abs(a.y-(end_m-72.0))<20.0&&a.x<16.0){
		vec2 cell=vec2(local.x*sign(local.y),a.y-(end_m-72.0));
		float number=dims.z+(local.y>0.0?0.0:18.0);
		nums=max(numeral(cell+vec2(7.4,0.0),int(floor(number/10.0)),aa),numeral(cell-vec2(7.4,0.0),int(mod(number,10.0)),aa));
	}
	float paint=max(max(centre,edges),max(max(bars,threshold),max(aim,nums)));
	paint*=strip*(1.0-smoothstep(1.1,4.5,aa));
	return mix(terrain,vec3(0.9,0.855,0.69),paint*(0.69+0.30*smoothstep(0.22,0.67,rough+0.10*chips)));
}

void fragment(){
	vec2 p=island_p.xz;
	vec2 q=p+vec2(0.39,-0.70)*island_p.y;
	float broad=texture(grain,p/913.0).r;
	float m=texture(grain,q/209.0+vec2(0.31,0.64)).r;
	float sand=texture(grain,q.yx/57.3).r;
	float chips=texture(grain,q/9.14).r;
	float strata=texture(grain,vec2((p.x+p.y)/97.0,island_p.y/24.0+0.12*m)).r;
	float rough=0.64*m+0.36*sand;
	float bluff=smoothstep(0.045,0.20,rock_face+0.07*(m-0.5));
	float grass=smoothstep(0.25,0.73,UV.y*0.72+0.32*m+0.09*sand);
	float aa=max(0.13,length(fwidth(p))*0.56);
	vec3 terrain;
	if(okinawa){
		terrain=limestone(p,UV.x,grass,bluff,broad,rough,m,sand,chips,strata,aa);
	}else{
		terrain=volcanic(p,UV.x,grass,bluff,broad,rough,m,sand,chips,strata,aa);
	}
	float runway;
	terrain=routes(terrain,p,rough,UV.x,aa,runway);
	terrain=airfield(terrain,p,rough,chips,aa,strip_0,size_0,runway);
	terrain=airfield(terrain,p,rough,chips,aa,strip_1,size_1,runway);
	vec2 drift=(vec2(sand,m)-0.5)*9.2+vec2(chips-0.5)*2.6;
	vec2 mask_uv=(p+drift+vec2(3840.0,5376.0))/vec2(7680.0,9216.0);
	float wear=texture(earthworks,mask_uv).r;
	vec3 dust=okinawa?vec3(0.424,0.348,0.282):vec3(0.391,0.354,0.312);
	dust*=0.64+0.37*rough+0.32*chips;
	float pavement=1.0-smoothstep(540.0,760.0,min(length(p-strip_0.xy),length(p-strip_1.xy)));
	float dirt=smoothstep(0.02,0.86,wear)*(0.4+0.54*chips)*(1.0-0.74*pavement);
	terrain=mix(terrain,dust,dirt);
	terrain*=1.0-0.125*smoothstep(0.33,1.0,wear);
	// UV2 follows the displaced triangles, keeping soot and loose spoil
	// attached to the cut even across a tile border or a painted runway.
	vec3 ash=okinawa?vec3(0.311,0.162,0.095):vec3(0.191,0.166,0.141);
	float blast=smoothstep(0.01,0.54,UV2.x*(0.65+0.9*chips));
	vec3 spoil=ash*(0.42+0.77*chips+0.42*sand+0.80*UV2.y);
	ALBEDO=mix(terrain,spoil,blast);
	// The same world-space grain resolves finer aggregate from a tank camera.
	float near_ground=1.0-smoothstep(13.0,67.0,length(VERTEX));
	if(near_ground>0.0){
		float grit=texture(grain,q/1.43).r;
		float scuff=texture(grain,q.yx/3.91+vec2(0.4,0.2)).r;
		ALBEDO*=1.0+near_ground*(0.64*(grit-0.5)+0.45*(scuff-0.5));
	}
	ROUGHNESS=1.0;
	if(bw_high_detail){
		float footprint=length(fwidth(q));
		float fine=texture(grain,q.yx/.73).r-.5;
		float scoria=texture(grain,q/2.73).r-.5;
		float damp=1.-smoothstep(1.6,11.0,UV.x+scoria*4.3);
		float scrub=grass*(1.-pavement)*(1.-blast)*(1.-damp);
		float flecks=smoothstep(.05,.23,fine+.55*scoria);
		ALBEDO*=1.+.48*fine+.26*scoria+.17*flecks*(1.-scrub);
		ALBEDO=mix(ALBEDO,ALBEDO*vec3(.67,.76,.84),damp);
		ALBEDO*=mix(vec3(1.),vec3(.80,1.05,.76),scrub*flecks);
		float h=(.006*fine+.017*scoria+.012*flecks)*(.53+.9*bluff+.56*blast);
		vec2 dx=dFdx(p);
		vec2 dy=dFdy(p);
		float det=dx.x*dy.y-dx.y*dy.x;
		vec2 grad=(dy.yx*dFdx(h)-dx.yx*dFdy(h))*vec2(1.,-1.)*sign(det)/max(abs(det),.0000001);
		grad*=1.-smoothstep(.14,.85,footprint);
		NORMAL=normalize(NORMAL-mat3(VIEW_MATRIX)*vec3(grad.x,0.,grad.y)/max(1.,length(grad)*2.5));
	}
}
