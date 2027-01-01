shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform sampler2D grit : filter_linear_mipmap,repeat_enable;
varying vec2 surface;
varying float level;
varying float roof;
void vertex() {
	vec3 n=abs(NORMAL);
	level=VERTEX.y;
	roof=step(.76,n.y);
	surface=roof>.5 ? VERTEX.xz : vec2(n.x>n.z?VERTEX.z:VERTEX.x,level);
	// Pattern is local to each rotating facade, even in a moving camera origin.
}
void fragment(){
	vec2 p=surface;
	float coarse=texture(grit,p*vec2(.049,.022)).r;
	float soot=texture(grit,p*vec2(.10,.034)).r;
	float fine=texture(grit,p*.32).r;
	vec2 lay=p*vec2(2.98,6.31);
	lay.x+=mod(floor(lay.y),2.)*.5;
	vec2 edge=abs(fract(lay)-.5);
	float joint=smoothstep(.39,.50,max(edge.x,edge.y))*(1.-smoothstep(.025,.28,length(fwidth(p))));
	float spall=smoothstep(.44,.62,.6*fine+.31*coarse+.13*soot);
	vec3 paint=COLOR.rgb;
	if(!OUTPUT_IS_SRGB)paint=pow(paint,vec3(2.2));
	float wall=step(.35,paint.r)*(1.-roof);
	float burn=smoothstep(.40,.71,soot*.50+coarse*.43+fine*.12+min(.13,level*.008));
	paint=mix(paint,paint*vec3(.72,.61,.54),wall*spall*.75);
	paint*=.68+fine*.33+coarse*.24;
	paint*=mix(.47,1.,smoothstep(0.,3.,level))*(1.-.48*burn);
	ALBEDO=paint*(1.-joint*.33);
	ROUGHNESS=.95;
}
