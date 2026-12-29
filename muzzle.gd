extends Node3D
# Pooled under the aircraft. The jet follows both wing roll and translation,
# while the rounds become independent world-space projectiles at release.
const DURATION := 0.055
static var _jet_mesh:ArrayMesh
static var _bloom_mesh:QuadMesh
var remaining:=0.0
var _jet:MeshInstance3D
var _bloom:MeshInstance3D
var _spill:OmniLight3D
var _length:=1.0
var _index:=-1

func _init():
	name="MuzzleFlash"
	visible=false
	if _jet_mesh==null:
		_jet_mesh=_make_jet()
		_bloom_mesh=_make_glare()
	_jet=_attach("Flame",_jet_mesh)
	_bloom=_attach("Glow",_bloom_mesh)
	_bloom.position.z=-0.19

func _attach(id:String, geometry:Mesh)->MeshInstance3D:
	var node:=MeshInstance3D.new()
	node.name=id
	node.mesh=geometry
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node

func trigger(aircraft, player:bool)->Vector3:
	_index+=1
	var side:=1.0 if _index%2==0 else -1.0
	position=aircraft.gun_port(side,floori(_index*0.5)%3)
	if player and _spill==null:
		_spill=OmniLight3D.new()
		_spill.name="WingLight"
		_spill.position=Vector3(0,0.16,-0.10)
		_spill.light_color=Color("ffb153")
		_spill.omni_range=2.25
		_spill.shadow_enabled=false
		add_child(_spill)
	# Retain gameplay RNG state. Vary the envelope and spokes per shot.
	_length=0.94+0.14*sin(float(_index)*3.86)
	_jet.rotation.z=fposmod(_index*2.39996,TAU)
	remaining=DURATION
	visible=true
	advance(0)
	return position

func advance(d:float):
	remaining=maxf(0,remaining-d)
	if remaining<=0:
		visible=false
		return
	var r:=sqrt(remaining/DURATION)
	var width:=0.21+0.79*r
	_jet.scale=Vector3(width,width,_length*r)
	_bloom.scale=Vector3.ONE*r
	if _spill!=null: _spill.light_energy=1.28*r*r

static func _additive()->StandardMaterial3D:
	var mat:=StandardMaterial3D.new()
	mat.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode=BaseMaterial3D.BLEND_MODE_ADD
	mat.depth_draw_mode=BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	return mat

static func _make_jet()->ArrayMesh:
	# A bright throat, tapering core, and five offset side jets. Vertices
	# carry the color falloff, so tips dissolve instead of ending on a plane.
	var st:=SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mat:=_additive()
	mat.vertex_color_use_as_albedo=true
	mat.vertex_color_is_srgb=true
	st.set_material(mat)
	var hot:=Color(1.0,0.97,0.80,0.98)
	var amber:=Color(1.0,0.54,0.11,0.64)
	var out:=Color(1.0,0.23,0.015,0.0)
	var axis:=Vector3.FORWARD
	for i in 5:
		var r:=Vector3.RIGHT.rotated(axis,TAU*i/5.0)
		var tangent:=axis.cross(r)
		var flame:=Vector3(0,0,-0.23)
		var tip:=flame+r*(0.3+0.055*(i%3))+axis*0.16
		var w:=r*0.115
		for p in [axis*0.008,flame-w,flame+w,flame-w,axis*1.14,flame+w,flame-tangent*0.062,tip,flame+tangent*0.062]:
			st.set_color(out if p.z< -0.35 else (hot if p.z> -0.05 else amber))
			st.add_vertex(p)
	return st.commit()

static func _make_glare()->QuadMesh:
	var img:=Image.create(64,64,false,Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var radius:=Vector2(x-31.5,y-31.5).length()/31.5
			var col:=Color("fff5bc").lerp(Color("ff691b"),clampf(radius*2.5,0,1))
			col.a=pow(maxf(0.0,1.0-radius),3.1)
			img.set_pixel(x,y,col)
	img.generate_mipmaps()
	var mat:=_additive()
	mat.albedo_texture=ImageTexture.create_from_image(img)
	mat.billboard_mode=BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale=true
	var quad:=QuadMesh.new()
	quad.size=Vector2(1.88,1.88)
	quad.material=mat
	return quad
