shader_type spatial;
render_mode diffuse_lambert, specular_disabled;

uniform sampler2D grain : filter_linear_mipmap,repeat_enable;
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
	float cone=1.0-smoothstep(170.0,369.0,length(p-vec2(-560.0,585.0))+m*60.0);
	vec3 earth=mix(vec3(0.36,0.31,0.245),vec3(0.63,0.53,0.38),broad);
	vec3 stone=mix(vec3(0.22,0.216,0.204),vec3(0.50,0.424,0.32),strata);
	vec3 scrub=mix(vec3(0.226,0.256,0.158),vec3(0.513,0.476,0.256),sand);
	vec3 cinder=mix(vec3(0.158,0.163,0.177),vec3(0.366,0.346,0.324),rough);
	vec3 terrain=mix(earth,scrub,grass);
	terrain=mix(terrain,mix(cinder,earth,0.23),cone);
	terrain=mix(terrain,stone,bluff);
	// Volcanic sand above the tide line, with a much darker damp edge.
	float beach=1.0-smoothstep(65.0,184.0,d+34.0*(m-0.5));
	terrain=mix(terrain,cinder,beach*(1.0-bluff));
	terrain*=0.57+0.43*smoothstep(1.0,16.0,d+sand*4.0);
	terrain*=0.51+0.44*m+0.28*sand+0.25*chips;

	// Graded dirt strip, apron, taxiways and a worn service track. The
	// markings are part of the ground, with derivative filtering at distance.
	vec2 runway=p-vec2(140.0,-115.0);
	float apron=slab(p-vec2(63.0,-147.0),vec2(25.0,88.0),aa+0.9);
	float taxi=slab(p-vec2(73.0,-124.0),vec2(6.7,210.0),aa+0.7);
	taxi=max(taxi,slab(vec2(runway.x+33.0,abs(runway.y)-208.0),vec2(34.0,6.7),aa+0.7));
	float track=abs(p.x+31.0+31.0*sin(p.y*0.009)+9.0*sin(p.y*0.024));
	float road=(1.0-smoothstep(2.4,5.6+aa,track+1.6*sand))*smoothstep(153.0,238.0,d);
	float shoulder=slab(runway,vec2(29.0,242.0),aa+4.0);
	vec3 packed=mix(vec3(0.48,0.39,0.283),vec3(0.67,0.56,0.419),rough);
	terrain=mix(terrain,packed,max(road*0.83,max(shoulder,max(apron,taxi))));
	float runway_mask=slab(runway,vec2(21.0,235.0),aa+0.4);
	float skid=1.0-smoothstep(0.3,1.8+aa,abs(abs(runway.x)-3.4));
	vec3 gravel=vec3(0.345,0.324,0.284)*(0.65+0.36*rough+0.31*chips);
	gravel*=1.0-skid*0.45*m;
	terrain=mix(terrain,gravel,runway_mask);
	float centre=slab(vec2(runway.x,mod(runway.y+12.0,24.0)-12.0),vec2(0.48,6.0),aa);
	float ends=slab(vec2(mod(runway.x+1.6,3.2)-1.6,abs(runway.y)-221.0),vec2(0.77,6.0),aa);
	ends*=1.0-smoothstep(14.5,15.5+aa,abs(runway.x));
	float edges=slab(vec2(abs(runway.x)-19.0,runway.y),vec2(0.26,231.0),aa);
	float paint=max(max(centre,ends),edges)*runway_mask*(1.0-smoothstep(0.62,3.6,aa));
	terrain=mix(terrain,vec3(0.82,0.77,0.60),paint*smoothstep(0.18,0.68,sand+0.17*m));
	return terrain;
}

vec3 limestone(vec2 p,float d,float grass,float bluff,float broad,float rough,float m,float sand,float chips,float strata,float aa){
	vec3 earth=mix(vec3(0.328,0.224,0.155),vec3(0.526,0.425,0.326),broad);
	vec3 stone=mix(vec3(0.29,0.281,0.241),vec3(0.74,0.687,0.56),strata);
	vec3 scrub=mix(vec3(0.144,0.196,0.148),vec3(0.374,0.408,0.252),rough);
	vec3 terrain=mix(earth,scrub,0.29+0.71*grass);
	// Field boundaries follow the valley. Alternate blocks have their own
	// planting direction, raised grassy edges and narrow access paths.
	float farm=slab(p-vec2(34.0,212.0),vec2(499.0,459.0),132.0);
	farm*=smoothstep(74.0,201.0,d)*(1.0-smoothstep(0.01,0.08,rock_face));
	vec2 grid=vec2(p.x+0.24*p.y,p.y-0.19*p.x)+vec2(4.7*sin(p.y*0.014),5.2*sin(p.x*0.018));
	vec2 cells=grid/vec2(86.0,63.0);
	vec2 id=floor(cells);
	float crop=fract(sin(dot(mod(id,31.0),vec2(13.17,8.35)))*731.5);
	vec2 margin=(0.5-abs(fract(cells)-0.5))*vec2(86.0,63.0);
	float track_distance=min(margin.x,margin.y);
	float furrows=sin((crop<0.44?grid.x:grid.y)*3.2)*(1.0-smoothstep(0.12,0.63,aa));
	vec3 plants=mix(vec3(0.238,0.316,0.171),vec3(0.453,0.416,0.248),crop);
	if(crop<0.16){plants=earth;}
	plants*=0.94+0.13*broad+0.027*furrows;
	plants=mix(scrub*0.75,plants,smoothstep(1.1,3.9+aa,track_distance+1.25*(sand-0.5)));
	plants=mix(earth*1.04,plants,smoothstep(0.49,1.34+aa*0.4,track_distance+0.62*(chips-0.5)));
	terrain=mix(terrain,plants,farm);
	terrain=mix(terrain,stone,bluff);
	// The trunk road bends through the two settlements to the ridge.
	float route=mix(-90.0,120.0,smoothstep(-600.0,-50.0,-p.y));
	route=mix(route,-30.0,smoothstep(-50.0,510.0,-p.y))+sin(p.y*0.024)*8.0;
	float road_distance=abs(p.x-route);
	float lane=min(abs(p.y-607.0-0.07*p.x),abs(p.y-39.0+0.18*p.x));
	road_distance=min(road_distance,lane+1.6+smoothstep(356.0,450.0,abs(p.x))*15.0);
	float road=1.0-smoothstep(3.0,5.6+aa,road_distance+1.15*(sand-0.5));
	terrain=mix(terrain,vec3(0.543,0.437,0.316)*(0.72+0.50*rough),road);
	vec3 coral=mix(vec3(0.586,0.493,0.332),vec3(0.87,0.811,0.66),rough);
	float beach=1.0-smoothstep(34.0,98.0,d+42.0*(m-0.5));
	terrain=mix(terrain,coral,beach*(1.0-bluff));
	terrain*=0.67+0.33*smoothstep(1.0,18.0,d+3.0*sand);
	return terrain*(0.66+0.19*m+0.18*sand+0.30*chips);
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
	float grass=smoothstep(0.48,0.70,UV.y*0.68+0.41*m+0.18*sand);
	float aa=max(0.13,length(fwidth(p))*0.56);
	vec3 terrain;
	if(okinawa){
		terrain=limestone(p,UV.x,grass,bluff,broad,rough,m,sand,chips,strata,aa);
	}else{
		terrain=volcanic(p,UV.x,grass,bluff,broad,rough,m,sand,chips,strata,aa);
	}
	// UV2 follows the displaced triangles, keeping soot and loose spoil
	// attached to the cut even across a tile border or a painted runway.
	vec3 ash=okinawa?vec3(0.311,0.162,0.095):vec3(0.191,0.166,0.141);
	float blast=smoothstep(0.015,0.78,UV2.x*(0.65+0.9*chips));
	vec3 spoil=ash*(0.42+0.77*chips+0.42*sand+0.80*UV2.y);
	ALBEDO=mix(terrain,spoil,blast);
	ROUGHNESS=1.0;
}
