extends RefCounted
## Metric, -Z forward. Each articulation has its own local mesh and pivot.
## The cache contains immutable geometry and socket descriptions, never nodes.

const SIDES := [-1.0,1.0]
const TYRE := Color("242627")
const DARK := Color("383d39")
const STEEL := Color("646b66")
const EDGE := Color("96998c")
const GLASS := Color("19343c")
const WOOD := Color("805333")
const LEATHER := Color("59452f")
const DUCK := Color("afa27b")
const WHITE := Color("e6e3cf")
const RED := Color("ae3627")
static var _cache := {}
static var _finish: StandardMaterial3D
static var _char: StandardMaterial3D

var _us: bool
var east:=false
var _paint: Color
var _shade: Color
var _parts := []
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _coarse := PackedInt32Array()
var _detail := false

var _companies:={}
func build(kind: String, us: bool, mg:=false, vehicle:="", field:Node3D=null) -> Node3D:
	var key := kind+("_US" if us else "_JP")+("_MG" if mg else "")
	if east and kind=="rifle":key+="_East"
	if vehicle!="": key+="_"+vehicle
	if _finish == null:
		_finish = StandardMaterial3D.new()
		_finish.vertex_color_use_as_albedo = true
		_finish.vertex_color_is_srgb = true
		_finish.roughness = 0.79
		_char = _finish.duplicate()
		_char.albedo_color = Color("695149")
		_char.roughness = 0.98
	if not _cache.has(key):
		_us = us
		_paint = Color("68704c") if us else Color("958450")
		if east and kind=="rifle":_paint=Color("91815c") if us else Color("606c65")
		_shade = _paint.darkened(0.31)
		_parts = []
		match kind:
			"tank":
				if vehicle=="": _tank(mg)
				else: _vehicle(vehicle,mg)
			"rifle":
				_rifle(mg)
				# A single silhouette replaces articulated legs, weapon and
				# body when the entire infantryman is only a few pixels tall.
				_box(Vector3(0,0.97,0),Vector3(0.46,0.99,0.34),_paint)
				_box(Vector3(0,0.29,0),Vector3(0.34,0.58,0.28),_shade)
				_box(Vector3(0,1.57,0),Vector3(0.31,0.28,0.32),_shade)
				_part("Distant")
			"aa": _flak()
			"at": _field_gun()
			"landing": _landing()
			_: push_error("Unsupported ground model "+kind)
		_cache[key] = _parts
	var root := Node3D.new()
	root.name = key
	for entry in _cache[key]:
		var parent := root if entry[1]=="" else root.get_node(entry[1]) as Node3D
		var part: Node3D
		if entry[3] == null or field!=null:
			part = Marker3D.new()
		elif entry.size()>4:
			# The wheels share immutable geometry. Only their poses are per vehicle.
			var wheels:=MultiMeshInstance3D.new()
			var instances:=MultiMesh.new()
			instances.transform_format=MultiMesh.TRANSFORM_3D
			instances.mesh=entry[3]
			instances.instance_count=entry[4].size()
			for j in instances.instance_count:
				instances.set_instance_transform(j,Transform3D(Basis.IDENTITY,entry[4][j]))
			wheels.multimesh=instances
			wheels.set_meta("axles",entry[4])
			wheels.set_meta("radius",entry[5])
			wheels.visibility_range_end=480
			part=wheels
		else:
			var body := MeshInstance3D.new()
			body.mesh = entry[3]
			# Keep silhouettes where the aircraft can still distinguish them.
			if kind=="rifle":
				if entry[0]=="Distant":
					body.visibility_range_begin=375
					body.visibility_range_end=1180
					body.visibility_range_end_margin=80
					body.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				else:
					body.visibility_range_end=375
			elif kind in ["tank","aa","at"]:
				body.visibility_range_end=3100
				body.visibility_range_end_margin=160
			part = body
		part.name = entry[0]
		part.position = entry[2]
		if entry[0]=="RearMG":part.rotation.y=PI
		if entry[0].begins_with("Broken"): part.visible=false
		parent.add_child(part)
	if field!=null:
		var group=_companies.get(key)
		if not is_instance_valid(group):
			group=preload("res://infantry_draw.gd").new()
			field.add_child(group)
			group.configure(_cache[key])
			if east:group.detail_range=132.0
			_companies[key]=group
		group.register(root)
	if vehicle!="":
		root.set_meta("rest",root.get_node("Turret/Gun").position)
		root.set_meta("recoil_m",CHASSIS[vehicle].kick)
	return root

func burn(root: Node3D) -> void:
	if not is_instance_valid(root) or root.has_meta("scorched"): return
	root.set_meta("scorched",true)
	for part in root.find_children("*","MeshInstance3D",true,false):
		part.material_override = _char
	for part in root.find_children("*","MultiMeshInstance3D",true,false):
		part.material_override = _char
	var turret := root.get_node_or_null("Turret") as Node3D
	if turret:
		turret.rotation.z = 0.13
		turret.rotation.y += 0.39
		turret.get_node("Gun").rotation.x = -0.32

func _part(label: String, pivot:=Vector3.ZERO, parent:="") -> void:
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var lod := {}
	if not _coarse.is_empty() and _coarse.size() < _indices.size():
		lod[0.095] = _coarse
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],lod)
	mesh.surface_set_material(0,_finish)
	_parts.append([label,parent,pivot,mesh])
	_vertices = PackedVector3Array()
	_normals = PackedVector3Array()
	_colors = PackedColorArray()
	_indices = PackedInt32Array()
	_coarse = PackedInt32Array()
	_detail = false

func _vertex(p: Vector3,n: Vector3,c: Color) -> void:
	_vertices.append(p)
	_normals.append(n)
	_colors.append(c)

func _face(a: Vector3,b: Vector3,c: Vector3,d: Vector3,color:Color) -> void:
	var k := _vertices.size()
	var n := (c-a).cross(d-b).normalized()
	_vertex(a,n,color)
	_vertex(b,n,color)
	_vertex(c,n,color)
	_vertex(d,n,color)
	_quad(k,k+1,k+2,k+3)

func _quad(a:int,b:int,c:int,d:int) -> void:
	var order := PackedInt32Array([a,c,b,a,d,c])
	_indices.append_array(order)
	if not _detail: _coarse.append_array(order)

func _tri(a: Vector3,b: Vector3,c: Vector3,color: Color) -> void:
	var k := _vertices.size()
	var n := (b-a).cross(c-a).normalized()
	_vertex(a,n,color)
	_vertex(b,n,color)
	_vertex(c,n,color)
	var order := PackedInt32Array([k,k+2,k+1])
	_indices.append_array(order)
	if not _detail: _coarse.append_array(order)

func _box(p: Vector3,size: Vector3,c: Color,frame:=Basis.IDENTITY) -> void:
	var x := frame.x*size.x*0.5
	var y := frame.y*size.y*0.5
	var z := frame.z*size.z*0.5
	_face(p-x+y+z,p+x+y+z,p+x+y-z,p-x+y-z,c.lightened(0.046))
	_face(p-x-y-z,p+x-y-z,p+x-y+z,p-x-y+z,c.darkened(0.24))
	_face(p-x-y+z,p+x-y+z,p+x+y+z,p-x+y+z,c)
	_face(p+x-y-z,p-x-y-z,p-x+y-z,p+x+y-z,c)
	_face(p+x-y+z,p+x-y-z,p+x+y-z,p+x+y+z,c)
	_face(p-x-y-z,p-x-y+z,p-x+y+z,p-x+y-z,c)

# Surface of revolution. Reversing the axial station builds a hollow muzzle.
func _lathe(a: Vector3,b: Vector3,rows: Array,steps: int,cap: Color) -> void:
	var axis := (b-a).normalized()
	var u := (Vector3.RIGHT if absf(axis.y)>0.98 else Vector3.UP).cross(axis).normalized()
	var v := axis.cross(u)
	var rays := PackedVector3Array()
	for i in steps:
		var theta := TAU*i/steps
		rays.append(u*cos(theta)+v*sin(theta))
	var start := a.lerp(b,rows[0][0])
	var r: float = rows[0][1]
	for i in steps:
		_tri(start,start+rays[(i+1)%steps]*r,start+rays[i]*r,rows[1][2])
	for j in range(1,rows.size()):
		var end := a.lerp(b,rows[j][0])
		var t: float = rows[j][1]
		var first := _vertices.size()
		var travel := (end-start).dot(axis)
		for i in steps:
			var n := (rays[i]*travel+axis*(r-t)).normalized()
			_vertex(start+rays[i]*r,n,rows[j][2])
			_vertex(end+rays[i]*t,n,rows[j][2])
			var k := first+i*2
			var m := first+((i+1)%steps)*2
			_quad(k,m,m+1,k+1)
		start = end
		r = t
	for i in steps:
		_tri(start,start+rays[i]*r,start+rays[(i+1)%steps]*r,cap)

func _rod(a: Vector3,b: Vector3,r: float,c: Color,n:=7,tip:=-1.0) -> void:
	_lathe(a,b,[[0,r],[1,r if tip<0.0 else tip,c]],n,c)

func _drum(p: Vector3,r:float,h:float,c:Color,n:=12,tip:=-1.0) -> void:
	_rod(p,p+Vector3.UP*h,r,c,n,tip)

# Successive horizontal rings give slanted cheeks and glacis plates.
# Each tier is [height, half-width, bow z, stern z, corner cut, face colour].
func _armour(rings: Array, field_coat:=false) -> void:
	var last := PackedVector3Array()
	for index in rings.size():
		var row: Array = rings[index]
		var h: float = row[0]
		var w: float = row[1]
		var f: float = row[2]
		var b: float = row[3]
		var cut: float = row[4]
		var corners := PackedVector3Array([
			Vector3(-w+cut,h,b),Vector3(w-cut,h,b),Vector3(w,h,b-cut),Vector3(w,h,f+cut),
			Vector3(w-cut,h,f),Vector3(-w+cut,h,f),Vector3(-w,h,f+cut),Vector3(-w,h,b-cut)])
		for i in 8:
			var j := (i+1)%8
			if index==0:
				_tri(Vector3(0,h,(b+f)*0.5),corners[j],corners[i],DARK)
			else:
				var paint: Color = row[5]
				if field_coat and index==2 and i in [2,6]:
					_field_coat(last[i],last[j],corners[j],corners[i],paint)
				else:
					_face(last[i],last[j],corners[j],corners[i],paint.darkened(0.063) if i%2 else paint)
			if index==rings.size()-1:
				_tri(Vector3(0,h,(b+f)*0.5),corners[i],corners[j],row[5])
		last = corners

# Break up long riveted side plates with irregular field-applied paint.
# These are cuts in the surface, so the two shades never overlap or flicker.
func _field_coat(a:Vector3,b:Vector3,c:Vector3,d:Vector3,base:Color)->void:
	var shades:=[base,Color("6a6b42"),Color("685235"),base,Color("5f673e"),base,Color("785a37")]
	var cuts:=[0.0,0.175,0.282,0.353,0.574,0.726,0.882,1.0]
	var shift:=[0.0,-0.088,-0.067,0.029,-0.047,0.086,0.032,0.0]
	var axis:=(b-a).cross(d-a).normalized()
	for i in shades.size():
		var l:float=cuts[i]
		var r:float=cuts[i+1]
		_face(a.lerp(b,l),a.lerp(b,r),d.lerp(c,r+shift[i+1]),d.lerp(c,l+shift[i]),shades[i])
	_detail=true
	for i in 16:
		var station:=(i+0.5)/16.0
		for height:float in [0.148,0.826]:
			var p:=a.lerp(b,station).lerp(d.lerp(c,station),height)
			_rod(p-axis*0.004,p+axis*0.018,0.017,base.lightened(0.081),5,0.014)
	_detail=false

func _mark(p: Vector3,normal: Vector3,r: float) -> void:
	var up := Vector3.FORWARD if normal.y>0.5 else Vector3.UP
	up = up.slide(normal).normalized()
	var steps := 10 if _us else 16
	var prev := up*r
	for i in range(1,steps+1):
		var next := up.rotated(normal,TAU*i/steps)*r*(0.39 if _us and i%2 else 1.0)
		_tri(p,p+prev,p+next,WHITE)
		prev = next
	if not _us:
		_rod(p+normal*0.001,p+normal*0.003,r*0.78,RED,16)

# The guide wheels are recessed inside a continuous belt. The bottom run
# sits on y=0, with individual grouser plates on the exposed upper run.
func _track(side: float,offset: float) -> void:
	var loop := [Vector2(0,-1.92),Vector2(0.26,-2.59),Vector2(0.69,-2.77),Vector2(1.02,-2.61),
		Vector2(1.075,-2.29),Vector2(1.04,2.42),Vector2(0.85,2.73),Vector2(0.45,2.71),
		Vector2(0.16,2.31),Vector2(0,1.93)]
	var outer := PackedVector3Array()
	var inner := PackedVector3Array()
	var x := offset*side
	var width := 0.438 if _us else 0.396
	for yz: Vector2 in loop:
		var point := Vector3(x,yz.x,yz.y)
		outer.append(point)
		inner.append(Vector3(x,0.54+0.813*(yz.x-0.54),yz.y*0.961))
	var tread := Vector3.RIGHT*width*0.5
	for i in outer.size():
		var j := (i+1)%outer.size()
		var a := outer[i]
		var b := outer[j]
		_face(a-tread,b-tread,b+tread,a+tread,TYRE)
		_face(inner[i]+tread,inner[j]+tread,inner[j]-tread,inner[i]-tread,DARK)
		_face(a+tread,b+tread,inner[j]+tread,inner[i]+tread,DARK)
		_face(b-tread,a-tread,inner[i]-tread,inner[j]-tread,DARK)
		_detail = true
		var n := maxi(2,roundi(a.distance_to(b)/0.173))
		var normal := (b-a).normalized().cross(Vector3.RIGHT)
		for k in n:
			var pad := a.lerp(b,(k+0.5)/n)
			var strip := (b-a)*0.28/n
			var rim := pad+tread*side*1.014
			var lower := rim-normal*0.063
			if side>0: _face(rim-strip,rim+strip,lower+strip,lower-strip,STEEL)
			else: _face(rim+strip,rim-strip,lower-strip,lower+strip,STEEL)
			if pad.y>0.06:
				var raised := pad+normal*0.007
				_face(raised-strip-tread,raised+strip-tread,raised+strip+tread,raised-strip+tread,DARK)
		_detail = false
	var hubs := [-2.32,-1.77,-1.07,-0.35,0.35,1.07,1.77,2.32] if _us else [-2.32,-1.84,-1.07,-0.38,0.38,1.07,1.84,2.32]
	var axle := Vector3.RIGHT*side
	for i in hubs.size():
		var end := i==0 or i==7
		var centre := Vector3(x,0.62 if end else 0.404,hubs[i])
		var r := 0.36 if end else 0.314
		var hub := centre+axle*0.176
		_lathe(centre-axle*0.18,hub,[[0,r],[0.92,r,TYRE],[1.0,r*0.87,DARK]],10,_shade)
		_rod(hub-axle*0.012,hub+axle*0.051,r*0.49,_paint,8,r*0.37)
		_detail = true
		_rod(hub+axle*0.042,hub+axle*0.083,r*0.24,STEEL,6)
		_detail = false
	for z: float in [-1.4,0,1.4]:
		var bar := Vector3(x,0.72,z)+axle*0.144
		if _us:
			_box(bar,Vector3(0.17,0.35,0.45),_shade)
			_box(bar+Vector3.UP*0.15,Vector3(0.22,0.09,0.55),_paint)
		else:
			_rod(bar-Vector3.BACK*0.49,bar+Vector3.BACK*0.49,0.109,_paint,7)
		for k: float in SIDES:
			_rod(bar,bar+Vector3(0,-0.32,k*0.35),0.075,_paint,5)
			_detail = true
			var lug := bar+Vector3(0,-0.045,k*0.143)
			_rod(lug+axle*0.053,lug+axle*0.116,0.038,STEEL,6)
			_detail = false

# All hull dimensions exclude the barrel. The origin lies in the centre of
# the track contact plane. Distances for the two tread runs are independent.
const TankGuns:=preload("res://tank_guns.gd")
const VEHICLES:=preload("res://armor.gd").TYPES
const CHASSIS:={
	"t3485":{"kick":0.27,"road":5,"paint":Color("667049")},
	"is2":{"kick":0.40,"road":6,"paint":Color("545f3b")},
	"isu152":{"kick":0.43,"road":6,"paint":Color("59653f")},
	"pz4":{"kick":0.24,"road":8,"paint":Color("a39668")},
	"panther":{"kick":0.27,"road":8,"paint":Color("958459")},
	"stug3":{"kick":0.24,"road":6,"paint":Color("857d57")},
	"sherman":{"kick":0.24,"road":6,"paint":Color("69744d")},
	"pershing":{"kick":0.31,"road":6,"paint":Color("515f43")},
	"m16":{"kick":0.027,"road":4,"paint":Color("687557")},
	"ha_go":{"kick":0.135,"road":4,"paint":Color("9f874a")},
	"chi_ha":{"kick":0.18,"road":6,"paint":Color("918042")},
	"tk94":{"kick":0.021,"road":4,"paint":Color("937a4a")},
	"ta_se":{"kick":0.068,"road":4,"paint":Color("697344")}
}

func animate_vehicle(model:Node3D,left_distance:float,right_distance:float,recoil:float,left_broken:bool,right_broken:bool) -> void:
	if not model.has_meta("rest") or model.has_meta("scorched"): return
	var gun:=model.get_node("Turret/Gun") as Node3D
	var coax:=model.get_node_or_null("Turret/Coax") as Node3D
	if coax!=null:coax.rotation.x=gun.rotation.x
	var rest:Vector3=model.get_meta("rest")
	gun.position=rest+gun.basis.z*clampf(recoil,0.0,1.0)*float(model.get_meta("recoil_m"))
	for index in 2:
		var side:="L" if index==0 else "R"
		var broken:=left_broken if index==0 else right_broken
		var dist:=left_distance if index==0 else right_distance
		var track:=model.get_node_or_null("Track"+side) as Node3D
		if track==null: continue
		if track.visible==broken:
			track.visible=not broken
			model.get_node("Broken"+side).visible=broken
		var treads:=track.get_node("Treads") as Node3D
		if not broken: treads.position.z=-fposmod(dist,0.152)
		var wheels:=model.get_node("Wheels"+side) as MultiMeshInstance3D
		_spin_wheels(wheels,dist)
		var front:=model.get_node_or_null("Front"+side) as MultiMeshInstance3D
		if front!=null: _spin_wheels(front,dist)

func _spin_wheels(wheels:MultiMeshInstance3D,dist:float) -> void:
	var hubs:PackedVector3Array=wheels.get_meta("axles")
	var spin:=Basis(Vector3.RIGHT,-dist/float(wheels.get_meta("radius")))
	for j in hubs.size():
		wheels.multimesh.set_instance_transform(j,Transform3D(spin,hubs[j]))

func _vehicle(id:String,mg:bool) -> void:
	var spec:Dictionary=VEHICLES[id]
	if spec.has("arc"):
		_east_vehicle(id,spec)
		return
	var size:Vector3=spec.size
	var h:float=spec.turret_y
	var f:=size.z*0.5
	var belt:=size.x*(0.182 if id=="pershing" else 0.159)
	var height:=h*(0.627 if id!="tk94" else 0.70)
	var pivot:=Vector3(0,h,size.z*(0.2 if id=="m16" else (0.23 if id=="tk94" else -0.08)))
	_paint=CHASSIS[id].paint
	_shade=_paint.darkened(0.29)
	for side:float in SIDES:
		_running_gear(id,side,size.x,size.z,belt,height)
	if id=="m16": _truck_body()
	else: _tank_body(id,size.x,h,f,height,belt)
	_part("Body")
	if spec.aa:
		_aa_vehicle(id,pivot)
	else:
		_tank_turret(id,pivot,size)
	var weapons:Array=TankGuns.ROSTER.get(id,[])
	for key:String in weapons:
		if key!="roof":_tank_mg(id,key)
	# Legacy AI and player rigs share exactly one heavy machine gun.
	if mg or "roof" in weapons:
		var pintle:=Vector3(-0.29,(size.y-h)*0.77,0.312)
		var pedestal:=TankGuns.mount(id,"roof").y-pintle.y if "roof" in weapons else maxf(0.344,2.75-pivot.y-pintle.y)
		_drum(Vector3.ZERO,0.117,0.082,_shade)
		_drum(Vector3.UP*0.071,0.044,pedestal-0.103,STEEL)
		for side:float in SIDES:
			_box(Vector3(0.097*side,pedestal-0.062,0),Vector3(0.028,0.178,0.111),DARK)
		_box(Vector3(0,pedestal-0.097,0),Vector3(0.217,0.048,0.091),DARK)
		_part("AAMount",pintle,"Turret")
		_machine_gun("Turret/AAMount",Vector3.UP*pedestal,true)

# Berlin and the Oder. The two assault guns keep the entire fighting
# compartment in Body. Their Turret node is just the traversing gun shield.
func _east_vehicle(id:String,spec:Dictionary):
	var size:Vector3=spec.size
	var h:float=spec.turret_y
	var pivot:=TankGuns.Armor.pivot(id)
	var fixed:bool=spec.arc<180.0
	var w:=size.x*0.5
	var l:=size.z*0.5
	var top:=h*(0.72 if fixed else 0.63)
	var belt:float={"t3485":0.5,"is2":0.65,"isu152":0.65,"panther":0.66,"pz4":0.4,"stug3":0.4}[id]
	_paint=CHASSIS[id].paint
	_shade=_paint.darkened(0.27)
	var light:=_paint.lightened(0.086)
	for side:float in SIDES:_running_gear(id,side,size.x,size.z,belt,top)
	var vertical:=id in ["pz4","stug3"]
	var nose:=0.72 if vertical else 0.594
	var deck:=w*(0.77 if _us else 0.808)
	_armour([[0.36,w-belt,-l*0.743,l*0.806,0.097],
		[top*0.757,w-belt*0.9,-l*0.956,l*0.944,0.088,_shade],
		[top+0.054,w*0.948,-l*(0.76 if vertical else 0.867),l*0.93,0.085,_paint],
		[h,deck,-l*nose,l*0.831,0.104,_paint]],not _us)
	if "bow" in TankGuns.ROSTER[id]:
		_ball_ring(TankGuns.mount(id,"bow"),Vector3.FORWARD.rotated(Vector3.RIGHT,0.15 if vertical else 0.92))
	if not fixed:
		var port:=Vector3(-0.56,h*0.817,-l*(0.742 if vertical else 0.756))
		var slope:=Basis(Vector3.RIGHT,0.10 if vertical else 0.945)
		_box(port,Vector3(0.521,0.413,0.136),_shade,slope)
		_box(port+slope*Vector3(0,0.079,-0.082),Vector3(0.30,0.071,0.061),GLASS,slope)
	for side:float in SIDES:
		var edge:=side*(w-0.49*belt)
		_box(Vector3(edge,top+0.051,0),Vector3(belt+0.062,0.059,l*1.912),_paint)
		_box(Vector3(edge,top-0.051,-l*0.956),Vector3(belt+0.066,0.317,0.058),_paint,Basis(Vector3.RIGHT,0.302))
		var tow:=Vector3(side*0.748,top*0.81,-l*0.955)
		_rod(tow-Vector3.RIGHT*0.065,tow+Vector3.RIGHT*0.065,0.107,_shade,10)
		var light_base:=Vector3(side*0.986,top+0.125,-l*0.738)
		_rod(light_base,light_base+Vector3.UP*0.137,0.031,_shade)
		_rod(light_base+Vector3.UP*0.14,light_base+Vector3(0,0.14,-0.109),0.084,_shade,12)
		_rod(light_base+Vector3(0,0.14,-0.11),light_base+Vector3(0,0.14,-0.117),0.069,EDGE,12)
		if _us:
			# External fuel drums, straps, tail pipes and deck grilles.
			for i in 2:
				var start:=Vector3(edge,top+0.267,l*0.241+i*1.019)
				var end:=start+Vector3.BACK*0.969
				_rod(start,end,0.184,light,14)
				for t:float in [0.144,0.841]:
					var cuff:=start.lerp(end,t)
					_rod(cuff,cuff+Vector3.BACK*0.052,0.194,_shade,14)
				_drum(end+Vector3(0,0.173,-0.13),0.039,0.039,DARK)
			var pipe:=Vector3(side*0.634,h*0.80,l*0.84)
			_rod(pipe,pipe+Vector3.BACK*0.352,0.102,DARK,12)
			_louvres(Vector3(side*0.547,h,l*0.587),0.792,l*0.319)
		else:
			var exhaust:=Vector3(side*0.36,h*0.59,l*0.938)
			_rod(exhaust,exhaust+Vector3.UP*0.61,0.112,Color("594236"),11)
			_rod(exhaust+Vector3.UP*0.56,exhaust+Vector3.UP*0.808,0.061,DARK,11)
			for i in 2:
				var fan:=Vector3(side*0.654,h,l*(0.448+i*0.226))
				_drum(fan,0.29,0.026,DARK,14)
				_detail=true
				for k in 6:
					_box(fan+Vector3.UP*0.035,Vector3(0.57,0.022,0.019),_shade,Basis(Vector3.UP,k*PI/6))
				_detail=false
			# Segmented side skirts leave the suspension visible.
			var drop:=0.264 if id=="panther" else 0.612
			for i in 5:
				var skirt:=Vector3(side*(w+0.039),top+0.13-drop*0.5,(i-2)*l*0.337)
				_box(skirt,Vector3(0.028,drop,l*0.327),[_paint,Color("666841"),Color("866449")][(i+int(side>0))%3])
				_box(skirt+Vector3(-side*0.068,drop*0.393,0),Vector3(0.193,0.071,0.075),_shade)
		_case(Vector3(edge,top+0.079,-l*0.206),Vector3(belt*0.767,0.224,0.796),_paint)
		var cable:=Vector3(edge,top+0.143,-l*0.718)
		_detail=true
		_rod(cable,cable+Vector3.BACK*1.13,0.026,STEEL)
		_detail=false
	# Spare track links carried on the glacis.
	for j in 7:
		var at:=Vector3((j-3)*0.147,top*0.77,-l*0.963)
		_box(at,Vector3(0.14,0.226,0.048),DARK)
		_detail=true
		_box(at+Vector3.FORWARD*0.035,Vector3(0.071,0.234,0.039),STEEL)
		_detail=false
	var ht:=size.y-h
	var cap:=ht*0.795
	var tw:=w*(0.681 if not fixed else 0.834)
	if fixed:
		var z:=pivot.z
		_armour([[h-0.173,tw,z-0.126,l*0.407,0.204],
			[h+0.184,tw,z-0.069,l*0.383,0.204,_shade],
			[h+cap,tw*0.905,z+0.233,l*0.295,0.214,_paint]],not _us)
		_east_roof(id,Vector3(0,h+cap,0),tw,ht-cap)
		_east_sign(tw,cap,h,0.12)
	_part("Body")
	if fixed:
		_rod(Vector3(0,ht*0.44,0.274),Vector3(0,ht*0.44,-0.251),ht*0.394,_shade,18,ht*0.33)
	else:
		_drum(Vector3.ZERO,tw*0.839,0.132,_shade,20)
		if _us:
			_cast_shell(tw,0.977 if id=="t3485" else 1.089,1.412,cap)
			if id=="is2":_ball_ring(TankGuns.mount(id,"rear"),Vector3.BACK)
			for side:float in SIDES:
				var handle:=Vector3(side*(tw+0.037),cap*0.674,0.301)
				_rod(handle,handle+Vector3.BACK*0.517,0.021,STEEL,6)
				for d:float in [0.0,0.517]:
					_rod(handle+Vector3.BACK*d,handle+Vector3(-side*0.289,0,d),0.019,STEEL)
		else:
			var front:=-1.114 if id=="panther" else -1.004
			_armour([[0.083,tw*0.926,front,1.137,0.33],
				[0.245,tw,front,1.201,0.327,_shade],
				[cap,tw*0.846,front+0.134,1.058,0.311,_paint]],true)
			if id=="pz4":
				_case(Vector3(0,0.251,1.244),Vector3(1.438,0.471,0.473),_shade)
				for side:float in SIDES:
					_box(Vector3(side*(tw+0.051),cap*0.582,0.404),Vector3(0.037,cap*0.77,1.412),_paint)
					for z:float in [-0.232,0.897]:_box(Vector3(side*tw,0.332,z),Vector3(0.293,0.045,0.034),_shade)
		_east_roof(id,Vector3(0,cap,0),tw,ht-cap)
		_east_sign(tw+(0.095 if id=="pz4" else 0.0),cap,0,0.042)
	_part("Turret",pivot)
	_east_gun(id,spec)
	for key:String in TankGuns.ROSTER[id]:
		if key!="roof":
			_tank_mg(id,key)
			continue
		var mount:=TankGuns.mount(id,key)
		var pintle:=Vector3(mount.x,cap,mount.z)
		var swivel:=Vector3.UP*(mount.y-cap)
		_drum(Vector3.ZERO,0.062,swivel.y,_shade,10)
		_drum(Vector3.ZERO,0.127,0.069,_paint,12)
		if id=="stug3":
			for s:float in SIDES:_box(swivel+Vector3(s*0.185,0.047,-0.236),Vector3(0.245,0.402,0.031),_paint)
		_part("AAMount",pintle,"Turret")
		_machine_gun("Turret/AAMount",swivel,true)

func _east_roof(id:String,at:Vector3,w:float,cap:float):
	var cup:=at+Vector3(-w*0.407,-0.014,0.317)
	_lathe(cup,cup+Vector3.UP*cap,[[0,0.311],[0.26,0.314,_shade],[0.31,0.29,GLASS],
		[0.77,0.29,GLASS],[0.82,0.309,_shade],[1,0.278,_paint]],16,_paint)
	_drum(at+Vector3(0.379,-0.023,0.162),0.258,0.059,_shade,14)
	_drum(at+Vector3(0.379,0.031,0.162),0.236,0.022,_paint,14)
	var antenna:=at+Vector3(0.501,-0.071,0.623)
	_drum(antenna,0.053,0.213,_shade,8)
	_rod(antenna+Vector3.UP*0.182,antenna+Vector3(0.017,1.623,0.109),0.012,DARK,6,0.005)
	if id=="t3485":
		for s:float in SIDES:_drum(at+Vector3(s*0.207,-0.057,0.784),0.172,0.119,_paint,10)
	_detail=true
	for i in 8:
		var frame:=Basis(Vector3.UP,i*PI*0.25)
		_box(cup+Vector3.UP*cap*0.534+frame.z*0.292,Vector3(0.089,cap*0.57,0.045),_paint,frame)
	_box(cup+Vector3.UP*cap,Vector3(0.216,0.037,0.049),DARK)
	_detail=false

func _east_sign(w:float,h:float,base:float,depth:float):
	for side:float in SIDES:
		var p:=Vector3(side*w,base+0.525*h,depth)
		_box(p-Vector3.RIGHT*side*0.052,Vector3(0.125,h*0.543,h*0.682),_paint)
		p.x+=side*0.014
		if _us:
			var outer:=Vector3.UP*h*0.244
			for j in 10:
				var tip:=Vector3.UP.rotated(Vector3.RIGHT*side,TAU*(j+1)/10)*h*(0.102 if j%2==0 else 0.244)
				_tri(p,p+outer,p+tip,RED)
				outer=tip
		else:
			for i in 2:
				var frame:=Basis(Vector3.RIGHT,PI*0.5*i)
				_box(p+Vector3.RIGHT*side*i*0.002,Vector3(0.004,0.46*h,h*0.159),WHITE,frame)
				_box(p+Vector3.RIGHT*side*(0.006+i*0.002),Vector3(0.004,0.462*h,h*0.084),TYRE,frame)

func _east_gun(id:String,spec:Dictionary):
	var bore:float=spec.caliber*0.0005
	var tip:Vector3=Vector3.FORWARD*spec.tube
	var radius:=0.292 if id in ["is2","isu152","panther"] else 0.239
	if id in ["panther","t3485","pz4"]:
		_lathe(Vector3.LEFT*0.501,Vector3.RIGHT*0.501,[[0,radius*0.923],[0.081,radius,_shade],
			[0.923,radius,_paint],[1,radius*0.923,_shade]],16,_shade)
	else:
		_rod(Vector3.BACK*0.084,Vector3.FORWARD*0.471,radius*1.21,_paint,20,radius*0.688)
	_rod(Vector3.FORWARD*0.183,Vector3.FORWARD*0.583,radius*0.66,_shade,16,bore*2.51)
	_lathe(Vector3.FORWARD*0.459,tip,[[0,bore*2.51],[0.231,bore*2.296,_paint],[0.244,bore*1.937,DARK],
		[0.962,bore*1.57,_paint],[1.0,bore*1.603,STEEL],[1.0,bore,EDGE],[0.912,bore,TYRE]],16,TYRE)
	if id!="t3485":
		var ring:=bore*2.563
		var n:=7 if id=="isu152" else 2
		var length:=0.633 if id=="isu152" else 0.371
		for i in n+1:
			var mouth:=tip+Vector3.BACK*(i*length/n)
			_rod(mouth,mouth+Vector3.BACK*0.037,ring,_shade,16)
		for s:float in SIDES:
			_box(tip+Vector3(0,s*ring*0.799,length*0.5),Vector3(ring*1.133,ring*0.383,length),_shade)
			_box(tip+Vector3(s*ring*0.718,0,length*0.5),Vector3(0.011,ring*0.92,length*0.961),TYRE)
		_rod(tip,tip+Vector3.FORWARD*0.005,bore,TYRE,16)
	_part("Gun",TankGuns.gun_axis(id),"Turret")
	_parts.append(["Muzzle","Turret/Gun",tip,null])

func _ball_ring(ball:Vector3,normal:Vector3):
	_rod(ball-normal*0.131,ball+normal*0.037,0.179,_shade,14,0.147)
	_rod(ball+normal*0.036,ball+normal*0.062,0.144,DARK,14,0.124)
	_detail=true
	for i in 8:
		var axis:=ball+normal*0.046+Vector3.RIGHT.rotated(normal,i*TAU/8.0)*0.132
		_rod(axis,axis+normal*0.019,0.013,STEEL,6)
	_detail=false

func _tank_mg(id:String,key:String):
	# The coaxial tube follows the main gun's elevation, but it has its
	# own trunnion and does not ride the cannon's recoiling breech.
	var pivot:=TankGuns.mount(id,key)
	var tip:Vector3=Vector3.FORWARD*TankGuns.LENGTH[key]
	var coax:=key=="coax"
	var base:=Vector3.FORWARD*(0.317 if coax else 0.145)
	if coax:
		_rod(Vector3.FORWARD*0.146,base,0.096,_shade,13,0.068)
	else:
		_lathe(Vector3.BACK*0.079,base,[[0,0.083],[0.42,0.133,_paint],
			[0.717,0.104,_shade],[0.96,0.063,STEEL],[1.0,0.061,DARK]],14,_shade)
	var barrel_color:=DARK if _us else _shade
	_lathe(base,tip,[[0,0.046],[0.07,0.046,STEEL],[0.087,0.035,barrel_color],
		[0.735,0.032,barrel_color],[0.753,0.024,STEEL],[0.911,0.022,DARK],
		[0.924,0.029,DARK],[1.0,0.029,STEEL],[1.0,0.016,EDGE],[0.908,0.015,TYRE]],10,TYRE)
	_detail=true
	if _us:
		for i in 6:
			var collar:=base.lerp(tip,0.133+0.108*i)
			_rod(collar,collar+Vector3.FORWARD*0.011,0.036,TYRE,9)
	else:
		for f:float in [0.197,0.591]:
			var collar:=base.lerp(tip,f)
			_rod(collar,collar+Vector3.FORWARD*0.019,0.042,_paint,9)
	var path:String=TankGuns.PATHS[key]
	_part(path.get_file(),pivot,path.get_base_dir())
	_parts.append(["Muzzle",path,tip,null])

func _tank_body(id:String,w:float,h:float,f:float,height:float,belt:float) -> void:
	var heavy:=id=="pershing"
	var tiny:=id=="tk94"
	var belly:=w*0.345
	var upper:=w*(0.416 if not heavy else 0.38)
	var nose:=-f*(0.643 if _us else 0.799)
	var light:=_paint.lightened(0.086)
	var camo:=_paint if _us else Color("67643a")
	# Lower hull, cast transmission cover and stepped upper deck.
	_armour([[h*0.194,belly*0.85,-f*0.821,f*0.844,0.085],
		[h*0.39,belly,-f*0.973,f*0.964,0.13,_shade],
		[height*1.04,belly,-f*0.914,f*0.949,0.098,_paint]])
	if id=="sherman":
		var diff:=Vector3(0,0.714,-f*0.862)
		_rod(diff-Vector3.RIGHT*belly,diff+Vector3.RIGHT*belly,0.393,_paint,18)
		_box(diff+Vector3(0,0.286,-0.256),Vector3(2*belly,0.074,0.089),_shade)
		_detail=true
		for i in range(-5,6):
			var bolt:=diff+Vector3(i*belly*0.172,0.29,-0.29)
			_rod(bolt,bolt+Vector3.FORWARD*0.029,0.027,light,6)
		_detail=false
	_armour([[height*0.95,belly,-f*0.945,f*0.941,0.125],
		[height+0.068,upper,-f*(0.882 if _us else 0.901),f*0.953,0.146,_shade],
		[h*0.94,upper*0.962,nose-0.054,f*0.875,0.168,_paint],
		[h,upper*0.91,nose,f*0.809,0.159,camo]],not _us)
	for sign_x:float in SIDES:
		var outer:=Vector3.RIGHT*sign_x
		var shelf:=Vector3(sign_x*(w-belt)*0.5,height+0.064,0)
		_box(shelf,Vector3(belt+0.047,0.04,f*1.911),_paint)
		_box(shelf+outer*belt*0.493-Vector3.UP*0.034,Vector3(0.036,0.103,f*1.916),_shade)
		_box(shelf+Vector3(0,-0.074,-f*0.945),Vector3(belt+0.054,0.039,0.233),_paint,Basis(Vector3.RIGHT,-0.704))
		if id!="tk94":
			var point:=Vector3(sign_x*upper*0.61,h,nose+0.292)
			_drum(point,0.206,0.038,_shade)
			_drum(point+Vector3.UP*0.035,0.191,0.043,light)
			_box(point+Vector3(0,0.101,-0.091),Vector3(0.146,0.085,0.078),_shade)
			_box(point+Vector3(0,0.103,-0.134),Vector3(0.116,0.028,0.016),GLASS)
		if _us:
			var stow:=shelf+Vector3(-sign_x*belt*0.125,0.019,f*0.514)
			if heavy:
				for n in 4:
					_case(shelf+Vector3(0,0.018,-1.12+n*0.944),Vector3(0.475,0.283,0.904),_paint)
			else:
				_case(stow,Vector3(0.362,0.297,0.81),_paint)
				var rail:=Vector3(sign_x*(upper+0.024),h-0.205,-0.437)
				_rod(rail-Vector3.BACK*0.766,rail+Vector3.BACK*0.728,0.027,WOOD,8)
				_box(rail+Vector3.BACK*0.771,Vector3(0.051,0.181,0.296),STEEL)
				for z:float in [-0.53,0.55]:
					_box(rail+Vector3(0,0,z),Vector3(0.163,0.083,0.057),_shade)
		else:
			var silencer:=shelf+Vector3(-sign_x*0.036,0.14,f*0.371)
			var end:=silencer+Vector3.BACK*f*0.472
			_rod(silencer,end,belt*0.357,Color("6e4e34"),13)
			_rod(end-Vector3.BACK*0.01,end+Vector3.BACK*0.231,0.049,DARK,9)
			_detail=true
			for t:float in [0.08,0.88]:
				var ring:=silencer.lerp(end,t)
				_rod(ring,ring+Vector3.BACK*0.063,belt*0.39,_shade,9)
			for i in 10:
				var stud:=shelf+outer*(belt*0.50+0.011)+Vector3(0,-0.032,f*(i*0.196-0.884))
				_rod(stud,stud+outer*0.02,0.018,light,6)
			_detail=false
		var lamp:=shelf+Vector3(-sign_x*belt*0.124,0.113,-f*0.857)
		_rod(lamp+Vector3.BACK*0.113,lamp,0.089,_shade,10)
		_rod(lamp,lamp+Vector3.FORWARD*0.021,0.071,DUCK,10)
		_detail=true
		for edge:float in SIDES:
			_rod(lamp+Vector3(edge*0.121,-0.097,0),lamp+Vector3(edge*0.112,0.122,0.031),0.012,DARK,5)
		_rod(lamp+Vector3(-0.118,0.122,0.031),lamp+Vector3(0.118,0.122,0.031),0.012,DARK,5)
		for front_back:float in SIDES:
			var eye:=Vector3(sign_x*belly*0.711,height*0.641,front_back*f*0.966)
			_box(eye,Vector3(0.095,0.179,0.17),_shade)
			_rod(eye-Vector3.RIGHT*0.064,eye+Vector3.RIGHT*0.064,0.041,STEEL,8)
		_detail=false
	var tail:=Vector3(0,height*0.721,f*0.964)
	var tail_width:=belly*(0.627 if _us else 0.738)
	_box(tail,Vector3(tail_width*2.0,height*0.406,0.056),_shade)
	if _us:
		for n in 4:
			_box(tail+Vector3(0,(n-1.5)*height*0.077,0.055),Vector3(tail_width*1.821,0.041,0.071),DARK,Basis(Vector3.RIGHT,0.431))
	else:
		_box(tail+Vector3.BACK*0.045,Vector3(tail_width*1.78,height*0.323,0.044),_paint)
	for s:float in SIDES:
		_box(tail+Vector3(s*tail_width*0.71,height*0.149,0.058),Vector3(0.15,0.072,0.088),STEEL)
		var light_at:=tail+Vector3(s*belly*0.82,height*0.12,0.008)
		_box(light_at,Vector3(0.111,0.165,0.072),_shade)
		_box(light_at+Vector3(0,0.039,0.041),Vector3(0.086,0.061,0.018),Color("8f3121"))
	if tiny:
		# TK driver to starboard, small rear-mounted machine-gun turret.
		_box(Vector3(0.267,h+0.076,-0.535),Vector3(0.506,0.181,0.696),_paint)
		_box(Vector3(0.267,h+0.11,-0.885),Vector3(0.328,0.054,0.021),DARK)
		_drum(Vector3(0.267,h+0.151,-0.538),0.21,0.059,light)
		_louvres(Vector3(-0.279,h,-0.393),0.457,0.948)
	else:
		_louvres(Vector3(0,h,f*0.508),upper*1.43,f*0.337)
		if id in ["sherman","pershing","ha_go","chi_ha"]:
			var ball:=TankGuns.mount(id,"bow")
			var normal:=Vector3.FORWARD.rotated(Vector3.RIGHT,0.91 if _us else 0.42)
			_ball_ring(ball,normal)
	if _us:
		var roll:=Vector3(0,h+0.137,f*0.767)
		_rod(roll-Vector3.RIGHT*0.768,roll+Vector3.RIGHT*0.768,0.161,DUCK,12)
		for sign_x:float in SIDES:
			var strap:=roll+Vector3.RIGHT*sign_x*0.492
			_rod(strap,strap+Vector3.RIGHT*0.066,0.17,LEATHER,12)
			_box(strap+Vector3(0.032,0.169,0),Vector3(0.075,0.023,0.081),STEEL)
	else:
		_case(Vector3(0,h,f*0.742),Vector3(upper*1.12,0.136,f*0.113),Color("755333"))

func _case(base:Vector3,size:Vector3,color:Color) -> void:
	_box(base+Vector3.UP*size.y*0.5,size,color)
	_detail=true
	_box(base+Vector3.UP*size.y,Vector3(size.x+0.021,0.031,size.z+0.022),color.lightened(0.086))
	for s:float in SIDES:
		_box(base+Vector3(0,size.y*0.5,s*size.z*0.321),Vector3(size.x+0.037,size.y+0.059,0.038),LEATHER)
	_detail=false

func _louvres(at:Vector3,w:float,l:float)->void:
	_box(at,Vector3(w,0.037,l),DARK)
	_detail=true
	for i in 10:
		_box(at+Vector3(0,0.027,(i-4.5)*l/10),Vector3(w*0.971,0.041,l*0.059),_paint,Basis(Vector3.RIGHT,0.35))
	_box(at+Vector3.UP*0.038,Vector3(0.044,0.063,l*1.032),_shade)
	_detail=false

func _truck_body()->void:
	# M16 half-track with truck nose, open cab and lowered side flaps.
	_box(Vector3(0,0.611,0.134),Vector3(1.204,0.327,5.777),DARK)
	_box(Vector3(0,1.087,1.116),Vector3(2.123,0.294,3.941),_shade)
	_box(Vector3(0,0.547,-2.165),Vector3(1.91,0.114,0.145),TYRE)
	_armour([[0.79,0.684,-3.082,-1.181,0.052],[1.24,0.632,-3.072,-1.113,0.075,_paint],
		[1.506,0.54,-2.967,-1.055,0.048,_paint.lightened(0.044)]])
	_box(Vector3(0,1.134,-3.084),Vector3(0.927,0.648,0.066),DARK)
	for i in 8:
		_box(Vector3(0,0.875+i*0.075,-3.124),Vector3(0.888,0.049,0.064),_paint,Basis(Vector3.RIGHT,-0.28))
	_box(Vector3(0,0.702,-3.15),Vector3(2.047,0.183,0.163),_shade)
	_rod(Vector3(-0.677,0.486,-3.189),Vector3(0.677,0.486,-3.189),0.13,_paint,13)
	_mark(Vector3(0,1.522,-2.127),Vector3.UP,0.379)
	_box(Vector3(0,1.215,-1.139),Vector3(1.928,0.676,0.158),_paint)
	_box(Vector3(0,1.736,-1.084),Vector3(1.837,0.484,0.037),GLASS,Basis(Vector3.RIGHT,0.161))
	_box(Vector3(0,1.954,-1.057),Vector3(1.911,0.074,0.074),_shade)
	_box(Vector3(0,1.732,-1.111),Vector3(0.051,0.52,0.068),_shade,Basis(Vector3.RIGHT,0.161))
	_box(Vector3(0,1.244,-0.057),Vector3(1.926,0.866,0.08),_paint)
	_box(Vector3(0,1.395,3.081),Vector3(2.078,0.488,0.084),_paint)
	_drum(Vector3(0,1.206,1.3),0.732,0.324,_shade,16)
	for s:float in SIDES:
		_box(Vector3(0.89*s,1.005,-2.071),Vector3(0.427,0.073,1.567),_paint)
		_box(Vector3(0.89*s,0.872,-2.936),Vector3(0.427,0.068,0.37),_paint,Basis(Vector3.RIGHT,-0.881))
		_rod(Vector3(0.796*s,1.148,-2.722),Vector3(0.796*s,1.148,-2.868),0.12,_shade,11)
		_rod(Vector3(0.796*s,1.148,-2.865),Vector3(0.796*s,1.148,-2.901),0.094,DUCK,11)
		_box(Vector3(0.958*s,1.19,-0.636),Vector3(0.072,0.774,1.179),_paint)
		_box(Vector3(0.902*s,1.737,-1.081),Vector3(0.078,0.491,0.079),_shade,Basis(Vector3.RIGHT,0.161))
		_box(Vector3(0.919*s,0.723,-0.873),Vector3(0.388,0.062,1.242),_shade)
		_box(Vector3(0.426*s,1.304,-0.232),Vector3(0.657,0.514,0.153),LEATHER,Basis(Vector3.RIGHT,0.093))
		_box(Vector3(1.024*s,1.366,1.516),Vector3(0.079,0.586,3.124),_paint)
		_box(Vector3(1.065*s,1.575,1.505),Vector3(0.041,0.197,3.088),_shade,Basis(Vector3.BACK,-0.216*s))
		_mark(Vector3(1.072*s,1.345,2.079),Vector3.RIGHT*s,0.151)
		_case(Vector3(0.652*s,1.244,2.735),Vector3(0.421,0.305,0.488),_paint)
		_detail=true
		_box(Vector3(0.994*s,1.397,-0.492),Vector3(0.044,0.029,0.173),STEEL)
		for i in 6:
			_box(Vector3(1.067*s,1.377,i*0.581+0.046),Vector3(0.033,0.44,0.051),_shade)
		_detail=false

func _running_gear(id:String,side:float,width:float,length:float,belt:float,top:float) -> void:
	var halftrack:=id=="m16"
	var label:="L" if side<0 else "R"
	var center:=Vector3((width-belt)*0.5*side,0.0,1.25 if halftrack else 0.0)
	var reach:=1.81 if halftrack else length*0.485
	var axle:=Vector3.RIGHT*side
	var tread:=Vector3.RIGHT*belt*0.5
	var end_rad:=0.286*top
	var hub_y:=top-end_rad-0.067
	var end_z:=reach-end_rad-0.064
	var run:=end_z-0.35*top
	var bottom:=run*0.97
	var profile:=[
		Vector2(-bottom,0),Vector2(-end_z-0.19*top,hub_y-0.29*top),Vector2(-reach,hub_y-0.08*top),
		Vector2(-reach,hub_y+0.14*top),Vector2(-end_z-0.2*top,top-0.048),Vector2(-end_z,top),
		Vector2(end_z,top),Vector2(end_z+0.2*top,top-0.048),Vector2(reach,hub_y+0.14*top),
		Vector2(reach,hub_y-0.08*top),Vector2(end_z+0.19*top,hub_y-0.29*top),Vector2(bottom,0)]
	for broken in [false,true]:
		var points:=profile.duplicate()
		if broken:
			# The upper run is missing and the two ends are loose on the ground.
			points=[Vector2(-reach-0.24,0.028),Vector2(-reach+0.1,0.053),Vector2(-bottom,0),
				Vector2(bottom,0),Vector2(reach-0.02,0.016),Vector2(reach+0.23,0.09)]
			points.reverse()
		for i in (points.size()-1 if broken else points.size()):
			var j:=(i+1)%points.size()
			var a:=center+Vector3(0,points[i].y,points[i].x)
			var b:=center+Vector3(0,points[j].y,points[j].x)
			var normal:=(b-a).normalized().cross(Vector3.RIGHT)
			var ai:=a-normal*0.069 if broken else center+Vector3(0,0.5*top+0.86*(a.y-0.5*top),points[i].x*0.96)
			var bi:=b-normal*0.069 if broken else center+Vector3(0,0.5*top+0.86*(b.y-0.5*top),points[j].x*0.96)
			_face(a-tread,b-tread,b+tread,a+tread,TYRE)
			_face(ai+tread,bi+tread,bi-tread,ai-tread,DARK)
			_face(a+tread,b+tread,bi+tread,ai+tread,DARK)
			_face(b-tread,a-tread,ai-tread,bi-tread,DARK)
			if not broken and i==5:continue
			_detail=true
			var count:=maxi(1,roundi(a.distance_to(b)/0.152))
			for k in count:
				var p:=a.lerp(b,(k+0.5)/count)
				var delta:=(b-a)*0.24/count
				var lug:=p+tread*side*1.02
				var lip:=lug-normal*0.056
				if side>0: _face(lug-delta,lug+delta,lip+delta,lip-delta,STEEL)
				else: _face(lug+delta,lug-delta,lip-delta,lip+delta,STEEL)
				if p.y>0.03:
					p+=normal*0.008
					_face(p-delta-tread,p+delta-tread,p+delta+tread,p-delta+tread,STEEL)
			_detail=false
		_part(("Broken" if broken else "Track")+label)
	# Top tread shoes translate along the straight, the ends wrap under fenders.
	var shoes:=floori(end_z*2/0.152)
	for i in shoes:
		var shoe:=center+Vector3(0,top,-end_z+(i+0.92)*0.152)
		_box(shoe,Vector3(belt+0.017,0.033,0.086),STEEL)
		_detail=true
		_box(shoe+axle*(belt*0.5),Vector3(0.035,0.107,0.088),STEEL)
		_detail=false
	_part("Treads",Vector3.ZERO,"Track"+label)
	var hubs:=PackedVector3Array()
	var n:int=CHASSIS[id].road
	var spacing:=run*2/n
	var radius:=minf(spacing*0.449,top*0.345)
	var interleaved:=id=="panther"
	if interleaved:radius=minf(spacing*0.675,top*0.39)
	if id=="t3485":radius=minf(spacing*0.466,top*0.415)
	for j in n:
		var z:=(j-(n-1)*0.5)*spacing
		if id in ["sherman","ha_go","tk94","m16"]: z+=spacing*(0.062 if j%2==0 else -0.062)
		var row:=axle*belt*(0.224 if j%2==0 else -0.224) if interleaved else Vector3.ZERO
		hubs.append(center+Vector3(0,radius+0.067,z)+row)
	_wheels("Wheels"+label,side,radius,belt*(0.35 if interleaved else 0.81),hubs)
	if halftrack:
		_wheels("Front"+label,side,0.463,0.295,PackedVector3Array([Vector3(0.917*side,0.463,-2.165)]),true)
	for end:float in SIDES:
		var center_hub:=center+Vector3(0,hub_y,end*end_z)
		var p:=center_hub+axle*belt*0.391
		_rod(center_hub-axle*belt*0.42,p,end_rad,DARK,14)
		_rod(p,p+axle*0.028,end_rad*0.88,_paint,14)
		_rod(p+axle*0.021,p+axle*0.065,end_rad*0.39,_shade,12,end_rad*0.32)
		_rod(center_hub-axle*belt*0.66,center_hub,0.111,STEEL)
		_detail=true
		for k in 10:
			var spoke:=Vector3.UP.rotated(axle,k*PI*0.2)
			var stud:=p+spoke*end_rad*0.65
			_rod(stud+axle*0.027,stud+axle*0.033,end_rad*0.151,DARK,7)
			if (end>0)==(id in ["pershing","t3485","is2","isu152"]):
				_box(center_hub+spoke*end_rad,Vector3(belt*0.78,0.078,0.063),STEEL,Basis(axle,k*PI*0.2))
		_detail=false
	if id=="t3485" or interleaved:
		for p in hubs:
			var anchor:Vector3=p-axle*belt*0.39
			_rod(anchor,anchor+Vector3(0,0.28,0.24),0.079,_shade,8)
		_part("Suspension"+label)
		return
	for j in range(0,n,2):
		var bar:=(hubs[j]+hubs[j+1])*0.5
		var bogie:=Vector3(bar.x,top*0.735,bar.z)
		var offset:=axle*belt*0.403
		var roller:=Vector3(bar.x,top*0.822,bar.z+0.12)
		_rod(roller-offset,roller+offset*0.8,top*0.115,TYRE,9)
		if id=="sherman" or halftrack:
			_box(bogie+offset*0.71,Vector3(0.196,top*0.35,0.32),_shade)
			_box(bogie+Vector3.UP*0.109+offset*0.74,Vector3(0.21,0.083,0.514),_paint)
		elif id!="pershing":
			_rod(bogie+offset-Vector3.BACK*0.47*spacing,bogie+offset+Vector3.BACK*0.47*spacing,0.081,_paint,9)
		for k in [j,j+1]:
			var pivot:=bogie if id!="pershing" else hubs[k]+Vector3(0,0.18,-0.286)
			_rod(pivot+offset,hubs[k]+offset,0.062,_shade,7)
			_detail=true
			_rod(pivot,pivot+axle*(belt*0.51),0.067,_paint,7)
			_detail=false
	_part("Suspension"+label)

# One instanced mesh per road wheel group, including flanges, bolt heads
# and a contrasting hub. Heavy front tyres are a separate pair on the M16.
func _wheels(label:String,side:float,r:float,thickness:float,hubs:PackedVector3Array,tyre:=false) -> void:
	var axis:=Vector3.RIGHT*side
	var outward:=axis*thickness*0.5
	var rim:=0.59 if tyre else 0.854
	_lathe(-outward,outward,[[0,r*0.91],[0.11,r,TYRE],[0.88,r,TYRE],[1,r*0.92,TYRE],[1,r*rim,TYRE]],16,_paint)
	_rod(outward,outward+axis*0.028,r*rim*0.872,_shade,16,r*rim*0.81)
	_rod(outward+axis*0.028,outward+axis*0.053,r*0.41,_paint,12,r*0.313)
	_detail=true
	for j in 8:
		var radial:=Vector3.UP.rotated(axis,TAU*j/8.0)
		var lug:=outward+radial*r*rim*0.656
		_rod(lug+axis*0.026,lug+axis*0.043,0.019,EDGE,6)
	if tyre:
		for j in 24:
			var rad:=TAU*j/24.0
			_box(Vector3.UP.rotated(axis,rad)*r*0.989,Vector3(thickness*0.933,0.022,0.048),DARK,Basis(axis,rad))
	_box(outward+axis*0.056+Vector3.UP*r*0.19,Vector3(0.012,r*0.21,0.034),DUCK)
	_part(label)
	_parts[-1].append_array([hubs,r])

# Cast turrets are lofted between elliptical sections. The large Pershing
# has a distinctly longer rear bustle and broad, heavy mantlet.
func _cast_shell(w:float,f:float,stern:float,h:float)->void:
	var previous:=PackedVector3Array()
	var rows:=[[0.06,0.74],[0.15,0.928],[0.29,1.0],[0.67,0.978],[0.866,0.919],[0.966,0.813],[1.0,0.706]]
	for i in rows.size():
		var ring:=PackedVector3Array()
		var height:float=rows[i][0]*h
		var radius:float=rows[i][1]
		for j in 24:
			var a:=TAU*j/24.0
			ring.append(Vector3(w*cos(a)*radius,height,(f if j<=12 else stern)*-sin(a)*radius))
		for j in 24:
			var k:=(j+1)%24
			if i==0: _tri(Vector3.UP*height,ring[k],ring[j],_shade)
			else: _face(previous[j],previous[k],ring[k],ring[j],_shade if i<=1 else _paint)
			if i==rows.size()-1: _tri(Vector3.UP*height,ring[j],ring[k],_paint.lightened(0.061))
		previous=ring

func _tank_turret(id:String,pivot:Vector3,size:Vector3) -> void:
	var heavy:=id=="pershing"
	var tiny:=id=="tk94"
	var light:=id=="ha_go"
	var ht:=size.y-pivot.y
	var h:=ht*(0.869 if tiny else 0.781)
	var w:=size.x*(0.268 if tiny else (0.325 if light else 0.348))
	var f:=w*(0.907 if heavy else 1.013)
	var stern:=w*(1.357 if heavy else (1.213 if id=="sherman" else 1.114))
	var axis:=Vector3(0,h*0.527,-f*0.943)
	var brighter:=_paint.lightened(0.079)
	_drum(Vector3.ZERO,w*0.88,0.104,_shade,22)
	if _us:
		_cast_shell(w,f,stern,h)
		_box(Vector3(0,h*0.58,stern*0.824),Vector3(1.297*w,h*0.515,stern*0.473),_paint)
		# Short welded radio bustle with a strapped roll and tubular rack.
		var rack:=Vector3(0,h*0.371,stern*1.066)
		_box(rack,Vector3(1.388*w,0.058,0.333),_shade)
		_rod(rack+Vector3(-0.634*w,0.156,0.096),rack+Vector3(0.634*w,0.156,0.096),0.131,Color("918764"),11)
		for side:float in SIDES:
			var post:=rack+Vector3(0.54*w*side,0,0.216)
			_rod(post,post+Vector3.UP*0.311,0.023,_shade,6)
			_rod(post+Vector3.UP*0.311,post+Vector3(0,0.311,-0.219),0.021,_shade,6)
		_rod(rack+Vector3(-w*0.54,0.217,0.216),rack+Vector3(w*0.54,0.217,0.216),0.021,_shade,6)
		_drum(Vector3(-0.293,h-0.021,0.043),0.236,0.053,_shade)
		_drum(Vector3(-0.293,h+0.032,0.043),0.222,0.027,brighter)
		_mark(Vector3(-0.293,h+0.062,0.043),Vector3.UP,0.143)
	else:
		if light or tiny:
			_lathe(Vector3.UP*0.045,Vector3.UP*h,[[0,w*0.886],[0.136,w,_shade],
				[0.811,w*0.932,_paint],[0.979,w*0.884,_paint],[1.0,w*0.803,brighter]],16,brighter)
		else:
			_armour([[0.039,w*0.909,-f*0.949,stern*0.927,0.379],
				[h*0.201,w,-f,stern,0.393,_shade],[h*0.891,w*0.913,-f*0.943,stern*0.893,0.315,_paint],
				[h,w*0.863,-f*0.88,stern*0.835,0.286,Color("747441")]])
			_case(Vector3(0.271,0.187,stern*1.015),Vector3(0.47,0.291,0.235),_shade)
		if not tiny:
			_ball_ring(TankGuns.mount(id,"rear"),Vector3.BACK)
		_detail=true
		for side:float in SIDES:
			for i in 6:
				for v:float in [0.261,0.785]:
					var radial:=Vector3.RIGHT*side
					var p:=Vector3((1.021-v*0.131)*side*w,h*v,(i-2.5)*f*0.218)
					if light or tiny:
						radial=radial.rotated(Vector3.UP,(i-2.5)*0.483)
						p=Vector3.UP*v*h+radial*w*(1.013-v*0.106)
					_rod(p-radial*0.035,p+radial*0.025,0.019,brighter,6,0.016)
		_detail=false
	for side:float in SIDES:
		# Flat painted insignia panels lie just tangent to the cast cheeks.
		var x:=w*(0.989 if _us else 0.964)
		var r:=h*0.223
		var panel:=Vector3(x*side,h*0.498,0)
		_box(panel,Vector3(0.023,r*2.321,r*2.321),_paint)
		_mark(panel+Vector3.RIGHT*side*0.014,Vector3.RIGHT*side,r)
		var grab:=Vector3(side*(w+0.036),h*0.551,0.38*w)
		_detail=true
		_rod(grab,grab+Vector3.BACK*w*0.249,0.013,_shade,6)
		for j in 2:
			var hook:=grab+Vector3.BACK*w*0.249*j
			_rod(hook,hook-Vector3.RIGHT*side*0.391*w,0.014,_shade,6)
		_detail=false
	var cupola:=Vector3(w*0.318 if not tiny else 0.0,h-0.017,w*0.192)
	var r:=minf(0.331,w*(0.58 if tiny else 0.38))
	var cap:=ht-h+0.014
	_lathe(cupola,cupola+Vector3.UP*cap,[[0,r],[0.319,r*0.956,_paint],[0.359,r*0.907,_shade],
		[0.708,r*0.907,GLASS],[0.728,r*0.998,_shade],[0.94,r*0.991,_paint],[1.0,r*0.884,brighter]],16,brighter)
	_detail=true
	for i in 8:
		var a:=i*PI*0.25
		var dir:=Vector3.FORWARD.rotated(Vector3.UP,a)
		_box(cupola+Vector3.UP*cap*0.532+dir*r*0.909,Vector3(r*0.288,cap*0.469,0.029),_paint,Basis(Vector3.UP,a))
	_box(cupola+Vector3.UP*(cap+0.013),Vector3(r*0.727,0.026,0.045),DARK)
	if not tiny:
		var base:=Vector3(-w*0.443,h*0.774,stern*0.633)
		_drum(base,0.049,h*0.381,_shade,9,0.031)
		_rod(base+Vector3.UP*h*0.341,base+Vector3(-0.051,1.041,0.111),0.011,DARK,5,0.006)
	_detail=false
	var block:=minf(w*0.56,h*0.741)
	_box(axis,Vector3(block*2.166,h*0.656,w*0.438),_shade)
	_part("Turret",pivot)
	var bore:float=VEHICLES[id].caliber*0.0005
	var barrel:float={"sherman":2.516,"pershing":4.181,"ha_go":1.118,"chi_ha":1.883,"tk94":0.688}[id]
	var tip:=Vector3.FORWARD*barrel
	if tiny:
		_rod(Vector3.BACK*0.03,Vector3.FORWARD*0.199,0.153,_shade,13,0.077)
		_rod(Vector3.FORWARD*0.184,tip,0.031,DARK,9,0.022)
		_rod(tip+Vector3.BACK*0.086,tip,0.036,STEEL,9)
	else:
		_lathe(Vector3.LEFT*block,Vector3.RIGHT*block,[[0,h*0.281],[0.063,h*0.367,_shade],
			[0.937,h*0.367,_paint],[1,h*0.281,_shade]],18,_shade)
		_rod(Vector3.FORWARD*0.151,Vector3.FORWARD*0.424,h*0.27,_paint,17,h*0.189)
		var bore_r:=bore*1.8
		_lathe(Vector3.FORWARD*0.376,tip,[[0,bore*3.41],[0.141,bore*3.116,_shade],
			[0.153,bore*2.394,DARK],[0.934,bore_r,_shade],[0.957,bore_r*1.09,_shade],
			[1.0,bore_r*1.09,STEEL],[1.0,bore*1.1,EDGE],[0.92,bore*1.1,TYRE]],16,TYRE)
		if heavy:
			# Twin-baffle muzzle brake.
			for depth:float in [0.042,0.241,0.398]:
				_rod(tip+Vector3.BACK*depth,tip+Vector3.BACK*(depth-0.044),0.143,_shade,14)
			for side:float in SIDES:
				_box(tip+Vector3(0,side*0.111,0.202),Vector3(0.131,0.062,0.389),_shade)
				_box(tip+Vector3(side*0.088,0,0.197),Vector3(0.022,0.119,0.332),TYRE)
			_rod(tip,tip+Vector3.FORWARD*0.005,bore*1.323,TYRE,14)

	_part("Gun",axis,"Turret")
	_parts.append(["Muzzle","Turret/Gun",tip,null])

func _aa_vehicle(id:String,pivot:Vector3) -> void:
	var quad:=id=="m16"
	var gt:=Vector3(0,0.697 if quad else 0.704,-0.047 if quad else -0.389)
	var rim:=0.527 if quad else 0.81
	_drum(Vector3.ZERO,rim,0.128,_shade,17)
	_drum(Vector3.UP*0.118,rim*0.939,0.094,_paint,17)
	if quad:
		_box(Vector3(0,0.403,0.345),Vector3(0.627,0.495,0.48),_shade)
		_box(Vector3(0,0.537,-0.303),Vector3(0.687,0.574,0.13),_paint,Basis(Vector3.RIGHT,0.143))
		for side:float in SIDES:
			_box(Vector3(side*0.323,0.519,0),Vector3(0.108,0.664,0.617),_paint)
			_rod(gt,gt+Vector3.RIGHT*side*0.541,0.126,DARK,10)
		_gunner(Vector3(0,0.337,0.102))
	else:
		# Open-topped Ta-Se shield with an unobstructed elevation slot.
		for side:float in SIDES:
			_box(Vector3(0.468*side,0.536,-0.592),Vector3(0.568,0.849,0.061),_paint,Basis(Vector3.RIGHT,0.196))
			_box(Vector3(0.738*side,0.523,0.013),Vector3(0.064,0.85,1.214),_paint,Basis(Vector3.BACK,0.118*side))
			_box(Vector3(0.571*side,0.483,0.717),Vector3(0.453,0.775,0.077),_shade,Basis(Vector3.UP,0.655*side))
			_mark(Vector3(0.778*side,0.522,0.05),Vector3.RIGHT.rotated(Vector3.BACK,0.118*side)*side,0.155)
			_box(Vector3(0.145*side,0.427,-0.241),Vector3(0.088,0.638,0.384),_shade)
			_rod(gt,gt+Vector3.RIGHT*side*0.233,0.091,STEEL,10)
			_case(Vector3(0.456*side,0.186,0.501),Vector3(0.276,0.317,0.411),Color("826e42"))
			_gunner(Vector3(0.407*side,0.276,0.101))
		_box(Vector3(0,0.427,0.861),Vector3(0.806,0.514,0.056),_shade)
	_part("Turret",pivot)
	var tip:=Vector3.FORWARD*(1.311 if quad else 1.728)
	if quad:
		for side:float in SIDES:
			_box(Vector3(0.451*side,0,0),Vector3(0.122,0.421,0.273),DARK)
			for row:float in SIDES:
				var breech:=Vector3(0.463*side,0.186*row,-0.032)
				_box(breech,Vector3(0.152,0.14,0.578),TYRE)
				_box(breech+Vector3.UP*0.069,Vector3(0.129,0.031,0.433),STEEL)
				var feed:=breech+Vector3(side*0.176,0,0.046)
				_rod(feed,feed+Vector3.RIGHT*0.191*side,0.153,_shade,11)
				_box(feed+Vector3(side*0.087,-0.033,0),Vector3(0.179,0.224,0.296),_paint)
				var end:=tip+breech
				var sleeve:=breech+Vector3.FORWARD*0.272
				_lathe(sleeve,end,[[0,0.056],[0.293,0.052,STEEL],[0.311,0.029,DARK],
					[0.953,0.023,TYRE],[0.97,0.032,DARK],[1.0,0.033,DARK],[1,0.013,STEEL],[0.977,0.013,TYRE]],10,TYRE)
				_detail=true
				for j in 6:
					var pt:=sleeve+Vector3.FORWARD*(0.038+j*0.043)
					_rod(pt,pt+Vector3.FORWARD*0.015,0.056,DARK,9)
				_detail=false
	else:
		_box(Vector3(0,0,0.123),Vector3(0.224,0.184,0.77),_shade)
		_box(Vector3(0,0.208,0.052),Vector3(0.103,0.289,0.228),DARK,Basis(Vector3.BACK,0.139))
		_rod(Vector3(0,-0.107,-0.174),Vector3(0,-0.106,-0.852),0.054,DARK,9)
		_lathe(Vector3.FORWARD*0.177,tip,[[0,0.092],[0.286,0.073,_shade],[0.33,0.043,DARK],
			[0.895,0.032,TYRE],[0.911,0.057,DARK],[1.0,0.063,DARK],[1.0,0.024,STEEL],[0.93,0.024,TYRE]],12,TYRE)
	var sight:=Vector3(0 if quad else -0.291,0.269,-0.317)
	_rod(Vector3(0,0,-0.18),sight,0.019,DARK,6)
	_detail=true
	for i in 14:
		var a:=Vector3.UP.rotated(Vector3.BACK,TAU*i/14)*0.094
		var b:=Vector3.UP.rotated(Vector3.BACK,TAU*(i+1)/14)*0.094
		_rod(sight+a,sight+b,0.008,STEEL,5)
	_rod(sight-Vector3.UP*0.093,sight+Vector3.UP*0.093,0.006,TYRE,5)
	_rod(sight-Vector3.RIGHT*0.093,sight+Vector3.RIGHT*0.093,0.006,TYRE,5)
	_part("Gun",gt,"Turret")
	# The M16 fires from four offsets around the central aiming line.
	_parts.append(["Muzzle","Turret/Gun",tip+Vector3.FORWARD*0.032 if quad else tip,null])

func _gunner(at:Vector3)->void:
	var tunic:=Color("817f53") if _us else Color("a5915a")
	var skin:=Color("bd9168")
	_box(at+Vector3.UP*0.254,Vector3(0.334,0.491,0.221),tunic,Basis(Vector3.RIGHT,-0.091))
	var face:=at+Vector3(0,0.434,-0.058)
	_drum(face,0.104,0.21,skin,10)
	_lathe(face+Vector3.UP*0.153,face+Vector3.UP*0.314,[[0,0.166],
		[0.19,0.151,_shade],[0.75,0.126,_paint],[0.948,0.089,_paint],[1,0.056,_paint]],12,_paint)
	for side:float in SIDES:
		var arm:=at+Vector3(0.154*side,0.413,-0.035)
		var elbow:=at+Vector3(0.21*side,0.193,-0.14)
		var grip:=at+Vector3(0.127*side,0.276,-0.288)
		_rod(arm,elbow,0.071,tunic,7)
		_rod(elbow,grip,0.064,tunic,7,0.055)
		_drum(grip-Vector3.UP*0.018,0.045,0.086,skin,7)

func _tank(mg:bool) -> void:
	var w := 1.447 if _us else 1.32
	var roof := 1.53 if _us else 1.41
	var paint := _paint.lightened(0.072)
	_armour([[0.32,0.92,-2.41,2.61,0.18],[0.68,0.99,-2.82,2.84,0.16,_shade],
		[1.16,1.0,-2.79,2.91,0.18,_paint]])
	var nose := -1.72 if _us else -1.98
	_armour([[0.89,0.97,-2.86,2.86,0.18],[1.14,w-0.14,-2.53,2.88,0.18,_shade],
		[1.19,w-0.15,-2.51,2.86,0.18,_paint],[roof,w-0.32,nose,2.54,0.24,paint]])
	for side: float in SIDES:
		_track(side,w-0.23)
		_box(Vector3((w-0.245)*side,1.117,0),Vector3(0.5,0.061,5.63),_paint)
		_box(Vector3((w-0.018)*side,1.083,0),Vector3(0.04,0.116,5.65),_shade)
		_box(Vector3((w-0.37)*side,roof,1.91),Vector3(0.326,0.236,1.09),_paint)
		_detail = true
		_box(Vector3((w-0.37)*side,roof+0.123,1.91),Vector3(0.35,0.046,1.118),paint)
		var hatch := Vector3(side*0.62,roof,-1.42)
		_drum(hatch,0.313,0.082,_shade)
		_drum(hatch+Vector3.UP*0.071,0.275,0.055,paint)
		_box(hatch+Vector3(0,0.13,-0.16),Vector3(0.24,0.09,0.102),DARK)
		var lamp := Vector3((w-0.44)*side,1.278,-2.32)
		_rod(lamp+Vector3.BACK*0.24,lamp,0.11,_shade)
		_rod(lamp+Vector3.BACK*0.01,lamp+Vector3.FORWARD*0.027,0.081,DUCK)
		for dz: float in [-0.38,0.38]:
			_box(Vector3((w-0.37)*side,roof+0.156,1.91+dz),Vector3(0.355,0.031,0.062),LEATHER)
		_detail = false
	_box(Vector3(0,roof,1.91),Vector3(1.63,0.057,1.12),DARK)
	_detail = true
	for i in 12:
		_box(Vector3(0,roof+0.045,1.416+i*0.09),Vector3(1.57,0.045,0.054),_paint,Basis(Vector3.RIGHT,0.26))
	_detail = false
	if _us:
		_rod(Vector3(-0.74,roof+0.16,2.46),Vector3(0.74,roof+0.16,2.46),0.168,DUCK,9)
		for side: float in SIDES:
			_box(Vector3(side*0.54,roof+0.15,2.46),Vector3(0.088,0.338,0.333),LEATHER)
	else:
		for side: float in SIDES:
			var muffler := Vector3(side*1.1,1.29,1.36)
			_rod(muffler,muffler+Vector3.BACK*1.35,0.155,Color("674437"),9)
			_rod(muffler+Vector3.BACK*1.31,muffler+Vector3.BACK*1.55,0.073,TYRE)
			_box(Vector3(side*1.31,1.19,1.79),Vector3(0.08,0.15,1.66),Color("815831"))
	_part("Body")
	_drum(Vector3.ZERO,0.98 if _us else 0.91,0.12,DARK,18)
	var top := 0.922 if _us else 0.84
	if _us:
		_armour([[0.095,0.82,-0.92,1.08,0.45],[0.29,1.02,-1.09,1.21,0.56,_shade],
			[0.71,0.99,-0.98,1.24,0.48,_paint],[top,0.83,-0.78,1.01,0.43,paint]])
		_box(Vector3(0,0.55,1.23),Vector3(1.25,0.39,0.31),_shade)
		_drum(Vector3(-0.48,top-0.012,-0.17),0.265,0.06,_shade)
		_mark(Vector3(-0.48,top+0.053,-0.17),Vector3.UP,0.224)
	else:
		_armour([[0.07,0.86,-0.88,0.86,0.39],[0.22,0.94,-0.94,1.02,0.33,_shade],
			[0.73,0.885,-0.885,0.89,0.34,_paint],[top,0.8,-0.82,0.8,0.36,paint]])
		_box(Vector3(0,0.47,0.95),Vector3(1.12,0.41,0.23),Color("684d37"))
		for i in 12:
			var a := Vector3.BACK.rotated(Vector3.UP,(i-6)*0.26)
			var b := a.rotated(Vector3.UP,0.26)
			_rod(Vector3.UP*0.94+a,Vector3.UP*0.94+b,0.024,STEEL,5)
			if i%3==0: _rod(Vector3.UP*0.61+a*0.76,Vector3.UP*0.94+a,0.031,_shade,5)
	for side: float in SIDES:
		var normal := Vector3(side,0.071 if _us else 0.108,0).normalized()
		_mark(Vector3((1.012 if _us else 0.923)*side,0.493,0.078),normal,0.201)
	var hatch := Vector3(0.295,top-0.013,0.26)
	_lathe(hatch,hatch+Vector3.UP*(0.296 if _us else 0.362),[
		[0,0.407],[0.51,0.375,_paint],[0.81,0.356,GLASS],[0.83,0.393,DARK],[1.0,0.372,paint]],14,_paint)
	_detail = true
	_box(hatch+Vector3.UP*(0.305 if _us else 0.374),Vector3(0.28,0.049,0.067),DARK)
	_rod(Vector3(-0.67,top-0.07,0.55),Vector3(-0.712,top+0.392,0.59),0.017,DARK,5,0.009)
	_detail = false
	var axis := Vector3(0.0,0.49,-0.966)
	_box(axis,Vector3(1.05,0.54,0.404),_shade)
	_part("Turret",Vector3(0 if _us else 0.082,roof,-0.238))
	_rod(Vector3.LEFT*0.461,Vector3.RIGHT*0.461,0.258,paint,12)
	_box(Vector3(0,0,-0.205),Vector3(0.561,0.398,0.239),_paint)
	var tip := Vector3.FORWARD*(2.336 if _us else 1.942)
	_lathe(Vector3.FORWARD*0.235,tip,[[0,0.164],[0.16,0.14,_shade],[0.19,0.099,DARK],
		[0.86,0.069,_shade],[0.887,0.078,DARK],[1.0,0.076,DARK],[1.0,0.041,STEEL],[0.93,0.041,TYRE]],10,TYRE)
	_rod(Vector3(0.345,0.071,-0.2),Vector3(0.345,0.071,-0.62),0.036,DARK,6)
	_part("Gun",axis,"Turret")
	_parts.append(["Muzzle","Turret/Gun",tip,null])
	if mg:
		# Roof pintle turns independently of the tank gun.
		_drum(Vector3.UP*0.049,0.154,0.09,_shade)
		_drum(Vector3.UP*0.163,0.06,0.197,STEEL)
		for side:float in SIDES:
			_box(Vector3(0.103*side,0.275,0),Vector3(0.029,0.161,0.119),DARK)
		_part("AAMount",hatch+Vector3.UP*(0.296 if _us else 0.362),"Turret")
		_machine_gun("Turret/AAMount",Vector3.UP*0.344,true)

# The two leg meshes pivot at the hip. The shoulder, stock and trigger arm
# stay together as one rigid aiming pose while walking.
func _rifle(mg:bool) -> void:
	var tunic := Color("7c8060") if _us else Color("ad935d")
	var cloth := Color("686d51") if _us else Color("928052")
	var web := Color("a39b72") if _us else Color("69432b")
	var skin := Color("bd8c68")
	var helmet := Color("60684a") if _us else Color("837341")
	if east:
		tunic=_paint
		cloth=Color("7c704e") if _us else Color("5b6059")
		web=Color("60523b") if _us else Color("393834")
		helmet=Color("535d41") if _us else Color("424b46")
	for side: float in SIDES:
		var knee := Vector3(side*0.023,-0.425,-0.043)
		var foot := Vector3(side*0.043,-0.825,0.022)
		_rod(Vector3.UP*0.046,knee,0.111,cloth,8,0.092)
		var thigh:="LegL" if side<0 else "LegR"
		_part(thigh,Vector3(side*0.1,0.92,0))
		foot-=knee
		_rod(Vector3.UP*0.069,foot,0.098,cloth.darkened(0.055),8,0.064)
		_rod(foot+Vector3(0,0.251,-0.04),foot,0.087,web,8,0.067)
		_box(foot+Vector3(0,-0.034,-0.052),Vector3(0.145,0.102,0.257),LEATHER)
		_box(foot+Vector3(0,-0.0785,-0.052),Vector3(0.154,0.033,0.268),DARK)
		_detail = true
		if _us:
			_box(foot+Vector3(side*0.071,0.144,-0.02),Vector3(0.022,0.18,0.023),DUCK)
		else:
			for i in 3:
				_box(foot+Vector3(0,0.092+i*0.049,-0.091),Vector3(0.105,0.016,0.026),LEATHER)
		_part("Calf",knee,thigh)
	_armour([[0.842,0.197,-0.112,0.113,0.064],[1.05,0.194,-0.127,0.099,0.061,cloth],
		[1.31,0.228,-0.177,0.07,0.078,tunic],[1.411,0.194,-0.161,0.021,0.067,tunic],
		[1.462,0.105,-0.128,-0.016,0.026,tunic]])
	_box(Vector3(0,1.027,-0.013),Vector3(0.405,0.091,0.246),web)
	_box(Vector3(0,1.234,0.125),Vector3(0.315,0.342,0.168),_shade)
	_box(Vector3(0,1.311,0.197),Vector3(0.322,0.136,0.057),cloth)
	_rod(Vector3(-0.177,1.414,0.101),Vector3(0.177,1.414,0.101),0.066,web,8)
	for side: float in SIDES:
		var belt := Vector3(side*0.108,1.002,-0.148)
		_box(belt,Vector3(0.145,0.117,0.069),web.darkened(0.13))
		_box(belt+Vector3(0,0.028,-0.036),Vector3(0.149,0.053,0.018),web)
		_detail = true
		_box(Vector3(side*0.124,1.258,-0.153),Vector3(0.051,0.312,0.029),web,Basis(Vector3.RIGHT,-0.108))
		_box(Vector3(side*0.093,1.245,0.213),Vector3(0.033,0.32,0.043),LEATHER)
		_box(Vector3(side*0.096,1.416,0.11),Vector3(0.044,0.137,0.133),LEATHER)
		_detail = false
	_part("Jacket")
	_drum(Vector3(0,1.404,-0.078),0.082,0.139,skin,8)
	var face := Vector3(0.04,1.469,-0.128)
	_lathe(face,face+Vector3.UP*0.242,[[0,0.064],[0.44,0.114,skin],[1,0.107,skin]],9,skin)
	_box(face+Vector3(0,0.088,-0.113),Vector3(0.034,0.044,0.031),skin)
	_detail = true
	for side: float in SIDES:
		_box(face+Vector3(side*0.044,0.119,-0.104),Vector3(0.037,0.013,0.012),DARK)
		_rod(face+Vector3(side*0.102,0.16,-0.049),face+Vector3(side*0.041,0.01,-0.076),0.011,LEATHER,5)
	_detail = false
	var brim := face+Vector3(0,0.153,-0.009)
	if east and _us:
		_lathe(brim,brim+Vector3.UP*0.172,[[0,0.151],[0.41,0.14,helmet],[0.78,0.109,helmet],[1,0.051,helmet]],12,helmet)
		_box(brim+Vector3(0,0.014,-0.129),Vector3(0.195,0.023,0.09),helmet)
		_rod(Vector3(-0.15,1.39,0.13),Vector3(0.14,1.11,0.21),0.083,Color("837255"),9)
	elif east:
		_lathe(brim,brim+Vector3.UP*0.156,[[0,0.174],[0.15,0.147,helmet],[0.72,0.133,helmet],[1,0.073,helmet]],12,helmet)
		_box(brim+Vector3(0,-0.032,0.095),Vector3(0.25,0.098,0.105),helmet)
		for s:float in SIDES:_box(brim+Vector3(s*0.136,-0.015,0.024),Vector3(0.047,0.097,0.172),helmet)
		_rod(Vector3(-0.17,1.093,0.22),Vector3(0.14,1.224,0.22),0.064,helmet,8)
	elif _us:
		_lathe(brim,brim+Vector3.UP*0.16,[[0,0.158],[0.22,0.161,helmet],[0.76,0.129,helmet],
			[0.95,0.087,helmet],[1,0.054,helmet]],12,helmet)
		_box(brim+Vector3(0,0.011,-0.132),Vector3(0.212,0.027,0.089),helmet)
	else:
		_lathe(brim,brim+Vector3.UP*0.154,[[0,0.186],[0.17,0.146,helmet],[0.72,0.119,helmet],
			[1,0.057,helmet]],12,helmet)
		_box(brim+Vector3(0,-0.079,0.112),Vector3(0.221,0.174,0.05),cloth,Basis(Vector3.RIGHT,-0.28))
		_box(brim+Vector3(0,0.068,-0.128),Vector3(0.034,0.039,0.017),DUCK)
	if mg:
		# Traverse with the torso, elevate with the shoulder socket. The
		# hands and forearms stay on the grips during a passing shot.
		_part("AAMount")
		var shoulder:=Vector3(0.146,1.432,-0.136)
		for side:float in SIDES:
			var a:=Vector3(side*0.207,1.369,-0.051)-shoulder
			var b:=Vector3(0.137,-0.237,-0.073) if side>0 else Vector3(-0.283,-0.225,-0.225)
			var c:=Vector3(0.025,-0.081,-0.235) if side>0 else Vector3(-0.039,-0.045,-0.538)
			_rod(a,b,0.081,tunic,7,0.068)
			_rod(b,c,0.065,tunic,7,0.048)
			_rod(c,c+Vector3.UP*0.047,0.049,skin)
		_machine_gun("AAMount",shoulder,false)
		return
	var stock := Vector3(0.138,1.435,-0.38)
	var muzzle := Vector3(0.138,1.491,-1.259 if _us else -1.396)
	if east:muzzle.z=-1.003 if _us else -1.313
	var steel := Color("393734")
	_box(stock+Vector3(0,0.014,-0.251),Vector3(0.067,0.064,0.698),WOOD)
	_box(stock+Vector3(0,-0.008,0.154),Vector3(0.078,0.107,0.312),LEATHER,Basis(Vector3.RIGHT,0.14))
	_rod(Vector3(0.138,1.491,-0.328),muzzle,0.021,steel,7,0.015)
	_box(stock+Vector3(0,0.044,-0.071),Vector3(0.073,0.047,0.265),steel)
	_box(stock+Vector3(0,-0.038,-0.098),Vector3(0.055,0.051,0.124),DARK)
	if east and _us:
		# PPSh drum magazine and perforated cooling jacket.
		_rod(stock+Vector3(-0.048,-0.068,-0.139),stock+Vector3(0.048,-0.068,-0.139),0.096,DARK,14)
		_rod(stock+Vector3(0,0.056,-0.212),muzzle,0.041,STEEL,9)
		for i in 6:
			_rod(muzzle+Vector3.BACK*(0.043+i*0.052),muzzle+Vector3.BACK*(0.061+i*0.052),0.043,DARK,8)
	elif east:
		_box(stock+Vector3(0,0.013,-0.63),Vector3(0.046,0.061,0.246),WOOD)
		_rod(stock+Vector3(0,0.043,-0.056),stock+Vector3(0.069,-0.015,-0.059),0.012,STEEL)
	_detail = true
	_box(muzzle+Vector3(0,0.022,0.078),Vector3(0.029,0.05,0.035),steel)
	_box(stock+Vector3(0,0.016,-0.551),Vector3(0.071,0.079,0.045),steel)
	_detail = false
	for side: float in SIDES:
		var shoulder := Vector3(side*0.207,1.369,-0.051)
		var elbow := Vector3(0.384,1.194,-0.18) if side>0 else Vector3(-0.149,1.195,-0.359)
		var hand := Vector3(0.169,1.415,-0.363) if side>0 else Vector3(0.117,1.412,-0.611)
		_rod(shoulder,elbow,0.085,tunic,7,0.071)
		_rod(elbow,hand,0.073,tunic,7,0.051)
		_rod(hand.lerp(elbow,0.15),hand+Vector3.UP*0.045,0.049,skin,7,0.046)
	_part("Body")
	_parts.append(["Muzzle","",muzzle,null])

func _machine_gun(parent:String,pivot:Vector3,heavy:bool):
	var tip:=Vector3.FORWARD*(1.316 if heavy else 1.075)
	var receiver:=Vector3.FORWARD*(0.012 if heavy else 0.37)
	var steel:=Color("424848")
	if east and not heavy:
		if _us:_drum(Vector3(0,0.073,-0.346),0.154,0.062,DARK,14)
		else:_box(Vector3(-0.107,-0.025,-0.359),Vector3(0.143,0.159,0.163),_shade)
	_box(receiver,Vector3(0.15 if heavy else 0.096,0.143 if heavy else 0.111,0.483 if heavy else 0.32),DARK)
	_box(receiver+Vector3.UP*0.072,Vector3(0.118,0.028,0.291),STEEL)
	var base:=receiver+Vector3.FORWARD*(0.225 if heavy else 0.135)
	_lathe(base,tip,[[0,0.061],[0.42,0.051,steel],[0.444,0.035,DARK],[0.88,0.028,steel],
		[0.93,0.045,DARK],[1.0,0.046,steel],[1.0,0.028,EDGE],[0.946,0.027,TYRE]],9,TYRE)
	if heavy:
		_box(receiver+Vector3(-0.192,-0.037,0.008),Vector3(0.194,0.21,0.244),_paint)
		_box(receiver+Vector3(-0.192,0.078,0.008),Vector3(0.213,0.031,0.25),_shade)
		for side:float in SIDES:
			_rod(receiver+Vector3(side*0.097,-0.077,0.26),receiver+Vector3(side*0.097,0.103,0.26),0.027,WOOD)
	else:
		_box(Vector3(0,-0.019,-0.123),Vector3(0.074,0.085,0.242),WOOD)
		_box(receiver+Vector3(0,-0.08,-0.059),Vector3(0.057,0.178,0.131),steel)
		_box(receiver+Vector3(0,-0.077,0.116),Vector3(0.053,0.156,0.059),WOOD)
		_rod(base,base+Vector3.FORWARD*0.182,0.053,WOOD)
	_detail=true
	for i in 7:
		var c:=base.lerp(tip,0.052+i*0.054)
		_rod(c,c+Vector3.FORWARD*0.012,0.059 if heavy else 0.056,STEEL,8)
	_box(tip+Vector3(0,0.052,0.163),Vector3(0.02,0.096,0.026),DARK)
	var sight:=receiver+Vector3.UP*0.159
	_rod(sight-Vector3.UP*0.084,sight,0.012,STEEL)
	for j in 10:
		var a:=Vector3.UP.rotated(Vector3.BACK,TAU*j/10.0)
		var b:=Vector3.UP.rotated(Vector3.BACK,TAU*(j+1)/10.0)
		_rod(sight+a*0.059,sight+b*0.059,0.008,DARK,4)
	_part("MachineGun",pivot,parent)
	_parts.append(["Muzzle",parent+"/MachineGun",tip,null])

# Towed twin anti-aircraft mount on four jacks. Only the pedestal rotates,
# and both barrels, the feed blocks and the sight share one elevation axis.
func _field_gun():
	# Fixed split trails and hubs. The shield turns with the traverse;
	# only the tube and breech recoil within the cradle.
	_paint=Color("566442") if _us else Color("9c8963")
	_shade=_paint.darkened(0.33)
	_rod(Vector3(-1,0.45,0),Vector3(1,0.45,0),0.089,_shade,10)
	_drum(Vector3(0,0.38,0),0.34,0.42,_shade,12,0.24)
	for side:float in SIDES:
		var rim:=Vector3(0.9*side,0.45,0)
		var axle:=Vector3.RIGHT*side
		_rod(rim-axle*0.109,rim+axle*0.109,0.45,TYRE,18)
		_rod(rim-axle*0.116,rim+axle*0.116,0.341,_paint,18)
		_rod(rim,rim+axle*0.17,0.118,_shade,12)
		for k in 8:
			var pt:=rim+Vector3(0,sin(k*PI/4),cos(k*PI/4))*0.235
			_rod(pt,pt+axle*0.124,0.044,DARK,6)
		var toe:=Vector3(side*1.31,0.14,2.74)
		var pin:=Vector3(side*0.26,0.45,0.03)
		var axis:=(toe-pin).normalized()
		var edge:=Vector3.UP.cross(axis).normalized()
		var rot:=Basis(Vector3.UP,side*0.37)
		_lathe(pin,toe,[[0,0.145],[0.19,0.128,_shade],[0.204,0.106,_paint],
			[0.81,0.089,_paint],[0.84,0.118,_shade],[1,0.124,_paint]],12,_shade)
		_box(toe,Vector3(0.45,0.36,0.065),_shade,rot*Basis(Vector3.RIGHT,-0.38))
		_box(toe+Vector3.UP*0.16,Vector3(0.49,0.04,0.15),_paint,rot)
		for s:float in SIDES:
			var pivot:=toe+edge*s*0.145
			_rod(pivot-axis*0.36,pivot+Vector3.UP*0.121,0.039,_shade)
			var grip:=pivot+axis*0.43+Vector3.UP*0.27
			_rod(pivot+Vector3.UP*0.124,grip,0.026,_paint)
			_rod(grip,grip-edge*s*0.15,0.031,STEEL)
		_detail=true
		for f:float in [0.27,0.52,0.74,0.92]:
			var clamp_at:=pin.lerp(toe,f)
			_rod(clamp_at,clamp_at+axis*0.064,0.134 if f>0.9 else 0.115,_shade,10)
			_drum(clamp_at+Vector3.UP*0.1,0.026,0.037,STEEL,6)
		var tool:=pin.lerp(toe,0.48)+Vector3.UP*0.119
		_rod(tool,tool+axis*1.08,0.025,WOOD)
		_rod(tool+axis*1.08,tool+axis*1.26,0.035,STEEL,8,0.059)
		_detail=false
		for k in 25:
			var frame:=Basis(Vector3.RIGHT,k*TAU/25)
			_box(rim+frame.y*0.448,Vector3(0.225,0.021,0.059),DARK,frame)
		_rod(rim+axle*0.164,rim+axle*0.186,0.075,STEEL,10)
		for k in 7:
			var nut:=rim+axle*0.112+Vector3(0,sin(k*TAU/7),cos(k*TAU/7))*0.151
			_rod(nut,nut+axle*0.037,0.023,_shade,6)
	_part("Carriage")
	_drum(Vector3.UP*0.72,0.34,0.12,_paint,12)
	_box(Vector3(0,0.89,0),Vector3(0.54,0.28,0.62),_shade)
	for side:float in SIDES:
		_box(Vector3(0.24*side,1.04,0),Vector3(0.11,0.31,0.36),_paint)
		_rod(Vector3(0.2*side,1.15,0),Vector3(0.33*side,1.15,0),0.106,_shade,12)
		_rod(Vector3(0.28*side,0.95,0.33),Vector3(0.48*side,0.95,0.33),0.033,STEEL)
		for k in 9:
			var h:=Vector3(0.46*side,0.95,0.33)
			var a:=Vector3(0,cos(k*TAU/9),sin(k*TAU/9))*0.137
			var b:=Vector3(0,cos((k+1)*TAU/9),sin((k+1)*TAU/9))*0.137
			_rod(h+a,h+b,0.015,DARK,5)
			if k%3==0:_rod(h,h+a,0.013,DARK,5)
	_rod(Vector3(-0.37,1.26,-0.16),Vector3(-0.37,1.26,0.36),0.045,DARK,9)
	_part("Turret")
	for side:float in SIDES:
		var leaf:=Vector3(side*0.55,0.94,-0.29)
		var incline:=Basis(Vector3.RIGHT,0.11 if _us else 0.26)
		_box(leaf,Vector3(0.82,1.16,0.042),_paint,incline)
		if not _us:_box(leaf+Vector3.BACK*0.073,Vector3(0.81,1.16,0.03),_shade,incline)
		_box(leaf+Vector3.UP*0.53,Vector3(0.71 if _us else 0.46,0.21,0.05),_paint,incline)
		_box(leaf+Vector3(0,-0.45,-0.11),Vector3(0.79,0.054,0.03),_shade)
		for k in 5:
			var bolt:=leaf+incline*Vector3(side*0.32,k*0.2-0.39,-0.035)
			_rod(bolt,bolt+Vector3.FORWARD*0.031,0.024,STEEL,6)
			var rear:=leaf+incline*Vector3(side*0.32,k*0.2-0.39,0.104)
			_rod(rear,rear+Vector3.BACK*0.022,0.024,_shade,6)
		var rear:=leaf+incline.z*(0.023 if _us else 0.097)
		_box(rear+incline.y*0.4,Vector3(0.82,0.031,0.063),_shade,incline)
		_box(rear+incline.x*side*0.256,Vector3(0.041,1.14,0.05),_shade,incline)
		_rod(rear+incline*Vector3(side*0.24,0.25,0),Vector3(0.21*side,0.73,0.061),0.027,STEEL)
		_box(rear+incline*Vector3(0.077*side,-0.07,0.043),Vector3(0.23,0.295,0.105),_shade,incline)
		_box(rear+incline*Vector3(0.077*side,0.042,0.104),Vector3(0.252,0.105,0.016),_paint,incline)
		_box(rear+incline*Vector3(0.077*side,0.0,0.119),Vector3(0.039,0.076,0.014),STEEL,incline)
		_rod(leaf+incline*Vector3(0,0.58,0),leaf+incline*Vector3(0,0.58,0.105),0.033,DARK,8)
	_box(Vector3(0,0.57,-0.32),Vector3(0.34,0.47,0.06),_paint)
	_part("Shield",Vector3.ZERO,"Turret")
	var length:=3.41 if _us else 2.79
	_armour([[-0.16,0.121,-0.031,0.72,0.031],[-0.11,0.161,-0.13,0.78,0.056,_shade],
		[0.098,0.161,-0.13,0.78,0.046,_paint],[0.16,0.11,0.014,0.743,0.034,_shade]])
	_rod(Vector3.BACK*0.74,Vector3.BACK*0.808,0.115,STEEL,14)
	_rod(Vector3.BACK*0.804,Vector3.BACK*0.811,0.074,TYRE,14)
	_rod(Vector3(0.131,0,0.52),Vector3(0.26,0,0.52),0.047,DARK)
	_rod(Vector3(0.26,0,0.52),Vector3(0.26,0.23,0.778),0.022,STEEL)
	_rod(Vector3(0.26,0.227,0.771),Vector3(0.26,0.28,0.85),0.032,WOOD)
	_rod(Vector3(0,0.16,0.66),Vector3(0,0.16,-0.69),0.046,_shade,10)
	_rod(Vector3(0,-0.136,0),Vector3(0,-0.136,-1.1),0.078,_shade,10)
	_lathe(Vector3.ZERO,Vector3.FORWARD*length,[[0,0.14],[0.29,0.117,_paint],
		[0.31,0.086,_shade],[0.9,0.063,_paint],[1,0.058,_shade]],14,DARK)
	if not _us:
		# Two open side ports, rings and continuous top and bottom webs.
		for j in 3:
			var b:=Vector3.FORWARD*(length-0.31+j*0.155)
			_rod(b,b+Vector3.FORWARD*0.047,0.115,_shade,16)
		for s:float in SIDES:
			_box(Vector3(0,s*0.091,-length+0.13),Vector3(0.118,0.039,0.353),_shade)
		length+=0.05
	_rod(Vector3.FORWARD*length,Vector3.FORWARD*(length+0.013),0.042,Color("131617"),12)
	_part("Gun",Vector3.UP*1.15,"Turret")
	_parts.append(["Muzzle","Turret/Gun",Vector3.FORWARD*(length+0.02),null])
	for side:float in SIDES:
		var tunic:=Color("91815c") if _us else Color("606c65")
		var skin:=Color("bf9268")
		var helmet:=Color("505c3a") if _us else Color("414d47")
		var web:=Color("67563a") if _us else Color("39342d")
		var cloth:=tunic.darkened(0.18)
		_armour([[0.51,0.17,-0.092,0.137,0.051],[0.64,0.179,-0.112,0.112,0.065,cloth],
			[0.69,0.163,-0.115,0.105,0.055,web],[0.905,0.21,-0.177,0.071,0.08,tunic],
			[1.015,0.188,-0.178,0.04,0.064,tunic],[1.073,0.093,-0.147,-0.016,0.038,cloth]])
		_drum(Vector3(0,1.027,-0.082),0.074,0.121,skin,9)
		var face:=Vector3(-side*0.028,1.074,-0.105)
		_lathe(face,face+Vector3.UP*0.215,[[0,0.069],[0.31,0.103,skin],[1,0.097,skin]],10,skin)
		_box(face+Vector3(0,0.077,-0.106),Vector3(0.031,0.043,0.025),skin)
		var brim:=face+Vector3.UP*0.136
		_lathe(brim,brim+Vector3.UP*0.165,
			[[0,0.166],[0.13,0.15,helmet],[0.61,0.128,helmet],[0.87,0.09,helmet],[1,0.051,helmet]],14,helmet)
		if not _us:
			_box(brim+Vector3(0,-0.02,0.092),Vector3(0.245,0.067,0.077),helmet)
			for s:float in SIDES:_box(brim+Vector3(s*0.132,-0.015,0.032),Vector3(0.032,0.076,0.139),helmet)
		_rod(Vector3(-0.138,0.823,0.153),Vector3(0.14,0.739,0.177),0.064,helmet,10)
		_rod(Vector3(-0.151,0.832,0.15),Vector3(-0.124,0.824,0.153),0.07,web,10)
		_drum(Vector3(side*0.181,0.55,0.116),0.071,0.17,cloth,9,0.059)
		for k:float in SIDES:
			var knee:=Vector3(k*0.163,0.29,-0.184)
			_rod(Vector3(k*0.11,0.584,0),knee,0.107,cloth,9,0.086)
			var ankle:=Vector3(k*0.196,0.091,0.23)
			_rod(knee,ankle,0.093,cloth,8,0.073)
			_rod(knee.lerp(ankle,0.42),ankle,0.088,web,9,0.069)
			_box(ankle+Vector3(0,-0.027,-0.031),Vector3(0.143,0.105,0.239),web)
			_box(ankle+Vector3(0,-0.078,-0.031),Vector3(0.151,0.032,0.246),TYRE)
			_rod(face+Vector3(k*0.112,0.151,-0.016),face+Vector3(k*0.051,0.009,-0.04),0.012,web,6)
			_rod(Vector3(k*0.113,1.03,-0.026),Vector3(k*0.033,0.868,0.095),0.024,web)
			_rod(Vector3(k*0.033,0.868,0.095),Vector3(k*0.123,0.66,0.097),0.022,web)
			_box(Vector3(k*0.145,0.621,0.091),Vector3(0.108,0.117,0.133),web)
			_box(Vector3(k*0.145,0.644,0.162),Vector3(0.108,0.062,0.016),LEATHER)
			var elbow:=Vector3(0.23*k,0.77,-0.17)
			_rod(Vector3(0.17*k,1.0,0),elbow,0.08,tunic)
			var grip:=Vector3(k*0.14-side*0.125,0.97,-0.395)
			_rod(elbow,grip,0.071,tunic)
			_drum(grip,0.052,0.096,skin,7)
		if side>0:
			_rod(Vector3(0.12,0.99,-0.24),Vector3(-0.36,0.99,-0.53),0.044,Color("b28a4d"),9)
		_part("Gunner" if side<0 else "Loader",Vector3(0.54*side,0,0.74 if side<0 else 1.06),"Turret")

func _flak() -> void:
	var steel := Color("63715c") if _us else Color("787047")
	var radius := 0.367 if _us else 0.325
	_box(Vector3(0,0.368,0),Vector3(1.48,0.211,3.54),_shade)
	for side: float in SIDES:
		for end: float in SIDES:
			var axle := Vector3(0.625*side,radius,1.31*end)
			var hub := axle+Vector3.RIGHT*side*0.306
			_lathe(axle,hub,[[0,radius*0.83],[0.12,radius,TYRE],[0.86,radius,TYRE],
				[1,radius*0.85,TYRE],[1,0.203,DARK]],10,steel)
			_rod(hub-Vector3.RIGHT*side*0.018,hub+Vector3.RIGHT*side*0.063,0.097,_shade,7)
			var foot := Vector3(side*1.65,0,1.82*end)
			var arm := foot+Vector3.UP*0.215
			_rod(axle*Vector3(0.67,1,0.47),arm,0.116,steel,6,0.079)
			_drum(foot,0.184,0.054,DARK,8)
			_drum(foot+Vector3.UP*0.04,0.065,0.357,_paint,6)
		_box(Vector3(side*0.624,0.497,0),Vector3(0.521,0.083,1.673),steel)
		_rod(Vector3(0,0.32,1.52*side),Vector3(0,0.25,2.38*side),0.079,DARK)
	_lathe(Vector3.UP*0.446,Vector3.UP*0.771,[[0,0.714],[0.51,0.665,steel],[0.78,0.642,DARK],[1.0,0.813,steel]],16,steel)
	_part("Body")
	_drum(Vector3.ZERO,0.747,0.08,_shade,16)
	_box(Vector3(0,0.334,0.083),Vector3(0.824,0.56,0.62),steel)
	for side: float in SIDES:
		var arm := Vector3(side*0.477,0.45,0)
		_box(arm,Vector3(0.145,0.853,0.52),steel)
		_rod(Vector3(0,0.787,0),Vector3(side*0.664,0.787,0),0.222,_shade,10)
		var shield := Vector3(side*0.805,0.652,-0.39)
		if _us:
			_box(shield,Vector3(0.632,1.126,0.085),_paint,Basis(Vector3.RIGHT,0.206))
			_box(shield+Vector3(0,0.563,0.138),Vector3(0.483,0.191,0.086),steel,Basis(Vector3.RIGHT,0.512))
			_box(shield+Vector3(side*0.393,0.012,0.082),Vector3(0.09,0.945,0.324),_shade,Basis(Vector3.UP,-0.506*side))
		else:
			_box(shield,Vector3(0.58,0.765,0.07),_paint,Basis(Vector3.RIGHT,0.321))
			_box(shield+Vector3(side*0.054,0.371,0.109),Vector3(0.429,0.216,0.074),steel)
		_box(Vector3(side*0.666,0.097,0.484),Vector3(0.604,0.088,1.347),steel)
		_drum(Vector3(side*0.674,0.12,0.873),0.057,0.308,DARK,7)
		_drum(Vector3(side*0.674,0.416,0.873),0.214,0.054,LEATHER,9)
		_detail = true
		var wheel := Vector3(side*0.607,0.638,0.31)
		_rod(wheel,wheel+Vector3.BACK*0.102,0.151,DARK,10)
		_rod(wheel+Vector3(0.108,0,0.091),wheel+Vector3(0.108,0,0.197),0.031,WOOD)
		_box(Vector3(side*0.704,0.236,-0.011),Vector3(0.337,0.223,0.413),_shade)
		_box(Vector3(side*0.704,0.365,-0.011),Vector3(0.368,0.049,0.439),steel)
		_detail = false
	_part("Turret",Vector3.UP*0.771)
	var tip := Vector3.FORWARD*(2.664 if _us else 2.253)
	for side: float in SIDES:
		var offset := Vector3.RIGHT*side*0.212
		_box(offset+Vector3.BACK*0.18,Vector3(0.318,0.284,1.017),_shade)
		_box(offset+Vector3.BACK*0.369,Vector3(0.321,0.301,0.284),steel)
		_lathe(offset+Vector3.FORWARD*0.213,offset+tip,[[0,0.141],[0.21,0.127,steel],
			[0.247,0.085,DARK],[0.51,0.079,DARK],[0.53,0.05,TYRE],
			[0.924,0.044,DARK],[1.0,0.083,TYRE],[1.0,0.056,STEEL],[0.932,0.026,TYRE]],10,TYRE)
		_rod(offset+Vector3(0,-0.092,-0.25),offset+Vector3(0,-0.103,-1.13),0.049,STEEL)
		var feed := offset+Vector3.UP*0.237
		_box(feed,Vector3(0.149,0.267 if _us else 0.446,0.275),DARK,Basis(Vector3.BACK,side*0.121))
		_detail = true
		if _us:
			for i in 4:
				var base := feed+Vector3(0,i*0.066,0.162)
				_rod(base,base+Vector3.FORWARD*0.312,0.026,Color("be9953"),6)
		else:
			_box(feed+Vector3(-0.027*side,0.239,0.067),Vector3(0.15,0.124,0.267),TYRE,Basis(Vector3.RIGHT,0.41))
		_detail = false
	_rod(Vector3(0,0,0.541),Vector3(0,0.346,0.578),0.034,STEEL)
	_rod(Vector3(0,0.346,0.689),Vector3(0,0.346,0.369),0.066,TYRE)
	_part("Gun",Vector3.UP*0.787,"Turret")
	_parts.append(["Muzzle","Turret/Gun",tip,null])

# The ramp hinge is just below the well deck. Negative X rotation lowers
# the textured inner face into a walkable-looking bow ramp.
func _landing() -> void:
	var plate := Color("637780") if _us else Color("78714e")
	var rim := plate.lightened(0.16)
	var top := 1.24 if _us else 1.038
	var w := 1.7 if _us else 1.63
	_armour([[-0.529,w-0.372,-4.47,5.052,0.43],[-0.082,w-0.136,-5.147,5.371,0.247,Color("483b34")],
		[0.065,w-0.097,-5.248,5.389,0.192,DARK],[0.284,w,-5.372,5.41,0.118,plate]])
	_box(Vector3(0,0.292,-1.62),Vector3(2.523,0.034,7.408),Color("8b785c"))
	_detail = true
	for i in range(-5,6):
		_box(Vector3(i*0.222,0.304,-1.62),Vector3(0.206,0.029,7.386),Color("9e896b").darkened((i%3+2)*0.043))
	_detail = false
	# Each side is a continuous angled coaming around the landing well.
	for side: float in SIDES:
		var outer := w*side
		var inner := 1.243*side
		var last := PackedVector3Array()
		for row in [[-5.351,1.488],[-4.168,top+0.151],[-2.49,top],[2.179,top],[5.389,top+0.139]]:
			var z: float = row[0]
			var h: float = row[1]
			var points := PackedVector3Array([Vector3(inner,0.269,z),Vector3(outer,0.269,z),
				Vector3(outer,h,z),Vector3(inner,h,z)])
			if side<0: points.reverse()
			if last.is_empty():
				_face(points[3],points[2],points[1],points[0],plate)
			else:
				for i in 4:
					var j := (i+1)%4
					_face(last[i],last[j],points[j],points[i],rim if i==(2 if side>0 else 0) else plate)
			last = points
		_face(last[0],last[1],last[2],last[3],plate)
		_mark(Vector3(outer+0.006*side,0.834,-3.937),Vector3.RIGHT*side,0.377)
		_box(Vector3(1.05*side,0.527,-1.12),Vector3(0.363,0.12,5.613),WOOD)
		for z: float in [-3.6,-1.8,0.1,1.36]:
			_box(Vector3(1.083*side,0.403,z),Vector3(0.226,0.205,0.115),DARK)
		for z: float in [-2.784,0.829,4.264]:
			var fender := Vector3((w+0.102)*side,top+0.086,z)
			_rod(fender-Vector3.RIGHT*side*0.22,fender-Vector3.UP*0.282,0.034,DUCK,5)
			_rod(fender-Vector3.UP*0.249,fender-Vector3.UP*0.821,0.122,DUCK if _us else TYRE,8)
		_detail = true
		for i in 9:
			_box(Vector3(1.218*side,0.283+0.5*(top-0.283),-4.817+0.833*i),Vector3(0.081,top-0.302,0.083),rim)
		for z: float in [-4.02,0.26,4.87]:
			var cleat := Vector3((w-0.182)*side,top+(0.164 if absf(z)>4.0 else 0.0),z)
			_drum(cleat-Vector3.UP*0.079,0.058,0.211,STEEL,6)
			_rod(cleat+Vector3(0,0.124,-0.151),cleat+Vector3(0,0.124,0.151),0.041,DARK,6)
		_detail = false
	_box(Vector3(0,0.759,3.718),Vector3(2.63,0.953,3.341),plate.darkened(0.14))
	_box(Vector3(0,1.226,3.703),Vector3(2.548,0.112,3.356),plate)
	_box(Vector3(0,1.341,3.932),Vector3(1.192,0.169,1.693),DARK)
	_detail = true
	for i in 12:
		_box(Vector3(0,1.43,3.188+i*0.133),Vector3(1.142,0.071,0.083),rim,Basis(Vector3.RIGHT,0.242))
	_detail = false
	var wheel := Vector3(-0.787,1.244,2.638)
	_box(wheel+Vector3.UP*0.188,Vector3(0.801,0.409,0.853),plate)
	_box(wheel+Vector3(0,0.506,-0.361),Vector3(0.804,0.273,0.071),GLASS,Basis(Vector3.RIGHT,-0.178))
	if _us:
		_drum(Vector3(0.898,1.228,4.733),0.463,0.382,plate,12)
		_drum(Vector3(0.898,1.604,4.733),0.376,0.038,DARK,12)
		_box(Vector3(0.898,1.69,4.643),Vector3(0.158,0.192,0.448),DARK)
		_rod(Vector3(0.898,1.691,4.471),Vector3(0.898,1.823,3.604),0.045,TYRE,7)
	else:
		for side: float in SIDES:
			for z: float in [-0.374,0.375]:
				_rod(wheel+Vector3(0.389*side,0.346,z),wheel+Vector3(0.389*side,1.062,z),0.032,STEEL,5)
		_box(wheel+Vector3.UP*1.065,Vector3(1.098,0.09,1.317),DUCK)
		_box(Vector3(0.773,1.394,2.562),Vector3(0.824,0.296,0.857),WOOD)
	_drum(Vector3(-0.884,1.177,4.687),0.142,0.702,STEEL,8)
	_drum(Vector3(-0.884,1.83,4.687),0.179,0.09,DARK,8)
	_part("Body")
	_box(Vector3(0,0.654,0),Vector3(2.451,1.374,0.103),plate)
	for side: float in SIDES:
		_box(Vector3(1.125*side,0.653,-0.057),Vector3(0.157,1.367,0.094),rim)
		_box(Vector3(0.602*side,0.651,-0.086),Vector3(0.101,1.51,0.081),rim,Basis(Vector3.BACK,-0.69*side))
		_rod(Vector3(0.261*side,0,0),Vector3(1.162*side,0,0),0.079,DARK,8)
	_box(Vector3(0,1.322,0),Vector3(2.471,0.103,0.164),rim)
	for i in 8:
		_box(Vector3(0,0.142+i*0.147,0.061),Vector3(2.387,0.057,0.046),STEEL)
	_part("Ramp",Vector3(0,0.231,-5.371))
