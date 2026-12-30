extends MultiMeshInstance3D
# Only actual blasts generate columns. One bounded draw for drifting
# smoke and soil over all fronts. Simulation time freezes on the map.
const SHADER="""
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform sampler2D smoke : source_color, filter_linear_mipmap;
uniform float seconds;
varying vec4 shade;
void vertex(){
	float age=seconds-INSTANCE_CUSTOM.x;
	float ttl=INSTANCE_CUSTOM.y;
	float seed=INSTANCE_CUSTOM.z;
	float gas=INSTANCE_CUSTOM.w;
	float u=clamp(age/ttl,0.,1.);
	float radius=(gas>0.5 ? 8.0 : 5.0)+(gas>0.5 ? 28. : 12.)*sqrt(u);
	float phase=seed+u*3.5;
	vec3 travel=vec3(2.4*age+sin(phase)*radius*.21,(gas>.5 ? 4.65 : 2.3)*age+.8,age*.82+cos(phase*.73)*radius*.2);
	float angle=seed+age*.15;
	vec2 rotated=mat2(vec2(cos(angle),sin(angle)),vec2(-sin(angle),cos(angle)))*VERTEX.xy;
	vec3 view_center=(VIEW_MATRIX*vec4(MODEL_MATRIX[3].xyz+travel,1.)).xyz;
	POSITION=PROJECTION_MATRIX*vec4(view_center+vec3(rotated*radius,0.),1.);
	float fade=smoothstep(0.,.24,age)*(1.-smoothstep(.14,1.,u));
	vec3 soot=mix(vec3(.054,.048,.045),vec3(.39,.38,.34),u);
	shade=vec4(gas>.5?soot:vec3(.42,.34,.24),fade*(gas>.5?.8:.46));
}
void fragment(){
	vec4 tex=texture(smoke,UV);
	ALBEDO=tex.rgb*shade.rgb;
	ALPHA=tex.a*shade.a;
}
"""
var _mat:=ShaderMaterial.new()
var _cursor:=0
var _last:Dictionary={}

func build(texture:Texture2D,low:bool):
	var program:=Shader.new()
	program.code=SHADER
	_mat.shader=program
	_mat.set_shader_parameter("smoke",texture)
	var quad:=QuadMesh.new()
	quad.size=Vector2.ONE
	quad.material=_mat
	multimesh=MultiMesh.new()
	multimesh.transform_format=MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data=true
	multimesh.mesh=quad
	multimesh.instance_count=160 if low else 320
	multimesh.visible_instance_count=0
	custom_aabb=AABB(Vector3(-1000,-70,-12200),Vector3(11600,560,13000))
	cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func step(now:float):
	_mat.set_shader_parameter("seconds",now)

func mark(p:Vector3,now:float,burning:bool):
	if not burning:
		var tile:=Vector2i(floori(p.x/55),floori(p.z/55))
		if now-_last.get(tile,-10.0)<2.0:return
		_last[tile]=now
	for i in (10 if burning else 3):
		var a:=i*2.42+float(_cursor%11)*0.32
		var origin:=p+Vector3(cos(a),0,sin(a))*(0.35+i*0.26)
		var lag:=i*(0.81 if burning else 0.23)
		# Keep offsets in a small range. Compatibility mode stores custom
		# instance attributes in half precision on some adapters.
		multimesh.set_instance_transform(_cursor,Transform3D(Basis.IDENTITY,origin))
		multimesh.set_instance_custom_data(_cursor,Color(now+lag,13.5 if burning else 5.0,a,float(burning)))
		multimesh.visible_instance_count=maxi(multimesh.visible_instance_count,_cursor+1)
		_cursor=(_cursor+1)%multimesh.instance_count
