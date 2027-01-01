extends Node3D
const Flight = preload("res://flight.gd")
## Original carrier aircraft. SI dimensions, -Z forward. The airfoil tables
## control both the external skin and the position of markings on the wings.
## All fixed parts share a single draw call. Repeated aircraft reuse meshes.

const NAVY := Color("294966")
const BLUE := Color("547999")
const BELLY := Color("c2ced0")
const DARK := Color("162635")
const METAL := Color("a8b1ac")
const STEEL := Color("596872")
const BLACK := Color("161d24")
const WHITE := Color("ede9d7")
const AMBER := Color("efb943")
const ROUND := Color("b72822")
const MARK := Color("142e4c")
const GREEN := Color("3f574e")
const GREY := Color("bac2ae")
const GLASS := Color("285067")
const CROSS := [0.0, 0.045, 0.14, 0.31, 0.55, 0.78, 1.0]
const THICK := [0.0, 0.041, 0.059, 0.066, 0.053, 0.032, 0.004]

static var _cache: Dictionary = {}
static var _paints: Dictionary = {}
static var _lacquer:ImageTexture
var _v := PackedVector3Array()
var _n := PackedVector3Array()
var _c := PackedColorArray()
var _i := PackedInt32Array()
var _type: String
var _player: bool
var _twin: bool
var japanese: bool
var east:=false
const EasternModel=preload("res://east_plane_model.gd")
var _east:EasternModel
var variant := 0  # 0 fighter, 1 dive bomber, 2 torpedo bomber
var _skin: Color
var _bottom: Color
var _seam: Color
var _wing: Array
var _tail: Array
var _props: Array[Node3D] = []
var _discs: Array[Node3D] = []
var _gear: Array[Node3D] = []
var _wheels: Array[Node3D] = []
var _sliders: Array[Node3D] = []
var _doors: Array[Node3D] = []
var _links: Array[Node3D] = []
var _ram: Node3D
var _piston: Node3D
var _simulated_gear := false
var _ailerons: Array[Node3D] = []
var _flaps: Array[Node3D] = []
var _brakes: Array[Node3D] = []
var _elevators: Array[Node3D] = []
var _rudder: Node3D
var _rudder_jammed := false
var _hook: Node3D
var _cargo := {"rocket": [], "bomb": [], "torpedo": []}
var _damage := {}
var _prop_phase := 0.0
var _last_t := -1.0

static func _model_key(kind:String, jp:bool, design:int)->String:
	return kind + ("_jp_" if jp else "_us_") + (str(design)+"_" if design!=0 else "")

static func ready_for_launch(jp:bool, design:int,is_east:=false)->bool:
	return _cache.has(("east_" if is_east else "")+_model_key("player",jp,design)+"airframe")

func build(kind: String, swap_sides: bool = false, aircraft_variant: int = 0) -> void:
	# The role selects the animated parts. The nation selects the airframe.
	_player = kind == "player"
	_twin = kind == "bomber"
	japanese = swap_sides == _player
	variant = aircraft_variant if _player and aircraft_variant in [1,2] else 0
	_type = _model_key(kind, japanese, variant)
	if east:
		# Both teams fly the same articulated rigs as the player's aircraft.
		# The second argument is the actual German flag in the eastern theatre.
		_player=true
		_twin=false
		japanese=swap_sides
		variant=1 if aircraft_variant==1 or kind=="bomber" else 0
		_type="east_"+_model_key("player",japanese,variant)
		_east=EasternModel.new(japanese,variant)
	_skin = (GREEN if _player or _twin else GREY) if japanese else NAVY
	if variant != 0:
		if variant == 1:
			_skin = Color("53674b") if japanese else Color("365d7c")
		else:
			_skin = Color("2a524a") if japanese else Color("243e57")
	_bottom = Color("d0d0bf") if japanese else BELLY
	_seam = _skin.darkened(0.29)
	if east:_east.configure(self)
	else:_configure()
	if _player:
		# The two-panel inboard flap turns around one straight pin. Align
		# the shared station with that axis so the centre cannot orbit it.
		var a:Vector4=_wing[1]
		var b:Vector4=_wing[3]
		var middle:Vector4=_wing[2]
		var datum:=a.lerp(b,(middle.x-a.x)/(b.x-a.x))
		middle.w=datum.w
		middle.z=datum.z+(datum.y-middle.y)*(1.0-CROSS[5])/CROSS[5]
		_wing[2]=middle
	if not _cached("airframe"):
		if east:
			_east.body(self)
			_gear_bays()
		elif _twin:
			_bomber_body()
		else:
			_fighter_body()
			if _player: _gear_bays()
		for sign_x in [-1.0, 1.0]:
			_wing_skin(_wing, sign_x, false)
			_wing_skin(_tail, sign_x, true)
			if east:_east.markings(self,sign_x)
			else:_markings(sign_x)
	_part("airframe")
	if east:
		_prop(Vector3(0,0,_east.nose),_east.radius)
	elif _twin:
		_prop(Vector3(-3.14, 0.1, -3.38), 1.88)
		_prop(Vector3(3.14, 0.1, -3.38), 1.88)
	else:
		_prop(Vector3(0, 0, -4.21), 1.49)
	if _player:
		_surfaces()
		_landing_gear()
		_stores()
		_scars()

static func _finish_map()->ImageTexture:
	if _lacquer==null:
		# A shallow variation in gloss above the painted metal. Project
		# in part space so the texture follows the hinged controls.
		var noise:=FastNoiseLite.new()
		noise.seed=470
		noise.frequency=.069
		noise.fractal_octaves=4
		var data:=noise.get_seamless_image(128,128).get_data()
		for i in data.size():data[i]=144+roundi(data[i]*.42)
		var coat:=Image.create_from_data(128,128,false,Image.FORMAT_L8,data)
		coat.generate_mipmaps()
		_lacquer=ImageTexture.create_from_image(coat)
	return _lacquer

func stabilize_player_shading(high:=false) -> void:
	# The chase camera can resolve several screen pixels per shadow texel.
	# Keep the moving shadow grid off the local model without changing the
	# shared wingman meshes, their materials or the silhouette cast on deck.
	var overrides := {}
	for part in get_children():
		if not part is MeshInstance3D: continue
		var paint:StandardMaterial3D = part.mesh.surface_get_material(0)
		if not overrides.has(paint):
			var local_paint:StandardMaterial3D = paint.duplicate()
			local_paint.disable_receive_shadows = true
			if high and paint.transparency==BaseMaterial3D.TRANSPARENCY_DISABLED:
				local_paint.roughness_texture=_finish_map()
				local_paint.roughness=.53
				local_paint.metallic=.17
				local_paint.uv1_triplanar=true
				local_paint.uv1_scale=Vector3.ONE*.62
				local_paint.uv1_triplanar_sharpness=2.2
				local_paint.texture_filter=BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			elif high:
				local_paint.roughness=.24
				local_paint.metallic=.05
			overrides[paint] = local_paint
		part.material_override = overrides[paint]

func pose(t: float, rpm: float, gear: float, hook: float, flaps: float, roll_input: float, pitch_input: float, stores: Dictionary, damaged: Dictionary) -> void:
	var dt := clampf(t - _last_t, 0.0, 0.12) if _last_t >= 0 else 0.0
	_last_t = t
	_prop_phase = fposmod(_prop_phase + dt * rpm * 68.0, TAU)
	for k in _props.size():
		_props[k].rotation.z = _prop_phase + k * 0.52
		_props[k].visible = rpm < 0.43
		_discs[k].visible = rpm >= 0.43
		_discs[k].rotation.z = _prop_phase * 0.29 + k * 0.52
	if not _player:
		return
	# Escort aircraft use the shared pose interface. The player supplies
	# contact state in set_undercarriage() on every physics tick.
	if not _simulated_gear:
		var rest:=Vector3(0.11,0.11,0.065) if position.y<=Flight.HEIGHT else Vector3.ZERO
		_gear_pose(gear,rest,Vector3.ZERO,lerpf(Flight.HOOK_UP,Flight.HOOK_DOWN,hook))
	_rudder_jammed = damaged.get("tail",1.0) <= 0.0
	for side in 2:
		var health: float = damaged.get("left" if side == 0 else "right", 1.0)
		var deflect := 0.36 * roll_input * (1.0 if side == 0 else -1.0)
		_hinge(_ailerons[side],deflect if health > 0.0 else 1.04)
		_hinge(_flaps[side],flaps * 0.74 if health > 0.0 else 0.49)
		if variant == 1 and not east:
			# Split flaps in flight. With the gear extended only the lower
			# leaf moves, preserving lift for the approach.
			_hinge(_brakes[side],-flaps * (1.0-gear) * 0.92 if health > 0.0 else 0.0)
		_hinge(_elevators[side],-pitch_input * 0.43 if damaged.get("tail", 1.0) > 0.0 else 0.78)
	for key in _cargo:
		for k in _cargo[key].size():
			_cargo[key][k].visible = k >= _cargo[key].size() - int(stores.get(key, 0))
	for zone in _damage:
		_damage[zone].visible = damaged.get(zone, 1.0) < 0.80

func _hinge(part: Node3D, angle: float) -> void:
	part.basis = Basis(part.get_meta("hinge_axis"),angle)

func set_rudder(angle: float) -> void:
	# Mechanical position, in radians. A failed linkage stays where it jammed.
	if _rudder != null and not _rudder_jammed:
		_hinge(_rudder,angle)

func _cached(id: String) -> bool:
	return _cache.has(_type + id)

func _part(id: String, at := Vector3.ZERO, transparent := false) -> MeshInstance3D:
	var key := _type + id
	if not _cache.has(key):
		if not _paints.has(transparent):
			var mat := StandardMaterial3D.new()
			mat.vertex_color_use_as_albedo = true
			mat.vertex_color_is_srgb = true
			mat.roughness = 0.44
			mat.metallic = 0.13
			if transparent:
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			_paints[transparent] = mat
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _v
		arrays[Mesh.ARRAY_NORMAL] = _n
		arrays[Mesh.ARRAY_COLOR] = _c
		arrays[Mesh.ARRAY_INDEX] = _i
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, _paints[transparent])
		_cache[key] = mesh
		_v = PackedVector3Array()
		_n = PackedVector3Array()
		_c = PackedColorArray()
		_i = PackedInt32Array()
	var part := MeshInstance3D.new()
	part.mesh = _cache[key]
	part.name = id
	part.position = at
	# Once the whole aircraft is only a few pixels wide keep its complete
	# silhouette, but cull subpixel landing gear, stores and propeller parts.
	if _player and id not in ["airframe","Rudder"] and not id.begins_with("Flap") and not id.begins_with("Aileron") and not id.begins_with("Elevator"):
		part.visibility_range_end=1150.0
		part.visibility_range_end_margin=55.0
	if transparent:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part, true)
	return part

# Godot uses clockwise front faces. Give each patch its exterior direction
# explicitly so mirrored port and starboard geometry culls consistently.
func _face(a: Vector3, b: Vector3, c: Vector3, color: Color, hint: Vector3) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 0.00000000000001:
		return
	if n.dot(hint) < 0:
		var swap := c
		c = b
		b = swap
		n = -n
	n = n.normalized()
	var j := _v.size()
	for p in [a, b, c]:
		_v.append(p)
		_n.append(n)
		_c.append(color)
	_i.append_array(PackedInt32Array([j,j+1,j+2]))

func _patch(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3) -> void:
	var j := _v.size()
	for p in [a,b,c,d]:
		_v.append(p)
		_c.append(color)
	for n in [na,nb,nc,nd]:
		_n.append(n)
	if (c-a).cross(b-a).dot(na+nb+nc+nd) >= 0:
		_i.append_array(PackedInt32Array([j,j+1,j+2,j,j+2,j+3]))
	else:
		_i.append_array(PackedInt32Array([j,j+2,j+1,j,j+3,j+2]))

func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,color:Color,hint:Vector3) -> void:
	var n := (c-a).cross(b-a).normalized()
	if n.is_zero_approx():
		_face(a,c,d,color,hint)
		return
	if n.dot(hint) < 0:
		n = -n
	_patch(a,b,c,d,color,n,n,n,n)

func _box(center: Vector3, size: Vector3, color: Color) -> void:
	for axis in [Vector3.RIGHT,Vector3.UP,Vector3.BACK]:
		var u := Vector3(axis.y,axis.z,axis.x) * size * 0.5
		var v := Vector3(axis.z,axis.x,axis.y) * size * 0.5
		for s in [-1.0,1.0]:
			var p: Vector3 = center + axis * size * 0.5 * s
			_quad(p-u-v,p+u-v,p+u+v,p-u+v,color,axis*s)

func _tube(a: Vector3,b: Vector3,r1: float,r2: float,color: Color,steps := 8,cap := true) -> void:
	var axis := (b-a).normalized()
	var u := axis.cross(Vector3.UP if absf(axis.y)<0.9 else Vector3.BACK).normalized()
	var v := axis.cross(u)
	var slope := axis * ((r1-r2) / maxf((b-a).length(),0.0001))
	for j in steps:
		var th := TAU * j / steps
		var th2 := TAU * (j+1) / steps
		var e := u * cos(th) + v * sin(th)
		var f := u * cos(th2) + v * sin(th2)
		var n1 := (e+slope).normalized()
		var n2 := (f+slope).normalized()
		_patch(a+e*r1,a+f*r1,b+f*r2,b+e*r2,color,n1,n2,n2,n1)
		if cap:
			_face(a,a+e*r1,a+f*r1,color,-axis)
			_face(b,b+e*r2,b+f*r2,color,axis)

func _rod(a:Vector3,b:Vector3,r:float,color:Color,n:=6) -> void:
	_tube(a,b,r,r,color,n,false)

# Cross section = (Z, centre Y, X radius, Y radius).
func _loft(table: Array, x: float, color: Color, steps: int, camouflage := false) -> void:
	for j in table.size()-1:
		var a: Vector4 = table[j]
		var b: Vector4 = table[j+1]
		var da: Vector4 = b - table[maxi(0,j-1)]
		var db: Vector4 = table[mini(table.size()-1,j+2)] - a
		for k in steps:
			var u := Vector2.from_angle(TAU*k/steps)
			var v := Vector2.from_angle(TAU*(k+1)/steps)
			var tint := color
			if camouflage:
				if east:
					tint=_east.paint(self,a.x,(u+v)*0.5)
				elif (u.y+v.y) * 0.5 < -0.51:
					tint = _bottom
				elif not japanese and (u.y+v.y) * 0.5 < 0.27:
					tint = BLUE
			_patch(_ring(a,x,u),_ring(a,x,v),_ring(b,x,v),_ring(b,x,u),tint,
				_rnormal(a,u,da),_rnormal(a,v,da),_rnormal(b,v,db),_rnormal(b,u,db))

func _ring(q: Vector4,x: float,p: Vector2) -> Vector3:
	return Vector3(x + p.x*q.z,q.y + p.y*q.w,q.x)

func _rnormal(q: Vector4,p: Vector2,d: Vector4) -> Vector3:
	var n := Vector3(p.x*q.w,p.y*q.z,0.0)
	n.z = -(n.x*d.z*p.x + n.y*(d.y + d.w*p.y))/maxf(0.0001,d.x)
	return n.normalized()

func _band(q: Vector4, thickness: float, color: Color) -> void:
	var a := q+Vector4(-thickness*0.5,0.0,0.008,0.008)
	_loft([a,a + Vector4(thickness,0,0,0)],0,color,20)

# Wing stations = (half span X, leading Z, trailing Z, datum Y).
func _configure() -> void:
	if _twin and not japanese:
		# Straight inner panel, descending outboard panels and endplate fins.
		_wing = [Vector4(0,-2.68,2.38,0.22),Vector4(3.12,-2.53,2.14,0.41),
			Vector4(8.28,-1.84,1.20,0.30),Vector4(10.11,-1.51,0.83,0.26),
			Vector4(10.44,-1.36,0.66,0.25),Vector4(10.51,-1.23,0.51,0.25)]
		_tail = [Vector4(0,5.47,8.58,0.71),Vector4(3.24,5.91,8.51,0.76),
			Vector4(4.42,6.22,8.35,0.78),Vector4(4.58,6.32,8.25,0.78)]
	elif _twin:
		_wing = [Vector4(0,-2.8,2.43,0),Vector4(3.12,-2.53,2.23,0.1),Vector4(8.8,-1.34,1.85,0.53),Vector4(11.2,-0.64,1.5,0.79),Vector4(11.63,-0.13,1.23,0.86),Vector4(11.78,0.42,0.65,0.90)]
		_tail = [Vector4(0,5.7,8.5,0.52),Vector4(3.9,6.65,8.24,0.73),Vector4(4.37,7.28,8.06,0.78),Vector4(4.45,7.55,7.7,0.79)]
	elif not japanese:
		_wing = [Vector4(0,-2.27,1.54,-0.36),Vector4(0.88,-2.18,1.41,-0.37),Vector4(2.1,-1.96,1.21,-0.30),Vector4(3.37,-1.73,1.01,-0.18),Vector4(5.82,-1.26,0.61,0.09),Vector4(6.22,-1.15,0.49,0.135),Vector4(6.43,-0.92,0.28,0.153),Vector4(6.54,-0.62,0.02,0.168),Vector4(6.57,-0.35,-0.22,0.171)]
		_tail = [Vector4(0,3.41,5.56,0.30),Vector4(0.45,3.54,5.49,0.32),Vector4(2.31,4.08,5.25,0.43),Vector4(2.52,4.20,5.15,0.45),Vector4(2.68,4.46,4.95,0.465),Vector4(2.72,4.69,4.73,0.47)]
	elif _player:
		# A shorter, rounded wing with more dihedral. Keep the flap and
		# aileron hinge breaks at indices 1, 3 and 4 on both deck aircraft.
		_wing = [Vector4(0,-2.36,1.41,-0.39),Vector4(0.88,-2.24,1.31,-0.39),
			Vector4(2.1,-1.89,1.19,-0.32),Vector4(3.23,-1.59,1.07,-0.15),
			Vector4(5.02,-1.13,0.87,0.13),Vector4(5.52,-0.99,0.75,0.21),
			Vector4(5.86,-0.71,0.54,0.26),Vector4(6.04,-0.38,0.19,0.29),
			Vector4(6.08,-0.14,-0.04,0.30)]
		_tail = [Vector4(0,3.53,5.53,0.23),Vector4(0.45,3.63,5.49,0.26),
			Vector4(1.97,4.00,5.35,0.38),Vector4(2.27,4.17,5.27,0.42),
			Vector4(2.42,4.43,5.08,0.44),Vector4(2.49,4.64,4.82,0.45)]
	else:
		_wing = [Vector4(0,-2.29,1.33,-0.38),Vector4(2.59,-1.71,1.14,-0.19),Vector4(5.42,-1.0,0.7,0.11),Vector4(5.82,-0.71,0.49,0.16),Vector4(6.0,-0.33,0.09,0.19),Vector4(6.02,-0.18,-0.1,0.20)]
		_tail = [Vector4(0,3.53,5.53,0.23),Vector4(1.99,4.0,5.35,0.38),Vector4(2.37,4.30,5.16,0.43),Vector4(2.49,4.64,4.82,0.45)]
	if variant != 0:
		_strike_planform()

func _strike_planform() -> void:
	# Keep the wheel wells and fuselage join. All outer stations are new
	# so flaps, ailerons, fold lines and painted panels follow the new foil.
	_wing.resize(2)
	if variant == 1:
		if japanese:
			_wing.append_array([Vector4(2.1,-2.06,1.43,-0.33),Vector4(3.82,-1.78,1.42,-0.16),
				Vector4(5.86,-1.31,1.17,0.19),Vector4(6.36,-1.12,1.02,0.27),
				Vector4(6.78,-0.84,0.77,0.33),Vector4(7.01,-0.45,0.41,0.36),Vector4(7.07,-0.09,0.07,0.37)])
		else:
			_wing.append_array([Vector4(2.1,-2.14,1.46,-0.33),Vector4(3.96,-1.98,1.49,-0.18),
				Vector4(6.62,-1.18,0.92,0.18),Vector4(7.06,-1.04,0.82,0.24),
				Vector4(7.25,-0.85,0.60,0.27),Vector4(7.31,-0.64,0.32,0.28),Vector4(7.32,-0.25,-0.08,0.28)])
	else:
		if japanese:
			_wing.append_array([Vector4(2.1,-2.18,1.57,-0.35),Vector4(4.24,-1.93,1.61,-0.17),
				Vector4(7.06,-1.26,1.12,0.26),Vector4(7.52,-1.12,1.02,0.32),
				Vector4(7.81,-0.79,0.76,0.36),Vector4(7.96,-0.42,0.45,0.38),Vector4(8.01,-0.08,0.09,0.39)])
		else:
			_wing.append_array([Vector4(2.1,-2.22,1.65,-0.34),Vector4(4.48,-2.17,1.79,-0.23),
				Vector4(7.72,-1.38,0.97,0.15),Vector4(8.19,-1.25,0.85,0.21),
				Vector4(8.34,-1.12,0.74,0.23),Vector4(8.38,-0.94,0.53,0.24),Vector4(8.39,-0.33,-0.02,0.24)])
	for i in range(2,_tail.size()):
		var tip: Vector4 = _tail[i]
		tip.x *= 1.13 if variant == 1 else 1.26
		tip.y -= 0.14 if variant == 1 else 0.32
		_tail[i] = tip

func _station(table: Array, x: float) -> Vector4:
	for k in table.size()-1:
		var a: Vector4 = table[k]
		var b: Vector4 = table[k+1]
		if x <= b.x:
			return a.lerp(b,clampf((x-a.x)/(b.x-a.x),0,1))
	return table.back()

func _pt(q: Vector4, side: float, layer: float, k: int) -> Vector3:
	var ht: float = THICK[k] * (1.18 if layer > 0 else 0.82)
	return Vector3(q.x*side,q.w+(q.z-q.y)*ht*layer,lerpf(q.y,q.z,CROSS[k]))

# A negative offset projects the insignia onto the underside of the wing.
func _on(table:Array, side:float, x:float, z:float, rise := 0.009) -> Vector3:
	var q := _station(table,absf(x))
	var f := clampf((z-q.y)/(q.z-q.y),0.0,1.0)
	var k := 0
	while k < CROSS.size()-2 and f > CROSS[k+1]:
		k += 1
	var frac := inverse_lerp(CROSS[k],CROSS[k+1],f)
	var layer := -1.0 if rise < 0 else 1.0
	var p := _pt(q,side,layer,k).lerp(_pt(q,side,layer,k+1),frac)
	p.y += rise
	return p

func _end_rib(q:Vector4, side:float, normal:Vector3, origin:=Vector3.ZERO):
	_quad(_pt(q,side,1,5)-origin,_pt(q,side,-1,5)-origin,
		_pt(q,side,-1,6)-origin,_pt(q,side,1,6)-origin,_seam,normal)

func _trailing_edge(a:Vector4,b:Vector4,side:float,origin:=Vector3.ZERO):
	_quad(_pt(a,side,1,6)-origin,_pt(b,side,1,6)-origin,
		_pt(b,side,-1,6)-origin,_pt(a,side,-1,6)-origin,_seam,Vector3.BACK)

func _wing_skin(table: Array, side: float, tail: bool) -> void:
	for j in table.size()-1:
		var a: Vector4 = table[j]
		var b: Vector4 = table[j+1]
		var movable := _player and j > 0 and j <= (1 if tail else 3)
		for k in (5 if movable else 6):
			for layer in [1.0,-1.0]:
				var tint := _skin if layer > 0 else _bottom
				if east:
					if layer>0:tint=_east.panel(self,j,k,side,tail)
				elif not tail and japanese and k == 0 and j < (4 if _player else table.size()-3):
					tint = AMBER
				elif k == 5 or (_player and j == 2 and k == 3):
					tint = tint.darkened(0.055)
				_patch(_pt(a,side,layer,k),_pt(a,side,layer,k+1),_pt(b,side,layer,k+1),_pt(b,side,layer,k),tint,
					_foil_normal(table,j,side,layer,k),_foil_normal(table,j,side,layer,k+1),
					_foil_normal(table,j+1,side,layer,k+1),_foil_normal(table,j+1,side,layer,k))
		if movable:
			_quad(_pt(a,side,-1,5),_pt(a,side,1,5),_pt(b,side,1,5),_pt(b,side,-1,5),DARK,Vector3.BACK)
			# Hinge barrel behind the fixed lip. It remains in the fixed
			# mesh as the flap, aileron or elevator swings away.
			var inner:=_pt(a,side,0,5)
			var outer:=_pt(b,side,0,5)
			_tube(inner,outer,(a.z-a.y)*0.031,(b.z-b.y)*0.031,DARK,12)
		elif _player:
			if j==0: _end_rib(b,side,Vector3.RIGHT*side)
			if j==(2 if tail else 4): _end_rib(a,side,Vector3.LEFT*side)
			_trailing_edge(a,b,side)
		if _player:
			for k in 5:
				_rod(_pt(b,side,1,k),_pt(b,side,1,k+1),0.012 if j == 2 else 0.007,_seam,4)
			_rod(_pt(a,side,1,2),_pt(b,side,1,2),0.007,_seam,4)
			_rod(_pt(a,side,1,5),_pt(b,side,1,5),0.011,DARK,4)

func _foil_normal(table:Array, j:int, side:float, layer:float, k:int) -> Vector3:
	var across := _pt(table[mini(j+1,table.size()-1)],side,layer,k)-_pt(table[maxi(0,j-1)],side,layer,k)
	var back := _pt(table[j],side,layer,mini(6,k+1))-_pt(table[j],side,layer,maxi(k-1,0))
	if k == 0:
		back = Vector3.UP*layer
	return back.cross(across).normalized()*side*layer

func _surfaces() -> void:
	if not _cached("Rudder"):
		_player_fin(true)
	_rudder = _part("Rudder",_rudder_root())
	_rudder.set_meta("hinge_axis",RUDDER_AXIS.normalized())
	for s in [-1.0,1.0]:
		_flaps.append(_surface("Flap",_wing,s,1,3))
		_ailerons.append(_surface("Aileron",_wing,s,3,4))
		_elevators.append(_surface("Elevator",_tail,s,1,2))
		if variant == 1 and not east: _brakes.append(_split_brake(s))

func _split_brake(side:float) -> Node3D:
	var id := "DiveBrakeLeft" if side < 0 else "DiveBrakeRight"
	var inner := _station(_wing,1.03)
	var outer := _station(_wing,_wing[3].x-0.07)
	var a := _pt(inner,side,1,5)+Vector3.UP*0.024
	var b := _pt(outer,side,1,5)+Vector3.UP*0.024
	var pivot := (a+b)*0.5
	if not _cached(id):
		var c := _pt(inner,side,1,6)+Vector3.UP*0.022
		var d := _pt(outer,side,1,6)+Vector3.UP*0.022
		# Open slots built out of strips; the lower flap is visible through
		# them when closed, daylight and the red inside face when deployed.
		_rod(a-pivot,b-pivot,0.026,STEEL,8)
		_rod(c-pivot,d-pivot,0.015,_seam,6)
		for j in 2:
			var v := 0.04+j*0.43
			for i in 15:
				var u := i/15.0
				var start := a.lerp(b,u)-pivot
				var end := a.lerp(b,u+1.0/15)-pivot
				var tail_start := c.lerp(d,u)-pivot
				var tail_end := c.lerp(d,u+1.0/15)-pivot
				var p := start.lerp(tail_start,v)
				var q := end.lerp(tail_end,v)
				var r := end.lerp(tail_end,v+0.43)
				var t := start.lerp(tail_start,v+0.43)
				var center := (p+q+r+t)*0.25
				var corners := [p,q,r,t]
				for k in 4:
					var x: Vector3 = corners[k]
					var y: Vector3 = corners[(k+1)%4]
					var m := x.lerp(center,0.43)
					var n := y.lerp(center,0.43)
					_quad(x,y,n,m,_skin.darkened(0.17),Vector3.UP)
					_quad(x,y,n,m,Color("953427"),Vector3.DOWN)
		_quad(a.lerp(c,0.90)-pivot,b.lerp(d,0.90)-pivot,d-pivot,c-pivot,_seam,Vector3.UP)
		_quad(a.lerp(c,0.90)-pivot,b.lerp(d,0.90)-pivot,d-pivot,c-pivot,ROUND,Vector3.DOWN)
	var brake := _part(id,pivot)
	brake.set_meta("hinge_axis",(b-a).normalized()*side)
	return brake

func _surface(id:String,table:Array,side:float,start:int,end:int) -> Node3D:
	var origin := _pt(table[start],side,0,5).lerp(_pt(table[end],side,0,5),0.5)
	id += "Left" if side<0 else "Right"
	if not _cached(id):
		for j in range(start,end):
			# Give the end ribs a few millimetres of lateral clearance.
			var a: Vector4 = table[j]
			var b: Vector4 = table[j+1]
			if j==start: a=_station(table,a.x+0.006)
			if j+1==end: b=_station(table,b.x-0.006)
			for layer in [1.0,-1.0]:
				var color := _skin.darkened(0.09) if layer > 0 else _bottom
				var p := _pt(a,side,layer,5) - origin
				var q := _pt(b,side,layer,5) - origin
				var r := _pt(b,side,layer,6) - origin
				var t := _pt(a,side,layer,6) - origin
				_quad(p,q,r,t,color,Vector3.UP*layer)
				if layer > 0:
					for k in 5:
						_rod(p.lerp(q,k*0.2),t.lerp(r,k*0.2),0.006,_seam,4)
			if j==start: _end_rib(a,side,Vector3.LEFT*side,origin)
			if j+1==end: _end_rib(b,side,Vector3.RIGHT*side,origin)
			_trailing_edge(a,b,side,origin)
			_quad(_pt(a,side,1,5)-origin,_pt(a,side,-1,5)-origin,_pt(b,side,-1,5)-origin,_pt(b,side,1,5)-origin,_seam,Vector3.FORWARD)
	var part := _part(id,origin)
	var hinge := _pt(table[end],side,0,5) - _pt(table[start],side,0,5)
	part.set_meta("hinge_axis",hinge.normalized()*side)
	return part

func _fighter_body() -> void:
	var n := 20 if _player else 12
	var cowl := BLACK if japanese else _skin
	_loft([Vector4(-4.06,0,0.63,0.64),Vector4(-3.98,0,0.79,0.80),
		Vector4(-3.74,0,0.87,0.86),Vector4(-2.55,0,0.90,0.90)],0,cowl,n,not japanese)
	_loft([Vector4(-2.56,0,0.85,0.86),Vector4(-2.23,0,0.86,0.85),
		Vector4(-1.51,-0.02,0.84,0.88),Vector4(-0.45,0,0.81,0.91),
		Vector4(0.86,0.07,0.74,0.84),Vector4(2.05,0.11,0.579,0.698),
		Vector4(3.41,0.17,0.386,0.493),Vector4(4.52,0.24,0.247,0.298),
		Vector4(5.26,0.31,0.148,0.17),Vector4(5.58,0.33,0.022,0.042)],0,_skin,n,true)
	_tube(Vector3(0,0,-4.04),Vector3(0,0,-3.86),0.665,0.66,BLACK,n)
	if _player:
		for j in 14:
			var radial := Vector3(cos(TAU*j/14), sin(TAU*j/14),0)
			var p := Vector3(0,0,-4.055)
			_tube(p+radial*0.2,p+radial*0.56,0.084,0.105,STEEL,6)
			_rod(p+radial*0.28+Vector3.FORWARD*0.09,p+radial*0.5+Vector3.FORWARD*0.116,0.019,METAL)
		_loft([Vector4(-4.073,0,0.623,0.635),Vector4(-4.0,0,0.797,0.806),Vector4(-3.85,0,0.847,0.846)],0,BLACK if japanese else AMBER,n)
		for z in [-3.54,-3.18,-2.82]:
			_band(Vector4(z,0,0.887+(z+3.54)*0.019,0.879+(z+3.54)*0.028),0.014,_seam)
		_band(Vector4(-2.55,0,0.902,0.904),0.055,DARK)
		_band(Vector4(2.05,0.11,0.579,0.698),0.017,_seam)
		_band(Vector4(3.41,0.17,0.386,0.493),0.02,_seam)
		for s in [-1.0,1.0]:
			for j in 5:
				var p := Vector3(s*0.802+0.081*s*sin(PI*j*0.25),-0.37+j*0.165,-2.56)
				_tube(p,p+Vector3(s*0.08,-0.048,0.26),0.068,0.048,BLACK,6)
			_rod(Vector3(s*0.58,0.715,-3.08),Vector3(s*0.55,0.705,-1.55),0.027,_seam,4)
			_rod(Vector3(s*0.57,0.51,-1.4),Vector3(s*0.57,0.58,0.95),0.052,_skin)
			_rod(Vector3(s*0.75,0.13,-2.06),Vector3(s*0.75,0.13,0.76),0.024,DARK,4)
		if variant == 0:
			_tube(Vector3(0,0.87,0.9),Vector3(0,1.73,1.19),0.04,0.022,STEEL,5)
			# Anchor the aerial on the fixed leading panel ahead of the hinge.
			_rod(Vector3(0,1.7,1.16),Vector3(0,2.03 if japanese else 2.14,4.71),0.009,BLACK,4)
			_rod(Vector3(0,0.75,2.15),Vector3(0,1.76,1.76),0.006,BLACK,4)
	if japanese:
		_loft([Vector4(2.56,0.132,0.521,0.636),Vector4(2.82,0.144,0.483,0.596)],0,WHITE,n)
	if variant != 0:
		_strike_cockpit()
	elif japanese:
		_canopy([Vector4(-1.55,0.69,0.39,0.172),Vector4(-1.04,0.71,0.49,0.65),
			Vector4(-0.53,0.72,0.495,0.739),Vector4(-0.12,0.72,0.50,0.748),
			Vector4(0.32,0.72,0.485,0.716),Vector4(0.74,0.71,0.45,0.633),
			Vector4(1.29,0.70,0.36,0.415),Vector4(1.82,0.69,0.19,0.097)],0,_player)
	else:
		_canopy([Vector4(-1.75,0.65,0.39,0.145),Vector4(-1.16,0.64,0.53,0.711),
			Vector4(-0.7,0.67,0.56,0.755),Vector4(0.14,0.68,0.54,0.738),
			Vector4(0.63,0.69,0.50,0.613),Vector4(1.18,0.695,0.39,0.375),
			Vector4(1.66,0.69,0.267,0.129)],0,_player)
	if _player:
		_player_fin(false)
	else:
		_fin(_fin_profile(),Vector2(4.78,0.84) if japanese else Vector2(4.71,0.86),0.149)

func _strike_cockpit() -> void:
	# Stations are joined under the solid rollover hoops. The first windscreen
	# and pilot eye position remain aligned with the optical sight.
	var pilot := [Vector4(-1.72,0.65,0.39,0.15),Vector4(-1.18,0.68,0.53,0.72),
		Vector4(-0.73,0.69,0.54,0.78),Vector4(-0.14,0.70,0.53,0.78),Vector4(0.18,0.70,0.52,0.71)]
	_canopy(pilot,0,true)
	var arches := [pilot.back()]
	if variant == 1:
		# Low turtledeck and paired, staggered rear windows.
		_canopy([pilot.back(),Vector4(0.51,0.71,0.50,0.63),Vector4(0.92,0.71,0.50,0.72),
			Vector4(1.39,0.70,0.48,0.71),Vector4(1.79,0.69,0.43,0.58),
			Vector4(2.18,0.66,0.34,0.34),Vector4(2.53,0.62,0.16,0.10)],0,true)
	else:
		var obs := [pilot.back(),Vector4(0.54,0.71,0.54,0.68),Vector4(0.91,0.71,0.54,0.71),
			Vector4(1.34,0.70,0.51,0.67),Vector4(1.50,0.69,0.49,0.59)]
		_canopy(obs,0,true)
		arches.append(obs.back())
		# Raised gunner's cupola and a reinforced ring over the aft bay.
		var ring := Vector3(0,0.81,1.98)
		_tube(ring-Vector3.UP*0.27,ring,0.54,0.50,_skin,20)
		_tube(ring,ring+Vector3.UP*0.082,0.51,0.51,STEEL,20)
		_canopy([obs.back(),Vector4(1.71,0.81,0.46,0.64),Vector4(1.98,0.81,0.48,0.71),
			Vector4(2.24,0.81,0.45,0.63),Vector4(2.46,0.80,0.32,0.43),
			Vector4(2.59,0.77,0.13,0.13),Vector4(2.71,0.63,0.07,0.06)],0,true)
		for z in [-2.06,-0.41]:
			var cradle := Vector3(0,-0.78,z)
			_box(cradle,Vector3(0.68,0.12,0.15),STEEL)
			for side in [-1,1]:
				_rod(cradle+Vector3(side*0.28,0.10,0),cradle+Vector3(side*0.22,-0.12,0),0.04,METAL)
	for hoop:Vector4 in arches:
		for i in 10:
			var a := _ring(hoop,0,Vector2.from_angle(PI*i/10))
			var b := _ring(hoop,0,Vector2.from_angle(PI*(i+1)/10))
			_rod(a,b,0.052,_seam,6)
			_rod(a+Vector3.BACK*0.06,b+Vector3.BACK*0.06,0.024,STEEL,5)
	for s in [-1.0,1.0]:
		_rod(Vector3(s*0.55,0.735,-1.18),Vector3(s*0.48,0.74,1.54),0.043,_seam,6)
		_rod(Vector3(s*0.48,0.74,1.54),Vector3(s*0.30,0.63,2.41),0.034,_seam,6)
	var mast := Vector3(0,1.89,0.29)
	_tube(Vector3(0,1.37,0.18),mast,0.045,0.019,STEEL,6)
	_rod(mast,Vector3(0,2.03 if japanese else 2.14,4.71),0.009,BLACK,4)
	var breech := Vector3(0.23,1.14,1.91) if variant == 1 else Vector3(0.19,1.24,2.38)
	var muzzle := breech+Vector3(0.23,0.31,0.97)
	_box(breech,Vector3(0.144,0.14,0.37),DARK)
	_rod(breech-Vector3(0,0.35,0.14),breech,0.047,STEEL)
	_tube(breech,muzzle,0.047,0.028,BLACK)
	_tube(breech.lerp(muzzle,0.90),muzzle,0.045,0.051,STEEL)

func _fin_profile() -> Array:
	if japanese:
		return [Vector2(2.82,0.53),Vector2(3.87,1.11),Vector2(4.35,1.81),
			Vector2(4.65,2.04),Vector2(4.95,2.07),Vector2(5.27,1.96),
			Vector2(5.49,1.74),Vector2(5.65,1.31),Vector2(5.70,0.77),
			Vector2(5.62,0.33),Vector2(5.36,0.09),Vector2(4.92,0.05)]
	return [Vector2(2.72,0.55),Vector2(3.55,0.88),Vector2(4.12,1.74),
		Vector2(4.47,2.1),Vector2(4.82,2.22),Vector2(5.17,2.2),
		Vector2(5.35,2.02),Vector2(5.64,0.58),Vector2(5.52,0.17),Vector2(4.94,0.06)]

func _bomber_body() -> void:
	_loft([Vector4(-7.32,0.045,0.36,0.5),Vector4(-6.66,0.05,0.783,0.88),
		Vector4(-4.99,0.1,1.13,1.17),Vector4(-2.7,0.11,1.23,1.3),
		Vector4(0,0.1,1.22,1.31),Vector4(2.6,0.14,1.02,1.09),
		Vector4(5.9,0.45,0.545,0.63),Vector4(8.28,0.66,0.31,0.298)],0,_skin,14,true)
	_loft([Vector4(-7.91,0.1,0.12,0.145),Vector4(-7.63,0.05,0.475,0.51),Vector4(-6.9,0.09,0.677,0.775)],0,GLASS,12)
	_rod(Vector3(0,0.1,-7.8),Vector3(0,0.03,-8.85),0.044,BLACK)
	_canopy([Vector4(-6.28,0.62,0.52,0.25),Vector4(-5.24,0.78,0.884,1.09),
		Vector4(-4.37,0.84,0.935,1.155),Vector4(-3.48,0.84,0.91,1.12),
		Vector4(-2.28,0.87,0.78,0.662)],0,false)
	_canopy([Vector4(0.48,1.05,0.312,0.29),Vector4(1.18,1.06,0.63,0.84),Vector4(1.85,1.06,0.41,0.52)],0,false)
	_rod(Vector3(0,1.64,1.42),Vector3(0,2.03,3.02),0.041,BLACK)
	_loft([Vector4(8.26,0.65,0.33,0.326),Vector4(8.71,0.69,0.117,0.12)],0,GLASS,10)
	_rod(Vector3(0,0.71,8.62),Vector3(0,0.74,9.65),0.047,BLACK)
	if japanese:
		_fin([Vector2(4.11,1.18),Vector2(5.68,1.92),Vector2(6.31,3.23),Vector2(6.98,3.92),
			Vector2(7.8,3.99),Vector2(8.1,3.71),Vector2(8.42,0.83),Vector2(7.81,0.28)],Vector2(7.1,1.78),0.195)
	for s in [-1.0,1.0]:
		if not japanese:
			_fin([Vector2(5.73,0.66),Vector2(6.28,1.91),Vector2(6.79,2.61),
				Vector2(7.48,2.95),Vector2(8.12,2.91),Vector2(8.43,2.55),
				Vector2(8.61,0.34),Vector2(8.47,-0.63),Vector2(7.62,-0.84),
				Vector2(6.64,-0.54)],Vector2(7.54,0.85),0.168,s*4.42)
		var x: float = 3.14*s
		_loft([Vector4(-3.23,0.1,0.71,0.72),Vector4(-3.02,0.105,0.86,0.86),
			Vector4(-1.61,0.11,0.86,0.86)],x,BLACK if japanese else NAVY,12)
		_loft([Vector4(-1.62,0.11,0.83,0.85),Vector4(-0.44,0.075,0.78,0.86),
			Vector4(1.42,0.05,0.52,0.61),Vector4(2.8,0.08,0.097,0.14)],x,_skin,10,true)
		_tube(Vector3(x,0.1,-3.24),Vector3(x,0.1,-3.03),0.73,0.72,STEEL,12)
		for k in 4:
			_box(Vector3(s*(1.174-k*0.045),0.48,0.5+k*0.51),Vector3(0.076,0.381,0.25),GLASS)

func _canopy(rings: Array, x: float, detail: bool) -> void:
	var n := 10 if detail else 6
	for j in rings.size()-1:
		for k in n:
			var u := Vector2.from_angle(PI*k/n)
			var v := Vector2.from_angle(PI*(k+1)/n)
			var a := _ring(rings[j],x,u)
			var b := _ring(rings[j],x,v)
			var c := _ring(rings[j+1],x,v)
			var d := _ring(rings[j+1],x,u)
			var color := GLASS.lerp(Color("7fafba"),(u.y+v.y)*0.25)
			if j == 0 or k==2:
				color = color.lightened(0.15)
			_quad(a,b,c,d,color,Vector3(u.x,u.y,0))
			if detail or j % 2 == 1:
				_rod(a,b,0.029,_skin,5)
			if k==1 or k==n-1 or k==int(n/2):
				_rod(a,d,0.023,_skin,5)
			if detail and k==n-3:
				_rod(a.lerp(b,0.68),d.lerp(c,0.68),0.009,Color("caedf2"),4)

func _fin(pts: Array, center: Vector2, half_width: float, x := 0.0) -> void:
	for j in pts.size():
		var u: Vector2 = pts[j]
		var v: Vector2 = pts[(j+1)%pts.size()]
		for s in [-1.0,1.0]:
			var p := Vector3(x+s*half_width,center.y,center.x)
			var a := Vector3(x+s*0.063,u.y,u.x)
			var b := Vector3(x+s*0.063,v.y,v.x)
			_face(p,a,b,_skin if j != pts.size()-4 else _skin.darkened(0.12),Vector3.RIGHT*s)
		_quad(Vector3(x+0.063,u.y,u.x),Vector3(x-0.063,u.y,u.x),Vector3(x-0.063,v.y,v.x),Vector3(x+0.063,v.y,v.x),_skin,Vector3(0,u.y-center.y,u.x-center.x))

const RUDDER_AXIS := Vector3(0,1,0.135)

func _rudder_root() -> Vector3:
	if east:return _east.hinge
	return Vector3(0,0.54,4.72 if japanese else 4.75)

func _hinge_z(y: float) -> float:
	var root := _rudder_root()
	return root.z + RUDDER_AXIS.z*(y-root.y)

# The planform in the Z/Y plane has a tapered skin on each side of the
# hinge. Project the markings onto the same skin, in the same local space.
func _fin_skin(p: Vector2, s: float, moving: bool, paint := 0.0) -> Vector3:
	var dz := p.x-_hinge_z(p.y)
	var width := 0.111-0.033*(p.y-0.54)+dz*(-0.084 if dz>=0 else 0.028)
	return Vector3(s*(width+paint),p.y,p.x)-(_rudder_root() if moving else Vector3.ZERO)

func _fin_piece(outline: Array, center: Vector2, moving: bool) -> void:
	var color := _skin.darkened(0.075) if moving else _skin
	for j in outline.size():
		var a: Vector2 = outline[j]
		var b: Vector2 = outline[(j+1)%outline.size()]
		for s in [-1.0,1.0]:
			_face(_fin_skin(center,s,moving),_fin_skin(a,s,moving),_fin_skin(b,s,moving),color,Vector3.RIGHT*s)
		_quad(_fin_skin(a,1,moving),_fin_skin(a,-1,moving),_fin_skin(b,-1,moving),_fin_skin(b,1,moving),
			color,Vector3(0,b.x-a.x,a.y-b.y))

func _player_fin(moving: bool) -> void:
	if east:
		_east.fin(self,moving)
		return
	var shape := _fin_profile()
	var top := 2.07 if japanese else 2.21
	var root := _rudder_root()
	var end := root+RUDDER_AXIS*(top-root.y)
	var trailing := 5.66 if japanese else 5.63
	if moving:
		var aft := [Vector2(root.z+0.023,root.y),Vector2(end.z+0.023,top)]
		aft.append_array(shape.slice(5,9 if japanese else 8))
		aft.append(Vector2(trailing,root.y))
		_fin_piece(aft,Vector2(5.15,1.19),true)
	else:
		var fore := shape.slice(0,4 if japanese else 5)
		fore.append_array([Vector2(end.z-0.052,top-0.003),Vector2(root.z-0.052,0.52),
			Vector2(4.4,0.28),Vector2(3.30,0.32)])
		_fin_piece(fore,Vector2(4.46,0.98),false)
		# The lower fairing stays with the tail cone, below the rudder travel.
		var fairing := [Vector2(root.z-0.052,0.52),Vector2(trailing-0.005,0.52)]
		fairing.append_array(shape.slice(9 if japanese else 8))
		fairing.append(Vector2(4.4,0.28))
		_fin_piece(fairing,Vector2(5.22,0.32),false)
		_tube(root-0.023*RUDDER_AXIS,end,0.106,0.106-0.033*(top-root.y),DARK,16)
		for fraction in [0.09,0.49,0.83]:
			var p := root.lerp(end,fraction)
			var r := 0.112-0.033*(p.y-root.y)
			_tube(p-RUDDER_AXIS*0.026,p+RUDDER_AXIS*0.026,r,r,STEEL,16)
	for s in [-1.0,1.0]:
		if japanese:
			_fin_band(s,4.47,5.30,1.77,0.068,AMBER,moving)
		else:
			_fin_band(s,4.39,5.32,1.90,0.13,WHITE,moving)
			_fin_band(s,4.53,5.24,2.07,0.051,WHITE,moving)
		if moving:
			_tail_code(s)

func _fin_band(s: float, a: float, b: float, y: float, w: float, color: Color, moving: bool) -> void:
	var split := _hinge_z(y)
	_fin_paint(s,Vector2(split+0.048 if moving else a,y),Vector2(b if moving else split-0.072,y),w,color,moving)

func _fin_paint(s:float, a:Vector2, b:Vector2, w:float, color:Color, moving:bool) -> void:
	var u := (b-a).normalized().orthogonal()*w*0.5
	_quad(_fin_skin(a+u,s,moving,0.005),_fin_skin(b+u,s,moving,0.005),
		_fin_skin(b-u,s,moving,0.005),_fin_skin(a-u,s,moving,0.005),color,Vector3.RIGHT*s)

func _tail_code(s:float) -> void:
	# The same 27 stencil on either face of the rudder.
	var start := 4.97 if s<0 else 5.378
	var step := -s*0.068
	for seg in [[0,0,2,0],[2,0,2,2],[0,2,2,2],[0,2,0,4],[0,4,2,4],[4,0,6,0],[6,0,4.5,4]]:
		var a := Vector2(start+step*seg[0],1.57-0.108*seg[1])
		var b := Vector2(start+step*seg[2],1.57-0.108*seg[3])
		_fin_paint(s,a,b,0.047,AMBER if japanese else WHITE,true)

# Shared by the barrel mesh, the attached flash and the projectile origin.
func gun_port(side: float, j: int) -> Vector3:
	if east:return _east.port(self,side,j)
	if not _player:
		var q := _station(_wing,2.59 if japanese else 2.44)
		return Vector3(side*q.x,q.w,q.y-0.015)
	var x := (2.23+0.31*j) if japanese else (2.44+0.28*j)
	var q := _station(_wing,x)
	var extension := (0.35+0.08*j) if japanese else (0.576-0.11*j)
	return Vector3(side*x,q.w+0.01,q.y-extension)

func _markings(side: float) -> void:
	var outer := 0.0 if variant == 0 else (0.71 if variant == 1 else 1.74)
	if japanese:
		var center := Vector2(8.08,0.031) if _twin else Vector2(4.12+outer,-0.35)
		var radius := 1.07 if _twin else 0.624
		_circle(side,center,radius*1.069,WHITE,false,0.013)
		_circle(side,center,radius,ROUND,false,0.029)
		_circle(side,center,radius,ROUND,false,-0.023)
		var body_center := Vector2(3.63,0.32) if _twin else Vector2(1.82,0.132)
		var body_radius := 0.60 if _twin else 0.39
		_circle(side,body_center,body_radius*1.07,WHITE,true,0.018)
		_circle(side,body_center,body_radius,ROUND,true,0.033)
	else:
		var center := Vector2(7.48,-0.31) if _twin else Vector2(4.72+outer,-0.465)
		_star(side,center,1.0 if _twin else 0.635,false,side > 0)
		_star(side,Vector2(3.96,0.29) if _twin else Vector2(2.27,0.147),0.57 if _twin else 0.414,true)
		if not _twin and side > 0:
			_wing_code(side,outer)
	if _player:
		var wingtip := _on(_wing,side,_wing.back().x-0.09,-0.30 if japanese else -0.55,0.0)
		var lens := Color("d14728") if side < 0 else Color("3ae5aa")
		_tube(wingtip+Vector3.FORWARD*0.13,wingtip+Vector3.BACK*0.12,0.055,0.051,lens,8)
		# Anti-slip strip at the root and a yellow stencil along the hinge.
		for i in 4:
			var a := _station(_wing,0.79)
			var b := _station(_wing,1.15)
			var pad := Vector3.UP*0.01
			_quad(_pt(a,side,1,i+1)+pad,_pt(b,side,1,i+1)+pad,_pt(b,side,1,i+2)+pad,
				_pt(a,side,1,i+2)+pad,BLACK.lightened(0.05),Vector3.UP)
		for i in 5:
			var x := 1.24+i*0.21
			_rod(_pt(_station(_wing,x),side,1,5)+Vector3.UP*0.008,
				_pt(_station(_wing,x+0.114),side,1,5)+Vector3.UP*0.008,0.013,AMBER,4)
		for j in 3:
			var port := gun_port(side,j)
			var x := absf(port.x)
			var q := _station(_wing,x)
			var socket := Vector3(side*x,q.w+0.01,q.y+0.07)
			var muzzle := port + Vector3.BACK*0.005
			_tube(socket,muzzle,0.084,0.046,BLACK,8)
			_tube(muzzle,muzzle+Vector3.BACK*0.075,0.063,0.059,STEEL,8)
			_tube(port,muzzle,0.04,0.04,BLACK,8)
			var left := _station(_wing,x-0.10)
			var right := _station(_wing,x+0.10)
			for i in [2,3]:
				var pad := Vector3.UP*0.009
				_quad(_pt(left,side,1,i)+pad,_pt(right,side,1,i)+pad,_pt(right,side,1,i+1)+pad,
					_pt(left,side,1,i+1)+pad,_skin.lightened(0.041),Vector3.UP)
		for j in 4:
			var x := 3.6+0.44*j
			var rack := _station(_wing,x)
			_box(Vector3(side*x,rack.w-0.18,-0.65),Vector3(0.096,0.152,0.88),STEEL)
		if variant == 0:
			_box(Vector3(side*2.6,-0.55,-0.55),Vector3(0.185,0.28,0.93),STEEL)
		else:
			for slot in [1,3]:
				var mount := Flight.bomb_port(slot)
				mount.x *= side
				var foot := mount+Vector3.UP*0.18
				var top := _on(_wing,side,mount.x,mount.z,-0.002)+Vector3.UP*0.05
				_box((foot+top)*0.5,Vector3(0.14,top.y-foot.y,0.78),STEEL)
				for z in [-0.32,0.30]:
					var hook: Vector3 = foot+Vector3.BACK*z
					_box(hook,Vector3(0.215,0.08,0.097),DARK)
			var fold := _station(_wing,_wing[3].x)
			for j in 5:
				var p := _pt(fold,side,1,j)+Vector3.UP*0.012
				var q := _pt(fold,side,1,j+1)+Vector3.UP*0.012
				_rod(p,q,0.018,DARK,6)
				if j>0: _tube(p,p.lerp(q,0.25),0.036,0.036,STEEL,6)
	elif not _twin:
		var port := gun_port(side,0)
		_tube(port,port+Vector3.BACK*0.115,0.05,0.077,BLACK)

func _projection(s: float, p: Vector2, body: bool, rise: float) -> Vector3:
	if not body:
		return _on(_wing,s,p.x,p.y,rise)
	if east:return _east.sidepoint(self,s,p,rise)
	var z := p.x
	var rx := 0.579 - (z-2.05)*0.14
	var ry := 0.698 - (z-2.05)*0.15
	var y0 := 0.11 + (z-2.05)*0.043
	if _twin:
		rx = 1.02-(z-2.6)*0.144
		ry = 1.09-(z-2.6)*0.139
		y0 = 0.14+(z-2.6)*0.094
	return Vector3(s*(rx*sqrt(maxf(0,1.0-pow((p.y-y0)/ry,2)))+rise),p.y,z)

func _circle(s:float,c:Vector2,r:float,color:Color,body:bool,rise:float) -> void:
	var n := 32 if _player else 16
	var hint := Vector3.RIGHT*s if body else Vector3.UP*signf(rise)
	for j in n:
		var a := c+Vector2.from_angle(TAU*j/n)*r
		var b := c+Vector2.from_angle(TAU*(j+1)/n)*r
		var p := _projection(s,c,body,rise)
		var q := _projection(s,a,body,rise)
		var t := _projection(s,b,body,rise)
		if body or _player or _twin:
			var u := _projection(s,c.lerp(a,0.55),body,rise)
			var v := _projection(s,c.lerp(b,0.55),body,rise)
			_face(p,u,v,color,hint)
			_quad(u,q,t,v,color,hint)
		else:
			_face(p,q,t,color,hint)

func _star(s:float,center:Vector2,r:float,body:bool,below := false) -> void:
	var layer_sign := -1.0 if below else 1.0
	var hint := Vector3.RIGHT*s if body else Vector3.UP*layer_sign
	for layer in 2:
		var width := r*(2.05 if layer==0 else 1.944)
		var ht := r*(0.366 if layer==0 else 0.259)
		var lift := (0.014+layer*0.008)*layer_sign
		for j in 2:
			var a := center + Vector2(-width,(j-1)*ht)
			var b := center + Vector2(width,(j-1)*ht)
			_quad(_projection(s,a,body,lift),_projection(s,b,body,lift),
				_projection(s,b+Vector2.DOWN*ht,body,lift),_projection(s,a+Vector2.DOWN*ht,body,lift),
				MARK if layer==0 else WHITE,hint)
	_circle(s,center,r,MARK,body,0.033*layer_sign)
	for i in 10:
		var a := center+Vector2.from_angle(i*PI/5+PI/2)*r*(0.87 if i%2==0 else 0.337)
		var b := center+Vector2.from_angle((i+1)*PI/5+PI/2)*r*(0.337 if i%2==0 else 0.87)
		if not body:
			a.y = 2*center.y-a.y
			b.y = 2*center.y-b.y
		_face(_projection(s,center,body,0.054*layer_sign),_projection(s,a,body,0.054*layer_sign),_projection(s,b,body,0.054*layer_sign),WHITE,hint)

func _wing_code(s:float,offset:float) -> void:
	for seg in [[0,0,2,0],[2,0,2,2],[0,2,2,2],[0,2,0,4],[0,4,2,4],[3.3,0,5.3,0],[5.3,0,3.75,4]]:
		var a := Vector2(4.48+offset+0.216*seg[0],-0.886+0.204*seg[1])
		var b := Vector2(4.48+offset+0.216*seg[2],-0.886+0.204*seg[3])
		var u := (b-a).normalized().orthogonal()*0.067
		var d := (b-a).normalized()*0.044
		a -= d
		b += d
		_quad(_projection(s,a+u,false,0.018),_projection(s,b+u,false,0.018),_projection(s,b-u,false,0.018),_projection(s,a-u,false,0.018),WHITE,Vector3.UP)

func _prop(p: Vector3,r: float) -> void:
	if east and not _cached("spinner"):
		_east.spinner(self)
	elif not _cached("spinner"):
		_tube(Vector3(0,0,0.22),Vector3(0,0,-0.15),0.21,0.195,STEEL,12)
		_tube(Vector3(0,0,-0.145),Vector3(0,0,-0.395),0.199,0.083,METAL if japanese else AMBER,12)
	_part("spinner",p)
	if not _cached("blades"):
		for j in 3:
			var axis := Vector3(cos(TAU*j/3),sin(TAU*j/3),0.0)
			var edge := Vector3(axis.y,-axis.x,-0.272).normalized()
			var spans := [0.11,0.41,0.80,0.91,0.996,1.0]
			var widths := [0.034,0.086,0.063,0.052,0.036,0.013]
			for k in 5:
				var c := BLACK if k < 3 else (STEEL if east else AMBER)
				var a: Vector3 = axis*spans[k]*r
				var b: Vector3 = axis*spans[k+1]*r
				var u: Vector3 = edge*widths[k]*r
				var v: Vector3 = edge*widths[k+1]*r
				_quad(a+u,b+v,b-v,a-u,c,Vector3.BACK)
				_quad(a+u,b+v,b-v,a-u,c,Vector3.FORWARD)
	_props.append(_part("blades",p))
	if not _cached("blur"):
		var sectors := 60 if _player else 24
		for k in sectors:
			var a := TAU*k/sectors
			var b := TAU*(k+1)/sectors
			var u := Vector3(cos(a),sin(a),0)*r
			var v := Vector3(cos(b),sin(b),0)*r
			var strength := 0.047+0.131*pow(maxf(0.0,cos(3*a)),4)
			_quad(u*0.12,v*0.12,v*0.917,u*0.917,Color(BLACK,strength),Vector3.FORWARD)
			_quad(u*0.917,v*0.917,v,u,Color(STEEL if east else AMBER,strength),Vector3.FORWARD)
	var disc := _part("blur",p,true)
	disc.visible = false
	_discs.append(disc)

# Main wheels fold inboard. Their centres, travel and rolling radii are
# shared with the deck contact solver. Each fork carries a free spinning
# hub, while the oleo piston and torque links move with the axle.
const TRUNNION := Vector3(1.875,-0.5,-1.22)
const TAIL_PIN := Vector3(0,-0.107,3.88)
const LINK_LENGTH := 0.235
const RAM_BASE := Vector3(0,-0.032,4.59)
const RAM_PIN := Vector3(0,0.036,0.97)

func set_undercarriage(f) -> void:
	if _player:
		_simulated_gear=true
		_gear_pose(f.gear,f.strut,f.wheel_angle,f.hook_angle())

func _gear_pose(extension:float, travel:Vector3, rotation_angle:Vector3, hook_radians:float) -> void:
	# Open both inboard leaves before the axles swing out of their wells.
	var fold:=1.0-smoothstep(0.15,0.96,extension)
	var opening:=smoothstep(0.0,0.15,extension)
	for i in 3:
		var side:float=-1.0 if i==0 else 1.0
		var leg:=_gear[i]
		var main:=i<2
		var folded:=fold if main else 1.0-smoothstep(0.0,0.96,extension)
		var rot:=Basis(Vector3.BACK,-side*PI*0.5*fold) if main else Basis(Vector3.RIGHT,1.82*folded)
		if east and main:
			if not japanese and variant==1:rot=Basis(Vector3.RIGHT,-PI*0.5*fold)
			if japanese and variant==0:rot=Basis(Vector3.BACK,side*PI*0.5*fold)
		leg.basis=rot
		var axle:Vector3=Flight.AXLES[i]+Vector3.UP*travel[i]
		var centre:=leg.transform*(axle-leg.position)
		_sliders[i].transform=Transform3D(rot,centre)
		_wheels[i].transform=Transform3D(rot*Basis(Vector3.RIGHT,-rotation_angle[i]),centre)
		# Cull the fully enclosed tyre, but leave the fairing in place.
		_wheels[i].visible=folded<1.0
		if east:
			leg.visible=folded<1.0
			_sliders[i].visible=leg.visible
			if main:
				_links[2*i].visible=leg.visible
				_links[2*i+1].visible=leg.visible
		if main:
			_doors[i].rotation.z=-side*1.86*opening
			var upper:=Vector3(0,-0.361,0.081)
			var lower:=Vector3(0,axle.y-leg.position.y+0.079,0.081)
			var theta:=asin(clampf((upper.y-lower.y)/(2*LINK_LENGTH),0,1))
			_links[2*i].transform=Transform3D(rot*Basis(Vector3.RIGHT,theta),leg.transform*upper)
			_links[2*i+1].transform=Transform3D(rot*Basis(Vector3.RIGHT,-theta),leg.transform*lower)
	if east:return
	_hook.rotation.x=hook_radians
	var end:=_hook.transform*RAM_PIN
	var length:=RAM_BASE.distance_to(end)
	var axis:=(end-RAM_BASE)/length
	var ram_basis:=Basis(Vector3.RIGHT,axis.cross(Vector3.RIGHT),axis)
	_ram.transform=Transform3D(ram_basis,RAM_BASE)
	_piston.transform=Transform3D(ram_basis,end)

# Revolved tyre, with narrow rain grooves, individual tread shoulders and
# a clocked alignment mark crossing the rim and sidewall.
func _tyre(radius:float, tail:bool) -> void:
	var steps:=24 if tail else 40
	var rubber:=Color("24282b")
	var profile:=[Vector2(0.435,0.323),Vector2(0.51,0.353),Vector2(0.686,0.37),
		Vector2(0.81,0.34),Vector2(0.924,0.263),Vector2(0.981,0.198),
		Vector2(0.995,0.103),Vector2(0.963,0.093),Vector2(0.963,0.067),
		Vector2(0.999,0.056),Vector2(1.0,0)]
	var half:=0.88 if tail else 1.0
	for sign_:float in [-1,1]:
		var axis:=Vector3.RIGHT*sign_*half
		for i in steps:
			var u:=Vector3.UP.rotated(Vector3.RIGHT,TAU*i/steps)
			var v:=Vector3.UP.rotated(Vector3.RIGHT,TAU*(i+1)/steps)
			for j in profile.size()-1:
				var a:Vector2=profile[j]
				var b:Vector2=profile[j+1]
				var cross:=axis*(b.x-a.x)
				var tint:=rubber
				if j in [6,7,8]: tint=Color("111619")
				elif j>=4: tint=Color("383d3e") if i%2==0 else Color("313638")
				elif i==2 and j<4: tint=WHITE
				elif i==3 and j<4: tint=AMBER if japanese else WHITE
				var n:=(cross+u*(a.y-b.y)).normalized()
				var m:=(cross+v*(a.y-b.y)).normalized()
				_patch((u*a.x+axis*a.y)*radius,(u*b.x+axis*b.y)*radius,
					(v*b.x+axis*b.y)*radius,(v*a.x+axis*a.y)*radius,tint,n,n,m,m)
		var x:=axis*radius
		_tube(x*0.245,x*0.36,radius*0.48,radius*0.462,METAL,steps)
		_tube(x*0.357,x*0.373,radius*0.411,radius*0.397,DARK,steps)
		_tube(x*0.371,x*0.402,radius*0.249,radius*0.229,STEEL,16)
		_tube(x*0.398,x*0.436,radius*0.147,radius*0.119,METAL,10)
		var count:=6 if tail else 8
		for i in count:
			var a:=TAU*i/count
			var stud:=Vector3.UP.rotated(Vector3.RIGHT,a)*radius*0.29
			var well:=Vector3.UP.rotated(Vector3.RIGHT,a+PI/count)*radius*0.324
			_tube(stud+x*0.364,stud+x*0.401,radius*0.039,radius*0.035,METAL,6)
			_tube(well+x*0.365,well+x*0.381,radius*0.059,radius*0.05,BLACK,8)
		var valve:=Vector3.DOWN*radius*0.36
		_tube(valve+x*0.36,valve+x*0.41,radius*0.026,radius*0.02,AMBER,6)
		# A red balance dot makes a full revolution visible from the side.
		var dot:=Vector3.BACK*radius*0.587
		_tube(dot+x*0.35,dot+x*0.371,radius*0.057,radius*0.053,ROUND,10)

# Pressed sheet with a dark return all the way around its perimeter.
func _gear_panel(points:PackedVector3Array, outward:Vector3) -> void:
	var centre:=Vector3.ZERO
	for point in points: centre+=point
	centre/=float(points.size())
	var gauge:=outward*0.018
	for i in points.size():
		var a:=points[i]
		var b:=points[(i+1)%points.size()]
		_face(centre,a,b,_bottom,outward)
		_face(centre-gauge,a-gauge,b-gauge,_bottom.darkened(0.25),-outward)
		_quad(a,b,b-gauge,a-gauge,STEEL,(a+b)*0.5-centre)

func _main_leg(side:float, tag:String) -> void:
	var pin:=Vector3(TRUNNION.x*side,TRUNNION.y,TRUNNION.z)
	var x:=Vector3.RIGHT*side
	var down:=Vector3.DOWN
	var cover:=x*0.132
	if not _cached(tag+"_leg"):
		_tube(Vector3.FORWARD*0.19,Vector3.BACK*0.19,0.107,0.107,STEEL,12)
		_tube(Vector3.ZERO,down*0.415,0.091,0.074,STEEL,14)
		for y:float in [0.115,0.277,0.391]:
			_tube(down*y,down*(y+0.027),0.095,0.095,METAL,12)
		_box(Vector3(0,-0.361,0.074),Vector3(0.076,0.077,0.077),DARK)
		# The leading half of the door travels with the upper barrel.
		var edge:=-0.268 if japanese else -0.307
		var shape:=PackedVector3Array()
		for q:Vector2 in [Vector2(0,edge*0.43),Vector2(0,0.143),Vector2(-0.109,0.184),
				Vector2(-0.31,0.179),Vector2(-0.455,0.139),Vector2(-0.549,0.119),
				Vector2(-0.549,edge),Vector2(-0.26,edge)]:
			shape.append(cover+Vector3(0,q.x,q.y))
		_gear_panel(shape,x)
		for y:float in [0.124,0.37]:
			for z:float in [-0.137,0.083]:
				var bolt:=cover+Vector3(0,-y,z)
				_tube(bolt-x*0.024,bolt+x*0.009,0.015,0.011,STEEL,8)
			_rod(down*y,cover+Vector3(0,-y,-0.121),0.026,DARK)
		for a:float in [-1,1]:
			var cap:=Vector3.BACK*a
			_tube(cap*0.185,cap*0.203,0.078,0.077,DARK,10)
			_tube(cap*0.2,cap*0.217,0.051,0.045,METAL,6)
		# Flexible line clipped to the non-sliding barrel.
		var elbow:=Vector3(-0.077*side,-0.143,-0.087)
		_rod(Vector3(-0.13*side,0,0),elbow,0.012,BLACK)
		_rod(elbow,Vector3(0,-0.414,-0.077),0.012,BLACK)
	_gear.append(_part(tag+"_leg",pin))
	if not _cached(tag+"_axle"):
		var heel:=x*0.215
		_tube(heel,heel+Vector3.UP*0.482,0.054,0.051,Color("d4d8d1"),14)
		_tube(heel,heel+Vector3.UP*0.104,0.073,0.068,DARK,12)
		_box(heel+Vector3(0,0.079,0.068),Vector3(0.085,0.053,0.067),DARK)
		_tube(x*0.116,heel+x*0.068,0.086,0.071,STEEL,12)
		_tube(heel+x*0.061,heel+x*0.08,0.051,0.041,METAL,8)
	_sliders.append(_part(tag+"_axle"))
	if not _cached(tag+"_leaf"):
		var shape:=PackedVector3Array()
		for q:Vector2 in [Vector2(0,-0.244),Vector2(0.124,-0.337),Vector2(0.47,-0.355),
				Vector2(0.686,-0.307),Vector2(0.686,0.298),Vector2(0.46,0.36),
				Vector2(0.154,0.35),Vector2(0,0.261)]:
			shape.append(Vector3(q.x*side,0,q.y))
		_gear_panel(shape,Vector3.DOWN)
		for z:float in [-0.154,0.154]:
			_box(Vector3(0.361*side,0.031,z),Vector3(0.541,0.03,0.032),STEEL)
			_tube(Vector3(0,0.012,z-0.085),Vector3(0,0.012,z+0.085),0.032,0.032,DARK,10)
	_doors.append(_part(tag+"_leaf",Vector3(side*0.632,-0.616,-1.22)))
	if east and japanese!=(variant==1):_doors[-1].visible=false
	for i in 2:
		var id:="torque_link_"+str(i)
		if not _cached(id):
			for sign_:float in [-1,1]:
				_tube(Vector3(sign_*0.041,0,0),Vector3(sign_*0.026,0,LINK_LENGTH),0.018,0.014,STEEL,6)
			for z:float in [0,LINK_LENGTH]:
				_tube(Vector3(-0.061,0,z),Vector3(0.061,0,z),0.023,0.023,METAL,8)
		_links.append(_part(id))


func _tail_leg() -> void:
	if not _cached("tail_leg"):
		_tube(Vector3.LEFT*0.131,Vector3.RIGHT*0.131,0.102,0.102,DARK,10)
		_tube(Vector3.ZERO,Vector3(0,-0.15,0.102),0.081,0.071,STEEL,10)
		_tube(Vector3(0,-0.12,0.102),Vector3(0,-0.606,0.102),0.063,0.056,STEEL,12)
		for y:float in [-0.198,-0.541,-0.586]:
			_tube(Vector3(0,y,0.102),Vector3(0,y-0.032,0.102),0.067,0.067,METAL,10)
		for side:float in [-1,1]:
			_rod(Vector3(side*0.098,0.03,-0.354),Vector3(side*0.078,-0.48,0.104),0.03,DARK)
		_rod(Vector3(-0.109,-0.48,0.104),Vector3(0.109,-0.48,0.104),0.043,STEEL,10)
	_gear.append(_part("tail_leg",TAIL_PIN))
	if not _cached("tail_fork"):
		_tube(Vector3(0,0.263,-0.073),Vector3(0,0.651,-0.073),0.041,0.039,METAL,12)
		_tube(Vector3(-0.13,0.264,-0.073),Vector3(0.13,0.264,-0.073),0.047,0.048,STEEL,10)
		_tube(Vector3.LEFT*0.148,Vector3.RIGHT*0.148,0.041,0.041,DARK,10)
		for side:float in [-1,1]:
			_tube(Vector3(side*0.114,0.264,-0.073),Vector3(side*0.116,0,0),0.034,0.029,STEEL,8)
			_tube(Vector3(side*0.121,0,0),Vector3(side*0.155,0,0),0.031,0.028,METAL,8)
	_sliders.append(_part("tail_fork"))

func _arresting_hook() -> void:
	if not _cached("hook"):
		_tube(Vector3.LEFT*0.152,Vector3.RIGHT*0.152,0.065,0.065,STEEL,12)
		for i in 8:
			var a:=Vector3.BACK*(i*0.232)
			_tube(a,a+Vector3.BACK*0.232,0.053-i*0.002,0.051-i*0.002,
				WHITE if i%2==0 else BLACK,12,false)
		_tube(Vector3.BACK*0.056,Vector3.BACK*0.143,0.071,0.062,DARK,12)
		_tube(RAM_PIN-Vector3.RIGHT*0.079,RAM_PIN+Vector3.RIGHT*0.079,0.043,0.043,STEEL,10)
		_tube(Vector3.BACK*1.77,Vector3.BACK*1.872,0.047,0.045,STEEL,12)
		# A solid forged J, open towards the bow. Each pair is an inner
		# and outer station in deck (aft, up) coordinates. Keep the span
		# between the cheeks clear where the captured pendant rests.
		var path:=[Vector4(-0.111,0.191,-0.074,0.266),
			Vector4(-0.017,0.102,0.038,0.161),Vector4(0.01,0.058,0.092,0.091),
			Vector4(0.037,0.032,0.112,0.041),Vector4(0.047,0.008,0.114,-0.018),
			Vector4(0.041,-0.021,0.083,-0.074),Vector4(0.016,-0.042,0.027,-0.106),
			Vector4(-0.024,-0.049,-0.052,-0.108),Vector4(-0.098,-0.046,-0.135,-0.096),
			Vector4(-0.162,-0.034,-0.182,-0.072),Vector4(-0.192,-0.038,-0.208,-0.059)]
		var inverse:=Basis(Vector3.RIGHT,-Flight.HOOK_DOWN-Flight.GROUND_PITCH)
		var prev_in:=Vector3.ZERO
		var prev_out:=Vector3.ZERO
		var half:=Vector3.RIGHT*0.041
		for i in path.size():
			var q:Vector4=path[i]
			var inner:=Flight.HOOK_EYE+inverse*Vector3(0,q.y,q.x)
			var outer:=Flight.HOOK_EYE+inverse*Vector3(0,q.w,q.z)
			if i>0:
				for side:float in [-1,1]:
					var offset:=half*side
					_quad(prev_in+offset,prev_out+offset,outer+offset,inner+offset,
						STEEL if i<8 else DARK,offset)
				_quad(prev_in-half,prev_in+half,inner+half,inner-half,METAL,inner-outer)
				_quad(prev_out-half,prev_out+half,outer+half,outer-half,DARK,outer-inner)
			if i==0 or i==path.size()-1:
				_quad(inner-half,inner+half,outer+half,outer-half,STEEL,Vector3.FORWARD)
			prev_in=inner
			prev_out=outer
		# Two flush pins hold the replaceable hardened shoe.
		for q:Vector2 in [Vector2(0.026,0.109),Vector2(0.062,0.061)]:
			var seat:=Flight.HOOK_EYE+inverse*Vector3(0,q.y,q.x)
			_tube(seat-Vector3.RIGHT*0.045,seat+Vector3.RIGHT*0.045,0.014,0.014,DARK,10)
			_tube(seat-Vector3.RIGHT*0.047,seat+Vector3.RIGHT*0.047,0.009,0.009,METAL,6)
	_hook = _part("hook",Flight.HOOK_HINGE)
	if not _cached("hook_ram"):
		_tube(Vector3.ZERO,Vector3.BACK*0.429,0.043,0.034,STEEL,10)
		_tube(Vector3.BACK*0.386,Vector3.BACK*0.438,0.042,0.042,DARK,10)
	_ram=_part("hook_ram")
	if not _cached("hook_rod"):
		_tube(Vector3.FORWARD*0.401,Vector3.ZERO,0.023,0.026,METAL,10)
	_piston=_part("hook_rod")

func _gear_bays() -> void:
	# Fixed hanger brackets bear on the lower wing skin and carry the
	# door pins at either end. The well outlines follow the airfoil.
	for side:float in [-1,1]:
		var point:=Vector3(TRUNNION.x*side,TRUNNION.y,TRUNNION.z)
		_box(point+Vector3.UP*0.042,Vector3(0.275,0.16,0.374),STEEL)
		_box(TAIL_PIN+Vector3(side*0.094,-0.029,-0.031),Vector3(0.05,0.18,0.234),STEEL)
		if east and japanese!=(variant==1):continue
		var pin:=Vector3(0.632*side,-0.616,-1.22)
		for z:float in [-0.154,0.154]:
			var mount:=pin+Vector3(0,0.012,z)
			_box(mount+Vector3(-0.026*side,0.058,0),Vector3(0.085,0.149,0.09),STEEL)
			_tube(mount-Vector3.BACK*0.039,mount+Vector3.BACK*0.039,0.046,0.046,METAL,10)
		var prev:=_on(_wing,side,1.37,-1.22,-0.013)
		for j in range(1,25):
			var a:=TAU*j/24.0
			var edge:=_on(_wing,side,1.007+0.363*cos(a),-1.22+0.358*sin(a),-0.013)
			var core:=_on(_wing,side,1.007,-1.22,-0.02)
			_face(core,prev,edge,DARK,Vector3.DOWN)
			_rod(prev,edge,0.015,STEEL,5)
			if j%3==0: _rod(core,edge,0.009,STEEL,4)
			prev=edge
		if not east:_box(Flight.HOOK_HINGE+Vector3(side*0.092,0.039,0),Vector3(0.05,0.133,0.141),DARK)
	if not east:_box(RAM_BASE+Vector3.UP*0.023,Vector3(0.128,0.139,0.158),DARK)

func _landing_gear() -> void:
	for i in 3:
		if i<2: _main_leg(-1 if i==0 else 1,"port" if i==0 else "starboard")
		else: _tail_leg()
		var id:String=["wheel_left","wheel_right","tail_wheel"][i]
		if not _cached(id): _tyre(Flight.RADII[i],i==2)
		_wheels.append(_part(id))
	if not east:_arresting_hook()
	_gear_pose(1,Vector3(0.11,0.11,0.065),Vector3.ZERO,Flight.HOOK_UP)

func rocket_port(count:int)->Vector3:
	var side:=-1.0 if count%2==0 else 1.0
	if east:
		var x:=3.82 if count>2 else 4.31
		var q:=_station(_wing,x)
		return Vector3(side*x,q.w-0.351,q.y+0.184)
	return Vector3(side*(3.6+0.44*floor((8-count)/2.0)),-0.6,-1.7)

func _stores() -> void:
	if east and variant==0:return
	for i in ((0 if japanese else 2) if east else 4):
		var x := 3.60 + i*0.44
		var y := _station(_wing,x).w - 0.308
		for s in [-1.0,1.0]:
			if not _cached("rocket"):
				_tube(Vector3(0,0,-0.79),Vector3(0,0,0.871),0.074,0.064,METAL)
				_tube(Vector3(0,0,-0.828),Vector3(0,0,-0.552),0.079,0.079,GREEN)
				_tube(Vector3(0,0,-0.983),Vector3(0,0,-0.827),0.011,0.079,STEEL)
				_fins(0.87,0.163,0.14)
			var at:=Vector3(s*x,y,-0.931)
			if east:at=rocket_port(4-2*i-int(s>0))+Vector3.BACK*0.983
			_cargo.rocket.append(_part("rocket",at))
	for count in range(4 if variant != 0 else 2,0,-1):
		if not _cached("bomb"):
			_loft([Vector4(-1.062,0,0.024,0.024),Vector4(-0.97,0,0.145,0.145),
				Vector4(-0.829,0,0.198,0.198),Vector4(0.183,0,0.198,0.198),Vector4(0.88,0,0.044,0.044)],0,Color("565741"),10)
			_rod(Vector3(0,0,-0.782),Vector3(0,0,-0.712),0.201,AMBER,10)
			_fins(0.89,0.41,0.213)
		_cargo.bomb.append(_part("bomb",Flight.bomb_port(count)))
	if east:return
	if not _cached("torpedo"):
		_loft([Vector4(-2.078,0,0.029,0.029),Vector4(-1.964,0,0.208,0.208),
			Vector4(-1.82,0,0.267,0.267),Vector4(-1.158,0,0.267,0.267)],0,BLACK,12)
		_loft([Vector4(-1.16,0,0.267,0.267),Vector4(1.143,0,0.267,0.267),
			Vector4(1.777,0,0.158,0.158),Vector4(2.037,0,0.043,0.043)],0,STEEL,12)
		for z in [-1.16,-0.81,0.72]:
			_rod(Vector3(0,0,z),Vector3(0,0,z+0.045),0.271,METAL,12)
		_fins(1.99,0.55,0.335)
		_tube(Vector3(0,0,2.029),Vector3(0,0,2.13),0.085,0.117,AMBER)
	_cargo.torpedo.append(_part("torpedo",Vector3(0,-1.026,-1.249)))

func _fins(z:float, length:float, r:float) -> void:
	for j in 4:
		var a := TAU*(j+0.5)/4
		var u := Vector3(cos(a),sin(a),0)*r
		var p := Vector3(0,0,z)
		var v := Vector3.FORWARD*length
		for n in [-1.0,1.0]:
			_quad(p,p+u,p+u+v*0.58,p+v,STEEL,u.cross(v)*n)

func _scars() -> void:
	for side in [-1.0,1.0]:
		var id := "left" if side < 0 else "right"
		if not _cached("scar_"+id):
			for j in 7:
				var x := 2.19+0.51*j
				var z := -0.91 + sin(j*2.5)*0.39
				if east:
					x=lerpf(1.62,_wing[4].x,0.15*j)
					var q:=_station(_wing,x)
					z=lerpf(q.y,q.z,0.31+0.13*sin(2.5*j))
				var r := 0.101+0.06*sin(1.4*j)
				_circle(side,Vector2(x,z),r*1.43,STEEL,false,0.065)
				_circle(side,Vector2(x,z),r,BLACK,false,0.074)
		_damage[id] = _part("scar_"+id)
		_damage[id].visible = false
	if not _cached("scorched"):
		for k in 7:
			var a := k*0.324+0.48
			var p := Vector3(cos(a)*0.89,sin(a)*0.89,-2.54)
			if east:p=_east.scar(self,a)
			_tube(p,p+Vector3.BACK*(0.48+sin(k*1.23)*0.3),0.141,0.038,BLACK,5)
	_damage.engine = _part("scorched")
	_damage.engine.visible = false
