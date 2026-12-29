extends Node3D
## Metric ship geometry. Bow is -Z and the waterline is Y=0.
## Faces share a vertex-colour material except for the painted timber flight deck.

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
var _pivot := Vector3.ZERO
var _section := ""
var _facing := 0.0
var _muzzle_offset := Vector3.ZERO
var _tint: Color
var _timber: Color

func build(kind: String, friendly: bool) -> void:
	_style = kind
	_ally = friendly
	var dimensions: Vector3 = DIM[kind]
	_length = dimensions.z
	_beam = dimensions.x
	_height = dimensions.y
	_scale = _beam / 33.0
	_tint = Color("56697a") if friendly else Color("667077")
	_timber = Color("927e66") if kind != "destroyer" else Color("5e6467")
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
		elif data[2] == "wires":
			node.name = "ArrestingWires"
			node.visible = _wires.is_empty()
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

func set_wire(index: int) -> void:
	# The moving V from the hook to the two purchase points is drawn by the
	# flight controller. Omit only that wire from the fixed cable mesh.
	if _active_wire == index or index < -1 or index+1 >= _wires.size():
		return
	_wires[_active_wire+1].visible = false
	_active_wire = index
	_wires[index+1].visible = true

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

func _finish() -> void:
	if _indices.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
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
	var paint := [Color("6a3028"), Color("802f25"), BLACK, _tint.darkened(0.19), _tint, LIGHT]
	var old: Array = []
	for i in STATIONS.size():
		var section:=_section_points(i)
		var z: float = _length * STATIONS[i]
		var w: float = _beam * 0.5 * WIDTHS[i]
		if i > 0:
			for j in LEVELS.size() - 1:
				var col: Color = paint[j]
				if j in [3,4] and i in [3,7,10,11,14]:
					col = col.darkened(0.12)
				_face(old[j], old[j+1], section[j+1], section[j], col)
				var m := Vector3(-1, 1, 1)
				_face(old[j]*m, section[j]*m, section[j+1]*m, old[j+1]*m, col)
			var reflect := Vector3(-1, 1, 1)
			_face(old[-1], old[-1]*reflect, section[-1]*reflect, section[-1], _timber)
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
	var tint := _timber.darkened(0.135)
	var dz := last.z-first.z
	var steps := maxi(1,roundi(dz/3.44))
	for side: float in SIDES:
		var a := first * Vector3(side,1,1)
		var b := last * Vector3(side,1,1)
		if idx<6 or idx>10:
			_rod(a,b,0.16,RIM,4)
			_rod(a+Vector3.UP*0.9,b+Vector3.UP*0.9,0.067,LIGHT,4)
			for j in steps:
				var foot := a.lerp(b,float(j)/steps)
				_box(foot+Vector3.UP*0.45,Vector3(0.13,0.95,0.13),STEEL)
		for j in range(1,ceili(minf(first.x,last.x)/1.21)):
			var x := side*j*1.21
			_face(Vector3(x-0.04,first.y+0.04,first.z),Vector3(x-0.04,last.y+0.04,last.z),
				Vector3(x+0.04,last.y+0.04,last.z),Vector3(x+0.04,first.y+0.04,first.z),tint)
		if idx in [3,5,6,9,11,12]:
			var mooring := a.lerp(b,0.56)
			mooring.x -= side*1.24
			_box(mooring+Vector3.UP*0.18,Vector3(0.94,0.36,2.33),RIM)
			for s: float in SIDES:
				_drum(mooring+Vector3(0,0.31,s*0.65),0.28,0.64,DARK,6)
				_drum(mooring+Vector3(0,0.93,s*0.65),0.39,0.1,LIGHT,6)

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
			_box(Vector3(side*18.11,14.94,z),Vector3(0.1,0.77,0.13), STEEL)
			_box(Vector3(side*16.62,16.07,z),Vector3(0.38,0.16,0.38), Color("ffd589"))
		_box(Vector3(side*18.1,15.31,0),Vector3(0.1,0.11,246), LIGHT)
		for z in [-74,-61,63,76]:
			_boat(Vector3(side*15.94,11.34,z), 1.0)
		for z in [-115,-48,52,114]:
			_rod(Vector3(side*17.4,13.8,z),Vector3(side*21.4,20,z),0.13,LIGHT)
		for z in [-93,-44,42,91]:
			_box(Vector3(side*18.34,13.23,z),Vector3(4.4,1.86,9.4), _tint)
			_box(Vector3(side*18.64,14.25,z),Vector3(4.8,0.41,9.78), RIM)
	for z in [99,89,79,69,59]:
		for side: float in SIDES:
			_box(Vector3(side*15.6,16.13,z),Vector3(1.57,0.35,0.71),DARK)
			_box(Vector3(side*15.6,16.33,z),Vector3(1.15,0.07,0.39),COPPER)
	for z in [-126.5,126.5]:
		for j in range(-7,8):
			_box(Vector3(j*2.1,15.32,z+signf(z)*0.55),Vector3(1.06,0.83,0.17),BONE)
	for side: float in SIDES:
		_box(Vector3(side*15.26,15.66,127.21),Vector3(1.81,0.42,0.27), Color("f0422d"))
	for omitted in range(-1,5):
		_begin("wires",Vector3.ZERO)
		for index in 5:
			if index != omitted:
				var z := 99.0-index*10.0
				_rod(Vector3(-15.21,16.13,z), Vector3(15.21,16.13,z),0.085,BLACK,6)
	# Starboard island, high bridge, angled stack and radar.
	var c := Vector3(15.6,16,-8.0)
	_begin("bridge", c)
	_zone("bridge", c+Vector3(0,7.7,0), Vector3(7.2,15.4,31.0))
	# Recess the bridge footing into the slab instead of sharing deck depth.
	_box(c+Vector3(0,2.84,0),Vector3(6.9,6.32,31),_tint)
	for level in 3:
		_windows(c+Vector3(0,7.0+level*2.3,-8.1+level*1.1), 7.1-level*0.43,2.21,14.1-level*1.76)
	_box(c+Vector3(0,8.18,12),Vector3(6.3,4.35,6.3),STEEL)
	_rangefinder(c+Vector3(0,10.4,12),0.73)
	_rangefinder(c+Vector3(0,12.87,-9.39),0.74)
	_mast(c+Vector3(0,11,-2.0),1.0)
	_begin("engine", c+Vector3(0,5,5))
	_stack(c+Vector3(0,5,5), 3.3, 11.0)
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

func _windows(p: Vector3, w: float, h: float, d: float) -> void:
	_box(p, Vector3(w, h, d), STEEL)
	_box(p+Vector3.UP*h*0.16, Vector3(w+0.12,h*0.34,d+0.12), GLASS)
	_box(p+Vector3.UP*h*0.47, Vector3(w+0.45,h*0.12,d+0.45), LIGHT)
	for s: float in SIDES:
		for i in range(-3,4):
			_box(p+Vector3(i*w*0.146,h*0.16,s*(d+0.15)*0.5),Vector3(0.13,h*0.52,0.2), LIGHT)
			_box(p+Vector3(s*(w+0.15)*0.5,h*0.16,i*d*0.146),Vector3(0.2,h*0.52,0.13), LIGHT)

func _rangefinder(p: Vector3, s: float) -> void:
	_drum(p,1.7*s,2.45*s, RIM)
	_drum(p+Vector3.UP*2.18*s,2.04*s,1.31*s, STEEL,10,1.6*s)
	_box(p+Vector3.UP*2.7*s, Vector3(10.67,1.16,1.46)*s, LIGHT)
	for sign_: float in SIDES:
		_box(p+Vector3(4.86*sign_,2.73,-0.48)*s,Vector3(1.48,1.55,1.97)*s, STEEL)
		_box(p+Vector3(4.86*sign_,2.73,-1.5)*s,Vector3(0.94,0.55,0.19)*s, GLASS)

func _mast(p: Vector3, s: float) -> void:
	var head := p + Vector3.UP*11.3*s
	_rod(p,p+Vector3.UP*12.5*s,0.47*s,RIM,6,0.18*s)
	for side: float in SIDES:
		_rod(p+Vector3(side*2,-1.3,0)*s,head,0.17*s,STEEL,5)
		_rod(p+Vector3(side*4.8,5,0)*s,head,0.047*s,DARK,4)
		_rod(p+Vector3(side*2,-1.3,0)*s,p+Vector3(side*7,7,0)*s,0.04*s,BLACK,4)
	for j in 3:
		_box(p+Vector3.UP*(5+j*2.16)*s,Vector3(10-j*1.65,0.21,0.31)*s,LIGHT)
	_box(head,Vector3(1.95,0.29,1.95)*s,STEEL)
	var top := head + Vector3.UP*1.15*s
	_begin("radar",top)
	for i in range(-4,5):
		_box(top+Vector3(i*0.67,0,0)*s,Vector3(0.13,2.03,0.19)*s,DARK)
	for i in range(-1,2):
		_box(top+Vector3(0,i*0.94,0)*s,Vector3(5.49,0.13,0.23)*s,LIGHT)

func _stack(p: Vector3, r: float, h: float) -> void:
	var top := p+Vector3(0,h,h*0.14)
	_rod(p,top,r,_tint,12,r*0.92)
	for f: float in [0.21,0.61,0.78]:
		var q := p.lerp(top,f)
		_drum(q,r*(1.06-f*0.071),0.21,LIGHT,12)
	_rod(p.lerp(top,0.81),top+Vector3.UP*0.16,r*0.971,BLACK,12,r*0.95)
	_drum(top+Vector3.UP*0.12,r*0.75,0.22,Color("131619"))
	for side: float in SIDES:
		_rod(p+Vector3(side*r,0,0),top+Vector3(side*r,0,0),r*0.084,STEEL,5)

func _boat(p: Vector3, s: float) -> void:
	_box(p,Vector3(1.94,0.98,6.96)*s,BONE)
	_box(p+Vector3.UP*0.54*s, Vector3(1.69,0.34,6.3)*s, Color("776958"))
	for i in range(-2,3):
		_box(p+Vector3(0,0.73,i*1.22)*s,Vector3(1.88,0.15,0.37)*s,BONE)
	for side: float in SIDES:
		_box(p+Vector3(0,0.11,side*3.87)*s,Vector3(1.17,0.76,1.09)*s,BONE)
		_rod(p+Vector3(0,-1.9,side*2.2)*s,p+Vector3(0,-0.39,side*2.2)*s,0.21*s,DARK)

func _aa_mount(p: Vector3, s: float, side: float) -> void:
	_zone("aa",p+Vector3.UP*1.14*s, Vector3(4.44,2.44,4.38)*s)
	_drum(p,2.05*s,0.47*s, STEEL,8)
	_drum(p+Vector3.UP*0.45*s,1.82*s,0.15*s, DARK,8)
	_box(p+Vector3.UP*1.21*s, Vector3(1.9,1.32,1.52)*s,RIM)
	_box(p+Vector3(side*0.72,1.34,0)*s, Vector3(0.31,1.63,2.87)*s,LIGHT)
	for j in [-1,0,1]:
		var a := p+Vector3(side*0.4,1.68,j*0.46)*s
		_rod(a,a+Vector3(side*2.45,1.45,0)*s,0.13*s,BLACK,4)

func _secondary(p: Vector3, s: float, side: float) -> void:
	_zone("guns",p+Vector3.UP*1.63*s,Vector3(4.8,3.36,5.07)*s)
	_drum(p,2.41*s,0.68*s,DARK)
	_box(p+Vector3.UP*1.67*s,Vector3(4.23,2.11,4.34)*s,STEEL)
	_box(p+Vector3.UP*2.92*s,Vector3(3.56,0.5,3.88)*s,LIGHT)
	for j: float in SIDES:
		var a := p + Vector3(1.87*side,1.78,j*0.7)*s
		_rod(a, a+Vector3(5.31*side,1.41,0)*s,0.2*s,DARK,6,0.12*s)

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

func _turret(z: float, raised: bool, s: float, count: int) -> void:
	var side := signf(z)
	var p := Vector3(0,_height,z)
	var h := 5.4*s if raised else 0.0
	_begin("guns", p, PI if side > 0 else 0.0)
	_zone("guns",p+Vector3.UP*(h+5.82*s)*0.5, Vector3(12.53*s,h+5.82*s,13.5*s))
	_drum(p+Vector3.DOWN*0.15,6.16*s,h+1.26*s,RIM,12)
	var base := p+Vector3.UP*(h+s)
	_drum(base,6.32*s,0.67*s,DARK,12)
	_drum(base+Vector3.UP*0.58*s,6.61*s,3.52*s,STEEL,8,5.92*s)
	_box(base+Vector3(0,2.3,0.6*side)*s, Vector3(10.63,3.61,10.5)*s, STEEL)
	_box(base+Vector3(0,4.17,0.61*side)*s, Vector3(10.21,0.29,10.13)*s,LIGHT)
	_box(base+Vector3(0,2.51,-3.18*side)*s,Vector3(13.11,1.55,2.22)*s, RIM)
	for j: float in SIDES:
		_box(base+Vector3(j*5.98,2.72,-2.01*side)*s,Vector3(0.83,0.67,0.4)*s,GLASS)
		_drum(base+Vector3(j*2.9,4.25,-2.63*side)*s,0.84*s,0.45*s, STEEL,6)
	for i in count:
		var root := base + Vector3((i - (count-1)*0.5)*2.93,2.01,5.34*side)*s
		var muzzle := root + Vector3(0,2.51,16.48*side)*s
		_rod(root,muzzle,0.58*s,DARK,7,0.36*s)
		_rod(root,root.lerp(muzzle,0.14),1.07*s,Color("b4ad99"),7,0.67*s)
		_rod(root.lerp(muzzle,0.12),root.lerp(muzzle,0.37),0.68*s,RIM,7,0.61*s)
		var tip := muzzle+Vector3(0,0,side*0.13)*s
		_rod(root.lerp(muzzle,0.96),tip,0.39*s,BLACK,7)
		_muzzle_offset += (tip-p)/count

func _torpedo_bank(side: float) -> void:
	# Triple tubes under the aft director, clear of the swivel guns.
	var seat := Vector3(side*_beam*0.398,_height+1.0,_length*0.145)
	var across := Vector3.RIGHT*side*_beam
	_box(seat,Vector3(_beam*0.227,0.28,2.9),RIM)
	for i in range(-1,2):
		var tube := seat+Vector3(0,0.51,i*0.89)
		_rod(tube-across*0.107,tube+across*0.118,0.365,STEEL,8)
		_rod(tube+across*0.114,tube+across*0.122,0.397,DARK,8)
		_rod(tube+across*0.122,tube+across*0.123,0.308,BLACK,8)
	for t in [-0.05,0.06]:
		_box(seat+across*t+Vector3.UP*0.93,Vector3(0.16,0.16,2.71),LIGHT)

func _surface_ship() -> void:
	var bb := _style == "battleship"
	var dd := _style == "destroyer"
	var s := _scale
	var k := 1.0 if bb else (0.56 if dd else 0.77)
	var deck := Vector3.UP*_height
	var top := deck + Vector3.UP*4.41*k
	var super_len := _length*0.339
	_after_deck(deck,k,dd)
	_box(deck+Vector3.UP*2.18*k,Vector3(19.42*s,4.4*k,super_len), _tint)
	_box(top,Vector3(20.22*s,0.37*k,super_len+0.64),RIM)
	_zone("engine",deck+Vector3.UP*2.15*k,Vector3(19.42*s,4.4*k,super_len))
	for side: float in SIDES:
		_box(Vector3(side*_beam*0.477,_height+0.13,0), Vector3(0.18,0.34,_length*0.46), LIGHT)
		_box(Vector3(side*_beam*0.477,_height+0.94,0), Vector3(0.095,0.075,_length*0.46), STEEL)
		for i in range(-7,8):
			_box(Vector3(side*_beam*0.477,_height+0.5,i*_length*0.0325),Vector3(0.13,0.96,0.13), STEEL)
		for z: float in [-0.415,0.395]:
			var p := Vector3(side*_beam*0.137,_height,z*_length)
			_drum(p,1.1*k,1.12*k,RIM,7)
			_drum(p+Vector3.UP*1.09*k,1.25*k,0.26*k,DARK,7)
			if z < 0:
				_rod(p+Vector3.UP*0.27,p+Vector3(-side*_beam*0.093,1.27,-_length*0.063),0.15*k,BLACK)
		if not dd:
			_boat(deck+Vector3(11.87*s,2.41*k,3.5)*Vector3(side,1,1),k)
			_boat(deck+Vector3(side*11.87*s,2.41*k,15.2*k),k)
		# Splinter shields and the inclined transition into the upper deck.
		var shoulder := top+Vector3(side*7.1*s,0,-super_len*0.5)
		_rod(shoulder,shoulder+Vector3(0,-3.71,-6.11)*k,0.94*k,STEEL,4)
		for i in range(-4,5):
			var point := deck+Vector3(side*9.74*s,2.72*k,i*super_len*0.104)
			_box(point,Vector3(0.15,0.58,1.77)*k,GLASS)
		for z: float in [-0.28,-0.189,0.189,0.272]:
			var point := deck+Vector3(side*8.82*s,0.0,z*_length)
			_box(point+Vector3.UP*0.45*k,Vector3(2.27,0.87,4.16)*k,RIM)
			_box(point+Vector3.UP*0.95*k,Vector3(2.51,0.21,4.47)*k,LIGHT)
			for m in range(-2,3):
				_box(point+Vector3(0,1.08,m*0.68)*k,Vector3(1.81,0.11,0.35)*k,DARK)
	# Sloping after mast, boat derricks and secondary director.
	var rear := top+Vector3.BACK*_length*0.123
	_box(rear+Vector3.UP*1.65*k,Vector3(10,3.41,8.4)*k,STEEL)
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
	_drum(bridge,6.0*k,5.96*k,_tint,10,5.1*k)
	for i in floors:
		var point := bridge + Vector3(0,5.6+2.52*i,i*0.55)*k
		var extent := 13.07-i*0.82
		if i == 0 or i == floors-1 or (bb and i==3):
			_windows(point,extent*k,2.48*k,extent*0.78*k)
		else:
			_box(point, Vector3(extent*0.85,2.48,extent*0.73)*k, STEEL)
		_box(point+Vector3.UP*1.17*k, Vector3(extent+1.81,0.31,extent*0.9)*k,RIM)
	var high := bridge + Vector3(0,4.37+2.52*floors,(floors-1)*0.55)*k
	_rangefinder(high, k)
	_mast(high+Vector3(0,1.1,2.78)*k, k)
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
	var pennant := pole+Vector3(0,5.4,1.77)*k
	_box(pennant,Vector3(0.08,2.1,3.54)*k,BONE)
	_rod(pennant-Vector3.RIGHT*0.073,pennant+Vector3.RIGHT*0.073,0.65*k,RED,12)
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
