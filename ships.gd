extends Node3D
## Metric ship geometry. Bow is -Z and the waterline is Y=0.
## Faces share a vertex-colour material except for the painted timber flight deck.

const Flight = preload("res://flight.gd")
const DIM := {
	"carrier": Vector3(34, 8.0, 254),
	"battleship": Vector3(33, 7.8, 236),
	"cruiser": Vector3(20, 6.3, 188),
	"destroyer": Vector3(12, 4.8, 120),
}
const STEEL := Color("77848b")
const LIGHT := Color("a5afb0")
const DARK := Color("444e55")
const RIM := Color("5c686e")
const BLACK := Color("202930")
const GLASS := Color("15323e")
const BONE := Color("d6d6c6")
const COPPER := Color("ad854d")
const RED := Color("ad382c")
const SIDES := [-1.0, 1.0]
const TRAIN_LIMIT := 2.38
const PARTS := ["bridge", "engine", "bow", "stern", "deck", "aa", "guns", "magazine"]

static var _models: Dictionary = {}
static var _steel: StandardMaterial3D
static var _burnt: StandardMaterial3D
var _style: String
var _ally: bool
var _length: float
var _beam: float
var _height: float
var _scale: float
var _broad: Dictionary = {}
var _boxes: Dictionary = {}
var _moving: Array = []
var _breaches: Array[MeshInstance3D] = []
var _wires: Array[MeshInstance3D] = []
var _active_wire := -1
var _buffers: Array = []
var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
# Keep separate index lists, not duplicate geometry or per-fitting nodes.
# The rendering backend chooses by projected size, including camera zoom.
var _near_only := PackedInt32Array()
var _detail := false:
	set(value):
		if _detail != value:
			_near_only.append(_indices.size())
			_detail = value
var _pivot := Vector3.ZERO
var _section := ""
var _facing := 0.0
var _muzzle_offset := Vector3.ZERO
var _tint: Color
var _timber: Color
static var _deck_materials := {}

func build(kind: String, friendly: bool) -> void:
	_style = kind
	_ally = friendly
	var dimensions: Vector3 = DIM[kind]
	_length = dimensions.z
	_beam = dimensions.x
	_height = dimensions.y
	_scale = _beam / 33.0
	_tint = Color("56697a") if friendly else Color("667077")
	_timber = Color("9b876f") if friendly else Color("aa916e")
	if kind == "destroyer": _timber = Color("616d77") if friendly else Color("726157")
	if _steel == null:
		_steel = StandardMaterial3D.new()
		_steel.vertex_color_use_as_albedo = true
		_steel.vertex_color_is_srgb = true
		_steel.roughness = 0.67
		_steel.metallic = 0.14
		_burnt = StandardMaterial3D.new()
		_burnt.albedo_color = Color("372f2a")
		_burnt.roughness = 0.96
	var key := kind + ("_us" if friendly else "_jp")
	if not _models.has(key):
		for p in PARTS:
			_boxes[p] = []
		_hull()
		if kind == "carrier":
			_carrier()
		else:
			_surface_ship()
		_finish()
		for p in PARTS:
			for volume in _boxes[p]:
				if _broad.has(p):
					_broad[p] = _broad[p].merge(volume)
				else:
					_broad[p] = volume
		_models[key] = [_buffers, _broad, _boxes]
	var cached: Array = _models[key]
	_broad = cached[1]
	_boxes = cached[2]
	for data in cached[0]:
		var node := MeshInstance3D.new()
		node.mesh = data[0]
		node.position = data[1]
		if data[2] == "flight_surface":
			# Receive aircraft and island shadows, but never sample shadows
			# from this same horizontal plane at grazing angles.
			node.name = "FlightDeck"
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif data[2] == "weather_deck":
			node.name = "WeatherDeck"
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif data[2] == "wires":
			node.name = "ArrestingWires"
			node.visible = false
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_wires.append(node)
		elif data[2] != "":
			node.name = data[2].capitalize()
			node.visible = data[2] != "scar"
			_moving.append([node, data[1], data[2], data[3], data[4]])
		else:
			node.name = "Hull"
		add_child(node)

func zones() -> Dictionary:
	return _broad

func hit_boxes() -> Dictionary:
	return _boxes

func set_wire(index: int, lift: float) -> void:
	# Stowed pendants lie flush. Do not draw a coplanar line over the deck.
	# During arrestment the moving cable replaces just the engaged pendant.
	if index < -1 or index+1 >= _wires.size():
		return
	if _active_wire != index:
		_wires[_active_wire+1].visible = false
		_active_wire = index
	var fixed := _wires[index+1]
	fixed.visible = lift > 0.0
	fixed.position.y = lerpf(16.0 - Flight.WIRE_RADIUS, Flight.WIRE_Y, lift) - Flight.WIRE_Y

func mark_flight_deck(contact:Vector3) -> void:
	if _style!="carrier": return
	# Move only this instance. Near an edge, shrink the burnt patch so it
	# remains on the flight deck and never hangs over the sea.
	var half:=Vector2(_beam,_length)*0.5
	var room:=minf(half.x-absf(contact.x),half.y-absf(contact.z))
	var radius:=clampf(room,1.65,5.71)
	for data in _moving:
		if data[2]!="scar": continue
		var node:MeshInstance3D=data[0]
		node.visible=true
		node.position.x=clampf(contact.x,radius-half.x,half.x-radius)
		node.position.z=clampf(contact.z,radius-half.y,half.y-radius)
		node.scale=Vector3(radius/5.71,1,radius/5.71)

func mark_hit(part:String, pt:Vector3, weapon:String) -> void:
	if part=="deck" and _style=="carrier":
		if weapon in ["bomb","raid","rocket","shell"]: mark_flight_deck(pt)
		return
	if weapon!="torpedo" and (weapon!="rocket" or pt.y>_height*0.76): return
	var side:= -1.0 if pt.x<0 else 1.0
	var heavy:=weapon=="torpedo"
	var span:=minf(7.3,_height*1.18) if heavy else 2.34
	# The collision boxes include a margin. Reproject onto the actual
	# strakes, including the inclined stem, instead of using the box face.
	var end:=_length*0.5-_height*0.65-1.25
	var center:=Vector3(0,clampf(pt.y,-0.57,_height*0.7),clampf(pt.z,-end,end))
	var sections: Array=[]
	for i in STATIONS.size():
		if absf(STATIONS[i]*_length-center.z)<span+_length*0.18:
			sections.append(_section_points(i))
	center=_plating_point(center,side,sections)
	for old in _breaches:
		if signf(old.position.x)==side and old.position.distance_to(center)<span*0.55:
			if old.get_meta("heavy") or not heavy: return
			_breaches.erase(old)
			old.free()
			break
	var mesh:=SurfaceTool.new()
	mesh.begin(Mesh.PRIMITIVE_TRIANGLES)
	mesh.set_material(_steel)
	var ring:=PackedVector3Array()
	for i in 25:
		var angle:=TAU*(i%24)/24.0
		var ray:=Vector3(0,cos(angle)*0.62,side*sin(angle))*span*(0.88+0.11*sin(angle*9+pt.z))
		# Clip whole radial strips, so the inner rings cannot fold over at
		# the raked bow, stern or the lower edge of a small destroyer.
		var extent:=1.0
		if ray.y<0: extent=minf(extent,(-_height*0.64-center.y)/ray.y)
		if ray.y>0: extent=minf(extent,(_height*0.94-center.y)/ray.y)
		for direction:float in SIDES:
			for slope:float in [0.0,-0.65]:
				var distance:=direction*ray.z+slope*ray.y
				if distance>0:
					extent=minf(extent,(end+1.10-direction*center.z-slope*center.y)/distance)
		ray*=extent
		var next:=PackedVector3Array([Vector3.ZERO])
		for r in [0.51,0.72,1.0]:
			next.append(_plating_point(center+ray*r,side,sections)-center)
		if i>0:
			# Ragged dark opening, heat-stained perimeter and a few curled
			# steel lips. All faces are ship-local, including during sinking.
			_fragment(mesh,Vector3.ZERO,ring[1],next[1],Color("0e1012"))
			_fragment(mesh,ring[1],ring[2],next[1],Color("493930"))
			_fragment(mesh,next[1],ring[2],next[2],Color("28211e"))
			if i%5==1:
				var lip:=next[1]*0.75+Vector3.RIGHT*side*span*0.097
				_fragment(mesh,lip,ring[2],next[2],STEEL)
				_fragment(mesh,lip,ring[1],ring[2],DARK)
			_fragment(mesh,ring[2],ring[3],next[2],Color("2e2b29"))
			_fragment(mesh,next[2],ring[3],next[3],Color("3d3732"))
		ring=next
	var mark:=MeshInstance3D.new()
	mark.name="Breach"
	mark.mesh=mesh.commit()
	mark.set_meta("heavy",heavy)
	mark.position=center
	mark.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _breaches.size()>=6: _breaches.pop_front().free()
	_breaches.append(mark)
	add_child(mark,true)

func _fragment(mesh:SurfaceTool,a:Vector3,b:Vector3,c:Vector3,tint:Color) -> void:
	var normal:=(b-a).cross(c-a).normalized()
	if normal.is_zero_approx(): return
	mesh.set_normal(normal)
	mesh.set_color(tint)
	for p in [a,c,b]: mesh.add_vertex(p)

func _plating_point(p:Vector3,side:float,sections:Array) -> Vector3:
	p.x=0
	p.y=clampf(p.y,-_height*0.65,_height*0.945)
	var limit:=_length*0.5-(_height-minf(0,p.y))*0.65-0.12
	p.z=clampf(p.z,-limit,limit)
	for i in range(1,sections.size()):
		var a:Array=sections[i-1]
		var b:Array=sections[i]
		for k in a.size()-1:
			if p.y<minf(a[k].y,b[k].y) or p.y>maxf(a[k+1].y,b[k+1].y): continue
			var hit=Geometry3D.ray_intersects_triangle(p,Vector3.RIGHT,a[k],a[k+1],b[k+1])
			if hit==null: hit=Geometry3D.ray_intersects_triangle(p,Vector3.RIGHT,a[k],b[k],b[k+1])
			if hit!=null:
				p.x=side*(hit.x+0.075)
				return p
	return p

func _bearing(aim: Vector3, pivot: Vector3, home: float) -> float:
	var dir := aim - pivot
	return wrapf(atan2(-dir.x,-dir.z) - home,-PI,PI)

# Hull-local aim and muzzle positions. A mount on the far side of the
# superstructure cannot contribute to a bow-on or stern-on salvo.
func salvo_origins(aim: Vector3) -> Array:
	var result: Array[Vector3] = []
	if aim.length_squared() <= 1.0:
		return result
	for data in _moving:
		var muzzle: Vector3 = data[4]
		if muzzle == Vector3.ZERO:
			continue
		var node: MeshInstance3D = data[0]
		var bearing := _bearing(aim,data[1],data[3])
		if absf(bearing) > TRAIN_LIMIT or node.material_override == _burnt:
			continue
		# Resolve the final lead correction before sampling the actual barrels.
		node.rotation.y = bearing
		result.append(node.transform * muzzle)
	return result

func pose(t: float, parts: Dictionary, aim: Vector3) -> void:
	for data in _moving:
		var node: MeshInstance3D = data[0]
		var pivot: Vector3 = data[1]
		var group: String = data[2]
		var home: float = data[3]
		var hp: float = parts.get(group, 1.0)
		if group == "scar":
			continue
		if hp <= 0.001:
			if node.material_override == null:
				node.material_override = _burnt
				if group == "bridge":
					node.scale.y = 0.64
					node.rotation.z = 0.19
				elif group == "aa":
					node.scale.y = 0.56
				elif group == "guns":
					# Carrier batteries share one pivot amidships. Tilting
					# that batch would lift the after mounts clear of the deck.
					if _style != "carrier":
						node.rotation.x = -0.28 if home == 0.0 else 0.28
					node.scale.y = 0.65
				elif group == "engine":
					node.scale.y = 0.71
					node.rotation.x = 0.16
			continue
		if node.material_override != null:
			node.material_override = null
			node.scale = Vector3.ONE
			node.rotation = Vector3.ZERO
		if group == "guns" and _style != "carrier" and is_finite(home):
			# Each mount is laid out facing its end of the ship, and cannot traverse through the tower.
			var target := 0.0
			if aim.length_squared() > 1.0:
				target = clampf(_bearing(aim,pivot,home),-TRAIN_LIMIT,TRAIN_LIMIT)
			node.rotation.y = lerpf(node.rotation.y,target,0.085)
		if group == "radar":
			node.rotation.y = t * 0.83 if parts.get("bridge", 1.0) > 0.0 else 0.0
			node.visible = parts.get("bridge", 1.0) > 0.0

func _zone(part: String, center: Vector3, size: Vector3) -> void:
	_boxes[part].append(AABB(center - size * 0.5, size))

# Build one indexed mesh per animated assembly. No runtime primitive nodes.
func _begin(part: String, point: Vector3, facing: float = 0.0) -> void:
	_finish()
	_section = part
	_pivot = point
	_facing = facing

func _distance_indices() -> PackedInt32Array:
	var result := PackedInt32Array()
	var start := 0
	for i in range(0,_near_only.size(),2):
		result.append_array(_indices.slice(start,_near_only[i]))
		start = _near_only[i+1]
	result.append_array(_indices.slice(start))
	return result

func _finish() -> void:
	_detail = false
	if _indices.is_empty():
		_near_only.clear()
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	var lods := {}
	if not _near_only.is_empty():
		var distant := _distance_indices()
		if not distant.is_empty() and distant.size() < _indices.size():
			lods[0.39] = distant
		_near_only.clear()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods)
	if _section=="scar":
		var soot:=StandardMaterial3D.new()
		soot.vertex_color_use_as_albedo=true
		soot.vertex_color_is_srgb=true
		soot.roughness=1
		soot.metallic_specular=0
		soot.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
		soot.render_priority=-2
		mesh.surface_set_material(0,soot)
	else:
		mesh.surface_set_material(0, _steel)
	_buffers.append([mesh, _pivot, _section, _facing, _muzzle_offset])
	_muzzle_offset = Vector3.ZERO
	_vertices = PackedVector3Array()
	_normals = PackedVector3Array()
	_colors = PackedColorArray()
	_indices = PackedInt32Array()

func _vertex(v: Vector3, normal: Vector3, color: Color) -> void:
	_vertices.append(v - _pivot)
	_normals.append(normal)
	_colors.append(color)

func _face(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	var i := _vertices.size()
	var n := (c - a).cross(d - b).normalized()
	_vertex(a, n, color)
	_vertex(b, n, color)
	_vertex(c, n, color)
	_vertex(d, n, color)
	_indices.append_array(PackedInt32Array([i, i + 2, i + 1, i, i + 3, i + 2]))

func _tri(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var i := _vertices.size()
	var n := (b - a).cross(c - a).normalized()
	_vertex(a, n, color)
	_vertex(b, n, color)
	_vertex(c, n, color)
	_indices.append_array(PackedInt32Array([i, i + 2, i + 1]))

func _box(p: Vector3, size: Vector3, color: Color, basis_: Basis = Basis.IDENTITY) -> void:
	var x := basis_.x * size.x * 0.5
	var y := basis_.y * size.y * 0.5
	var z := basis_.z * size.z * 0.5
	_face(p-x+y+z, p+x+y+z, p+x+y-z, p-x+y-z, color)
	_face(p-x-y-z, p+x-y-z, p+x-y+z, p-x-y+z, color.darkened(0.19))
	_face(p-x-y+z, p+x-y+z, p+x+y+z, p-x+y+z, color)
	_face(p+x-y-z, p-x-y-z, p-x+y-z, p+x+y-z, color)
	_face(p+x-y+z, p+x-y-z, p+x+y-z, p+x+y+z, color)
	_face(p-x-y-z, p-x-y+z, p-x+y+z, p-x+y-z, color)

func _rod(a: Vector3, b: Vector3, radius: float, color: Color, sides: int = 6, tip: float = -1.0) -> void:
	var axis := (b - a).normalized()
	var u := Vector3.UP.cross(axis).normalized() if absf(axis.y) < 0.98 else Vector3.RIGHT.cross(axis).normalized()
	var v := axis.cross(u)
	var r := radius if tip < 0.0 else tip
	var p := u
	for i in range(1, sides + 1):
		var t := TAU * i / sides
		var q := u * cos(t) + v * sin(t)
		_face(a+p*radius, a+q*radius, b+q*r, b+p*r, color)
		_tri(b, b+p*r, b+q*r, color)
		_tri(a, a+q*radius, a+p*radius, color)
		p = q

func _drum(p: Vector3, radius: float, h: float, color: Color, sides: int = 10, tip: float = -1.0) -> void:
	_rod(p, p + Vector3.UP * h, radius, color, sides, tip)

# Cross sections from stem to transom. Each strake has its own flare and sheer.
const STATIONS := [-0.5, -0.479, -0.442, -0.397, -0.32, -0.24, -0.16, 0.0, 0.17, 0.25, 0.32, 0.39, 0.45, 0.486, 0.50]
const WIDTHS := [0.012, 0.22, 0.406, 0.583, 0.82, 0.957, 1.0, 1.0, 0.995, 0.951, 0.886, 0.773, 0.659, 0.561, 0.426]
const LEVELS := [-0.94, -0.69, -0.15, 0.085, 0.43, 0.955, 1.0]
const FLARE := [0.43, 0.72, 0.95, 0.965, 0.984, 1.0, 1.0]

func _section_points(i:int) -> Array:
	var section: Array = []
	var z: float = _length * STATIONS[i]
	var w: float = _beam * 0.5 * WIDTHS[i]
	var sheer: float = maxf(0.0, -STATIONS[i] - 0.395) * 1.6
	for j in LEVELS.size():
		var y: float = _height * LEVELS[j]
		var rake: float = signf(STATIONS[i]) * pow(absf(STATIONS[i] * 2.0), 8.0) * (1.0 - LEVELS[j]) * _height * 0.65
		section.append(Vector3(w * FLARE[j], y + maxf(0, y) * sheer, z - rake))
	return section

func _hull() -> void:
	var paint := [Color("6a3028"), Color("802f25"), BLACK, _tint.darkened(0.18), _tint, RIM]
	var planks := PackedVector3Array()
	var old: Array = []
	for i in STATIONS.size():
		var section:=_section_points(i)
		var z: float = _length * STATIONS[i]
		var w: float = _beam * 0.5 * WIDTHS[i]
		if i > 0:
			for j in LEVELS.size() - 1:
				var col: Color = paint[j]
				if j in [3,4] and i in [3,7,10,11,14]:
					col = col.darkened(0.048)
				_face(old[j], old[j+1], section[j+1], section[j], col)
				var m := Vector3(-1, 1, 1)
				_face(old[j]*m, section[j]*m, section[j+1]*m, old[j+1]*m, col)
			var reflect := Vector3(-1, 1, 1)
			if _style == "carrier":
				_face(old[-1],old[-1]*reflect,section[-1]*reflect,section[-1],DARK)
			else:
				planks.append_array(PackedVector3Array([old[-1],old[-1]*reflect,section[-1]*reflect,section[-1]]))
			_face(old[0], section[0], section[0]*reflect, old[0]*reflect, paint[0])
			if _style != "carrier":
				_forecastle(old[-1],section[-1],i)
			var dz: float = z - old[-1].z
			var middle: float = (old[-1].z + z) * 0.5
			var hull_width: float = (w + old[-1].x) * 0.97
			var region := "engine"
			if middle < -_length * 0.31:
				region = "bow"
			elif middle > _length * 0.33:
				region = "stern"
			elif absf(middle) > _length * 0.17:
				region = "magazine"
			_zone(region, Vector3(0, _height * 0.2, middle), Vector3(hull_width, _height * 1.46, dz))
			if _style != "carrier":
				_zone("deck", Vector3(0, _height * 0.98, middle), Vector3(hull_width, _height * 0.14, dz))
		if i == 0 or i == STATIONS.size() - 1:
			var mirror := Vector3(-1,1,1)
			for j in LEVELS.size() - 1:
				var a: Vector3 = section[j]
				var b: Vector3 = section[j+1]
				if i == 0:
					_face(a, a*mirror, b*mirror, b, paint[j])
				else:
					_face(a*mirror, a, b, b*mirror, paint[j])
		old = section
	if not planks.is_empty():
		_weather_deck(planks)
	for side: float in SIDES:
		# Anchors and longitudinal rubbing strakes
		var a := Vector3(side * _beam * 0.206, _height * 0.67, _length * -0.442)
		_rod(a, a + Vector3(side*0.38, 0, 0), _height * 0.136, DARK)
		_box(a + Vector3(side*0.43, -0.64, 0), Vector3(0.25, 1.7, 0.26), BLACK)
		_box(a + Vector3(side*0.43, -1.44, 0), Vector3(0.25, 0.3, 1.72), BLACK)
		_box(Vector3(side*_beam*0.493, _height*0.59, 0), Vector3(0.24, 0.2, _length * 0.36), RIM)
		for i in range(-12, 13):
			_box(Vector3(side*_beam*0.496, _height*0.735, i*_length*0.0135), Vector3(0.13,0.38,0.46), BLACK)

func _forecastle(first: Vector3, last: Vector3, idx: int) -> void:
	var steps := maxi(1,ceili(first.distance_to(last)/3.35))
	for side: float in SIDES:
		var a := first * Vector3(side,1,1)
		var b := last * Vector3(side,1,1)
		_rod(a,b,0.127,RIM,5)
		_detail = true
		for h:float in [0.46,0.92]:
			var up:=Vector3.UP*h
			_rod(a+up,b+up,0.034 if h<0.7 else 0.049,STEEL,4)
		for j in steps:
			var foot := a.lerp(b,float(j)/steps)
			_box(foot+Vector3.UP*0.45,Vector3(0.085,0.95,0.085),LIGHT)
			if j==0:
				_rod(foot.lerp(b,0.69/first.distance_to(last)),foot+Vector3.UP*0.78,0.043,STEEL,4)
		_detail = false
		if idx in [3,5,6,9,11,12]:
			var mooring := a.lerp(b,0.56)
			mooring.x -= side*1.24
			_box(mooring+Vector3.UP*0.18,Vector3(0.94,0.36,2.33),RIM)
			for s: float in SIDES:
				_drum(mooring+Vector3(0,0.31,s*0.65),0.28,0.64,DARK,12)
				_drum(mooring+Vector3(0,0.93,s*0.65),0.39,0.1,LIGHT,12)

# UVs follow the raised bow. The entire timber pattern is mipmapped so
# caulking seams and plate joints disappear gracefully at grazing angles.
func _weather_deck(verts: PackedVector3Array) -> void:
	var key := _timber.to_html()
	if not _deck_materials.has(key):
		var steel := _style == "destroyer"
		var img := Image.create(512,1024,false,Image.FORMAT_RGB8)
		var rand := RandomNumberGenerator.new()
		rand.seed = 6046
		img.fill(_timber)
		var plank := 64 if steel else 10
		for x in range(0,512,plank):
			var z:=0
			while z<1024:
				var end:=mini(1024,z+rand.randi_range(132,342))
				var col:=_timber.darkened(rand.randf_range(0,0.068)).lightened(rand.randf_range(0,0.052))
				var w:=mini(plank,512-x)
				img.fill_rect(Rect2i(x,z,w,end-z),col)
				img.fill_rect(Rect2i(x,z,1,end-z),col.darkened(0.105))
				img.fill_rect(Rect2i(x,z,w,1),col.darkened(0.13))
				for i in 12:
					var f:=rand.randi_range(z,end-1)
					img.fill_rect(Rect2i(x+rand.randi_range(1,w-1),f,1,mini(end-f,rand.randi_range(3,68))),col.darkened(rand.randf_range(0.01,0.052)))
				z=end
		img.generate_mipmaps()
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = ImageTexture.create_from_image(img)
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		mat.roughness=0.93
		_deck_materials[key]=mat
	var uv:=PackedVector2Array()
	var normals:=PackedVector3Array()
	var indices:=PackedInt32Array()
	for i in range(0,verts.size(),4):
		var normal:=(verts[i+1]-verts[i]).cross(verts[i+2]-verts[i]).normalized()
		for j in 4:
			var v:=verts[i+j]
			uv.append(Vector2(v.x/13.6,v.z/27.2))
			normals.append(normal)
		indices.append_array(PackedInt32Array([i,i+2,i+1,i,i+3,i+2]))
	var surface:=[]
	surface.resize(Mesh.ARRAY_MAX)
	surface[Mesh.ARRAY_VERTEX]=verts
	surface[Mesh.ARRAY_NORMAL]=normals
	surface[Mesh.ARRAY_TEX_UV]=uv
	surface[Mesh.ARRAY_INDEX]=indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,surface)
	mesh.surface_set_material(0,_deck_materials[key])
	_buffers.append([mesh,Vector3.ZERO,"weather_deck",0.0])

# A 16 texels/m painted flight deck. Bake joints, elevator recesses and worn
# paint once, then mipmap to keep the view stable during a low pass.
func _paint(img: Image, x: float, z: float, w: float, d: float, color: Color) -> void:
	var rect := Rect2i(roundi((x + 17.0 - w * 0.5)*16), roundi((z + 127.0 - d*0.5)*16), maxi(1,roundi(w*16)), maxi(1,roundi(d*16)))
	img.fill_rect(rect.intersection(Rect2i(0,0,544,4064)), color)

func _flight_deck() -> void:
	var image := Image.create(544, 4064, false, Image.FORMAT_RGB8)
	var wood := Color("535f69") if _ally else Color("ac916b")
	var white := Color("dddcca")
	var ochre := Color("d6ad58") if _ally else white
	var rng := RandomNumberGenerator.new()
	rng.seed = 2484
	# Vary the board widths and stagger end joints. A continuous dark
	# seam at a fixed texel interval aliases badly along the runway.
	image.fill(wood)
	var row := 0
	while row < image.get_height():
		var board := mini(image.get_height()-row,rng.randi_range(4,6))
		var edge := 0
		while edge < image.get_width():
			var next := mini(image.get_width(),edge + rng.randi_range(82,226))
			var grain := wood.lightened(rng.randf_range(0.0,0.022)).darkened(rng.randf_range(0.0,0.025))
			image.fill_rect(Rect2i(edge,row,next-edge,board),grain)
			image.fill_rect(Rect2i(edge,row,next-edge,1),grain.darkened(rng.randf_range(0.009,0.031)))
			image.fill_rect(Rect2i(edge,row,1,board),grain.darkened(0.069))
			edge = next
		row += board
	for side: float in SIDES:
		_paint(image, side*16.28, 0, 1.42, 254, RIM)
		_paint(image, side*15.55, 0, 0.25, 254, white)
		for x: float in [4.2, 9.4, 13.1]:
			_paint(image, side*x, 0, 0.16, 254, DARK)
			for z in range(-125, 126, 2):
				_paint(image, side*x, z, 0.13, 0.31, LIGHT)
		for z in range(-124, 125, 5):
			_paint(image, side*14.99, z, 0.97, 0.19, white)
		for z in range(52, 115, 3):
			_paint(image, side*10.86, z, 0.28, 2.1, ochre)
		for z in [57, 104]:
			_paint(image, side*12.0, z, 5.32, 0.62, white)
		for z in range(-125, -35, 3):
			_paint(image, side*10.75, z, 0.23, 2.0, ochre)
		_paint(image, side*5.9,-85, 0.42, 81, BLACK)
		_paint(image, side*5.9,-85, 0.14, 81, RIM)
		_paint(image, side*6.51,-85, 0.19, 81, ochre)
	for z in [-65, -4, 40]:
		for s: float in SIDES:
			_paint(image, s*7.3, z, 0.21, 14.2, BLACK)
			_paint(image, 0, z+s*7.0, 14.6, 0.21, BLACK)
			_paint(image, s*7.63, z, 0.1, 14.0, ochre)
			_paint(image, 0, z+s*7.4, 15.3, 0.1, ochre)
	for z in range(-94,108,9):
		_paint(image, 0, z, 0.55, 5.1, white)
	for z in [-126, 125]:
		_paint(image, 0, z, 31.5, 0.66, white)
	for i in range(-7,8):
		_paint(image, i*2.03, 123.4, 0.98, 1.61, white)
	if _ally:
		# Air-group recognition numerals, painted at both ends.
		for z in [-110,115]:
			_paint(image, -1.26, z, 1.42, 11.0, white)
			_paint(image, -3.63, z, 6.2, 1.46, white)
			_paint(image, -5.82, z-2.74, 1.42, 5.5, white)
			for k in [-1,0,1]:
				_paint(image, 3.5, z+k*4.8, 5.67, 1.4, white)
			_paint(image, 5.64, z-2.38, 1.4, 4.76, white)
			_paint(image, 1.36, z+2.38, 1.4, 4.76, white)
	else:
		for offset in range(-166,167):
			var radius := sqrt(166.0*166.0 - offset*offset)/16.0
			_paint(image, 0, -106+offset/16.0, radius*2, 0.063, RED)
		for i in range(-7,8):
			_paint(image, i*2.03, 116, 0.98, 12.0, white)
			_paint(image, i*2.03+1.0, 116, 1.03, 12.0, RED)
	# Rubber streaks, short plank repairs and patches of worn deck stain.
	for i in 250:
		var side := 1 if i % 2 else -1
		var x := side * rng.randf_range(1.15, 3.5) + rng.randf_range(-1.3,1.3)
		_paint(image, x, rng.randf_range(64, 104), rng.randf_range(0.08,0.2), rng.randf_range(0.6,4.3), wood.darkened(rng.randf_range(0.05,0.3)))
	for i in 2900:
		_paint(image, rng.randf_range(-15.8,15.8), rng.randf_range(-126,126), rng.randf_range(0.08,0.83), 0.064, wood.darkened(rng.randf_range(0,0.1)))
	image.generate_mipmaps()
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = ImageTexture.create_from_image(image)
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	mat.texture_repeat = false
	mat.roughness = 0.93
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-17,16,127),Vector3(17,16,127),Vector3(17,16,-127),Vector3(-17,16,-127)])
	arr[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arr[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0,1),Vector2(1,1),Vector2(1,0),Vector2(0,0)])
	arr[Mesh.ARRAY_INDEX] = PackedInt32Array([0,2,1,0,3,2])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mesh.surface_set_material(0,mat)
	_buffers.append([mesh, Vector3.ZERO, "flight_surface", 0.0])
	# Close the sides and underside of this slab, sharing its exact upper
	# outline. No second top face directly underneath the painted surface.
	var corners: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var down := Vector3.DOWN * 1.60
	var fascia := _tint.darkened(0.2)
	for i in 4:
		var a := corners[i]
		var b := corners[(i+1)%4]
		_face(a+down,b+down,b,a,fascia)
	_face(corners[3]+down,corners[2]+down,corners[1]+down,corners[0]+down,fascia.darkened(0.19))

func _carrier() -> void:
	_flight_deck()
	var c := Vector3(15.6,16,-8.0)
	_island_seat(c)
	_zone("deck", Vector3(0,15.22,0),Vector3(34,1.56,254))
	_zone("engine", Vector3(0,11.2,0), Vector3(29,6.4,105))
	for side: float in SIDES:
		_zone("magazine",Vector3(0,11.2,side*79.75), Vector3(27,6.4,54.5))
		_zone("bow" if side < 0 else "stern",Vector3(0,11.2,side*113),Vector3(17.5,6.4,12))
	_box(Vector3(0,11.2,0), Vector3(27,6.46,212), _tint)
	_box(Vector3(0,11,0), Vector3(17,7.1,238), _tint.darkened(0.19))
	for side: float in SIDES:
		for i in range(-11,12):
			var z := i*9.0
			_box(Vector3(side*13.6,11.09,z), Vector3(0.25,4.3,7.45), DARK)
			for n in range(-2,3):
				_box(Vector3(side*13.78,11.13+n*0.64,z), Vector3(0.19,0.22,7.4), RIM)
			_box(Vector3(side*13.9,11.1,z+4), Vector3(0.82,6.5,0.72), STEEL)
			_rod(Vector3(side*13.74,9.72,z+4), Vector3(side*16.66,14.67,z+4),0.34, RIM,4)
		for z in [-117,-110,110,117]:
			_rod(Vector3(side*8.1,6.2,z), Vector3(side*15.7,14.6,z),0.48, RIM,4)
		_box(Vector3(side*17.48,14.61,0), Vector3(1.5,0.29,247), RIM)
		_box(Vector3(side*17,15.59,0), Vector3(0.16,0.32,253), LIGHT)
		for z in range(-122,125,6):
			if side>0.0 and absf(z-c.z)<16.85: continue
			_box(Vector3(side*18.11,14.94,z),Vector3(0.1,0.77,0.13), STEEL)
			if side>0.0 and absf(z-c.z)<19.0: continue
			_box(Vector3(side*16.62,16.07,z),Vector3(0.38,0.16,0.38), Color("ffd589"))
		_box(Vector3(side*18.1,15.31,0),Vector3(0.1,0.11,246), LIGHT)
		for z in [-74,-61,63,76]:
			_boat(Vector3(side*15.94,11.34,z), 1.0)
			for offset: float in SIDES:
				var foot:=Vector3(side*15.94,9.23,z+offset*2.15)
				_box(foot-Vector3.RIGHT*side*1.35,Vector3(3.21,0.28,0.42),RIM)
				_rod(foot,foot-Vector3(side*3.01,1.53,0),0.17,STEEL,4)
		for z in [-115,-48,52,114]:
			_rod(Vector3(side*17.4,13.8,z),Vector3(side*21.4,20,z),0.13,LIGHT)
		for z in [-93,-44,42,91]:
			_box(Vector3(side*18.34,13.23,z),Vector3(4.4,1.86,9.4), _tint)
			_box(Vector3(side*18.64,14.25,z),Vector3(4.8,0.41,9.78), RIM)
	for z: float in Flight.WIRES:
		for side: float in SIDES:
			var seat := Vector3(side*Flight.PURCHASE_X,16.0,z)
			_box(seat+Vector3(side*0.49,0.014,0),Vector3(1.42,0.083,0.59),RIM)
			for offset: float in SIDES:
				_box(seat+Vector3(side*0.4,0.091,offset*0.172),Vector3(0.98,0.165,0.057),STEEL)
			for x: float in [0.0,0.61]:
				var axle := seat+Vector3(side*x,0.102,0)
				_rod(axle-Vector3.BACK*0.153,axle+Vector3.BACK*0.153,0.096,DARK,12)
				_rod(axle-Vector3.BACK*0.21,axle+Vector3.BACK*0.21,0.043,COPPER,8)
	for z in [-126.5,126.5]:
		for j in range(-7,8):
			_box(Vector3(j*2.1,15.32,z+signf(z)*0.55),Vector3(1.06,0.83,0.17),BONE)
	for side: float in SIDES:
		_box(Vector3(side*15.26,15.66,127.21),Vector3(1.81,0.42,0.27), Color("f0422d"))
	for omitted in range(-1,Flight.WIRES.size()):
		_begin("wires",Vector3.ZERO)
		for index in Flight.WIRES.size():
			if index != omitted:
				var p := Vector3(Flight.PURCHASE_X, Flight.WIRE_Y, Flight.WIRES[index])
				_rod(p*Vector3(-1,1,1),p,Flight.WIRE_RADIUS,Flight.WIRE_PAINT,8)
	# Starboard island, high bridge, angled stack and radar.
	_begin("bridge", c)
	_zone("bridge", c+Vector3(0,7.7,0), Vector3(7.2,15.4,31.0))
	_island(c)
	_begin("aa",Vector3(0,14.45,0))
	for side: float in SIDES:
		for z in [-93,-44,42,91]:
			for dz in [-2,2]:
				_aa_mount(Vector3(side*18.93,14.45,z+dz), 0.79, side)
	_begin("guns",Vector3(0,13.66,0))
	for side: float in SIDES:
		for z in [-111,110]:
			var p := Vector3(side*18.6,13.66,z)
			_drum(p+Vector3.DOWN*1.2, 2.85, 1.2, _tint)
			_secondary(p,1.0,side)
	_scar(Vector3(0,16.05,14),1.0)

# Offset courses of plate, joined along shared edges. A broad faceted pilot
# house and a round-fronted one have different window, sill and wing plans.
func _tower_ring(p: Vector3, w: float, d: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var shape := [Vector2(-0.56,-1),Vector2(0.56,-1),Vector2(0.88,-0.79),Vector2(1,-0.52),
		Vector2(1,0.68),Vector2(0.72,1),Vector2(-0.72,1),Vector2(-1,0.68),Vector2(-1,-0.52),Vector2(-0.88,-0.79)]
	if not _ally:
		shape = [Vector2(-0.21,-1),Vector2(0.21,-1),Vector2(0.65,-0.87),Vector2(0.92,-0.62),
			Vector2(1,-0.31),Vector2(1,0.47),Vector2(0.83,0.84),Vector2(0.52,1),
			Vector2(-0.52,1),Vector2(-0.83,0.84),Vector2(-1,0.47),Vector2(-1,-0.31),Vector2(-0.92,-0.62),Vector2(-0.65,-0.87)]
	for uv: Vector2 in shape:
		pts.append(p + Vector3(uv.x*w*0.5,0,uv.y*d*0.5))
	return pts

func _tower_skin(a: PackedVector3Array, b: PackedVector3Array, paint: Color) -> void:
	for i in a.size():
		var j := (i+1)%a.size()
		_face(a[i],b[i],b[j],a[j],paint)

func _tower_cap(loop: PackedVector3Array, paint: Color, upper: bool) -> void:
	for i in range(1,loop.size()-1):
		if upper: _tri(loop[0],loop[i+1],loop[i],paint)
		else: _tri(loop[0],loop[i],loop[i+1],paint)

func _tower_body(p: Vector3, w: float, d: float, h: float, paint: Color, taper := 1.0, rake := 0.0) -> void:
	var a:=_tower_ring(p,w,d)
	var b:=_tower_ring(p+Vector3(0,h,rake),w*taper,d*taper)
	_tower_skin(a,b,paint)
	_tower_cap(a,paint.darkened(0.35),false)
	_tower_cap(b,paint.lightened(0.05),true)

# The wing deck carries an armour lip even when the stanchions and lower
# handrail drop out. Brackets run from the outer soffit back to the bulkhead.
func _tower_walk(p: Vector3, w: float, d: float, s: float, wall: float, braces := true,
		gate:=Vector3(-1,0,0)) -> void:
	_tower_body(p-Vector3.UP*0.27*s,w,d,0.29*s,RIM,1.015)
	var edge:=_tower_ring(p,w*0.997,d*0.997)
	var top:=_tower_ring(p+Vector3.UP*wall*s,w,d)
	var lip:=_tower_ring(p+Vector3.UP*wall*s,w-0.18*s,d-0.18*s)
	var base:=_tower_ring(p,w-0.2*s,d-0.2*s)
	# Cut the skirt, cap and both handrails at the same two stations.
	# Gate.x selects the facet, y and z are fractions along that facet.
	for i in edge.size():
		var j:=(i+1)%edge.size()
		var segments:=[Vector2(0,gate.y),Vector2(gate.z,1)] if i==int(gate.x) else [Vector2(0,1)]
		for span:Vector2 in segments:
			var a:=edge[i].lerp(edge[j],span.x)
			var b:=edge[i].lerp(edge[j],span.y)
			var c:=top[i].lerp(top[j],span.x)
			var e:=top[i].lerp(top[j],span.y)
			var f:=lip[i].lerp(lip[j],span.x)
			var g:=lip[i].lerp(lip[j],span.y)
			var h:=base[i].lerp(base[j],span.x)
			var k:=base[i].lerp(base[j],span.y)
			_face(a,c,e,b,_tint.lightened(0.07))
			_face(c,f,g,e,STEEL)
			_face(f,h,k,g,DARK)
			if span.x>0: _face(a,h,f,c,RIM)
			if span.y<1: _face(b,e,g,k,RIM)
			_detail=true
			var n:=maxi(1,ceili(a.distance_to(b)/(2.15*s)))
			for m in range(n+int(span.y<1)):
				var foot:=a.lerp(b,float(m)/n)
				_rod(foot+Vector3.UP*(wall-0.09)*s,foot+Vector3.UP*0.99*s,0.046*s,STEEL,4)
			_rod(a+Vector3.UP*0.99*s,b+Vector3.UP*0.99*s,0.047*s,LIGHT,4)
			if wall<0.44:
				_rod(a+Vector3.UP*0.59*s,b+Vector3.UP*0.59*s,0.033*s,DARK,4)
			if braces and i%2==0 and span.x==0:
				_rod(p.lerp(a,0.55)-Vector3.UP*1.48*s,a.lerp(b,0.08)-Vector3.UP*0.12*s,0.125*s,_tint,4,0.082*s)
			_detail=false

# Continuously glazed strip on canted facets. Glazing is an actual section
# of the wall, so a moving camera never sees coplanar window decals.
func _tower_house(p: Vector3, w: float, d: float, s: float) -> void:
	var sill:=p+Vector3.UP*1.09*s
	var brow:=p+Vector3.UP*2.15*s
	var a:=_tower_ring(p-Vector3.UP*0.11*s,w,d)
	var b:=_tower_ring(sill,w*0.963,d*0.963)
	var c:=_tower_ring(brow,w,d)
	_tower_skin(a,b,STEEL)
	# Keep the distant glazing as a single belt. The carrier bridge
	# uses a deeper frame with canted, individually shaded panes.
	var island:=_style=="carrier"
	if island:
		var brow_base:=_tower_ring(brow-Vector3.UP*0.17*s,w+0.07*s,d+0.07*s)
		_tower_skin(brow_base,_tower_ring(brow,w+0.42*s,d+0.42*s),DARK)
		var lower:=_tower_ring(sill-Vector3.UP*0.19*s,w*0.972,d*0.972)
		_tower_skin(lower,_tower_ring(sill,w*0.982,d*0.982),_tint.darkened(0.13))
	else:
		_tower_skin(b,c,GLASS)
	_tower_body(brow-Vector3.UP*0.025*s,w+0.29*s,d+0.29*s,0.21*s,LIGHT,1.026)
	_tower_body(brow+Vector3.UP*0.16*s,w+0.52*s,d+0.52*s,0.185*s,_tint,0.98)
	_detail=true
	for i in b.size():
		var j:=(i+1)%b.size()
		var panes:=maxi(1,roundi(c[i].distance_to(c[j])/(0.92*s)))
		_rod(b[i],b[j],0.083*s,RIM,4)
		for n in panes:
			var u:=float(n)/panes
			var foot:=b[i].lerp(b[j],u)
			var head:=c[i].lerp(c[j],u)
			if island:
				var upper:=c[i].lerp(c[j],float(n+1)/panes)
				var lower:=b[i].lerp(b[j],float(n+1)/panes)
				var pane:=Color("214550") if _ally else Color("263f44")
				if (n+2*i)%5==2: pane=pane.lightened(0.076)
				var v:=_vertices.size()
				_detail=false
				_face(foot,head,upper,lower,pane)
				_colors[v]=pane.darkened(0.43)
				_colors[v+3]=pane.darkened(0.48)
				_detail=true
				var outside:=Vector3.UP.cross(upper-head).normalized()
				_rod(foot+outside*0.038,head+outside*0.038,0.122*s if n==0 else 0.066*s,LIGHT,4)
				if n%3==1:
					var centre:=foot.lerp(lower,0.5)+outside*0.03
					_rod(centre,centre.lerp(head+outside*0.041,0.69),0.022,DARK,4)
			else:
				_rod(foot,head,0.11*s if n==0 else 0.073*s,LIGHT,4)
	_detail=false

func _tower_ladder(a: Vector3, b: Vector3, side: Vector3, s: float) -> void:
	_detail=true
	var half:=side*0.32*s
	var back:=side.cross(b-a).normalized()*0.39*s
	for sign_: float in SIDES:
		_rod(a+half*sign_,b+half*sign_,0.053*s,LIGHT,4)
		for f: float in [0.09,0.87]:
			var lug:=a.lerp(b,f)+half*sign_
			_rod(lug,lug+back,0.05*s,RIM,4)
	var steps:=maxi(2,roundi(a.distance_to(b)/(0.383*s)))
	for i in steps:
		var p:=a.lerp(b,(i+0.49)/steps)
		_rod(p-half,p+half,0.036*s,STEEL,4)
	_detail=false

# A trained optical director with its geared base, hinged end hoods and
# blue-black glass ports. It also seats on the after control position.
func _rangefinder(p: Vector3, s: float) -> void:
	_drum(p-Vector3.UP*0.15*s,1.81*s,0.73*s,DARK,14,1.68*s)
	_drum(p+Vector3.UP*0.54*s,1.76*s,0.24*s,LIGHT,14)
	_drum(p+Vector3.UP*0.75*s,1.58*s,1.35*s,_tint,14,1.32*s)
	_tower_body(p+Vector3.UP*1.94*s,3.98*s,3.25*s,1.65*s,STEEL,0.77)
	var axis:=p+Vector3.UP*2.73*s
	for side: float in SIDES:
		var unit:=Vector3.RIGHT*side*s
		var pod:=axis+unit*4.68
		_rod(axis+unit*1.05,axis+unit*4.6,0.54*s,LIGHT,10,0.43*s)
		_tower_body(pod+Vector3(0,-0.73,-0.28)*s,1.38*s,1.93*s,1.48*s,RIM,0.91)
		_detail=true
		_rod(axis+unit*3.47,axis+unit*3.72,0.55*s,_tint,10)
		var port:=pod+Vector3.FORWARD*s
		_rod(port,port+Vector3.FORWARD*0.43*s,0.47*s,BLACK,10)
		_rod(port+Vector3.FORWARD*0.40*s,port+Vector3.FORWARD*0.49*s,0.337*s,Color("285061"),10)
		_rod(axis+unit*1.03-Vector3.UP*1.14*s,axis+unit*3.02,0.106*s,DARK,5)
		_detail=false
	_box(axis+Vector3(0,-0.14,-1.47)*s,Vector3(1.59,0.41,0.28)*s,GLASS)
	_drum(p+Vector3.UP*3.54*s,0.79*s,0.23*s,RIM,12)

func _tower_lamp(p: Vector3, s: float, side: float) -> void:
	_drum(p,0.42*s,0.78*s,DARK,8,0.29*s)
	var head:=p+Vector3.UP*1.19*s
	var dir:=Vector3(side*0.73,0.14,-0.81).normalized()*s
	_rod(head-dir*0.52,head+dir*0.47,0.48*s,STEEL,10)
	_rod(head+dir*0.44,head+dir*0.58,0.43*s,BLACK,10)
	_rod(head+dir*0.55,head+dir*0.63,0.37*s,Color("aec3be"),10)
	_detail=true
	for sign_: float in SIDES:
		var hinge:=head+Vector3.UP.cross(dir)*sign_*0.47
		_rod(p+Vector3.UP*0.52*s,hinge,0.084*s,RIM,4)
	_detail=false

# Three converging columns carry the masthead. The yards, stays and signal
# halyards belong to the bridge. Only the aerial rotates about the spindle.
func _mast(p: Vector3, s: float) -> void:
	var head:=p+Vector3(0,10.36,0.65)*s
	var front:=p+Vector3(0,-0.36,-1.05)*s
	var spread:=1.52 if _ally else 1.94
	_rod(front,head,0.39*s,RIM,8,0.187*s)
	for side: float in SIDES:
		var foot:=p+Vector3(side*spread,-0.36,0.84)*s
		_rod(foot,head,0.24*s,STEEL,6,0.127*s)
		_detail=true
		for i in 6:
			var a:=i/6.5
			var b:=(i+1)/6.5
			_rod(foot.lerp(head,a),front.lerp(head,b),0.065*s,RIM,4)
			_rod(front.lerp(head,a),foot.lerp(head,b),0.057*s,STEEL,4)
			_rod(front.lerp(head,b),foot.lerp(head,b),0.062*s,LIGHT,4)
		_detail=false
	for i in 2:
		var yard:=p+Vector3(0,4.3+i*3.23,0.2+i*0.24)*s
		var reach:=(5.18-1.27*i) if _ally else (5.7-1.87*i)
		_drum(yard-Vector3.UP*0.17*s,(1.39-i*0.47)*s,0.33*s,DARK,10)
		for side: float in SIDES:
			var tip:=yard+Vector3(side*reach,0.36 if _ally else -0.07,0)*s
			_rod(yard,tip,0.16*s,LIGHT,5,0.085*s)
			_rod(tip,head,0.044*s,DARK,4)
			_rod(tip,front.lerp(head,0.23+i*0.32),0.063*s,RIM,4)
			_detail=true
			var anchor:=p+Vector3(side*spread,0,0.84)*s
			for r: float in [0.65,0.86,1.0]:
				_rod(anchor,yard.lerp(tip,r),0.027*s,BLACK,4)
			_drum(tip,0.104*s,0.25*s,RED if side<0 else Color("75aaa3"),6)
			_detail=false
	_drum(head-Vector3.UP*0.09*s,0.87*s,0.32*s,STEEL,10)
	_drum(head+Vector3.UP*0.19*s,0.31*s,1.61*s,DARK,8)
	var rotor:=head+Vector3.UP*1.78*s
	_begin("radar",rotor)
	# Curved broadside search array, or rectangular paired dipole banks.
	var hw:=2.46 if _ally else 2.91
	var hh:=1.14 if _ally else 0.87
	var count:=12 if _ally else 8
	var rib:=Vector3.ZERO
	for i in count+1:
		var u:=i*2.0/count-1.0
		var point:=rotor+Vector3(hw*u,0,-0.63*u*u if _ally else 0.0)*s
		_rod(point-Vector3.UP*hh*s,point+Vector3.UP*hh*s,0.058*s,DARK,4)
		if i>0:
			for j in range(-2,3):
				_detail=absi(j)==1
				var offset:=Vector3.UP*hh*s*j*0.5
				_rod(rib+offset,point+offset,0.041*s if _detail else 0.065*s,STEEL,4)
			_detail=false
		if not _ally and i%2==0:
			for y: float in SIDES:
				var root:=point+Vector3.UP*y*0.55*s
				_rod(root,root+Vector3.FORWARD*0.71*s,0.052*s,DARK,4)
		rib=point
	for side: float in SIDES:
		var r:=rotor+Vector3(side*hw,0,-0.63 if _ally else 0.0)*s
		_rod(rotor-Vector3.UP*1.36*s,r,0.079*s,RIM,4)
		if _ally:
			_rod(r,rotor+Vector3.FORWARD*1.44*s,0.051*s,BLACK,4)

# Oval exhaust casings use rings normal to the bent centreline. The dark
# bore continues below the rolled lip; its cross-grate is inside the rim.
func _tower_oval(p: Vector3, u: Vector3, v: Vector3) -> PackedVector3Array:
	var ring:=PackedVector3Array()
	for i in 20:
		var angle:=TAU*i/20.0
		ring.append(p+u*cos(angle)+v*sin(angle))
	return ring

func _tower_uptake(p: Vector3, u: Vector3, v: Vector3, axis: Vector3, r: float, base: PackedVector3Array) -> void:
	var mouth:=_tower_oval(p,u,v)
	var lip:=_tower_oval(p,u*0.87,v*0.87)
	var inner:=_tower_oval(p-axis*0.39*r,u*0.835,v*0.835)
	_tower_skin(base,mouth,BLACK)
	_tower_skin(mouth,lip,RIM)
	_tower_skin(lip,inner,Color("28292a"))
	_tower_cap(inner,Color("0c1317"),true)
	_detail=true
	var inset:=p-axis*0.082*r
	for i in range(-3,4):
		var line:=inset+u*(0.2*i)
		var bar:=v*sqrt(0.82-0.04*i*i)
		_rod(line-bar,line+bar,r*0.022,DARK,4)
	_rod(inset-u*0.90,inset+u*0.90,r*0.028,DARK,4)
	_detail=false

func _stack(p: Vector3, r: float, h: float) -> void:
	var rake:=0.115 if _ally else 0.195
	var a:=p-Vector3.UP*h*0.045
	var u:=Vector3.RIGHT*r*(0.84 if _ally else 0.78)
	var v:=Vector3.BACK*r*(1.09 if _ally else 1.17)
	var b:=p+Vector3(0,h,h*rake)
	var root:=_tower_oval(a,u,v)
	var shoulder:=_tower_oval(a.lerp(b,0.81),u*0.91,v*0.91)
	_tower_skin(root,shoulder,_tint.lightened(0.08))
	_tower_uptake(b,u*0.94,v*0.94,Vector3.UP,r,shoulder)
	for f: float in [0.18,0.53,0.78]:
		var radius:=1.057-0.107*f
		var seat:=a.lerp(b,f)
		var edge:=_tower_oval(seat,u*radius,v*radius)
		var rim:=_tower_oval(seat+Vector3.UP*0.064*r,u*radius,v*radius)
		_tower_skin(edge,rim,STEEL)
		_tower_skin(rim,_tower_oval(seat+Vector3.UP*0.064*r,u*(radius-0.08),v*(radius-0.08)),RIM)
	for side: float in SIDES:
		var foot:=a+u*side
		var crown:=a.lerp(b,0.88)+u*0.93*side
		_rod(foot,crown,r*0.096,RIM,8)
		_detail=true
		for f: float in [0.25,0.52,0.76,0.95]:
			var point:=foot.lerp(crown,f)
			_rod(point,point+Vector3.UP*r*0.054,r*0.118,LIGHT,8)
		_detail=false
	_tower_ladder(p-v*1.035,a.lerp(b,0.795)-v*0.96,Vector3.RIGHT,h/14.0)

# Low outboard uptakes clear the apron and turn downward past the catwalk.
func _island_bend(p: Vector3, r: float) -> void:
	var v:=Vector3.BACK*1.48*r
	var path:=[Vector3.ZERO,Vector3(1.7,0.84,0),Vector3(3.51,0.75,0.16),Vector3(5.03,0.04,0.37),Vector3(5.88,-0.83,0.52)]
	var angles:=[0.89,1.29,1.86,2.25,2.58]
	var loop:=_tower_oval(p,Vector3(cos(angles[0]),-sin(angles[0]),0)*r,v)
	for i in range(1,5):
		var axis:=Vector3(sin(angles[i]),cos(angles[i]),0)
		var u:=Vector3(axis.y,-axis.x,0)*r
		var q:Vector3=p+path[i]
		if i==4:
			_tower_uptake(q,u*0.90,v*0.90,axis,r,loop)
		else:
			var next:=_tower_oval(q,u,v)
			_tower_skin(loop,next,_tint if i<3 else RIM)
			_detail=true
			_tower_skin(_tower_oval(q-axis*0.08,u*1.06,v*1.06),_tower_oval(q+axis*0.08,u*1.06,v*1.06),STEEL)
			_detail=false
			loop=next

# Starboard island extends well past the flight deck (x=17). Carry its
# weight back to the hangar frames. Keep the apron, knees and uptake trunk
# in the static hull even when the bridge is crushed or its LOD changes.
func _island_seat(c: Vector3) -> void:
	var skirt:=PackedVector3Array()
	var table:=PackedVector3Array()
	var rim:=PackedVector3Array()
	for offset:Vector2 in [Vector2(0,-17.35),Vector2(2.84,-17.35),Vector2(4.32,-15.45),
			Vector2(4.32,15.45),Vector2(2.84,17.35),Vector2(0,17.35)]:
		skirt.append(c+Vector3(offset.x*0.88,-1.92,offset.y*0.966))
		table.append(c+Vector3(offset.x,-0.32,offset.y))
		rim.append(c+Vector3(offset.x,-0.035,offset.y))
	_tower_skin(skirt,table,_tint.darkened(0.11))
	_tower_skin(table,rim,STEEL)
	_tower_cap(skirt,DARK,false)
	_tower_cap(rim,RIM,true)
	# Framed webs intersect the longitudinal beam and the hangar wall.
	_box(c+Vector3(3.43,-1.91,0),Vector3(0.74,0.32,27.56),RIM)
	for z:float in [-21.8,-17.5,-13,-8.5,-4,0.5,5.0]:
		var heel:=Vector3(13.45,8.48,z)
		var toe:=Vector3(19.34,14.23,z)
		var root:=Vector3(13.45,14.23,z)
		var edge:=Vector3.BACK*0.135
		_tower_skin(PackedVector3Array([heel+edge,toe+edge,root+edge]),
				PackedVector3Array([heel-edge,toe-edge,root-edge]),_tint)
		_tri(heel+edge,toe+edge,root+edge,RIM)
		_tri(heel-edge,root-edge,toe-edge,RIM)
		_rod(heel,toe,0.25,STEEL,4)
	# Raised steel coaming wraps both sides of the bulkhead. Its outer
	# shoulder also seats the tilted outboard wall after bridge damage.
	_tower_body(c-Vector3.UP*0.18,7.86,32.62,0.46,DARK,0.978)
	_tower_body(c+Vector3.UP*0.23,7.64,32.28,0.27,_tint.darkened(0.13),0.977)
	_tower_body(c+Vector3.UP*0.47,7.55,32.01,0.086,RIM)
	if _ally:
		_tower_body(c+Vector3(0,0.38,3.3),4.65,7.1,3.89,DARK,0.976)
		_tower_body(c+Vector3(0,4.15,3.3),4.51,6.52,1.15,RIM,1.246)
	else:
		_tower_body(c+Vector3(0.18,0.38,3.35),4.58,10.48,0.65,DARK,0.953)
	_detail=true
	for i in range(-7,8):
		var offset:=i*1.83
		_box(c+Vector3(4.28,-0.52,offset),Vector3(0.1,0.19,0.73),BLACK)
		for side:float in SIDES:
			_drum(c+Vector3(3.59*side,0.53,offset*0.38),0.084,0.094,STEEL,6)
	_detail=false

# Recessed weather doors, scuttles and the machinery ventilation bank on the
# long flat faces. The outboard side is as visible to a low pass as the deck.
func _island_fittings(p: Vector3, width: float, length: float) -> void:
	_detail=true
	for side: float in SIDES:
		var x:=Vector3.RIGHT*side
		var wall:=p+x*width*0.5
		var aft:=Vector3.BACK*side
		# Two short rubbing strips leave the US ladder and its feet clear.
		var strips:=[Vector2(-7.62,-3.09),Vector2(-1.96,5.42)] if _ally else [Vector2(-2.95,3.45)]
		for ends:Vector2 in strips:
			var mid:=wall+Vector3.BACK*(ends.x+ends.y)*0.5
			_box(mid+Vector3.UP*0.634,Vector3(0.074,0.17,ends.y-ends.x),_tint.darkened(0.22))
			_box(mid+Vector3.UP*4.06,Vector3(0.09,0.083,ends.y-ends.x),RIM)
		# Bevelled scuttles. The pane sits behind the rolled lip. Deflect
		# rain off the pane with a short sloped brow above each port.
		for i in 7:
			var z:=(-6.66+1.52*i+(1.0 if i>=3 else 0.0)) if _ally else (-2.62+0.955*i)
			var port:=wall+Vector3(0,3.54,z)
			var a:=Vector3.UP
			for j in range(1,13):
				var t:=TAU*j/12.0
				var b:=Vector3.UP*cos(t)+aft*sin(t)
				var lip:=port+x*0.112
				var glass:=port+x*0.056
				_face(port-x*0.025+a*0.263,port-x*0.025+b*0.263,lip+b*0.227,lip+a*0.227,RIM)
				_face(lip+a*0.227,lip+b*0.227,lip+b*0.18,lip+a*0.18,STEEL)
				_face(lip+a*0.18,lip+b*0.18,glass+b*0.18,glass+a*0.18,BLACK)
				_tri(glass,glass+a*0.18,glass+b*0.18,GLASS)
				a=b
			_box(port+x*0.087+Vector3.UP*0.295,Vector3(0.215,0.052,0.54),STEEL,Basis(Vector3.BACK,-side*0.17))
		# Chamfered weather door, two hinge straps and a three-spoke handwheel.
		var door:=wall+Vector3(0,1.77,-length*(0.187 if _ally else 0.079))
		var frame:=door+x*0.136
		var leaf:=door+x*0.081
		var outline:=[Vector2(-0.393,1.16),Vector2(0.393,1.16),Vector2(0.54,1.0),Vector2(0.54,-1.0),
			Vector2(0.393,-1.16),Vector2(-0.393,-1.16),Vector2(-0.54,-1.0),Vector2(-0.54,1.0)]
		for j in outline.size():
			var u:Vector2=outline[j]
			var v:Vector2=outline[(j+1)%outline.size()]
			var a:=aft*u.x+Vector3.UP*u.y
			var b:=aft*v.x+Vector3.UP*v.y
			var c:=b*Vector3(1,0.927,0.837)
			var d:=a*Vector3(1,0.927,0.837)
			_face(door-x*0.03+a,door-x*0.03+b,frame+b,frame+a,DARK)
			_face(frame+a,frame+b,frame+c,frame+d,RIM)
			_face(frame+d,frame+c,leaf+c,leaf+d,BLACK)
			_tri(leaf,leaf+d,leaf+c,_tint.lightened(0.17))
		_box(door+x*0.095+Vector3.UP*1.225,Vector3(0.25,0.075,1.25),STEEL)
		_box(door+x*0.118-Vector3.UP*1.17,Vector3(0.34,0.104,1.19),RIM)
		for y:float in [-0.71,0.71]:
			var hinge:=door+Vector3.UP*y
			_box(hinge+x*0.14-aft*0.382,Vector3(0.097,0.098,0.365),DARK)
			_box(hinge+x*0.137-aft*0.52,Vector3(0.112,0.24,0.088),STEEL)
			_box(hinge+x*0.141+aft*0.452,Vector3(0.076,0.074,0.24),RIM)
		var hub:=door+x*0.228
		_rod(leaf,hub+x*0.034,0.076,RIM,8,0.056)
		var prev:=hub+Vector3.UP*0.218
		for j in range(1,13):
			var t:=TAU*j/12.0
			var pt:=hub+(Vector3.UP*cos(t)+aft*sin(t))*0.218
			_rod(prev,pt,0.026,LIGHT,4)
			if j%4==0: _rod(hub,pt,0.024,STEEL,4)
			prev=pt
		# Twin-bay louvres. Each blade slopes out at its lower edge.
		var vent:=wall+Vector3(0,1.71,2.37 if _ally else 1.71)
		var span:=3.28 if _ally else 2.76
		_box(vent+x*0.019,Vector3(0.12,1.67,span),DARK)
		_box(vent+x*0.075,Vector3(0.08,1.50,span-0.15),BLACK)
		for sign_:float in SIDES:
			_box(vent+x*0.104+Vector3.BACK*sign_*(span*0.5-0.044),Vector3(0.21,1.65,0.089),RIM)
			_box(vent+x*0.116+Vector3.UP*sign_*0.79,Vector3(0.236,0.087,span+0.03),STEEL)
		for j in 7:
			_box(vent+Vector3(0.16*side,0.202*(j-3),0),Vector3(0.18,0.056,span-0.146),
				_tint.lightened(0.09),Basis(Vector3.BACK,-side*0.45))
		_box(vent+x*0.176,Vector3(0.201,1.52,0.09),RIM)
		# Two parallel runs turn back into the bulkhead below the ports.
		var pipes:=wall+Vector3.BACK*(-0.19 if _ally else -0.31)
		for sign_:float in SIDES:
			var line:=pipes+x*0.14+Vector3.BACK*sign_*0.111
			var bend:=line+Vector3.UP*(2.87+sign_*0.083)
			_rod(line+Vector3.UP*0.532,bend,0.068,STEEL,6)
			_rod(bend,bend-x*0.18+Vector3.UP*0.128,0.069,RIM,6)
			for y:float in [0.74,2.46]:
				_drum(line+Vector3.UP*y,0.088,0.086,LIGHT,6)
		for y:float in [1.01,2.22]:
			_box(pipes+x*0.108+Vector3.UP*y,Vector3(0.248,0.077,0.446),RIM)
		if _ally:
			for z:float in [-7.37,4.96]:
				var down:=wall+x*0.119+Vector3.BACK*z
				_rod(down+Vector3.UP*0.532,down+Vector3.UP*5.25,0.093,RIM,7)
				for y:float in [1.04,2.92,4.76]:
					_box(down+Vector3.UP*y-x*0.012,Vector3(0.252,0.106,0.275),STEEL)
	_detail=false

# Flanged gallery knees fitted between lights, not through the windows
# of the deck beneath them. Offsets are measured from the island centre.
func _gallery_supports(c:Vector3) -> void:
	var y:=5.22 if _ally else 4.35
	var frames: Array = [[-12.4,2.77,3.54],[-9.2,3.15,3.97],[-7.01,3.31,4.14],
		[-4.49,3.31,4.14],[-0.37,3.31,4.14],[2.72,3.31,4.14],[5.87,3.31,4.14],
		[8.9,3.31,4.14],[11.3,3.14,3.93],[13.69,2.65,3.31]] if _ally else [
		[-12.6,2.26,3.51],[-10,2.84,4.17],[-8.75,2.91,4.29],[-7.31,2.97,4.34],
		[-5.40,2.97,4.34],[-3.49,2.97,4.34],[-0.15,2.89,3.71],[0.92,2.73,3.17]]
	_detail=true
	for side:float in SIDES:
		for frame in frames:
			var root:=c+Vector3(side*(frame[1]-0.17),y,frame[0])
			var toe:=c+Vector3(side*frame[2],y,frame[0])
			var heel:=root-Vector3.UP*(1.12 if _ally else 0.81)
			var flange:=Vector3.BACK*0.058
			_face(toe+flange,toe-flange,heel-flange,heel+flange,RIM)
			for sign_:float in SIDES:
				var dz:=flange*sign_
				if side*sign_>0: _tri(root+dz,heel+dz,toe+dz,_tint)
				else: _tri(root+dz,toe+dz,heel+dz,_tint)
			_box(toe.lerp(root,0.5),Vector3(absf(root.x-toe.x)+0.04,0.14,0.24),STEEL)
			_rod(heel,toe,0.09,STEEL,4)
	_detail=false

# Grab line and four canvas bands around a cork ring on two short lugs.
func _life_ring(p:Vector3, out:Vector3) -> void:
	var right:=Vector3.UP.cross(out)
	var hub:=p+out*0.184
	for f:float in SIDES:
		var lug:=p+right*f*0.272+Vector3.UP*0.276
		_rod(lug-out*0.11,lug+out*0.223,0.049,DARK,5)
	var last:=Vector3.UP
	var rope:=hub+last*0.415
	for i in range(1,21):
		var angle:=TAU*i/20.0
		var axis:=Vector3.UP*cos(angle)+right*sin(angle)
		var paint:=BONE if i%5==1 else Color("c85529")
		_rod(hub+last*0.371,hub+axis*0.371,0.111,paint,7)
		var point:=hub+axis*(0.422 if i%5==0 else 0.531)
		_rod(rope,point,0.021,BONE,4)
		rope=point
		last=axis

func _island_trim(c:Vector3) -> void:
	_detail=true
	var p:=c if _ally else c+Vector3.FORWARD*5.17
	var width:=6.63 if _ally else 5.95
	var length:=30.5 if _ally else 19.65
	var belt:=_tower_ring(p+Vector3.UP*1.04,width+0.094,length+0.112)
	var top:=_tower_ring(p+Vector3.UP*2.83,width+0.094,length+0.112)
	var frames:=_tower_ring(p+Vector3.UP*4.07,width+0.094,length+0.112)
	for i in belt.size():
		var j:=(i+1)%belt.size()
		if i!=3 and i!=belt.size()-3:
			_rod(belt[i],belt[j],0.074,RIM,4)
			_rod(frames[i],frames[j],0.095,STEEL,4)
			var n:=maxi(1,roundi(top[i].distance_to(top[j])/1.54))
			for k in n:
				var station:=float(k)/n
				var a:=belt[i].lerp(belt[j],station)
				var b:=frames[i].lerp(frames[j],station)
				if _ally and absf(a.x-c.x)<0.91 and a.z>c.z:continue
				_rod(a,b,0.049,STEEL,4)
				for h:float in [0.07,0.92]:
					_rod(a.lerp(b,h-0.017),a.lerp(b,h+0.017),0.073,RIM,5)
	for side:float in SIDES:
		var x:=Vector3.RIGHT*side
		var wall:=p+x*width*0.5
		if _ally:
			_life_ring(wall+Vector3(0,2.52,6.53),x)
			_life_ring(c+Vector3(1.48*side,2.04,15.25),Vector3.BACK)
		else:
			_life_ring(wall+Vector3(-side*0.07,2.27,5.34),x)
		var equipment:=p+Vector3(0,2.25,-length*0.5)
		var at:=equipment+x*(0.88 if _ally else 0.44)
		_box(at,Vector3(0.65,1.56,0.28),RIM)
		_box(at+Vector3.FORWARD*0.154,Vector3(0.54,1.39,0.128),_tint.lightened(0.14))
		_box(at+Vector3(0,0.23,-0.23),Vector3(0.35,0.17,0.054),DARK)
		_box(at+Vector3(0,-0.26,-0.23),Vector3(0.24,0.065,0.075),COPPER)
	_detail=false

# Companionways run alongside the deck, with separate treads, stringers,
# handrails and a landing. The edge of the landing bears on a gallery.
func _companionway(a:Vector3,b:Vector3,dock:float) -> void:
	var steps:=ceili((b.y-a.y)/0.28)
	var run:=absf(a.z-b.z)/steps
	var x:=Vector3.RIGHT
	var top:=b+Vector3.BACK*0.35*signf(b.z-a.z)
	_box(top+Vector3((dock-b.x-0.51)*0.5,-0.092,0),Vector3(dock-b.x+0.51,0.19,0.98),RIM)
	for side:float in SIDES:
		var low:=a+x*side*0.438
		var high:=b+x*side*0.438
		_rod(low,high,0.109,RIM,4)
		_detail=true
		var height:=Vector3.UP*0.91
		_rod(low+height,high+height,0.047,LIGHT,5)
		_rod(low+height*0.55,high+height*0.55,0.032,RIM,4)
		for j in 6:
			var q:=low.lerp(high,j*0.2)
			_rod(q,q+height,0.044,STEEL,4)
		_detail=false
	for i in steps:
		var step:=a.lerp(b,(i+0.5)/steps)
		_box(step,Vector3(0.82,0.089,run+0.077),STEEL)
		_detail=true
		_box(step+Vector3(0,0.036,-signf(b.z-a.z)*run*0.51),Vector3(0.82,0.039,0.071),BONE if i%5==0 else RIM)
		_detail=false
	_detail=true
	var corner:=top+Vector3(-0.438,0,signf(b.z-a.z)*0.42)
	_rod(corner,corner+Vector3.UP*0.91,0.05,STEEL,5)
	for h:float in [0.51,0.91]:
		var offset:=Vector3.UP*h
		_rod(corner+offset,b-x*0.438+offset,0.043,STEEL,4)
		_rod(corner+offset,corner+offset+x*(dock-corner.x+0.05),0.043,LIGHT,4)
	_detail=false

# Enclosed aviation stations have a raked windscreen and an outboard
# sun visor. Different stations have different outlines and sight lines.
func _air_control(p:Vector3,w:float,d:float,s:float) -> void:
	var lean:=Vector3(-0.23 if _ally else -0.08,0,0.19)*s
	var low:=_tower_ring(p-Vector3.UP*0.09,w*0.86,d*0.86)
	var sill:=_tower_ring(p+Vector3.UP*0.89*s,w*0.905,d*0.89)
	var lintel:=_tower_ring(p+lean+Vector3.UP*2.35*s,w,d)
	var roof:=p+lean+Vector3.UP*2.35*s
	_tower_skin(low,sill,_tint.lightened(0.10))
	_tower_cap(low,DARK,false)
	_tower_body(p+Vector3.UP*0.73*s,w*0.922,d*0.913,0.16*s,RIM)
	_tower_body(roof-Vector3.UP*0.045*s,w+0.41,d+0.48,0.195*s,DARK,1.04)
	_tower_body(roof+Vector3.UP*0.12*s,w+0.71,d+0.78,0.145*s,STEEL,0.985)
	for i in sill.size():
		var j:=(i+1)%sill.size()
		var panes:=maxi(1,roundi(lintel[i].distance_to(lintel[j])/(0.92*s)))
		for n in panes:
			var foot:=sill[i].lerp(sill[j],float(n)/panes)
			var head:=lintel[i].lerp(lintel[j],float(n)/panes)
			var upper:=lintel[i].lerp(lintel[j],float(n+1)/panes)
			var lower:=sill[i].lerp(sill[j],float(n+1)/panes)
			var pane:=Color("2d5664") if _ally else Color("385356")
			var v:=_vertices.size()
			_face(foot,head,upper,lower,pane)
			_colors[v]=pane.darkened(0.59)
			_colors[v+3]=pane.darkened(0.54)
			_detail=true
			var out:=Vector3.UP.cross(upper-head).normalized()
			_rod(foot,head,0.131*s if n==0 else 0.079*s,LIGHT,4)
			var lintel_bar:=head.lerp(foot,0.23)+out*0.025
			_rod(lintel_bar,upper.lerp(lower,0.23)+out*0.025,0.039*s,STEEL,4)
			if n%2==0:
				_rod(head.lerp(foot,0.31)+out*0.018,head+out*0.31,0.043*s,RIM,4)
			_detail=false

# Shielded open wings carrying the searchlights and their training rings.
func _lamp_wings(c:Vector3) -> void:
	for side:float in SIDES:
		var tub:=c+Vector3(side*(4.17 if _ally else 4.12),8.06 if _ally else 7.19,-6.18 if _ally else -6.48)
		_drum(tub-Vector3.UP*0.37,0.92,0.39,RIM,12,1.274)
		var prev:=tub+Vector3.FORWARD*1.25
		for i in range(1,9):
			var angle:=i*PI/8
			var point:=tub+Vector3(side*sin(angle),0,-cos(angle))*1.25
			var rim:=Vector3.UP*0.83
			_face(prev,point,point+rim,prev+rim,_tint)
			_face(prev+rim,point+rim,point,prev,STEEL)
			_detail=true
			_rod(prev+rim,point+rim,0.071,LIGHT,5)
			_rod(prev+rim,prev,0.045,RIM,4)
			_detail=false
			prev=point
		_tower_lamp(tub+Vector3.UP*0.017,1.04,side)
		_detail=true
		var outer:=tub+Vector3.RIGHT*side*1.22
		_box(outer+Vector3.UP*0.427,Vector3(0.14,0.42,0.54),DARK)
		_box(outer+Vector3(side*0.098,0.43,0),Vector3(0.108,0.247,0.398),RED if side<0 else Color("359678"))
		_detail=false

func _air_lookout(p:Vector3,side:float) -> void:
	_detail=true
	_drum(p,0.29,0.14,DARK,8)
	_drum(p,0.135,1.23,STEEL,7,0.081)
	var axis:=p+Vector3.UP*1.23
	_rod(axis-Vector3.RIGHT*0.29,axis+Vector3.RIGHT*0.29,0.103,RIM,6)
	var dir:=Vector3(0.37*side,0.01,0.91)
	for sign_:float in SIDES:
		var eye:=axis+Vector3.RIGHT*sign_*0.163
		_rod(eye-dir*0.28,eye+dir*0.38,0.073,RIM,7,0.143)
		_rod(eye+dir*0.34,eye+dir*0.43,0.145,BLACK,8)
		_rod(eye+dir*0.42,eye+dir*0.45,0.118,GLASS,8)
	_detail=false

func _operations_us(c:Vector3) -> void:
	# Two listening platforms offset from the uptakes. The lower one
	# carries the aft flying-control room, the upper one the open watch.
	var q:=c+Vector3(-0.59,7.58,11.89)
	_tower_body(c+Vector3(-0.27,5.37,11.87),5.29,5.84,2.24,_tint,0.907,-0.15)
	_tower_walk(q,8.52,7.59,1.0,0.27)
	_air_control(q+Vector3(0.04,0.02,-0.16),6.55,5.91,1.0)
	var roof:=q+Vector3(-0.19,2.65,0.03)
	_tower_walk(roof,6.12,5.53,0.89,0.41,false)
	_drum(roof,0.79,0.24,RIM,10)
	_drum(roof+Vector3.UP*0.17,0.4,1.61,STEEL,9,0.29)
	var light:=roof+Vector3.UP*1.78
	_rod(light-Vector3.BACK*0.44,light+Vector3.BACK*0.53,0.56,_tint,12,0.61)
	_rod(light+Vector3.BACK*0.49,light+Vector3.BACK*0.65,0.626,DARK,12)
	_rod(light+Vector3.BACK*0.61,light+Vector3.BACK*0.69,0.516,Color("d4cdae"),12)
	for side:float in SIDES:
		_air_lookout(roof+Vector3(side*1.68,0,1.46),side)
		var pole:=roof+Vector3(side*2.04,0,-1.15)
		_drum(pole,0.152,0.78,RIM,7)
		_rod(pole,pole+Vector3(side*0.28,4.14,0.36),0.066,STEEL,6,0.024)
		_detail=true
		for z:float in [10.33,12.42,13.43]:
			_rod(c+Vector3(side*1.48-0.4,5.64,z),c+Vector3(side*3.97-0.58,7.46,z),0.132,STEEL,5)
		_detail=false
	# A landing and two braced cantilevers outside the lower gallery.
	_companionway(c+Vector3(-4.76,0.57,6.59),c+Vector3(-4.76,5.48,11.08),c.x-3.68)
	for k in 2:
		var z:=6.56+k*4.85
		var height:=0.56+k*4.79
		_box(c+Vector3(-4.16,height-0.118,z),Vector3(2.19,0.19,0.94),RIM)
		_rod(c+Vector3(-3.24,0.0 if k==0 else 3.99,z),c+Vector3(-5.09,height-0.13,z),0.117,RIM,4)
	_tower_ladder(c+Vector3(-3.03,5.49,10.36),c+Vector3(-3.03,7.54,10.36),Vector3.FORWARD,0.77)
	_detail=true
	_box(q+Vector3(-2.39,0.583,3.70),Vector3(0.44,1.135,0.133),RIM)
	for i in 4:
		var lens:=q+Vector3(-2.39,0.27+i*0.226,3.76)
		_box(lens,Vector3(0.51,0.24,0.191),BLACK)
		_rod(lens,lens+Vector3.BACK*0.19,0.089,[RED,BONE,Color("639f85"),COPPER][i],8)
	_detail=false

func _operations_jp(c:Vector3) -> void:
	var rear:=c+Vector3(-0.22,0,11.38)
	_tower_body(rear-Vector3.UP*0.26,4.84,6.16,3.88,_tint,0.86,-0.07)
	var gallery:=rear+Vector3(-0.36,3.63,-0.06)
	_tower_walk(gallery,7.16,7.54,0.92,0.48,true,Vector3(10,0.02,0.98))
	_air_control(gallery+Vector3(0,0.02,-0.19),5.59,5.81,0.88)
	_tower_walk(gallery+Vector3(-0.07,2.36,0),5.88,5.69,0.81,0.35,false)
	_rangefinder(gallery+Vector3(-0.07,2.37,0.14),0.499)
	# Inboard passage over the exhaust trunks. Rise to the navigation
	# bridge through an inclined four-step section at its forward end.
	var way:=c+Vector3(-3.11,3.62,5.58)
	_box(way-Vector3.UP*0.12,Vector3(1.59,0.24,6.76),RIM)
	_box(way+Vector3(0.73,0.14,0),Vector3(0.17,0.42,6.84),_tint)
	var rail:=way+Vector3(-0.746,0,-3.36)
	_rod(rail+Vector3.BACK*5.89,rail+Vector3(0,1,5.89),0.055,STEEL,4)
	for n in 5:
		var post:=rail+Vector3.BACK*n*1.68
		var span:=0.85 if n==3 else 1.68
		if n<4: _box(post+Vector3(0,0.18,span*0.5),Vector3(0.142,0.43,span+0.01),_tint)
		_rod(post,post+Vector3.UP*1.0,0.055,STEEL,4)
		if n<4:
			for h:float in [0.59,1.0]:
				_rod(post+Vector3.UP*h,post+Vector3(0,h,span),0.041,LIGHT,4)
			_rod(post+Vector3.DOWN*0.17,post+Vector3(2.21,-2.16,0),0.12,STEEL,5)
	_companionway(c+Vector3(-3.03,3.6,2.42),c+Vector3(-3.03,4.62,1.04),c.x-2.27)
	_companionway(c+Vector3(-4.54,0.55,5.17),c+Vector3(-4.54,3.63,8.54),c.x-3.51)
	_box(c+Vector3(-3.86,0.41,5.15),Vector3(2.53,0.278,1.08),RIM)
	for z:float in [4.85,5.42]:
		_rod(c+Vector3(-3.12,-0.03,z),c+Vector3(-5.03,0.34,z),0.12,RIM,5)
	_rod(c+Vector3(-4.83,3.48,8.9),c+Vector3(-2.08,1.18,9.42),0.119,STEEL,5)
	_detail=true
	_life_ring(c+Vector3(-3.92,4.11,4.17),Vector3.LEFT)
	for i in 5:
		var pos:=rear+Vector3(0,1.09+i*0.28,2.981-i*0.046)
		_box(pos,Vector3(1.74,0.13,0.29),DARK if i%2 else STEEL)
	_detail=false
	for side:float in SIDES:
		var pole:=gallery+Vector3(side*2.64,0,-1.08)
		_drum(pole,0.14,0.69,RIM,7)
		_rod(pole,pole+Vector3(0.31*side,3.9,0.14),0.071,LIGHT,6,0.034)
		_air_lookout(gallery+Vector3(side*2.22,0,1.91),side)

# Hoist follows the outer halyard exactly. Wind opens the free edge aft,
# with the peak and the clew at different points of the same travelling fold.
func _island_bunting(top: Vector3, down: Vector3, side: float, s: float, code: String) -> void:
	var white:=Color("ebe6d3")
	var blue:=Color("254c77")
	var gold:=Color("e1ac3e")
	var vermilion:=Color("bb4439")
	var height:=0.94*s
	var phase:=top.y*1.72+side
	for corner:Vector3 in [top,top+down*height]:
		_rod(corner-down*0.047*s,corner+down*0.047*s,0.055*s,COPPER,4)
	var previous:=PackedVector3Array()
	for i in 13:
		var u:=float(i)/12.0
		var column:=PackedVector3Array()
		for j in 5:
			var v:=float(j)*0.25
			var wave:=TAU*1.31*u+phase+v*1.18
			var billow:=0.153*sin(wave)*smoothstep(0.0,0.52,u)
			var fly:=Vector3(side*(0.68*u+billow),u*(0.073*cos(wave)-0.125),1.11*u-billow*0.39)
			column.append(top+down*(height*v)+fly*s)
			if i==0 or j==0: continue
			# Boundaries follow the cloth grid, including the 4x4 checks.
			var ink:Color
			match code:
				"N": ink=blue if (floori((i-1)/3.0)+j)%2==1 else white
				"U": ink=vermilion if (i<=6)==(j<=2) else white
				"D": ink=gold if j==1 or j==4 else blue
				_: ink=white if i>=4 and i<=9 and j>=2 and j<=3 else blue
			# Reverse winding around the same diagonal on the far face.
			_face(previous[j-1],column[j-1],column[j],previous[j],ink)
			_face(previous[j-1],previous[j],column[j],column[j-1],ink)
		previous=column

func _island_signals(p: Vector3, s: float) -> void:
	_detail=true
	var spread:=1.52 if _ally else 1.94
	var high_side:=-1.0 if _ally else 1.0
	for side:float in SIDES:
		var anchor:=p+Vector3(side*spread,0,0.84)*s
		for level in 2:
			if level==0 and side==high_side: continue
			# Match _mast's outer sheave. The return falls just inboard.
			var reach:=(5.18-1.27*level) if _ally else (5.7-1.87*level)
			var tip:=p+Vector3(side*reach,4.3+3.23*level+(0.36 if _ally else -0.07),0.2+0.24*level)*s
			var down:=tip.direction_to(anchor)
			var block:=tip+down*0.109*s
			_rod(block-Vector3.BACK*0.073*s,block+Vector3.BACK*0.073*s,0.117*s,RIM,6)
			_rod(anchor,block-Vector3.RIGHT*side*0.107*s,0.021*s,COPPER,4)
			if level==0:
				_island_bunting(tip+down*1.51*s,down,side,s,"P" if _ally else "N")
			elif side==high_side:
				_island_bunting(tip+down*0.56*s,down,side,s,"N" if _ally else "D")
				_island_bunting(tip+down*1.87*s,down,side,s,"U")
			else:
				_island_bunting(tip+down*0.93*s,down,side,s,"D" if _ally else "P")

	# Rungs span the two aft tripod legs up to the existing upper platform.
	for i in 7:
		var y:=4.85+i*0.38
		var f:=(y+0.36)/10.72
		var mid:=p+Vector3(0,y,lerpf(0.84,0.65,f))*s
		var edge:=Vector3.RIGHT*spread*(1.0-f)*s
		_rod(mid-edge,mid+edge,0.043*s,STEEL,4)
	var platform:=p+Vector3(0,7.665,0.44)*s
	for i in 10:
		var a:=platform+Vector3.RIGHT.rotated(Vector3.UP,TAU*i/10.0)*0.867*s
		var b:=platform+Vector3.RIGHT.rotated(Vector3.UP,TAU*(i+1)/10.0)*0.867*s
		if i%2==0: _rod(a,a+Vector3.UP*0.86*s,0.042*s,STEEL,4)
		for h:float in [0.41,0.86]:
			var lift:=Vector3.UP*h*s
			_rod(a+lift,b+lift,0.037*s,LIGHT if h>0.6 else RIM,4)
	# Aft lookout binoculars on a geared pedestal, clear of the rotating array.
	var seat:=platform+Vector3.BACK*0.61*s
	var axle:=seat+Vector3.UP*1.165*s
	_drum(seat,0.176*s,1.18*s,_tint,6,0.106*s)
	_rod(axle-Vector3.RIGHT*0.212*s,axle+Vector3.RIGHT*0.212*s,0.083*s,RIM,6)
	for side:float in SIDES:
		var body:=axle+Vector3(side*0.169,0.076,0)*s
		var axis:=Vector3(0,-0.10,1).normalized()*s
		_rod(body-axis*0.167,body+axis*0.514,0.089*s,DARK,6,0.141*s)
		_rod(body+axis*0.501,body+axis*0.622,0.157*s,BLACK,6)
		_rod(body+axis*0.616,body+axis*0.64,0.113*s,Color("3a6173"),6)
	_detail=false

# Add to the active engine group. Keep the platform, principal pipes
# and the rolled edges of the two exhaust mouths in the distant mesh.
func _island_uptake(c:Vector3) -> void:
	_detail=false
	if _ally:
		# The girder ring follows the rake of the existing elliptical casing.
		var foot:=c+Vector3(0,5.28,3.30)
		var a:=foot-Vector3.UP*(10.87*0.045)
		var b:=foot+Vector3(0,10.87,10.87*0.115)
		var deck:=a.lerp(b,0.706)
		var ux:=Vector3.RIGHT*3.71
		var vz:=Vector3.BACK*4.06
		var edge:=_tower_oval(deck,ux,vz)
		var webs:=_tower_oval(deck-Vector3.UP*0.19,ux*0.983,vz*0.983)
		_tower_skin(webs,edge,_tint.darkened(0.17))
		_tower_skin(edge,_tower_oval(deck,ux*0.64,vz*0.77),RIM)
		_tower_skin(_tower_oval(deck-Vector3.UP*0.19,ux*0.64,vz*0.77),webs,DARK)
		# Rolled, smoke-blackened cap with a separate steel drip edge.
		var rim:=_tower_oval(b-Vector3.UP*0.11,Vector3.RIGHT*2.75,Vector3.BACK*3.52)
		var crown:=_tower_oval(b+Vector3.UP*0.025,Vector3.RIGHT*2.74,Vector3.BACK*3.51)
		_tower_skin(_tower_oval(b-Vector3.UP*0.19,Vector3.RIGHT*2.56,Vector3.BACK*3.31),rim,DARK)
		_tower_skin(rim,crown,RIM)
		_tower_skin(crown,_tower_oval(b+Vector3.UP*0.025,Vector3.RIGHT*2.45,Vector3.BACK*3.17),BLACK)
		_detail=true
		var rail:=_tower_oval(deck+Vector3.UP*0.95,ux*0.986,vz*0.986)
		for i in 20:
			var j:=(i+1)%20
			var radial:=edge[i]-deck
			var point:=deck+radial*0.986
			var next:=deck+(edge[j]-deck)*0.986
			if i%2==0:
				_rod(point-Vector3.UP*0.08,rail[i],0.046,STEEL,4)
				_rod(deck+radial*0.63-Vector3.UP*1.10,deck+radial*0.95-Vector3.UP*0.14,0.097,RIM,5)
			if i==4 or i==5: continue
			_rod(rail[i],rail[j],0.044,LIGHT,4)
			_rod(point.lerp(rail[i],0.52),next.lerp(rail[j],0.52),0.033,RIM,4)
			_face(edge[i],edge[i]+Vector3.UP*0.132,edge[j]+Vector3.UP*0.132,edge[j],STEEL)
		# An aft access ladder reaches the break in the rail.
		var top:=deck+Vector3.BACK*4.135
		_tower_ladder(c+Vector3(0,5.43,7.19),top,Vector3.LEFT,0.94)
		_detail=true
		for side:float in SIDES:
			var grip:=top+Vector3.RIGHT*(0.3008*side)
			_rod(grip,grip+Vector3(0,0.95,-0.139),0.048,STEEL,5)
			_rod(grip+Vector3(0,0.95,-0.139),rail[4 if side>0.0 else 6],0.044,LIGHT,4)
			# The standpipes rise in steps, with open ends and recessed bores.
			for spec:Vector4 in [Vector4(2.84,1.34,14.68,0.149),Vector4(3.02,2.04,16.91,0.205),
					Vector4(3.16,2.75,15.48,0.166)]:
				var start:=c+Vector3(spec.x*side,5.37,spec.y)
				var end:=start+Vector3(0,1,0.083)*(spec.z-5.37)
				var r:=spec.w
				_detail=false
				_rod(start,end-Vector3.UP*0.16,r,STEEL,8)
				_rod(end-Vector3.UP*0.18,end,r*1.04,DARK,8,r*1.16)
				_detail=true
				for h:float in [7.28,10.16,12.41]:
					var collar:=start+Vector3(0,1,0.083)*(h-5.37)
					_drum(collar-Vector3.UP*0.071,r*1.29,0.142,RIM,8)
				_drum(end+Vector3.UP*0.017,r*0.78,0.013,Color("11181c"),8)
				_drum(end-Vector3.UP*0.024,r*1.19,0.043,STEEL,8)
			# Common clamps return into the uptake. The diagonal knees meet
			# the lower flange beneath each rack.
			for h:float in [7.28,10.16,12.41,14.22]:
				var seat:=c+Vector3(3.013*side,h,2.04+0.083*(h-5.37))
				_box(seat,Vector3(0.176,0.098,1.82),DARK)
				_box(seat-Vector3.RIGHT*side*0.61,Vector3(1.46,0.113,0.215),RIM)
				_rod(seat-Vector3(1.32*side,0.78,0),seat,0.074,STEEL,5)
	else:
		# Paired downward exhausts. Each radial frame uses the same ellipse
		# and bend stations as _island_bend, including the narrowed mouth.
		for duct in 2:
			var r:=1.38 if duct==0 else 1.18
			var base:=c+Vector3(0.03,1.4,1.23 if duct==0 else 5.83)
			var path:=[Vector3(1.7,0.84,0),Vector3(3.51,0.75,0.16),Vector3(5.03,0.04,0.37),Vector3(5.88,-0.83,0.52)]
			var angles:=[1.29,1.86,2.25,2.58]
			var centers:=PackedVector3Array()
			var us:=PackedVector3Array()
			var vs:=PackedVector3Array()
			for i in 4:
				var theta:float=angles[i]
				var scale_:float=r*(0.90 if i==3 else 1.0)
				centers.append(base+path[i])
				us.append(Vector3(cos(theta),-sin(theta),0)*scale_)
				vs.append(Vector3.BACK*1.48*scale_)
			var exit_axis:=Vector3(sin(2.58),cos(2.58),0)
			var mouth:=centers[3]
			var u:=us[3]
			var v:=vs[3]
			_detail=false
			var root:=_tower_oval(mouth-exit_axis*0.28,u*0.99,v*0.99)
			var skirt:=_tower_oval(mouth-exit_axis*0.146,u*1.092,v*1.092)
			var edge:=_tower_oval(mouth+exit_axis*0.094,u*1.06,v*1.06)
			var liner:=_tower_oval(mouth+exit_axis*0.094,u*0.915,v*0.915)
			_tower_skin(root,skirt,DARK)
			_tower_skin(skirt,edge,STEEL)
			_tower_skin(edge,liner,RIM)
			_tower_skin(liner,_tower_oval(mouth-exit_axis*0.068,u*0.884,v*0.884),BLACK)
			_detail=true
			for i in range(0,20,2):
				var fastener:=edge[i].lerp(liner[i],0.50)
				_rod(fastener-exit_axis*0.014,fastener+exit_axis*0.059,0.05,LIGHT,5)
			# Air-gapped heat shields. Rolled leading lips alternate with
			# open slots, over three rails fixed into the original casting.
			for t:float in [-0.78,0.0,0.78]:
				var prev:=Vector3.ZERO
				for i in 4:
					var ray:=vs[i]*sin(t)-us[i]*cos(t)
					var point:=centers[i]+ray*1.112
					if i>0: _rod(prev,point,0.062,RIM,5)
					_rod(centers[i]+ray*0.968,point,0.073,STEEL,5)
					prev=point
			for i in 3:
				var rows:=4 if i==0 else 3
				for j in rows:
					var near:=(j+0.09)/rows
					var far:=(j+0.79)/rows
					var ip:=centers[i].lerp(centers[i+1],near)
					var op:=centers[i].lerp(centers[i+1],far)
					var a:=vs[i]*sin(-0.78)-us[i]*cos(-0.78)
					var b:=vs[i+1]*sin(-0.78)-us[i+1]*cos(-0.78)
					for k in range(1,9):
						var t:float=-0.78+1.56*k/8
						var d:=vs[i]*sin(t)-us[i]*cos(t)
						var e:=vs[i+1]*sin(t)-us[i+1]*cos(t)
						var seam_a:=a.lerp(b,near)
						var seam_b:=d.lerp(e,near)
						var left:=ip+seam_a*1.161
						var right:=ip+seam_b*1.161
						_face(left,right,op+d.lerp(e,far)*1.13,op+a.lerp(b,far)*1.13,STEEL)
						_face(left,ip+seam_a*1.10,ip+seam_b*1.10,right,DARK)
						a=d
						b=e
			# Suppression lines return into the casing and feed the mouth
			# from both sides, clear of the vertical exhaust grille.
			for sign_:float in SIDES:
				var prev:=base+Vector3(0.08,1.27,sign_*r*1.23)
				for i in 4:
					var trace:=vs[i]*(sign_*0.946)-us[i]*0.635
					var point:=centers[i]+trace
					_rod(prev,point,0.072,LIGHT,6)
					_rod(point,centers[i]+trace*0.848,0.104,RIM,6)
					prev=point
				_rod(prev,prev+exit_axis*0.29,0.076,DARK,6)
	_detail=false

func _island(c: Vector3) -> void:
	# Common armoured foundation is seated below the timber surface.
	var lower:=c-Vector3.UP*0.31
	_gallery_supports(c)
	_island_trim(c)
	if _ally:
		_tower_body(lower,6.63,30.5,5.75,_tint)
		_island_fittings(c,6.63,30.5)
		# Aft access hatch faces the landing aircraft. Its sill meets the
		# top of the coaming rather than straddling the deck edge lights.
		_detail=true
		var aft:=c+Vector3(0,0.55,15.25)
		_box(aft+Vector3.UP*1.16,Vector3(1.32,2.38,0.14),DARK)
		_box(aft+Vector3(0,1.16,0.09),Vector3(1.13,2.22,0.085),STEEL)
		_box(aft+Vector3(0,2.48,0.16),Vector3(1.63,0.13,0.43),RIM)
		_box(aft+Vector3(0.35,1.11,0.17),Vector3(0.24,0.068,0.14),DARK)
		for x:float in [-1.36,0,1.36]:
			var q:=aft+Vector3(x,3.04,-0.03)
			_rod(q,q+Vector3.BACK*0.15,0.289,RIM,12)
			_rod(q+Vector3.BACK*0.14,q+Vector3.BACK*0.18,0.204,GLASS,12)
		_detail=false
		_tower_walk(c+Vector3.UP*5.48,8.35,30.5,1.0,0.35,false,Vector3(6,0.67,0.89))
		_tower_house(c+Vector3(0,5.51,-7.03),7.32,14.18,1.0)
		_tower_walk(c+Vector3(0,8.03,-7.41),9.33,14.98,1.0,0.72,false)
		_tower_body(c+Vector3(0,7.99,-7.4),6.57,11.86,2.53,STEEL,0.88,0.53)
		_tower_walk(c+Vector3(0,10.48,-7.64),8.43,12.25,1.0,0.38)
		_tower_house(c+Vector3(0,10.49,-7.43),6.25,9.52,1.0)
		_rangefinder(c+Vector3(0,12.88,-9.41),0.73)
		_lamp_wings(c)
		_operations_us(c)
		_tower_ladder(c+Vector3(-3.53,0.54,-2.52),c+Vector3(-3.53,5.5,-2.52),Vector3.FORWARD,1.0)
		_island_signals(c+Vector3(0.22,12.93,-5.27),1.0)
		_mast(c+Vector3(0.22,12.93,-5.27),1.0)
		var foot:=c+Vector3(0,5.28,3.30)
		_begin("engine",foot)
		_stack(foot,3.32,10.87)
	else:
		var house:=lower+Vector3.FORWARD*5.17
		_tower_body(house,5.95,19.65,4.87,_tint)
		_island_fittings(house+Vector3.UP*0.31,5.95,19.65)
		_tower_walk(c+Vector3(0,4.61,-6.65),8.78,17,1.0,0.49,false,Vector3(8,0.39,0.99))
		_tower_house(c+Vector3(0,4.66,-7.07),6.55,13.07,1.0)
		_tower_walk(c+Vector3(0,7.16,-7.16),9.32,14.56,1.0,0.57,false)
		_tower_house(c+Vector3(0,7.18,-7.65),5.92,9.97,1.0)
		_tower_walk(c+Vector3(0,9.61,-7.27),7.57,10.86,0.91,0.35,false)
		_rangefinder(c+Vector3(0,9.62,-9.48),0.64)
		_lamp_wings(c)
		_operations_jp(c)
		_tower_ladder(c+Vector3(-3.19,0.54,-1.23),c+Vector3(-3.19,4.66,-1.23),Vector3.FORWARD,0.95)
		_island_signals(c+Vector3(0.17,9.66,-5.06),0.87)
		_mast(c+Vector3(0.17,9.66,-5.06),0.87)
		var foot:=c+Vector3(0.18,0.42,3.35)
		_begin("engine",foot)
		_tower_body(foot-Vector3.UP*0.72,4.54,10.33,3.31,_tint,0.87)
		_island_bend(foot+Vector3(-0.15,0.98,-2.12),1.38)
		_island_bend(foot+Vector3(-0.15,0.98,2.48),1.18)
	_island_uptake(c)

func _tower(bridge: Vector3, k: float, floors: int) -> void:
	# Offset each tier aft. The first gallery overhangs the splinter belt.
	var base:=bridge+Vector3.UP*4.37*k
	_tower_body(bridge-Vector3.UP*0.18*k,11.6*k,12.76*k,4.63*k,_tint,0.84)
	_tower_body(bridge+Vector3.UP*0.18*k,12.4*k,13.27*k,0.47*k,DARK,0.94)
	for side: float in SIDES:
		_tower_ladder(bridge+Vector3(side*5.98,0.3,0.26)*k,base+Vector3(side*5.11,0,0.26)*k,Vector3.BACK*side,k)
		_detail=true
		for i in 4:
			var p:=bridge+Vector3(side*5.12,2.57,i*0.89-1.42)*k
			_rod(p,p+Vector3.RIGHT*side*0.33*k,0.214*k,DARK,8)
		_detail=false
	var crown:Vector3
	if _ally:
		# Broad flag bridge, continuous sloped armour trunk, higher pilot house.
		_tower_walk(base,14.09*k,13.07*k,k,0.76)
		_tower_house(base,11.15*k,10.67*k,k)
		var upper:=base+Vector3(0,2.52,0.27)*k
		var trunk_height:=(floors-2)*2.52*k
		var setback:=(floors-2)*0.43*k
		if floors>2:
			_tower_body(upper-Vector3.UP*0.13*k,9.86*k,9.93*k,trunk_height+0.15*k,STEEL,0.69,setback)
			for side: float in SIDES:
				var p:=upper+Vector3(side*4.95,0,0.72)*k
				var q:=upper+Vector3(side*3.41,0,0.72)*k+Vector3(0,trunk_height,setback)
				_tower_ladder(p+Vector3.RIGHT*side*0.18*k,q+Vector3.RIGHT*side*0.18*k,Vector3.BACK*side,k)
				for j in 2:
					var v:=Vector3.BACK*(j*0.53-1.49)*k
					_rod(p+v,q+v,0.18*k,RIM,6)
			if floors==6:
				var station:=upper+Vector3(0,trunk_height,setback)*0.5
				_tower_walk(station,12.29*k,11.33*k,k,0.59)
				for side: float in SIDES:
					_tower_lamp(station+Vector3(side*5.14,0.03,0.2)*k,k,side)
		var pilot:=upper+Vector3(0,trunk_height,setback)
		_tower_walk(pilot,11.76*k,10.31*k,k,0.38)
		_tower_house(pilot,9.27*k,8.8*k,k)
		crown=pilot+Vector3.UP*2.49*k
	else:
		# Open pagoda levels around a narrow conning core. The outer inclined
		# struts run through the balconies and meet under the control crown.
		crown=base+Vector3(0,floors*2.52,(floors-1)*0.48)*k
		for side: float in SIDES:
			for z: float in [-2.81,2.08]:
				var foot:=base+Vector3(side*5.43,-0.23,z)*k
				var peak:=crown+Vector3(side*2.29,-0.15,z*0.61)*k
				_rod(foot,peak,0.284*k,RIM,8,0.17*k)
		for i in floors:
			var p:=base+Vector3(0,i*2.52,i*0.48)*k
			var w:=14.0-i*0.96
			var d:=12.5-i*0.96
			var glass:=i==0 or i==floors-1 or (i==3 and floors==6)
			_tower_walk(p,(w if glass else w-0.67)*k,d*k,k,0.55 if glass else 0.3)
			if glass:
				_tower_house(p,(w-2.65)*k,(d-2.06)*k,k)
			else:
				_tower_body(p-Vector3.UP*0.1*k,(w-4.77)*k,(d-3.85)*k,2.61*k,_tint,0.86,0.32*k)
				for side: float in SIDES:
					var point:=p+Vector3(side*(w*0.5-1.17),0.04,-0.45)*k
					if i==1: _tower_lamp(point,0.91*k,side)
					_rod(point+Vector3.BACK*2*k,point+Vector3(-side*1.12,2.47,-1.47)*k,0.13*k,STEEL,5)
	_tower_body(crown-Vector3.UP*0.18*k,8.8*k,8.04*k,0.33*k,DARK,1.04)
	_rangefinder(crown+Vector3(0,0.12,-1.23)*k,k)
	_mast(crown+Vector3(0,0.12,2.39)*k,k)

# Fixed breastwork below a superfiring mount. Trunk and access steps stay
# with the ship when the armoured hood trains or is knocked out.
func _barbette(z:float, s:float) -> void:
	var p:=Vector3(0,_height,z)
	var aft:=-signf(z)
	var toward:=Vector3.BACK*aft
	var r:=6.35*s
	var h:=5.4*s
	var length:=absf(z)-0.165*_length
	var paint:=_tint.lightened(0.06)
	_drum(p-Vector3.UP*0.064,r,h*0.91,paint,36,6.17*s)
	_drum(p+Vector3.UP*h*0.85,r,0.27*s,DARK,36)
	_drum(p,r+0.29*s,0.42*s,RIM,36,r)
	_drum(p+Vector3.UP*(2.25*s),6.47*s,0.115*s,STEEL,36)
	# Armoured ammunition trunk blends into the deckhouse.
	var tail:=p+toward*(length*0.5+0.55*s)
	_box(tail+Vector3.UP*1.95*s,Vector3(9.92*s,4.0*s,length),paint)
	_box(tail+Vector3.UP*3.97*s,Vector3(10.24*s,0.18*s,length),RIM)
	_detail=true
	for i in 12:
		var ray:=Vector3.BACK.rotated(Vector3.UP,TAU*i/12.0)
		_rod(p+(ray*6.37+Vector3.UP*0.31)*s,p+(ray*6.17+Vector3.UP*4.68)*s,0.055*s,RIM,4)
	for side:float in SIDES:
		var x:=Vector3.RIGHT*side*s
		var point:=p+toward*(length*0.57)+x*5.0
		_box(point+Vector3.UP*1.49*s,Vector3(0.11,2.77,1.71)*s,BLACK)
		_box(point+Vector3.UP*1.49*s+x*0.08,Vector3(0.14,2.57,1.53)*s,STEEL)
		for y:float in [0.61,1.49,2.35]:
			_box(point+Vector3.UP*y*s+x*0.18+toward*0.68*s,Vector3(0.12,0.14,0.32)*s,DARK)
		for i in 5:
			var toe:=p+x*6.14+toward*(4+i*0.78)*s
			_rod(toe,toe+(x*0.92+Vector3.UP*0.74*s),0.11*s,RIM,5)
	_detail=false

func _deckhouse(deck:Vector3, k:float, s:float, length:float) -> void:
	# Two swept shoulders, a narrow foot and a continuous armoured ledge.
	var top:=deck+Vector3.UP*4.41*k
	var ext:=length*0.5
	var lower:=PackedVector3Array()
	var upper:=PackedVector3Array()
	var rim:=PackedVector3Array()
	for plan:Vector2 in [Vector2(-5.3,-1),Vector2(5.3,-1),Vector2(8.7,-0.942),Vector2(9.71,-0.78),
			Vector2(9.71,0.70),Vector2(8.81,0.89),Vector2(6.7,1),Vector2(-6.7,1),Vector2(-8.81,0.89),
			Vector2(-9.71,0.70),Vector2(-9.71,-0.78),Vector2(-8.7,-0.942)]:
		var edge:=Vector3(plan.x*s,0,plan.y*ext)
		lower.append(deck+edge*1.032-Vector3.UP*0.12)
		upper.append(top+edge-Vector3.UP*0.15*k)
		rim.append(top+edge*1.021+Vector3.UP*0.19*k)
	_tower_skin(lower,upper,_tint)
	_tower_skin(upper,rim,LIGHT)
	_tower_cap(rim,RIM,true)
	for side:float in SIDES:
		var right:=Vector3.RIGHT*side
		# Inclined ladders under the forward corners of the gallery.
		var stair:=top+Vector3(side*6.85*s,0.13*k,-ext*0.959)
		var end:=stair+Vector3(0,-4.43,-4.81)*k
		_rod(stair,end,0.55*k,RIM,4)
		_detail=true
		for i in 11:
			_box(stair.lerp(end,(i+0.55)/11.0)+Vector3.UP*0.34*k,Vector3(1.59,0.11,0.54)*k,STEEL)
		for sign_:float in SIDES:
			var a:=stair+right*(0.78*sign_)*k
			var b:=end+right*(0.78*sign_)*k
			_rod(a,b,0.095*k,DARK,5)
			_rod(a+Vector3.UP*1.21*k,b+Vector3.UP*1.21*k,0.059*k,LIGHT,4)
			for i in 4:
				var foot:=a.lerp(b,i/3.0)
				_rod(foot,foot+Vector3.UP*1.23*k,0.059*k,STEEL,4)
		for i in range(-4,5):
			var p:=deck+Vector3(side*9.88*s,0,i*length*0.082)
			if i in [-2,1,3]:
				_box(p+Vector3.UP*1.49*k,Vector3(0.33,2.74,1.62)*k,DARK)
				_box(p+Vector3.UP*1.49*k+right*0.18*k,Vector3(0.13,2.49,1.44)*k,STEEL)
				for y:float in [0.66,1.49,2.32]:
					_box(p+Vector3(0,y,-0.62)*k+right*0.26*k,Vector3(0.13,0.12,0.34)*k,RIM)
			else:
				for j in [-1,0,1]:
					var glass:=p+Vector3(0,2.83,j*0.92)*k
					_rod(glass-right*0.23*k,glass+right*0.07*k,0.311*k,RIM,10)
					_rod(glass+right*0.06*k,glass+right*0.11*k,0.243*k,BLACK,10)
			_rod(p+Vector3(0,3.54,1.43)*k,p+Vector3(side*0.53,4.32,1.43)*k,0.13*k,STEEL,4)
		_rod(top+Vector3(side*9.83*s,-0.46*k,-ext*0.755),top+Vector3(side*9.83*s,-0.46*k,ext*0.68),0.096*k,DARK,6)
		_detail=false

func _boat(p: Vector3, s: float) -> void:
	# Tapered tender on cradles, with an open interior and wooden thwarts.
	var keel:=_tower_ring(p-Vector3.UP*0.49*s,0.56*s,5.83*s)
	var chine:=_tower_ring(p-Vector3.UP*0.15*s,1.85*s,7.24*s)
	var lip:=_tower_ring(p+Vector3.UP*0.46*s,2.08*s,7.74*s)
	_tower_skin(keel,chine,Color("58473a"))
	_tower_skin(chine,lip,BONE)
	_tower_skin(lip,chine,RIM)
	_tower_cap(chine,DARK,true)
	_tower_cap(keel,DARK,false)
	for i in range(-2,3):
		_box(p+Vector3(0,0.32,i*1.22)*s,Vector3(1.94,0.12,0.35)*s,Color("977453"))
	for side: float in SIDES:
		var cradle:=p+Vector3(0,-0.34,side*2.15)*s
		_rod(cradle-Vector3.UP*1.71*s,cradle,0.16*s,DARK)
		_box(cradle,Vector3(1.54,0.19,0.31)*s,STEEL)
		_detail=true
		for j:float in SIDES:
			_rod(cradle-Vector3.UP*0.77*s,cradle+Vector3.RIGHT*j*0.73*s,0.077*s,RIM,4)
		_detail=false

# Revolve a continuous section. Each station gives its fraction along the
# axis, scaled radius and the finish of the segment that ends here. Turning
# back inside the last ring models the lip, bore and dark recessed throat.
func _gun_turn(start: Vector3, end: Vector3, s: float, rows: Array, steps: int, cap := false) -> void:
	var axis := (end-start).normalized()
	var u := Vector3.RIGHT.cross(axis).normalized() if absf(axis.y)>0.99 else Vector3.UP.cross(axis).normalized()
	var v := axis.cross(u)
	var radial := PackedVector3Array()
	for i in steps:
		var phase := TAU*i/steps
		radial.append(u*cos(phase)+v*sin(phase))
	var a := start.lerp(end,rows[0][0])
	var r: float = rows[0][1]*s
	for j in range(1,rows.size()):
		var b := start.lerp(end,rows[j][0])
		var t: float = rows[j][1]*s
		var paint: Color = rows[j][2]
		# Share normals around the circumference while retaining sharp
		# machining steps, a beveled crown and the reversed inner surface.
		var rise := (b-a).dot(axis)
		var first := _vertices.size()
		for i in steps:
			var ray := radial[i]
			var n := (ray*rise+axis*(r-t)).normalized()
			_vertex(a+ray*r,n,paint)
			_vertex(b+ray*t,n,paint)
			var m := first+2*i
			var k := first+2*((i+1)%steps)
			_indices.append_array(PackedInt32Array([m,k+1,k,m,m+1,k+1]))
		a = b
		r = t
	if cap:
		for i in steps:
			_tri(a,a+radial[i]*r,a+radial[(i+1)%steps]*r,Color("080b0f"))

# Chamfered armour courses. Coordinates are local to the mount, +Z forward.
# Each course specifies height, half-beam, front and rear reach, corner cut
# and the exposed plate colour. The top and underside close the shell.
func _gun_casemate(p: Vector3, frame: Basis, s: float, rows: Array) -> void:
	var last := PackedVector3Array()
	for j in rows.size():
		var row: Array = rows[j]
		var h: float = row[0]
		var w: float = row[1]
		var f: float = row[2]
		var b: float = row[3]
		var c: float = row[4]
		var rear := c*(0.68 if _ally else 1.27)
		var outline := PackedVector3Array([
			Vector3(-w+c,h,f),Vector3(w-c,h,f),Vector3(w,h,f-c),
			Vector3(w,h,-b+rear),Vector3(w-rear,h,-b),Vector3(-w+rear,h,-b),
			Vector3(-w,h,-b+rear),Vector3(-w,h,f-c)])
		for i in 8:
			outline[i] = p+frame*outline[i]*s
		var centre := p+Vector3.UP*h*s
		for i in 8:
			var k := (i+1)%8
			if j==0:
				_tri(centre,outline[k],outline[i],DARK)
			else:
				var steel: Color = row[5]
				_face(last[i],last[k],outline[k],outline[i],steel.darkened(0.055) if i%2 else steel)
			if j==rows.size()-1:
				_tri(centre,outline[i],outline[k],row[5])
		last = outline

# Folded canvas is gathered on the jacket at the forward end. A low belly,
# irregular vertical seams and alternating crests keep it distinct from steel.
func _gun_bag(root: Vector3, side: float, s: float) -> void:
	var frame := Basis(Vector3.UP,0 if side>0 else PI)
	var cloth := Color("949088") if _ally else Color("ccc6af")
	var rings := [[-0.99,1.12],[-0.06,1.18],[0.44,1.09],[0.72,1.14],
		[1.02,0.96],[1.30,1.02],[1.59,0.87],[1.84,0.92],[2.12,0.72],[2.36,0.67]]
	var previous := PackedVector3Array()
	for j in rings.size():
		var offset: float = rings[j][0]
		var radius: float = rings[j][1]
		var ring := PackedVector3Array()
		for i in 16:
			var phase := TAU*i/16.0
			var sag := sin(PI*j/(rings.size()-1))
			var radius_in_fold := radius*(1.0+0.086*sag*sin(5*phase+j*0.74))
			var x := radius_in_fold*cos(phase)
			var y := 0.152*offset+1.06*radius_in_fold*sin(phase)-0.125*sag
			var z := offset+0.094*sag*cos(3*phase+j)
			ring.append(root+frame*Vector3(x,y,z)*s)
		if j>0:
			for i in 16:
				var k := (i+1)%16
				var shade := (0.13 if j%2==0 else 0.0)+(0.14 if i>=8 else 0.0)
				_face(previous[i],previous[k],ring[k],ring[i],cloth.darkened(shade))
		previous = ring

func _gun_barrel(root: Vector3, tip: Vector3, side: float, s: float) -> void:
	var jacket := Color("596873") if _ally else Color("515a61")
	var steel := Color("465059")
	var hot := Color("343a3d")
	_gun_bag(root,side,s)
	_gun_turn(root,tip,s,[
		[0.118,0.657],[0.142,0.659,jacket],[0.144,0.706,DARK],
		[0.161,0.704,RIM],[0.163,0.631,DARK],[0.31,0.585,jacket],
		[0.316,0.538,steel],[0.391,0.526,jacket],[0.395,0.484,steel],
		[0.619,0.435,steel],[0.626,0.4,DARK],[0.905,0.355,steel],
		[0.977,0.35,hot],[0.98,0.375,DARK],[0.996,0.373,hot],
		[1.0,0.345,RIM],[1.0,0.218,steel],[0.996,0.205,BLACK],
		[0.965,0.205,Color("171b20")],[0.88,0.205,Color("0c1015")]],24,true)

# Paired optical hoods extend beyond the rear cheeks of the turret.
func _gun_optics(base: Vector3, frame: Basis, s: float) -> void:
	var y := 3.06 if _ally else 3.67
	var z := -3.27 if _ally else -2.72
	for j: float in SIDES:
		var ear := base+frame*Vector3(j*5.79,y,z)*s
		var brow := ear+frame.z*1.01*s
		if _ally:
			_box(ear,Vector3(1.69,1.54,2.1)*s,RIM)
			_box(ear+Vector3.UP*0.79*s,Vector3(1.8,0.16,2.23)*s,STEEL)
		else:
			_rod(ear-frame.x*j*1.34*s,ear+frame.x*j*0.77*s,0.88*s,RIM,12)
			_box(ear+frame.z*0.39*s,Vector3(1.48,1.16,1.37)*s,STEEL)
		_box(brow+frame.x*j*0.28*s,Vector3(0.86,0.66,0.28)*s,BLACK)
		_detail = true
		var lens := brow+frame.x*j*0.28*s+frame.z*0.13*s
		_rod(lens,lens+frame.z*0.12*s,0.244*s,DARK,10)
		_rod(lens+frame.z*0.116*s,lens+frame.z*0.138*s,0.186*s,GLASS,10)
		_box(lens+Vector3.UP*0.31*s,Vector3(0.91,0.09,0.57)*s,LIGHT)
		_box(ear+frame.x*j*0.83*s,Vector3(0.13,0.87,1.18)*s,STEEL)
		_detail = false

func _gun_roof(roof: Vector3, frame: Basis, s: float) -> void:
	# Raised sighting hoods, two armoured access covers and a rear handrail.
	for j: float in SIDES:
		var station := roof+frame*Vector3(j*(3.52 if _ally else 2.92),0,-1.62)*s
		if _ally:
			_gun_casemate(station,frame,s,[[-0.07,0.8,0.96,1.12,0.23],
				[0.64,0.65,0.69,1.02,0.18,STEEL],[0.78,0.57,0.63,0.93,0.16,LIGHT]])
			_box(station+frame*Vector3(0,0.47,0.75)*s,Vector3(0.91,0.17,0.16)*s,GLASS)
		else:
			_drum(station-Vector3.UP*0.04*s,0.84*s,0.55*s,STEEL,14,0.73*s)
			_drum(station+Vector3.UP*0.49*s,0.69*s,0.19*s,BLACK,14)
			_drum(station+Vector3.UP*0.67*s,0.81*s,0.19*s,LIGHT,14,0.68*s)
		_detail = true
		var hatch := roof+frame*Vector3(j*1.18,0.049,-3.65)*s
		_box(hatch,Vector3(1.59,0.137,1.49)*s,DARK)
		_box(hatch+Vector3.UP*0.106*s,Vector3(1.39,0.11,1.29)*s,STEEL)
		for k: float in SIDES:
			_box(hatch+frame*Vector3(k*0.41,0.17,-0.65)*s,Vector3(0.32,0.14,0.18)*s,LIGHT)
		_box(hatch+frame*Vector3(0,0.218,0.33)*s,Vector3(0.46,0.12,0.086)*s,DARK)
		var panel := roof+frame*Vector3(j*3.23,0.06,1.48)*s
		_box(panel,Vector3(1.32,0.16,1.75)*s,RIM)
		for i in 7:
			_box(panel+frame*Vector3(0,0.105,0.21*(i-3))*s,Vector3(1.18,0.105,0.105)*s,STEEL)
		var rail := roof+frame*Vector3(j*4.25,0,-1.28)*s
		for i in 5:
			var post := rail+frame.z*(1.58*i-3.16)*s
			_rod(post-Vector3.UP*0.02*s,post+Vector3.UP*0.67*s,0.043*s,RIM,5)
		for h: float in [0.35,0.65]:
			var bar := rail+Vector3.UP*h*s
			_rod(bar-frame.z*3.2*s,bar+frame.z*3.2*s,0.04*s,LIGHT,5)
		_detail = false

func _turret(z: float, raised: bool, s: float, count: int) -> void:
	var side := signf(z)
	var p := Vector3(0,_height,z)
	var h := 5.4*s if raised else 0.0
	_begin("guns", p, PI if side > 0 else 0.0)
	_zone("guns",p+Vector3.UP*(h+5.82*s)*0.5, Vector3(12.53*s,h+5.82*s,13.5*s))
	var base := p+Vector3.UP*(h+s)
	var frame := Basis(Vector3.UP,0 if side>0 else PI)
	var plate := Color("637888") if _ally else Color("697178")
	# Barbette, narrow dark race, stepped rotating skirt and armoured floor.
	_gun_turn(p-Vector3.UP*0.15,base,s,[[0,6.11],[0.92,6.07,plate],[1.0,6.12,RIM]],36)
	_gun_turn(base-Vector3.UP*0.033*s,base+Vector3.UP*0.82*s,s,[
		[0,6.12],[0.17,6.32,LIGHT],[0.26,6.32,RIM],[0.27,5.89,DARK],[0.45,5.89,BLACK],
		[0.5,6.39,DARK],[0.84,6.39,plate],[1.0,6.05,STEEL]],36,true)
	# The broad flat hood has deeply chamfered cheeks and a swept glacis.
	# The higher alternative carries the optics near the roof shoulder.
	var roof := 4.25 if _ally else 4.49
	var top := 3.88 if _ally else 4.04
	var reach := 4.04 if _ally else 4.73
	var cut := 1.52 if _ally else 0.91
	var width := 5.53 if _ally else 5.08
	_gun_casemate(base,frame,s,[
		[0.47,5.52,6.12,5.8,cut],
		[0.78,5.93,6.47,6.05,cut,DARK],
		[top,width,reach,5.71,cut*0.86,plate],
		[top+0.07,width-0.02,reach-0.05,5.69,cut*0.86,DARK],
		[top+0.14,width+0.01,reach,5.72,cut*0.86,STEEL],
		[roof,width-0.22,reach-0.25,5.52,cut*0.81,plate.lightened(0.13)]])
	_gun_optics(base,frame,s)
	_gun_roof(base+Vector3.UP*roof*s,frame,s)
	_detail = true
	# Facings follow the actual slope of the glacis and rear bulkhead.
	var rake := atan2(reach-6.47,top-0.78)
	var slope := frame*Basis(Vector3.RIGHT,rake)
	var centre := base+frame*Vector3(0,(top+0.78)*0.5,(reach+6.47)*0.5)*s
	var span := (top-0.78)/cos(rake)
	for i in count+1:
		var x := (i-count*0.5)*2.93
		if absf(x)>4.12: x = signf(x)*4.12
		var seam := centre+(slope.x*x+slope.z*0.017)*s
		_box(seam,Vector3(0.065,span*0.98,0.057)*s,DARK,slope)
		for j in 5:
			var bolt := seam+slope*Vector3(0.105,span*0.213*(j-2),0.012)*s
			_rod(bolt-slope.z*0.043*s,bolt+slope.z*0.077*s,0.069*s,STEEL,6)
	var aft := frame*Basis(Vector3.RIGHT,atan2(0.34,top-0.78))
	var entry := base+frame*Vector3(0,(top+0.78)*0.5,-5.88)*s
	_box(entry,Vector3(1.84,2.38,0.13)*s,BLACK,aft)
	_box(entry-aft.z*0.093*s,Vector3(1.62,2.16,0.12)*s,STEEL,aft)
	for j: float in SIDES:
		_box(entry+aft*Vector3(-0.74,j*0.64,-0.16)*s,Vector3(0.31,0.19,0.2)*s,RIM,aft)
		var ladder := entry+aft.x*j*3.25*s
		for k: float in SIDES:
			_box(ladder+aft*Vector3(k*0.42,0,-0.17)*s,Vector3(0.08,3.55,0.11)*s,RIM,aft)
		for i in 8:
			_box(ladder+aft*Vector3(0,(i-3.5)*0.43,-0.22)*s,Vector3(0.94,0.078,0.085)*s,LIGHT,aft)
		for i in 3:
			var seam := base+frame*Vector3(j*(width-0.22)*0.5,roof+0.014,-3.04+i*2.39)*s
			_box(seam,Vector3(width-0.5,0.039,0.046)*s,RIM)
	for i in 24:
		var axis := Vector3.BACK.rotated(Vector3.UP,TAU*i/24.0)
		var pin := base+(axis*6.37+Vector3.UP*0.54)*s
		_rod(pin-axis*0.05*s,pin+axis*0.063*s,0.073*s,LIGHT,6)
	_detail = false
	for i in count:
		var root := base + Vector3((i - (count-1)*0.5)*2.93,2.01,5.34*side)*s
		var muzzle := root + Vector3(0,2.51,16.48*side)*s
		var tip := muzzle+Vector3(0,0,side*0.13)*s
		_gun_barrel(root,tip,side,s)
		_muzzle_offset += (tip-p)/count

func _secondary(p: Vector3, s: float, side: float) -> void:
	_zone("guns",p+Vector3.UP*1.63*s,Vector3(4.8,3.36,5.07)*s)
	var frame := Basis(Vector3.UP,PI*0.5*side)
	var reach := 1.24 if _ally else 1.61
	var top := 3.04 if _ally else 3.24
	_gun_turn(p,p+Vector3.UP*0.73*s,s,[
		[0,2.4],[0.48,2.34,RIM],[0.54,2.17,DARK],[0.73,2.17,BLACK],[0.81,2.4,RIM],[1.0,2.37,STEEL]],12)
	_gun_casemate(p,frame,s,[
		[0.59,2.04,2.06,2.02,0.54],[0.79,2.22,2.24,2.22,0.56,RIM],
		[top-0.21,1.98,reach,2.04,0.52,STEEL],[top-0.15,1.95,reach-0.03,2.01,0.5,DARK],
		[top,1.81,reach-0.12,1.9,0.48,LIGHT]])
	for j: float in SIDES:
		var a := p + Vector3(1.87*side,1.78,j*0.7)*s
		var tip := a+Vector3(5.31*side,1.41,0)*s
		_gun_turn(a.lerp(tip,-0.10),tip,s,[
			[0,0.49],[0.14,0.51,RIM],[0.25,0.31,BONE if not _ally else STEEL],
			[0.26,0.24,DARK],[0.45,0.214,RIM],[0.47,0.17,DARK],
			[0.956,0.123,DARK],[0.965,0.145,RIM],[1.0,0.14,DARK],
			[1.0,0.081,STEEL],[0.92,0.081,BLACK]],10,true)
		_detail = true
		var sight := p+frame*Vector3(1.37*j,top+0.12,-0.55)*s
		_box(sight,Vector3(0.52,0.35,0.84)*s,RIM,frame)
		_box(sight+frame.z*0.42*s,Vector3(0.38,0.16,0.098)*s,GLASS,frame)
		var rack := p+frame*Vector3(j*2.17,1.87,-0.64)*s
		_box(rack,Vector3(0.34,0.91,1.05)*s,RIM,frame)
		for i in 3:
			_box(rack+frame*Vector3(j*0.18,(i-1)*0.245,0)*s,Vector3(0.08,0.097,0.87)*s,LIGHT,frame)
		_detail = false
	_detail = true
	_drum(p+Vector3.UP*(top-0.03)*s,0.69*s,0.12*s,RIM,10)
	_drum(p+Vector3.UP*(top+0.075)*s,0.58*s,0.087*s,STEEL,10)
	_detail = false

func _aa_mount(p: Vector3, s: float, side: float) -> void:
	_zone("aa",p+Vector3.UP*1.14*s, Vector3(4.44,2.44,4.38)*s)
	var frame := Basis(Vector3.UP,PI*0.5*side)
	var base := p+Vector3.UP*0.56*s
	_drum(p,2.05*s,0.39*s,RIM,12)
	_drum(base-Vector3.UP*0.18*s,1.92*s,0.2*s,DARK,12)
	# Curved splinter shield with an open rear and a rolled upper lip.
	var width := 1.85 if _ally else 1.56
	var height := 1.16 if _ally else 0.94
	for i in 10:
		var a := frame*Vector3.BACK.rotated(Vector3.UP,width*(0.2*i-1.0))
		var b := frame*Vector3.BACK.rotated(Vector3.UP,width*(0.2*(i+1)-1.0))
		var y := Vector3.UP*height
		_face(base+a*2.04*s,base+b*2.04*s,base+(y+b*2.04)*s,base+(y+a*2.04)*s,STEEL)
		_face(base+b*1.94*s,base+a*1.94*s,base+(y+a*1.94)*s,base+(y+b*1.94)*s,RIM)
		_face(base+(y+a*2.04)*s,base+(y+b*2.04)*s,base+(y+b*1.94)*s,base+(y+a*1.94)*s,LIGHT)
		if i==0: _face(base+a*1.94*s,base+a*2.04*s,base+(y+a*2.04)*s,base+(y+a*1.94)*s,RIM)
		if i==9: _face(base+b*2.04*s,base+b*1.94*s,base+(y+b*1.94)*s,base+(y+b*2.04)*s,RIM)
	_box(p+Vector3.UP*1.07*s,Vector3(1.7,1.07,1.37)*s,RIM,frame)
	for j in [-1,0,1]:
		var a := p+Vector3(side*0.4,1.68,j*0.46)*s
		var tip := a+Vector3(side*2.45,1.45,0)*s
		_gun_turn(a,tip,s,[
			[0,0.175],[0.25,0.171,BLACK],[0.27,0.125,RIM],[0.54,0.116,STEEL],
			[0.57,0.083,RIM],[0.88,0.071,DARK],[1.0,0.11,BLACK],
			[1.0,0.068,RIM],[0.91,0.053,BLACK]],8,true)
		_box(a-frame.z*0.42*s,Vector3(0.39,0.45,1.37)*s,DARK,frame*Basis(Vector3.RIGHT,-0.35))
		_detail = true
		_box(a+frame*Vector3(0,0.21,-0.68)*s,Vector3(0.28,0.47,0.58)*s,STEEL,frame)
		_detail = false
	for j: float in SIDES:
		var cheek := p+frame*Vector3(j*1.05,1.46,0.39)*s
		_box(cheek,Vector3(0.36,1.43,0.84)*s,STEEL,frame)
		_detail = true
		_rod(cheek+frame.x*j*0.14*s,cheek+frame.x*j*0.25*s,0.33*s,DARK,8)
		var locker := base+frame*Vector3(j*1.18,0.42,-0.67)*s
		_box(locker,Vector3(0.58,0.91,0.77)*s,RIM,frame)
		_box(locker+Vector3.UP*0.47*s,Vector3(0.65,0.11,0.85)*s,LIGHT,frame)
		_box(cheek+frame*Vector3(0,0.61,0.44)*s,Vector3(0.25,0.17,0.14)*s,GLASS,frame)
		_detail = false

func _torpedo_bank(side: float) -> void:
	# Triple launch tubes under the aft director, above the outboard rail.
	var seat := Vector3(side*_beam*0.398,_height+1.0,_length*0.145)
	var across := Vector3.RIGHT*side*_beam
	var metal := Color("637785") if _ally else Color("4a5358")
	_drum(seat-Vector3.UP*1.04,1.25,1.03,DARK,12,1.17)
	_box(seat,Vector3(_beam*0.227,0.28,2.9),RIM)
	for i in range(-1,2):
		var tube := seat+Vector3(0,0.51,i*0.89)
		_gun_turn(tube-across*0.107,tube+across*0.123,1.0,[
			[0,0.384],[0.07,0.384,RIM],[0.09,0.353,DARK],[0.79,0.35,metal],
			[0.82,0.37,STEEL],[0.938,0.37,metal],[0.94,0.402,LIGHT],
			[1.0,0.4,RIM],[1.0,0.301,STEEL],[0.92,0.301,BLACK],[0.59,0.3,Color("11181c")]],10,true)
		_detail = true
		_rod(tube-across*0.11,tube-across*0.102,0.34,BLACK,8)
		_detail = false
	for t: float in [-0.05,0.06]:
		var clamp_base := seat+across*t
		_box(clamp_base+Vector3.UP*0.91,Vector3(0.16,0.16,2.81),LIGHT)
		for j: float in SIDES:
			_box(clamp_base+Vector3(0,0.51,j*1.36),Vector3(0.16,0.84,0.102),STEEL)
	_detail = true
	var cylinder := seat+Vector3(0,1.16,0)
	_rod(cylinder-across*0.078,cylinder+across*0.075,0.194,DARK,10)
	_rod(cylinder+across*0.069,cylinder+across*0.082,0.147,COPPER,6)
	_detail = false

func _scar(p: Vector3, s: float) -> void:
	_begin("scar",p)
	# Scattered burns with a feathered soot perimeter and broken strips of
	# plating. Keep a local seed so building a ship never affects combat.
	var rng:=RandomNumberGenerator.new()
	rng.seed=39162
	var previous:=Vector3.ZERO
	var first:=Vector3.ZERO
	for i in 49:
		var ray:=Vector3.BACK.rotated(Vector3.UP,TAU*i/48.0)*rng.randf_range(3.97,5.71)*s
		if i==0: first=ray
		if i==48: ray=first
		if i>0:
			var k:=_vertices.size()
			var tint:=Color("29221e").darkened(rng.randf_range(0.04,0.32))
			_vertex(p,Vector3.UP,Color("110f0f"))
			_vertex(p+previous*0.61,Vector3.UP,tint)
			_vertex(p+ray*0.61,Vector3.UP,tint)
			_vertex(p+previous,Vector3.UP,Color(tint,0))
			_vertex(p+ray,Vector3.UP,Color(tint,0))
			for index in [0,2,1,1,2,3,3,2,4]: _indices.append(k+index)
		previous=ray
	for i in 17:
		var rot:=Basis(Vector3.UP,rng.randf_range(0,TAU))
		var point:=p+(rot.z*rng.randf_range(1.62,4.24)+Vector3.UP*0.14)*s
		var dims:=Vector3(rng.randf_range(0.14,0.72),0.15,rng.randf_range(0.58,2.24))*s
		_box(point,dims,Color("362e28"),rot*Basis(Vector3.RIGHT,rng.randf_range(-0.74,0.74)))

func _surface_ship() -> void:
	var bb := _style == "battleship"
	var dd := _style == "destroyer"
	var s := _scale
	var k := 1.0 if bb else (0.56 if dd else 0.77)
	var deck := Vector3.UP*_height
	var top := deck + Vector3.UP*4.41*k
	var super_len := _length*0.339
	_after_deck(deck,k,dd)
	_deckhouse(deck,k,s,super_len)
	if bb:
		_barbette(-0.244*_length,1.0)
	elif dd:
		_barbette(0.223*_length,0.344)
	else:
		for sign_:float in SIDES: _barbette(sign_*0.225*_length,0.644)
	_zone("engine",deck+Vector3.UP*2.15*k,Vector3(19.42*s,4.4*k,super_len))
	for side: float in SIDES:
		for z: float in [-0.415,0.395]:
			var p := Vector3(side*_beam*0.137,_height,z*_length)
			_drum(p,1.31*k,0.39*k,DARK,20)
			_drum(p+Vector3.UP*0.3*k,1.06*k,0.88*k,STEEL,20,0.79*k)
			_drum(p+Vector3.UP*1.09*k,1.17*k,0.22*k,RIM,20)
			_drum(p+Vector3.UP*1.29*k,0.86*k,0.14*k,STEEL,16,0.65*k)
			if z < 0:
				_rod(p+Vector3.UP*0.27,p+Vector3(-side*_beam*0.093,1.27,-_length*0.063),0.15*k,BLACK)
		if not dd:
			_boat(deck+Vector3(11.87*s,2.41*k,3.5)*Vector3(side,1,1),k)
			_boat(deck+Vector3(side*11.87*s,2.41*k,15.2*k),k)
		for z: float in [-0.28,-0.189,0.189,0.272]:
			var point := deck+Vector3(side*8.82*s,0.0,z*_length)
			_box(point+Vector3.UP*0.45*k,Vector3(2.27,0.87,4.16)*k,RIM)
			_box(point+Vector3.UP*0.95*k,Vector3(2.51,0.21,4.47)*k,LIGHT)
			for m in range(-2,3):
				_box(point+Vector3(0,1.08,m*0.68)*k,Vector3(1.81,0.11,0.35)*k,DARK)
	# Sloping after mast, boat derricks and secondary director.
	var rear := top+Vector3.BACK*_length*0.123
	_tower_body(rear,10.6*k,9.42*k,3.28*k,_tint,0.8,0.29*k)
	_tower_walk(rear+Vector3.UP*3.34*k,11.31*k,9.06*k,k,0.63)
	_rangefinder(rear+Vector3.UP*3.32*k,0.95*k)
	for side: float in SIDES:
		_rod(rear+Vector3(side*3.14,0,0)*k,rear+Vector3(0,17.6,-1.23)*k,0.25*k,STEEL)
		_rod(rear+Vector3(side*3.14,0,0)*k,rear+Vector3(side*9.21,10.4,-7.76)*k,0.21*k,DARK)
	_box(rear+Vector3(0,14.37,-0.8)*k,Vector3(9.6,0.38,0.54)*k,RIM)
	_rod(rear+Vector3(0,17.6,-1.23)*k,rear+Vector3(0,22,-1.35)*k,0.15*k,DARK)
	var bridge := top + Vector3.FORWARD*_length*0.117
	_begin("bridge",bridge)
	var floors := 6 if bb else (2 if dd else 4)
	var tower_height := (floors*2.52+6.61)*k
	_zone("bridge", bridge+Vector3.UP*tower_height*0.5,Vector3(14.23*k,tower_height,14.57*k))
	_tower(bridge,k,floors)
	_begin("engine",top)
	for i in range(1 if bb else 2):
		var pos := top+Vector3.BACK*_length*(-0.027+0.075*i)
		var r := (4.71 if bb else 3.66)*s
		_stack(pos,r,14.41*k)
		_zone("engine",pos+Vector3.UP*7.2*k,Vector3(2.0*r,14.51*k,2.0*r+1.63))
	_begin("aa",deck)
	for side: float in SIDES:
		for j in range(5 if bb else 3):
			var p := deck+Vector3(side*13.24*s,0.21,(j-2)*0.063*_length)
			_aa_mount(p,0.94*k,side)
		if not dd:
			for j: float in [-0.059,0.061]:
				_aa_mount(top+Vector3(side*7.34*s,0.2,j*_length),0.86*k,side)
	_begin("guns",top,INF)
	if not bb:
		for side: float in SIDES:
			_torpedo_bank(side)
	if not dd:
		for side: float in SIDES:
			_secondary(top+Vector3(side*7.39*s,0.11,0),0.97*k,side)
	if dd:
		_turret(-0.312*_length,false,0.344,2)
		_turret(0.313*_length,false,0.344,2)
		_turret(0.223*_length,true,0.344,2)
	elif bb:
		_turret(-0.349*_length,false,1.0,3)
		_turret(-0.244*_length,true,1.0,3)
		_turret(0.277*_length,false,1.0,3)
	else:
		for side: float in SIDES:
			_turret(side*0.326*_length,false,0.644,2)
			_turret(side*0.225*_length,true,0.644,2)
	_scar(deck+Vector3(0,0.07,_length*0.38),0.9*k)

func _after_deck(deck: Vector3, k: float, dd: bool) -> void:
	var pole := deck+Vector3.BACK*_length*0.485
	_rod(pole,pole+Vector3.UP*6.6*k,0.144*k,LIGHT,5,0.09*k)
	# Small identification ensign with a cambered flying edge.
	for i in 17:
		for j in 13:
			var paint:=BONE
			if _ally:
				if j<7 and i<7: paint=Color("2a4669") if i%2==0 or j%2==0 else BONE
				elif j%2==0: paint=RED
			elif Vector2((i-8)*0.20,(j-6)*0.157).length()<0.63:
				paint=RED
			var a:=pole+Vector3(0.167*sin(i*0.61),6.47-j*0.157-0.017*i,i*0.2)*k
			var b:=pole+Vector3(0.167*sin((i+1)*0.61),6.47-j*0.157-0.017*(i+1),(i+1)*0.2)*k
			var down:=Vector3.DOWN*0.157*k
			_face(a,b,b+down,a+down,paint)
			_face(b,a,a+down,b+down,paint)
	if dd:
		for side: float in SIDES:
			var base := deck+Vector3(side*1.39,0.46,_length*0.451)
			_box(base,Vector3(1.24,0.79,7.05),RIM)
			for i in 5:
				var mid := base+Vector3(0,0.7,i*1.16-2.2)
				_rod(mid-Vector3.RIGHT*0.57,mid+Vector3.RIGHT*0.57,0.51,DARK,7)
		return
	var aft := deck+Vector3.BACK*_length*0.426
	# Rails, derrick and a pair of seaplane handling tracks on the fantail.
	for side: float in SIDES:
		var base := aft+Vector3(side*6.9*_scale,0,0)
		_drum(base,1.54*k,1.88*k,RIM,10)
		var tilt := Basis(Vector3.UP,side*0.19)
		_box(base+Vector3.UP*1.77*k,Vector3(1.82,0.38,14.17)*k,STEEL,tilt)
		for n: float in SIDES:
			_box(base+Vector3(n*0.67,2.16,0)*k,Vector3(0.16,0.51,14.6)*k,LIGHT,tilt)
	var high := aft+Vector3(0,8.28,-1.02)*k
	var tip := high+Vector3(-4.11,5.06,10.36)*k
	_rod(aft,high,1.07*k,RIM,8,0.59*k)
	_rod(aft+Vector3.UP*2.06*k,tip,0.25*k,LIGHT,5)
	_rod(high,tip,0.073*k,BLACK,4)
	_rod(tip,tip-Vector3.UP*7.3*k,0.082*k,DARK,4)
	_box(tip-Vector3.UP*7.33*k,Vector3(0.6,0.91,0.74)*k,BLACK)
