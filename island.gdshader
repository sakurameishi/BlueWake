shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D grain : filter_linear_mipmap,repeat_enable;
uniform sampler2D earthworks : hint_default_black, filter_linear_mipmap, repeat_disable;
uniform bool okinawa=false;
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
	float cone=1.0-smoothstep(510.0,1107.0,length(p-vec2(-1680.0,1755.0))+m*180.0);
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
	// Field boundaries follow the valley. Alternate blocks have their own
	// planting direction, raised grassy edges and narrow access paths.
	float farm=slab(p-vec2(102.0,636.0),vec2(1497.0,1377.0),260.0);
	farm*=smoothstep(74.0,201.0,d)*(1.0-smoothstep(0.01,0.08,rock_face));
	vec2 grid=vec2(p.x+0.24*p.y,p.y-0.19*p.x)+vec2(4.7*sin(p.y*0.014),5.2*sin(p.x*0.018));
	vec2 cells=grid/vec2(86.0,63.0);
	vec2 id=floor(cells);
	float crop=fract(sin(dot(mod(id,31.0),vec2(13.17,8.35)))*731.5);
	vec2 margin=(0.5-abs(fract(cells)-0.5))*vec2(86.0,63.0);
	float track_distance=min(margin.x,margin.y);
	float furrows=sin((crop<0.44?grid.x:grid.y)*3.2)*(1.0-smoothstep(0.12,0.63,aa));
	vec3 plants=mix(vec3(0.212,0.313,0.178),vec3(0.387,0.394,0.249),crop);
	if(crop<0.16){plants=earth;}
	plants*=0.94+0.13*broad+0.027*furrows;
	plants=mix(scrub*0.75,plants,smoothstep(1.1,3.9+aa,track_distance+1.25*(sand-0.5)));
	plants=mix(earth*1.04,plants,smoothstep(0.49,1.34+aa*0.4,track_distance+0.62*(chips-0.5)));
	terrain=mix(terrain,plants,farm);
	terrain=mix(terrain,stone,bluff);
	vec3 coral=mix(vec3(0.586,0.493,0.332),vec3(0.87,0.811,0.66),rough);
	float beach=1.0-smoothstep(34.0,98.0,d+42.0*(m-0.5));
	terrain=mix(terrain,coral,beach*(1.0-bluff));
	terrain*=0.67+0.33*smoothstep(1.0,18.0,d+3.0*sand);
	return terrain*(0.66+0.19*m+0.18*sand+0.30*chips);
}

// Three supply roads from the invasion beaches converge on narrow
// northern passes. The high road follows the ridge and ties them together.
vec3 routes(vec3 terrain,vec2 p,float grit,float d,float aa) {
	float centre=mix(165.0,462.0,smoothstep(-2150.0,0.0,-p.y));
	centre=mix(centre,120.0,smoothstep(0.0,2880.0,-p.y));
	float east=mix(1360.0,1680.0,smoothstep(-1840.0,125.0,-p.y));
	east=mix(east,1270.0,smoothstep(125.0,1960.0,-p.y));
	float west=mix(-920.0,-1410.0,smoothstep(-1850.0,-240.0,-p.y));
	west=mix(west,-1440.0,smoothstep(-240.0,2210.0,-p.y));
	float bend=16.0*sin(p.y*0.006)+6.0*sin(p.y*0.015);
	float dist=min(abs(p.x-west+bend+19.0),abs(p.x-east-bend-13.0));
	dist=min(dist,abs(p.x-centre+bend-19.0));
	float lateral=mix(1870.0,2150.0,smoothstep(-920.0,165.0,p.x))-310.0*smoothstep(165.0,1360.0,p.x);
	float crossway=240.0-365.0*smoothstep(-1410.0,1680.0,p.x);
	float ridge=mix(-2210.0,-2880.0,smoothstep(-1440.0,120.0,p.x))+920.0*smoothstep(120.0,1270.0,p.x);
	float lane=min(min(abs(p.y-lateral-27.0),abs(p.y-crossway-27.0)),abs(p.y-ridge-27.0));
	dist=min(dist,abs(lane+5.0*sin(p.x*0.009))+1.25+35.0*smoothstep(1740.0,1970.0,abs(p.x)));
	float worn=1.0-smoothstep(3.4,6.8+aa,dist+1.4*(grit-0.5));
	worn*=smoothstep(38.0,120.0,d)*(1.0-smoothstep(0.035,0.095,rock_face));
	float ruts=(1.0-smoothstep(0.2,1.1+aa,abs(dist-2.1)))*(1.0-smoothstep(0.38,2.2,aa));
	return mix(terrain,vec3(0.482,0.427,0.349)*(0.70+0.47*grit-0.18*ruts),worn);
}

// Flight-direction numerals painted onto the terrain itself. Distances
// are in metres. Fade thin paint and slab joints before they alias.
float numeral(vec2 p,int digit,float aa){
	if(digit==1){return slab(p,vec2(1.1,9.9),aa);}
	float horizontal=slab(vec2(p.x,abs(p.y)-8.9),vec2(5.1,1.05),aa);
	horizontal=max(horizontal,slab(p,vec2(5.1,1.05),aa));
	float right=slab(p-vec2(4.1,0.0),vec2(1.0,9.1),aa);
	float left=slab(p+vec2(4.1,0.0),vec2(1.0,9.1),aa);
	if(digit==3){left=0.0;}
	if(digit==6){right*=smoothstep(-1.3,0.8,p.y);}
	return max(horizontal,max(right,left));
}

vec3 airfield(vec3 terrain,vec2 p,float rough,float chips,float aa){
	vec2 local=p-vec2(320.0,0.0);
	vec2 a=abs(local);
	if(a.x>264.0||a.y>747.0){return terrain;}
	float shoulder=slab(local,vec2(53.0,660.0),aa+6.0);
	float apron=slab(a-vec2(142.0,0.0),vec2(54.0,544.0),aa+3.0);
	float lane=slab(a-vec2(88.0,0.0),vec2(10.5,568.0),aa+1.7);
	float exit_lane=min(abs(a.y-556.0),abs(a.y-226.0));
	lane=max(lane,slab(vec2(a.x-82.0,exit_lane),vec2(62.0,10.5),aa+1.4));
	float joints=abs(fract(local.y/8.4)-0.5);
	float joint=(1.0-smoothstep(0.002,0.017+aa*0.08,joints))*(1.0-smoothstep(0.12,0.86,aa));
	vec3 gravel=vec3(0.502,0.491,0.429)*(0.64+0.48*rough+0.15*chips);
	terrain=mix(terrain,gravel,shoulder);
	terrain=mix(terrain,vec3(0.386,0.378,0.349)*(0.806+0.24*rough+0.11*chips-0.14*joint),max(apron,lane));
	// Earth berms separate the dispersals. Painted parking spurs and
	// dark tyre arcs mark the line of aircraft in front of each hangar.
	float zbay=min(min(abs(a.y-150.0),abs(a.y-310.0)),abs(a.y-480.0));
	float r=length(vec2(a.x-113.0,zbay-9.5));
	float stains=(1.0-smoothstep(3.0,10.0+aa,r))*rough;
	float arc=(1.0-smoothstep(0.5,2.5+aa,abs(r-13.0)))*(1.0-smoothstep(8.0,12.0,a.x-113.0));
	terrain*=1.0-0.59*stains-0.14*arc;
	float bays=slab(vec2(a.x-113.0,zbay-18.0),vec2(10.0,0.29),aa);
	bays=max(bays,slab(vec2(a.x-123.0,zbay-9.0),vec2(0.3,9.0),aa));
	terrain=mix(terrain,vec3(0.758,0.703,0.59),bays*(1.0-smoothstep(0.33,1.75,aa)));
	float taxi=slab(a-vec2(88.0,0.0),vec2(0.32,556.0),aa);
	taxi=max(taxi,slab(vec2(a.x-62.0,exit_lane),vec2(25.7,0.35),aa));
	terrain=mix(terrain,vec3(0.85,0.65,0.28),taxi*(1.0-smoothstep(0.38,2.3,aa)));
	float strip=slab(local,vec2(36.0,630.0),aa);
	float skid=1.0-smoothstep(0.26,1.78+aa,abs(a.x-2.6-0.8*rough));
	float touchdown=1.0-smoothstep(38.0,186.0,abs(a.y-415.0));
	float tyre=skid*(0.15+0.46*touchdown)*(1.0-smoothstep(0.4,3.0,aa));
	vec3 pavement=vec3(0.338,0.338,0.316)*(0.71+0.41*rough+0.14*chips-tyre-0.1*joint);
	terrain=mix(terrain,pavement,strip);
	float centre=slab(vec2(a.x,mod(a.y+19.0,38.0)-19.0),vec2(0.61,10.0),aa);
	centre*=1.0-smoothstep(500.0,521.0,a.y);
	float edges=slab(a-vec2(34.1,0.0),vec2(0.47,615.0),aa);
	float bars=slab(vec2(mod(a.x-0.72,5.6)-2.8,a.y-606.0),vec2(1.39,12.3),aa);
	bars*=1.0-smoothstep(27.0,28.0,a.x);
	float aim=slab(a-vec2(14.7,423.0),vec2(3.1,18.0),aa);
	float threshold=slab(a-vec2(0.0,623.0),vec2(34.0,0.9),aa);
	float nums=0.0;
	if(a.y>538.0&&a.y<578.0&&a.x<16.0){
		vec2 cell=vec2(local.x*sign(local.y),a.y-558.0);
		nums=max(numeral(cell+vec2(7.4,0.0),local.y>0.0?3:1,aa),numeral(cell-vec2(7.4,0.0),local.y>0.0?6:8,aa));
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
	terrain=routes(terrain,p,rough,UV.x,aa);
	terrain=airfield(terrain,p,rough,chips,aa);
	vec2 drift=(vec2(sand,m)-0.5)*9.2+vec2(chips-0.5)*2.6;
	vec2 mask_uv=(p+drift+vec2(3840.0,5376.0))/vec2(7680.0,9216.0);
	float wear=texture(earthworks,mask_uv).r;
	vec3 dust=okinawa?vec3(0.424,0.348,0.282):vec3(0.391,0.354,0.312);
	dust*=0.64+0.37*rough+0.32*chips;
	float pavement=slab(p-vec2(320.0,0.0),vec2(204.0,590.0),30.0);
	float dirt=smoothstep(0.02,0.86,wear)*(0.4+0.54*chips)*(1.0-0.74*pavement);
	terrain=mix(terrain,dust,dirt);
	terrain*=1.0-0.125*smoothstep(0.33,1.0,wear);
	// UV2 follows the displaced triangles, keeping soot and loose spoil
	// attached to the cut even across a tile border or a painted runway.
	vec3 ash=okinawa?vec3(0.311,0.162,0.095):vec3(0.191,0.166,0.141);
	float blast=smoothstep(0.01,0.54,UV2.x*(0.65+0.9*chips));
	vec3 spoil=ash*(0.42+0.77*chips+0.42*sand+0.80*UV2.y);
	ALBEDO=mix(terrain,spoil,blast);
	ROUGHNESS=1.0;
}
