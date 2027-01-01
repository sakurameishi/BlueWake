extends Node3D
## Local -Z faces the approach. The woodwork, enamel sign and status paint
## are independent batches. Each site reuses the same three immutable meshes.
const UP:=Vector3.UP
const WHITE:=Color("f5edd7")
const GOLD:=Color("efb455")
const OAK:=Color("855c38")
const IRON:=Color("343b38")
const CLOTH:=Color("777247")
const RIM:=Color("b8a174")
const PANEL:=Color("172425")
const SIGNS:={1:Color("45d5bd"),2:Color("ff932e"),4:Color("848886")}
static var _meshes:=[]
static var _paints:={}
var _signal:MeshInstance3D
var _status:=0

func _init():
	name="FieldDepot"
	if _meshes.is_empty():
		# Share the vehicle builder's rods, indexed faces and coarse LOD.
		var b=preload("res://ground_models.gd").new()
		_canopy(b)
		_inventory(b)
		_mast(b)
		b._part("Workshop")
		_symbols(b)
		b._part("SupplyAndRepair")
		_markings(b)
		b._part("Signal")
		for entry in b._parts:_meshes.append(entry[3])
		var paint:=StandardMaterial3D.new()
		paint.vertex_color_use_as_albedo=true
		paint.vertex_color_is_srgb=true
		paint.roughness=.9
		paint.cull_mode=BaseMaterial3D.CULL_DISABLED
		_meshes[0].surface_set_material(0,paint)
		var enamel:StandardMaterial3D=paint.duplicate()
		enamel.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
		_meshes[1].surface_set_material(0,enamel)
		for code in SIGNS:
			var mark:StandardMaterial3D=enamel.duplicate()
			mark.vertex_color_use_as_albedo=false
			mark.albedo_color=SIGNS[code]
			_paints[code]=mark
	for i in _meshes.size():
		var part:=MeshInstance3D.new()
		part.name=["Workshop","SupplyAndRepair","Signal"][i]
		part.mesh=_meshes[i]
		part.visibility_range_end=1350.0
		part.visibility_range_end_margin=60.0
		if i==1:part.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if i==2:_signal=part
		add_child(part)
	set_status(1)

func set_status(status:int):
	var code:=1 if status==3 else (status if SIGNS.has(status) else 4)
	if _status==code:return
	_status=code
	_signal.material_override=_paints[code]

func _canopy(b):
	# Skids and sunk legs keep the downhill edge seated on uneven ground.
	b._box(Vector3(0,-.33,0),Vector3(6.72,.89,5.08),Color("494230"))
	b._detail=true
	for j in 20:
		b._box(Vector3((j-9.5)*.34,.112,0),Vector3(.331,.057,5.15),OAK.darkened((j%3)*.05))
	b._detail=false
	for side:float in [-1.,1.]:
		var x:=side*3.25
		for z:float in [-2.4,0.,2.4]:
			b._box(Vector3(x,1.,z),Vector3(.14,2.99,.14),OAK)
			b._rod(Vector3(x,1.76,z),Vector3(x*.76,2.62,z),.06,OAK)
			var anchor:=Vector3(side*4.22,.085,z*1.18)
			b._detail=true
			b._rod(Vector3(x,2.24,z),anchor,.014,RIM,4)
			b._rod(anchor-UP*.61,anchor+UP*.14,.055,IRON,5)
			b._detail=false
		b._box(Vector3(x,2.34,0),Vector3(.17,.16,5.32),OAK)
		b._box(Vector3(x,1.2,1.22),Vector3(.075,2.32,2.42),CLOTH.darkened(.24))
		b._rod(Vector3(x,2.13,-2.35),Vector3(x,2.13,0),.14,CLOTH,10)
		# Six sewn panels fall away from the ridge. A little sag between
		# ribs breaks the silhouette without a fabric simulation.
		for i in 6:
			var z:=-2.7+.90*i
			var shade:=CLOTH.lightened((i%3)*.031)
			for seg in 2:
				var a:=Vector3(0,3.62,z+seg*.45)
				var d:=a+Vector3.BACK*.45
				var c:=Vector3(side*3.57,2.41,d.z)
				var e:=Vector3(c.x,c.y,a.z)
				if seg==0:c.y-=.09
				else:e.y-=.09
				var mid:=a.lerp(e,.53)-UP*.13
				var far:=d.lerp(c,.53)-UP*.13
				b._face(a,d,far,mid,shade)
				b._face(mid,far,c,e,shade.darkened(.05))
				b._face(e,c,c-UP*.24,e-UP*.24,shade.darkened(.25))
				if seg==0:
					b._detail=true
					b._rod(a,mid,.023,RIM,4)
					b._rod(mid,e,.023,RIM,4)
					b._detail=false
		for z:float in [-2.7,2.7]:
			var peak:=Vector3(0,3.62,z)
			var edge:=Vector3(side*3.57,2.41,z)
			var mid:=peak.lerp(edge,.53)-UP*.13
			var foot:=Vector3(0,2.41,z)
			b._tri(peak,mid,foot,CLOTH.darkened(.14))
			b._tri(mid,edge,foot,CLOTH.darkened(.19))
			b._rod(peak,mid,.047,RIM,6)
			b._rod(mid,edge,.047,RIM,6)
	b._rod(Vector3(0,3.6,-2.73),Vector3(0,3.6,2.73),.065,RIM)

func _inventory(b):
	# The passage down the middle is open at both ends.
	for i in 7:
		var p:=Vector3(-2.34,.147+.455*floori(i/3.),-1.97+(i%3)*.82)
		var tint:=OAK.lightened((i%3)*.072)
		b._box(p+UP*.215,Vector3(1.22,.43,.74),tint)
		b._detail=true
		b._box(p+UP*.434,Vector3(1.24,.034,.76),tint.lightened(.18))
		for s:float in [-1.,1.]:
			b._box(p+Vector3(s*.45,.225,0),Vector3(.068,.46,.77),IRON)
			b._box(p+Vector3(0,.25,s*.38),Vector3(.29,.064,.04),IRON)
		b._detail=false
	for p:Vector3 in [Vector3(-2.72,.14,1.87),Vector3(-2.,.14,1.78),Vector3(-2.34,.14,1.15),
			Vector3(2.74,.14,-1.99),Vector3(2.02,.14,-2.1),Vector3(2.45,.14,-1.43)]:
		b._drum(p,.302,.92,Color("51563f"),12)
		b._detail=true
		for h:float in [.01,.31,.62,.90]:b._drum(p+UP*h,.317,.039,IRON,12)
		b._drum(p+Vector3(.12,.92,.14),.051,.038,IRON)
		b._drum(p+UP*.73,.306,.08,Color("b89a5e"),12)
		b._detail=false
	var bench:=Vector3(2.32,1.02,.95)
	b._box(bench,Vector3(1.36,.13,2.55),OAK)
	for s:float in [-1.,1.]:
		for d:float in [-1.,1.]:
			b._box(bench+Vector3(.53*s,-.46,1.09*d),Vector3(.12,.9,.12),IRON)
	b._box(bench+Vector3(0,.22,.65),Vector3(.92,.33,.44),Color("853e2c"))
	b._box(bench+Vector3(-.45,.205,-.91),Vector3(.28,.25,.33),IRON)
	b._detail=true
	b._rod(bench+Vector3(-.41,.42,.65),bench+Vector3(.41,.42,.65),.035,IRON)
	for i in 4:
		b._rod(bench+Vector3(.32,.10,-.42+i*.15),bench+Vector3(-.31,.10,-.46+i*.13),.029,Color("9d9b90"))
	b._detail=false

func _mast(b):
	for side:float in [-1.,1.]:
		var x:=side*1.37
		b._box(Vector3(x,3.94,0),Vector3(.155,2.78,.155),IRON)
		b._rod(Vector3(x,4.57,.04),Vector3(3.2*side,2.36,.04),.06,OAK)
	b._box(Vector3(0,5.52,0),Vector3(3.85,2.11,.22),PANEL)
	b._rod(Vector3(-1.36,6.39,0),Vector3(-1.36,7.9,0),.05,OAK)

func _symbols(b):
	# A double-sided sign with an open-jaw spanner and two cartridges.
	# The small offset on each side prevents z fighting at oblique angles.
	for side:float in [-1.,1.]:
		var plane:=Basis(UP,PI if side>0. else 0.)
		var origin:=Vector3(0,5.52,side*.16)
		var a:=origin+plane*Vector3(-1.28,-.47,0)
		var head:=origin+plane*Vector3(-.5,.35,0)
		var along:=a.direction_to(head)
		var across:=plane.z.cross(along)
		b._box(a.lerp(head,.5),Vector3(.23,a.distance_to(head),.04),WHITE,Basis(across,along,-plane.z))
		for j in 12:
			var v:=Vector3.RIGHT.rotated(Vector3.BACK,TAU*j/12.)
			var w:=Vector3.RIGHT.rotated(Vector3.BACK,TAU*(j+1)/12.)
			b._face(a+v*.21,a+w*.21,a+w*.095,a+v*.095,WHITE)
		for j in 10:
			var t:=.78+j*(TAU-1.56)/10.
			var u:=t+(TAU-1.56)/10.
			var v:=along*cos(t)+across*sin(t)
			var w:=along*cos(u)+across*sin(u)
			b._face(head+v*.375,head+w*.375,head+w*.197,head+v*.197,WHITE)
		for x:float in [.52,1.16]:
			var low:=origin+plane*Vector3(x,-.66,0)
			var dx:=plane.x*.212
			var top:=low+UP*.91
			b._face(low-dx,low+dx,top+dx,top-dx,GOLD)
			b._tri(top-dx,top+dx,top+UP*.50,WHITE)
			b._box(low+UP*.094,Vector3(.504,.11,.041),WHITE)

func _markings(b):
	for s:float in [-1.,1.]:
		b._box(Vector3(0,5.52+s*.975,0),Vector3(3.86,.174,.25),WHITE)
		b._box(Vector3(s*1.84,5.52,0),Vector3(.17,2.06,.25),WHITE)
		for z:float in [-2.4,2.4]:
			b._box(Vector3(s*3.25,1.64,z),Vector3(.16,.39,.16),WHITE)
	var p:=Vector3(-1.36,7.8,0)
	for j in 6:
		var q:=p+Vector3(.35,-.016,.09+.24*sin(j*1.4))
		b._face(p,q,q-UP*.84,p-UP*.84,WHITE)
		p=q
