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
var _paint: Color
var _shade: Color
var _parts := []
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _coarse := PackedInt32Array()
var _detail := false

func build(kind: String, us: bool, mg:=false) -> Node3D:
	var key := kind+("_US" if us else "_JP")+("_MG" if mg else "")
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
		_shade = _paint.darkened(0.31)
		_parts = []
		match kind:
			"tank": _tank(mg)
			"rifle":
				_rifle(mg)
				# A single silhouette replaces articulated legs, weapon and
				# body when the entire infantryman is only a few pixels tall.
				_box(Vector3(0,0.97,0),Vector3(0.46,0.99,0.34),_paint)
				_box(Vector3(0,0.29,0),Vector3(0.34,0.58,0.28),_shade)
				_box(Vector3(0,1.57,0),Vector3(0.31,0.28,0.32),_shade)
				_part("Distant")
			"aa": _flak()
			"landing": _landing()
			_: push_error("Unsupported ground model "+kind)
		_cache[key] = _parts
	var root := Node3D.new()
	root.name = key
	for entry in _cache[key]:
		var parent := root if entry[1]=="" else root.get_node(entry[1]) as Node3D
		var part: Node3D
		if entry[3] == null:
			part = Marker3D.new()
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
			elif kind in ["tank","aa"]:
				body.visibility_range_end=3100
				body.visibility_range_end_margin=160
			part = body
		part.name = entry[0]
		part.position = entry[2]
		parent.add_child(part)
	return root

func burn(root: Node3D) -> void:
	if not is_instance_valid(root) or root.has_meta("scorched"): return
	root.set_meta("scorched",true)
	for part in root.find_children("*","MeshInstance3D",true,false):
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
func _armour(rings: Array) -> void:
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
				_face(last[i],last[j],corners[j],corners[i],paint.darkened(0.063) if i%2 else paint)
			if index==rings.size()-1:
				_tri(Vector3(0,h,(b+f)*0.5),corners[i],corners[j],row[5])
		last = corners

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
	for side: float in SIDES:
		var knee := Vector3(side*0.023,-0.425,-0.043)
		var foot := Vector3(side*0.043,-0.825,0.022)
		_rod(Vector3.UP*0.046,knee,0.111,cloth,8,0.092)
		_rod(knee+Vector3.UP*0.069,foot,0.098,cloth.darkened(0.055),8,0.064)
		_rod(foot+Vector3(0,0.251,-0.04),foot,0.087,web,8,0.067)
		_box(foot+Vector3(0,-0.034,-0.052),Vector3(0.145,0.102,0.257),LEATHER)
		_box(foot+Vector3(0,-0.0785,-0.052),Vector3(0.154,0.033,0.268),DARK)
		_detail = true
		if _us:
			_box(foot+Vector3(side*0.071,0.144,-0.02),Vector3(0.022,0.18,0.023),DUCK)
		else:
			for i in 3:
				_box(foot+Vector3(0,0.092+i*0.049,-0.091),Vector3(0.105,0.016,0.026),LEATHER)
		_part("LegL" if side<0 else "LegR",Vector3(side*0.1,0.92,0))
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
	if _us:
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
	var steel := Color("393734")
	_box(stock+Vector3(0,0.014,-0.251),Vector3(0.067,0.064,0.698),WOOD)
	_box(stock+Vector3(0,-0.008,0.154),Vector3(0.078,0.107,0.312),LEATHER,Basis(Vector3.RIGHT,0.14))
	_rod(Vector3(0.138,1.491,-0.328),muzzle,0.021,steel,7,0.015)
	_box(stock+Vector3(0,0.044,-0.071),Vector3(0.073,0.047,0.265),steel)
	_box(stock+Vector3(0,-0.038,-0.098),Vector3(0.055,0.051,0.124),DARK)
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
