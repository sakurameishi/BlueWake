shader_type spatial;
render_mode diffuse_lambert, specular_disabled;
uniform sampler2D grit : filter_linear_mipmap,repeat_enable;
uniform bool fractured = false;
uniform mat4 footprint;
uniform bool street=false;
uniform sampler2D street_mask : hint_default_black,filter_linear,repeat_disable;
uniform sampler2D scar_map : hint_default_black,filter_nearest,repeat_disable;
varying vec2 chart;
varying vec2 surface;
varying float level;

void vertex(){
	vec3 n=abs(NORMAL);
	chart=street?(VERTEX.xz+vec2(1280.))/2048.:(footprint*vec4(VERTEX,1.)).xz/360.0+.5;
	level=VERTEX.y-35.0;
	surface=n.y>.72 ? VERTEX.xz : vec2((n.x>n.z ? VERTEX.z : VERTEX.x),level);
}

void fragment(){
	// Soot and efflorescence run with the walls. Use the same noise atlas as
	// the ground. Mips suppress the masonry texture beyond the first street.
	float scar=0.;
	if(street && texture(street_mask,chart).r>.36)discard;
	if(fractured){
		scar=texture(scar_map,chart).r;
		if(scar>.9)discard;
	}
	vec2 p=surface;
	float noise=texture(grit,p/178.).r;
	float coarse=texture(grit,p/28.).r;
	float grain=texture(grit,p/4.8).r;
	float streak=texture(grit,p*vec2(.035,.007)).r;
	float fire=smoothstep(.44,.73,noise*.46+streak*.37+coarse*.17-.085+clamp(level*.004,0.,.11));
	float wear=smoothstep(.49,.68,grain*.45+coarse*.55+fire*.22);
	vec2 brick=p*vec2(.93,1.97);
	brick.x+=.5*mod(floor(brick.y),2.);
	vec2 f=abs(fract(brick)-.5);
	float edge=smoothstep(.432,.498,max(f.x,f.y))*(1.-smoothstep(.052,.49,length(fwidth(p))));
	vec3 base=COLOR.rgb;
	if(!OUTPUT_IS_SRGB){base=pow(base,vec3(2.2));}
	float ash=clamp(.72+grain*.34+coarse*.28-.38*wear-.6*fire,.18,.98);
	float footing=street?.94:mix(.63,1.,smoothstep(0.,3.,level));
	ALBEDO=base*ash*footing*(1.-.85*scar)*(1.-.26*edge);
	ROUGHNESS=.98;
}
