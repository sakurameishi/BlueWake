extends "res://east_scenery.gd"
## A small display set, separate from the playable terrain. Reuse the
## campaign vehicles and masonry, without initialising a battle or AI.
const Models=preload("res://ground_models.gd")
const Armor=preload("res://armor.gd")
const YAW:=2.22
var code:String
var defending:bool
var vehicle:String
var _distance:float
var _height:float

func stage(battle:String,defence:bool):
	code=battle
	defending=defence
	var coast:=code in ["iwo","okinawa"]
	city=code=="berlin"
	rng.seed=19450219 if coast else 19450416
	material.vertex_color_use_as_albedo=true
	material.vertex_color_is_srgb=true
	material.roughness=.89
	# Keep the sea at the foot of the beach. The carrier and parked
	# aircraft stay behind this camera and remain ready on return.
	position=Vector3(-2100,2.4 if coast else 36,0)
	rotation.y=2.66
	vehicle=("chi_ha" if defence else "sherman") if coast else ("panther" if defence else "t3485")
	var size:Vector3=Armor.TYPES[vehicle].size
	_distance=size.z*2.30
	_height=size.y*.55
	var model:=Models.new().build("tank",not defence,false,vehicle)
	add_child(model)
	model.rotation.y=YAW
	model.get_node("Turret").rotation.y=-.22
	model.get_node("Turret/Gun").rotation.x=.054
	var fill:=OmniLight3D.new()
	fill.light_color=Color("ffe3be")
	fill.omni_range=15
	fill.omni_attenuation=.67
	fill.light_energy=2.42
	fill.position=Vector3(-3,5,6)
	add_child(fill)
	var dirt:=Color("736555") if city else Color("886c45")
	if coast:dirt=Color("4d4844") if code=="iwo" else Color("b9a37a")
	var start:=-6.0 if coast else -230.0
	_face(Vector3(-180,0,22),Vector3(180,0,22),Vector3(180,0,start),Vector3(-180,0,start),dirt)
	if coast:
		_face(Vector3(-180,0,start),Vector3(180,0,start),Vector3(180,-4,-26),Vector3(-180,-4,-26),dirt)
	_flush("Apron")
	var soil:=ShaderMaterial.new()
	soil.shader=preload("res://hangar_ground.gdshader")
	soil.set_shader_parameter("track_angle",YAW)
	soil.set_shader_parameter("track_half_width",size.x*.409)
	soil.set_shader_parameter("paved",city)
	get_node("Apron").material_override=soil
	if coast:_landing_beach()
	elif city:_avenue()
	else:_ridge()
	# Foreground pieces give the tracks scale and break up the road edge.
	for i in 165:
		var p:=Vector3(rng.randf_range(-11,10),0,rng.randf_range(-5.7,7))
		if p.length()<3.5 or (absf(p.x)<4.2 and i%9!=0):continue
		var scale_k:=rng.randf_range(.04,.21) if absf(p.x)>4.2 else .052
		var color:=dirt.lightened(rng.randf_range(.03,.27)) if i%3 else dirt.darkened(.26)
		_box(p,Vector3(1,.61,.85)*scale_k,color,Basis(Vector3.UP,rng.randf()*PI)*Basis(Vector3.RIGHT,.32))
	_flush("Fieldworks")

func frame(camera:Camera3D,phase:float):
	var x:=-_distance*.221
	camera.fov=32
	camera.position=position+basis*Vector3(x+.55*phase,_height+1.54+phase*.11,_distance)
	camera.look_at(to_global(Vector3(x,_height,0)),Vector3.UP)

func _obstacle(p:Vector3):
	for side:float in [-1.,1.]:
		var crossbar:=Vector3(.83,.89*side,0)
		var center:=p+up*.81
		_beam(center-crossbar,center+crossbar,.145,ZINC)
		_beam(center-crossbar+Vector3.BACK*.067,center+crossbar+Vector3.BACK*.067,.04,DARK,.23)
	_beam(p+Vector3(0,-.12,.92),p+Vector3(0,1.82,-.92),.158,BURNT)
	_box(p+up*.81,Vector3(.38,.38,.40),ASH)

func _parapet(p:Vector3,count:int):
	for i in count:
		for j in 4:
			var at:=p+Vector3(i*.66+.29*(j%2),.106+j*.196,0)
			var canvas:=Color("897452").lightened(rng.randf_range(0,.19))
			var twist:=Basis(up,rng.randf_range(-.1,.1))
			_box(at,Vector3(.65,.135,.42),canvas,twist)
			_box(at,Vector3(.57,.219,.367),canvas,twist)

func _crest(offset:Vector3,extent:float,high:float,paint:Color):
	var last:=Vector3.ZERO
	var foot:=Vector3.ZERO
	for j in 33:
		var ratio:=j/16.-1.
		var height:=high*minf(1.,(1.-absf(ratio))*1.48)*rng.randf_range(.87,1.03)
		var p:=offset+Vector3(ratio*extent,height,rng.randf_range(-3.,4.))
		var q:=offset+Vector3(ratio*extent,-5,high*.76)
		if j>0:_face(foot,q,p,last,paint.darkened(rng.randf_range(0,.17)))
		last=p
		foot=q

func _landing_beach():
	if code=="iwo":
		_crest(Vector3(-91,-2,-253),130.,52.,Color("504942"))
		_crest(Vector3(-88,-2,-195),116.,23.,Color("544d43"))
		_obstacle(Vector3(5,0,-5))
		_obstacle(Vector3(-9,0,-4))
	else:
		_crest(Vector3(180,-2,-468),205.,45.,Color("637563"))
		for i in 3:
			var start:=Vector3(5.17 if i==0 else (-10-i),0,-4.7+i)
			var crown:=start+Vector3(-.83,4.47+i*.56,.38)
			_beam(start,crown,.24,ASH)
			for j in 14:
				var dir:=Vector3.RIGHT.rotated(up,j*2.4)
				var tip:=crown+dir*2.32+up*rng.randf_range(-1.4,.56)
				var rib:=crown+dir*1.02+up*.48
				var spread:=dir.cross(up)*.28
				var leaf:=Color("586839").lightened(rng.randf_range(0,.13))
				_face(crown,rib-spread,tip,rib+spread,leaf)
				_face(crown,rib+spread,tip,rib-spread,leaf)
	for i in 3:
		var craft:=Models.new().build("landing",true)
		add_child(craft)
		craft.position=Vector3([-17.,26.,-8.][i],-2.31,-37-i*24)
		craft.rotation.y=2.1+i*.8
	_parapet(Vector3(3.65,0,-3.9),5)

func _shell_hole(p:Vector3):
	# Exposed floors set back behind a broken street elevation.
	_wallblock(p+Vector3(2.4,0,0),Vector3(6.2,12.,19.6),3,BURNT)
	for side:float in [-1.,1.]:
		var pier:=p+Vector3(-3.,0,side*6.9)
		_wallblock(pier,Vector3(5.1,13+side*1.83,5.8),3,BRICK.lerp(STONE,.36))
		for j in 12:
			_box(pier+Vector3(-2.3,j+.49,-side*(2.96+rng.randf()*.57)),Vector3(.5,.88,.94),BRICK.darkened(rng.randf()*.31))
	for i in 3:
		var slab:=p+Vector3(-2.9,i*3.6+.32,0)
		_box(slab,Vector3(4.4,.31,8.7),ASH,Basis(Vector3.FORWARD,.082*i))
		for j in 5:
			var end:=slab+Vector3(-1.87,.2,j*1.79-3.58)
			_beam(end,end+Vector3(rng.randf_range(-.97,.1),-rng.randf_range(.4,2.7),.62),.13,BURNT)
		_beam(slab+Vector3(-1.3,0,-4.7),slab+Vector3(-1.5,3.8,3.6),.26,BURNT)
	for j in 45:
		var x:=rng.randf_range(5.8,10.6)
		_box(Vector3(x,(x-5.8)*.4,p.z+rng.randf_range(-5,5)),Vector3(.65,.75,1.01),ASH.lerp(BRICK,rng.randf()),Basis(up,rng.randf()*PI)*Basis(Vector3.RIGHT,.57))

func _avenue():
	for side:float in [-1.,1.]:
		_box(Vector3(8*side,.055,-40),Vector3(4.5,.11,100),ASH)
		for j in 6:
			var p:=Vector3(15.6*side,0,-j*20.)
			if side>0 and j in [1,3]:
				_shell_hole(p)
				continue
			var stories:=rng.randi_range(3,5)
			var h:=stories*3.44
			_wallblock(p,Vector3(11,h,19.6),stories,STONE.lerp(BRICK,rng.randf_range(.12,.8)),j<3)
			if j%3:_roof(p+up*(h+.4),11,19,2.91,BURNT)
		for j in 56:
			var p:=Vector3((4.6+rng.randf()*3.3)*side,.17,-rng.randf()*32.)
			var size:=Vector3(rng.randf_range(.21,.92),rng.randf_range(.13,1.1),.49)
			_box(p,size,BRICK.lerp(ASH,rng.randf()),Basis(up,rng.randf()*PI)*Basis(Vector3.RIGHT,.64))
		for i in 2:
			var p:=Vector3(5.95*side,0,-12-i*27.)
			_beam(p,p+up*5.36,.105,DARK)
			_box(p+up*5.43,Vector3(.54,.54,.54),ZINC)
			_roof(p+up*5.69,.72,.72,.27,DARK)
	for i in 3:
		_wallblock(Vector3(-19+i*18.,0,-129),Vector3(17.,[16.,9.,22.][i],14.),[4,2,5][i],ASH)
		_obstacle(Vector3(-5.+i*4.1,0,-16.-i*2.))
	for k in 2:
		var a:=Vector3(-9.9,9+k*2,-28.-k*32)
		var b:=a+Vector3(10,-1.8,-2)
		_beam(a,b,.044,DARK)
		_beam(b,b+Vector3(10,1.56,-2),.044,DARK)
	_parapet(Vector3(-6,0,-8),5)

func _ridge():
	_crest(Vector3(56,0,-126),127.,14.,Color("737348"))
	_crest(Vector3(-52,0,-79),112.,8.,Color("717340"))
	for i in 5:
		var p:=Vector3(-6,0,-8.-i*13)
		_beam(p,p+up*6,.18,BURNT)
		for h:float in [5.2,5.8]:
			_beam(p+Vector3(-1,h,0),p+Vector3(1,h,0),.13,BURNT)
			if i==4:continue
			for dx:float in [-.83,.83]:
				var a:=p+Vector3(dx,h,0)
				var b:=a+Vector3(0,-.4,-6.5)
				_beam(a,b,.03,DARK)
				_beam(b,a+Vector3.FORWARD*13,.03,DARK)
	for i in 4:
		var p:Vector3=[Vector3(-23,0,-55),Vector3(-8,0,-38),Vector3(12,0,-64),Vector3(26,0,-46)][i]
		var house_height:=rng.randf_range(3.,4.8)
		origin=Transform3D(Basis(up,rng.randf_range(-.7,.4)),p)
		_wallblock(Vector3.ZERO,Vector3(8,house_height,7),1,STONE.lerp(ASH,rng.randf()),false)
		_roof(up*(house_height+.37),8.61,7.54,2.7,BRICK.darkened(.09*i))
		_box(Vector3(-2,house_height+2.17,.8),Vector3(.63,3.91,.63),BURNT)
		origin=Transform3D.IDENTITY
	for j in 22:
		var p:=Vector3(rng.randf_range(-32,31),0,rng.randf_range(-36,-18.))
		var h:=rng.randf_range(3.1,8.8)
		_beam(p,p+up*h,.16,BURNT)
		for k in 6:
			var a:=p+up*h*(.27+k*.12)
			var b:=a+Vector3(rng.randf_range(-1.7,1.7),1.5,.01)
			_beam(a,b,.078,BURNT)
			_beam(a.lerp(b,.6),b+Vector3(.55,-.24,.22),.047,DARK)
	for k in 12:
		var p:=Vector3(4.8+k*.27,0,-3.-k*1.91)
		_beam(p,p+up*1.08,.112,BURNT)
		for h:float in [.51,.91]:_beam(p+up*h,p+Vector3(.27,h,-1.91),.074,ASH,.166)
	for j in 6:_obstacle(Vector3(-13+j*4.2,0,-11.-j))
	for side:float in [-1.,1.]:
		_parapet(Vector3(-8.3 if side<0 else 3.6,0,-4.7),8)
		for k in 135:
			var p:=Vector3((4.+rng.randf()*6)*side,0,rng.randf_range(-11,6))
			var t:=p+Vector3(.09,rng.randf_range(.13,.48),.0)
			_face(p,p+Vector3.RIGHT*.098,t,t,Color("8c8749"))
