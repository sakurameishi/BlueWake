shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
global uniform bool bw_high_detail;
uniform sampler2D puff : filter_linear_mipmap, repeat_disable;
uniform sampler2D curl : filter_linear_mipmap, repeat_enable;
varying vec2 noise_uv;
varying float illumination;

void vertex(){
	// Project sunlight onto the rotating world-space billboard. All
	// sprites share a material and a draw call, but never a noise phase.
	vec2 q=UV-.5;
	vec3 spoke=normalize(MODEL_MATRIX[0].xyz)*q.x-normalize(MODEL_MATRIX[1].xyz)*q.y;
	illumination=dot(spoke,vec3(-.551,.479,-.683));
	float phase=fract(float(INSTANCE_ID)*.618034);
	noise_uv=UV+vec2(phase,phase*.41);
}

void fragment(){
	vec4 sprite=texture(puff,UV);
	if(bw_high_detail){
		float flow=texture(curl,noise_uv*1.61+vec2(.036,.096)*TIME).a-.44;
		float wisp=texture(curl,noise_uv.yx*3.9+vec2(.12,-.034)*TIME+flow*.23).a-.44;
		float density=clamp(sprite.a*(1.02+flow*1.9+wisp*.83),0.,1.);
		float fringe=density*(1.-density)*4.;
		vec3 rim=vec3(1.,.88,.70)*fringe*max(0.,illumination+.22);
		sprite.rgb*=vec3(.97,.98,1.)*(.97+.43*illumination+.42*flow-.2*wisp);
		sprite.rgb+=rim*.47;
		sprite.a=density;
	}
	ALBEDO=COLOR.rgb*sprite.rgb;
	ALPHA=COLOR.a*sprite.a;
}
