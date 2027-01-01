extends Node3D
# Island structures in simulation coordinates. Local -Z is the front.
# Intact copies share one mesh per design, but never share health or wrecks.
const Blocks=preload("res://berlin_blocks.gd")
var urban
var monuments
const East=preload("res://east_layout.gd")
const LABELS := {"factory":"货运仓库","archway":"过街楼","masonry":"院墙","wreck":"烧毁的卡车","tenement":"街区住宅","ruin":"残破街楼","barricade":"路障","poplar":"白杨","farm":"农庄","cave":"岩壁坑道口","bunker":"射孔碉堡","hangar":"机场机库","house":"木屋","wall":"防护墙","fuel":"燃料库","tree":"椰树",
	"sandbags":"沙袋工事","stores":"军需物资","obstacle":"反登陆障碍",
	"tower":"机场管制塔","revetment":"防炮掩体",
	"post":"野战营地","shed":"军用仓舍","airframe":"停放飞机","trench":"交通壕"}
const CELL := 80.0
const SIDES := [-1.0,1.0]
const IRON := Color("455257")
const ZINC := Color("8c9991")
const ASH := Color("4a4439")
const PLANK := Color("99744d")
const TEAK := Color("604632")
const GLASS := Color("233c46")
const LIME := Color("c7b994")
const STONE := Color("817f6d")
const DRAB := Color("62634d")
const CLAY := Color("a4593c")
const RUST := Color("9b4332")
var g
var terrain
var sites:Array=[]
var secondary:Array[Vector3]=[]
var _dirty:={}
var _burns:=[]
var _flicker:=RandomNumberGenerator.new()
var _debris:=[]
var _fragments:={}
var _fallen:=[]
var _rubble:=false
var _chips:=RandomNumberGenerator.new()
var _catalog:={}
var _cells:={}
var _ceiling:=-INF
var _paint:=StandardMaterial3D.new()
var _rng:=RandomNumberGenerator.new()

# Short-lived builder buffers for one independently breakable section.
var _parts:=[]
var _piece:={}
var _v:=PackedVector3Array()
var _n:=PackedVector3Array()
var _c:=PackedColorArray()
var _ix:=PackedInt32Array()
var _far:=PackedInt32Array()
var _detail:=false

func setup(game, ground):
	g=game
	terrain=ground
	_rng.seed=19441207
	_flicker.seed=11308
	_paint.vertex_color_use_as_albedo=true
	_paint.vertex_color_is_srgb=true
	_paint.roughness=0.87

func _cell(p:Vector3)->Vector2i:
	return Vector2i(floori(p.x/CELL),floori(p.z/CELL))

func place(kind:String,p:Vector3,yaw:=0.0)->Dictionary:
	assert(LABELS.has(kind))
	var key:=kind
	var variant:=0
	if kind in ["tenement","ruin","farm","poplar","archway","factory","masonry","wreck"]:
		variant=sites.size()%3
		key+=str(variant)
	if kind=="tree":
		variant=sites.size()%4
		key+=str(variant)
	if not _catalog.has(key):
		_parts=[]
		match kind:
			"tenement","ruin","archway","factory","masonry","wreck":Blocks.model(self,kind,variant)
			"farm": _masonry(kind,variant)
			"poplar": _poplar(variant)
			"barricade": _roadblock()
			"bunker": _bunker()
			"cave": _cave()
			"house": _house()
			"hangar": _hangar()
			"fuel": _fuel()
			"wall": _wall()
			"tree": _tree(variant)
			"sandbags": _sandbags()
			"stores": _stores()
			"obstacle": _obstacle()
			"post": _post()
			"shed": _shed()
			"airframe": _parked()
			"trench": _trench()
			"tower": _tower()
			"revetment": _revetment()
		_flush()
		var bounds:AABB=_parts[0].bounds
		for part in _parts: bounds=bounds.merge(part.bounds)
		_catalog[key]={"parts":_parts,"mesh":_assemble(_parts),"bounds":bounds}
		_parts=[]
	var proto:Dictionary=_catalog[key]
	p.y=terrain.height_at(p)
	var frame:=Transform3D(Basis(Vector3.UP,yaw),p)
	var node:=MeshInstance3D.new()
	node.mesh=proto.mesh
	node.transform=frame
	# Collision and damage stay active after small details leave view.
	# Keep the navigational landmarks visible over a whole return leg.
	var light:bool=g!=null and g.low_spec
	var reach:=2400.0
	match kind:
		"sandbags","stores","wall","obstacle":reach=1180.0
		"tree","revetment":reach=1930.0
		"poplar","barricade":reach=740
		"tenement","ruin","factory","archway":reach=3600
		"wreck","masonry":reach=950
		"hangar","tower":reach=5600.0
		"shed","airframe":reach=3400.0
	node.visibility_range_end=reach*(0.78 if light else 1.0)
	node.visibility_range_end_margin=80.0
	if kind in ["sandbags","obstacle"] or light:node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	var members:=[]
	var adapted:=false
	var bounds_local:AABB=proto.bounds
	for ref in proto.parts:
		var part:Dictionary=ref.duplicate()
		if part.role not in ["roof","truss"]:
			part.seat=terrain.height_at(frame*part.bounds.get_center())
			if not (urban!=null and Blocks.housing(kind)) and kind not in ["tree","poplar","obstacle"] and _foundation(part,frame):
				adapted=true
				bounds_local=bounds_local.merge(part.bounds)
		members.append(part)
	if adapted: node.mesh=_assemble(members)
	if urban!=null and Blocks.housing(kind):node.material_override=urban.facade
	var outer:AABB=frame*bounds_local
	var site:={"kind":kind,"label":LABELS[kind],"pos":p,"dead":false,"id":sites.size(),
		"parts":members,"node":node,"frame":frame,"inv":frame.inverse(),"bounds":outer}
	_register(site,outer)
	if urban!=null and Blocks.housing(kind):urban.attach(site,key,not adapted)
	return site

func _register(site:Dictionary,outer:AABB):
	sites.append(site)
	_ceiling=maxf(_ceiling,outer.end.y)
	var lo:=_cell(outer.position)
	var hi:=_cell(outer.end)
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			var cell:=Vector2i(x,z)
			if not _cells.has(cell): _cells[cell]=[]
			_cells[cell].append(sites.size()-1)

func _begin(label:String,hp:float,role:="wall"):
	_flush()
	_piece={"id":_parts.size(),"label":label,"role":role,"hp":hp,"max_hp":hp,
		"dead":false,"bounds":AABB(),"shapes":[]}

func _flush():
	if _piece.is_empty(): return
	assert(not _piece.shapes.is_empty())
	_piece.geometry=_take_geometry()
	_parts.append(_piece)
	_piece={}

func _take_geometry()->Array:
	var result:=[_v,_n,_c,_ix,_far]
	_v=PackedVector3Array()
	_n=PackedVector3Array()
	_c=PackedColorArray()
	_ix=PackedInt32Array()
	_far=PackedInt32Array()
	_detail=false
	return result

# Seat each load-bearing bay on its own footing on a sloped or volcanic
# site. Feet share their parent section's hits and disappear with it.
func _foundation(part:Dictionary,frame:Transform3D)->bool:
	var bounds:AABB=part.bounds
	var midpoint:=bounds.get_center()
	var low:float=part.seat
	for x:float in SIDES:
		for z:float in SIDES:
			var corner:=midpoint+Vector3(x,0,z)*bounds.size*0.5
			low=minf(low,terrain.height_at(frame*corner))
	var depth:float=frame.origin.y-low
	if depth<maxf(0.10,-bounds.position.y-0.04): return false
	depth+=0.24
	_piece=part
	_piece.shapes=part.shapes.duplicate()
	_v=part.geometry[0]
	_n=part.geometry[1]
	_c=part.geometry[2]
	_ix=part.geometry[3]
	_far=part.geometry[4]
	midpoint.y=0.0
	if part.role=="tank":
		_rod(midpoint-Vector3.UP*depth,midpoint+Vector3.UP*0.04,2.95,DRAB,18)
	else:
		var span:=Vector3(bounds.size.x,0,bounds.size.z)
		_box(midpoint+Vector3.UP*(0.12-depth)*0.5,span+Vector3(0.075,depth+0.12,0.075),DRAB)
		if depth>1.5:
			_box(midpoint-Vector3.UP*(1.15+depth)*0.5,span+Vector3(0.49,depth-1.15,0.49),STONE)
	part.geometry=_take_geometry()
	_piece={}
	return true

func _assemble(parts:Array)->ArrayMesh:
	var verts:=PackedVector3Array()
	var normals:=PackedVector3Array()
	var colors:=PackedColorArray()
	var indices:=PackedInt32Array()
	var coarse:=PackedInt32Array()
	for part in parts:
		if part.dead and not part.has("wreck"): continue
		var data:Array=part.wreck if part.dead else part.geometry
		var base:=verts.size()
		verts.append_array(data[0])
		normals.append_array(data[1])
		if not part.dead and part.hp<=0.48*part.max_hp:
			for tint:Color in data[2]: colors.append(tint.darkened(0.35))
		else:
			colors.append_array(data[2])
		for i in data[3]: indices.append(base+i)
		for i in data[4]: coarse.append(base+i)
	if indices.is_empty(): return null
	var arrays:=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=verts
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_COLOR]=colors
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh:=ArrayMesh.new()
	var lods:={}
	if not coarse.is_empty() and coarse.size()<indices.size(): lods[0.21]=coarse
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],lods)
	mesh.surface_set_material(0,_paint)
	return mesh

func _shape(p:Vector3,size:Vector3,axes:Basis,radius:=0.0):
	var tr:=Transform3D(axes,p)
	var box:=AABB(-size*0.5,size)
	var bounds:=tr*box
	_piece.bounds=bounds if _piece.shapes.is_empty() else _piece.bounds.merge(bounds)
	_piece.shapes.append([tr.inverse(),box,radius])

func _face(a:Vector3,b:Vector3,c:Vector3,d:Vector3,paint:Color):
	var i:=_v.size()
	var normal:=(c-a).cross(d-b).normalized()
	for pt in [a,b,c,d]:
		_v.append(pt)
		_n.append(normal)
		_c.append(paint)
	var span:=PackedInt32Array([i,i+2,i+1,i,i+3,i+2])
	_ix.append_array(span)
	if not _detail: _far.append_array(span)

func _tri(a:Vector3,b:Vector3,c:Vector3,paint:Color):
	var i:=_v.size()
	var normal:=(b-a).cross(c-a).normalized()
	for pt in [a,b,c]:
		_v.append(pt)
		_n.append(normal)
		_c.append(paint)
	var span:=PackedInt32Array([i,i+2,i+1])
	_ix.append_array(span)
	if not _detail: _far.append_array(span)

func _box(center:Vector3,dims:Vector3,paint:Color,axes:=Basis.IDENTITY,solid:=true):
	if solid and not _detail and not _rubble: _shape(center,dims,axes)
	var x:=axes.x*dims.x*0.5
	var y:=axes.y*dims.y*0.5
	var z:=axes.z*dims.z*0.5
	var l:=center-y
	var h:=center+y
	_face(h-x+z,h+x+z,h+x-z,h-x-z,paint.lightened(0.06))
	_face(l-x-z,l+x-z,l+x+z,l-x+z,paint.darkened(0.32))
	_face(l-x+z,l+x+z,h+x+z,h-x+z,paint)
	_face(l+x-z,l-x-z,h-x-z,h+x-z,paint)
	_face(l+x+z,l+x-z,h+x-z,h+x+z,paint)
	_face(l-x-z,l-x+z,h-x+z,h-x-z,paint)

func _rod(a:Vector3,b:Vector3,r:float,paint:Color,sides:=6,solid:=true):
	var y:=a.direction_to(b)
	var x:=y.cross(Vector3.BACK if absf(y.z)<0.98 else Vector3.RIGHT).normalized()
	var z:=x.cross(y)
	if solid and not _detail and not _rubble:
		_shape((a+b)*0.5,Vector3(2*r,a.distance_to(b),2*r),Basis(x,y,z),r)
	var prev:=x*r
	for i in range(1,sides+1):
		var angle:=i*TAU/sides
		var arm:=(x*cos(angle)+z*sin(angle))*r
		_face(a+prev,b+prev,b+arm,a+arm,paint)
		_tri(a,a+prev,a+arm,paint.darkened(0.26))
		_tri(b,b+arm,b+prev,paint)
		prev=arm

# Rails and mullions are visual only. Walls, windows, columns and individual
# pitched sheets all register their actual oriented volumes while building.
func _beam(a:Vector3,b:Vector3,t:float,paint:Color):
	var y:=a.direction_to(b)
	var x:=y.cross(Vector3.BACK if absf(y.z)<0.98 else Vector3.RIGHT).normalized()
	_box((a+b)*0.5,Vector3(t,a.distance_to(b),t),paint,Basis(x,y,x.cross(y)),false)


# All tests stay in simulation space. A normal projectile visits one cell.
func _near(lo:Vector3,hi:Vector3)->Array:
	var a:=_cell(lo)
	var b:=_cell(hi)
	if a==b: return _cells.get(a,[])
	if (b.x-a.x+1)*(b.y-a.y+1)>64: return range(sites.size())
	var found:={}
	for x in range(a.x,b.x+1):
		for z in range(a.y,b.y+1):
			for i in _cells.get(Vector2i(x,z),[]): found[i]=true
	return found.keys()

func _entry(a:Vector3,b:Vector3,shape:Array,pad:float)->float:
	var x:Vector3=shape[0]*a
	var y:Vector3=shape[0]*b
	var box:AABB=shape[1]
	if pad>0: box=box.grow(pad)
	var point=box.intersects_segment(x,y)
	if point==null: return INF
	var delta:=y-x
	var q0:Vector3=point
	var t:=clampf((q0-x).dot(delta)/maxf(0.0000001,delta.length_squared()),0,1)
	if shape.size()>3:
		var slope:Plane=shape[3]
		var gap:=slope.distance_to(q0)-pad
		if gap>0:
			var approach:=-delta.dot(slope.normal)
			if approach<=0: return INF
			t+=gap/approach
			if t>1.0 or not box.grow(0.0001).has_point(x+delta*t): return INF
	if shape[2]<=0: return t
	# Clip the square around a tank or trunk to its cylindrical wall.
	var r:float=shape[2]+pad
	var q:=Vector2(point.x,point.z)
	if q.length_squared()<=r*r: return t
	var uv:=Vector2(x.x,x.z)
	var step:=Vector2(delta.x,delta.z)
	var aa:=step.length_squared()
	if aa<0.0000001: return INF
	var bb:=uv.dot(step)
	var disc:=bb*bb-aa*(uv.length_squared()-r*r)
	if disc<0: return INF
	t=(-bb-sqrt(disc))/aa
	if t<0 or t>1 or absf(x.y+t*delta.y)>box.size.y*0.5: return INF
	return t

func trace(a:Vector3,b:Vector3,pad:=0.0)->Array:
	if minf(a.y,b.y)>_ceiling+pad: return []
	var margin:=Vector3.ONE*pad
	var closest:=INF
	var hit:=[]
	for i in _near(a.min(b)-margin,a.max(b)+margin):
		var site:Dictionary=sites[i]
		var outer:AABB=site.bounds
		if outer.grow(pad).intersects_segment(a,b)==null: continue
		var start:Vector3=site.inv*a
		var end:Vector3=site.inv*b
		if site.kind=="landmark" and monuments!=null:
			var strike:Array=monuments.raycast(site,start,end,pad)
			if not strike.is_empty() and strike[0]<closest:
				closest=strike[0]
				hit=[a.lerp(b,closest),site,strike[1]]
			continue
		for part in site.parts:
			if part.dead or part.bounds.grow(pad).intersects_segment(start,end)==null: continue
			for shape in part.shapes:
				var entry:=_entry(start,end,shape,pad)
				if entry<closest:
					closest=entry
					hit=[a.lerp(b,entry),site,part]
	return hit

func _wall():
	for i in 6:
		_begin("墙段",0.58)
		var p:=Vector3(i*2-5,0,0)
		_box(p+Vector3.UP*0.54,Vector3(2.0,2.1,0.84),STONE.darkened(0.033*(i%3)))
		_box(p+Vector3.UP*1.67,Vector3(2.0,0.20,1.0),Color("afa791"))
		_box(p+Vector3.UP*0.12,Vector3(2.0,0.41,0.97),DRAB)
		_detail=true
		for side:float in SIDES:
			for j in 3:
				_box(p+Vector3(0,0.58+j*0.42,side*0.421),Vector3(1.993,0.035,0.018),DRAB)
			_box(p+Vector3(-0.88,0.83,side*0.43),Vector3(0.22,1.52,0.12),Color("99937f"))

# Recessed hillside firing bay. The dark inner setback is separate from
# the retaining walls, so blowing the reinforced lintel opens the front.
func _rock(p:Vector3,r:Vector3,seed_phase:float,colour:Color):
	var base:=PackedVector3Array()
	var cap:=PackedVector3Array()
	if not _detail and not _rubble:_shape(p,r*Vector3(1.44,1.4,1.38),Basis.IDENTITY)
	for i in 8:
		var a:=TAU*float(i)/8.0+seed_phase
		var extent:=1.0+0.1*cos(3*a+seed_phase)
		var radial:=Vector3(cos(a),0,-sin(a))*extent
		base.append(p+(radial-Vector3.UP*1.19)*r)
		cap.append(p+(radial*(0.67+0.21*sin(5*a))+Vector3.UP*(0.37+0.21*sin(a+0.1)))*r)
	var tip:=p+Vector3(0.19*sin(seed_phase),0.94,0.24)*r
	for i in 8:
		var next:=(i+1)%8
		var stone:=colour.darkened(0.042*(i%4))
		_face(base[i],base[next],cap[next],cap[i],stone)
		_tri(cap[i],cap[next],tip,stone.lightened(0.025))

func _cave():
	var basalt:=Color("595850")
	for side:float in SIDES:
		_begin("侧壁",1.1)
		_box(Vector3(side*2.21,0.92,0.2),Vector3(1.39,3.73,6.2),DRAB)
		_box(Vector3(side*1.53,1.19,-2.86),Vector3(0.32,2.68,0.61),TEAK)
		_rock(Vector3(side*4.21,0.83,0.97),Vector3(2.75,2.66,5.04),side*0.6,basalt)
		_rock(Vector3(side*6.22,0.06,1.73),Vector3(2.47,1.93,4.41),side*1.72,basalt.lightened(0.05))
		_rock(Vector3(side*2.46,0.39,-3.53),Vector3(1.14,1.19,1.08),side*2.22,basalt)
	_begin("坑道",1.72)
	_box(Vector3(0,0.79,1.76),Vector3(3.53,3.45,0.67),Color("141817"))
	_box(Vector3(0,0.05,-1.0),Vector3(3.35,0.28,5.05),ASH)
	_begin("岩顶",1.16,"roof")
	_box(Vector3(0,2.84,-0.23),Vector3(6.18,0.74,5.9),STONE)
	_rock(Vector3(0,3.54,1.21),Vector3(4.8,1.71,4.67),1.8,basalt)
	_rock(Vector3(0,2.1,4.26),Vector3(5.2,2.4,3.51),3.4,basalt.darkened(0.05))
	_box(Vector3(0,2.37,-3.01),Vector3(4.5,0.36,0.54),PLANK)
	_detail=true
	for j in 8:
		_rock(Vector3((j-3.5)*0.85,3.07,-2.9+sin(j)*0.44),Vector3(0.74,0.65+0.14*(j%3),1.3),0.65*j,basalt.lightened(0.025*(j%3)))

func _bunker():
	# Separate breastwork, piers and roof leave the embrasures clear.
	for side:float in SIDES:
		_begin("侧墙",1.24)
		_box(Vector3(6.32*side,1.15,0),Vector3(1.27,3.54,7.49),DRAB)
		_box(Vector3(6.53*side,0.38,0),Vector3(1.07,1.64,7.50),STONE,Basis(Vector3.BACK,side*0.168))
		for z:float in SIDES:
			var corner:=Vector3(side*5.96,1.15,z*3.97)
			_box(corner,Vector3(1.38,3.54,1.91),STONE,Basis(Vector3.UP,-side*z*PI/4))
		_begin("后壁",1.06)
		_box(Vector3(3.21*side,1.14,4.32),Vector3(4.78,3.54,1.21),STONE)
		_begin("枪眼侧柱",0.97)
		_box(Vector3(4.84*side,1.17,-4.30),Vector3(1.52,3.54,1.25),STONE)
		_begin("射击胸墙",0.96)
		var center:=Vector3(side*2.31,0,-4.31)
		_box(center+Vector3.UP*0.36,Vector3(3.64,2.19,1.22),STONE)
		_box(center+Vector3.UP*1.34,Vector3(3.64,0.24,1.39),DRAB)
		_box(center+Vector3.UP*0.35+Vector3.FORWARD*0.52,Vector3(3.61,1.73,0.55),DRAB,Basis(Vector3.RIGHT,0.24))
	_begin("中柱",1.16)
	_box(Vector3(0,1.18,-4.29),Vector3(1.04,3.52,1.23),DRAB)
	_begin("防爆门",0.78)
	_box(Vector3(0,1.04,4.11),Vector3(1.64,2.37,0.23),IRON)
	_box(Vector3(0,2.54,4.31),Vector3(1.73,0.79,1.26),STONE)
	_detail=true
	for i in 3: _box(Vector3(0,0.31+0.76*i,4.27),Vector3(1.66,0.12,0.17),ASH)
	_rod(Vector3(0.5,0.84,4.32),Vector3(0.5,1.34,4.32),0.05,ZINC)
	for i in 3:
		_begin("混凝土顶板",1.31,"roof")
		var x:=4.68*(i-1)
		var strip:=Vector3(x,0,0)
		var l:=10.39 if i==1 else 9.91
		_box(strip+Vector3.UP*3.22,Vector3(4.68,0.83,l),STONE)
		_box(strip+Vector3.UP*3.69,Vector3(4.68,0.19,l-0.18),DRAB)
		_box(strip+Vector3(0,2.54,-4.3),Vector3(4.67,0.72,1.51),DRAB)
		_detail=true
		_box(strip+Vector3(0,2.27,-5.01),Vector3(4.61,0.13,0.22),ASH)
		for j in 3:
			var vent:=strip+Vector3(j*0.67-0.66,3.78,2.9)
			_rod(vent,vent+Vector3.UP*0.47,0.19,IRON,8)
			_rod(vent+Vector3.UP*0.41,vent+Vector3.UP*0.55,0.28,ASH,8)


# Half-timbered bays have an open, shoot-through window between rails.
func _house_wall(p:Vector3,w:float,yaw:float,door:bool):
	var axes:=Basis(Vector3.UP,yaw)
	_begin("门廊" if door else "木墙",0.48)
	for side:float in SIDES:
		_box(p+axes*Vector3(w*side*0.365,1.52,0),Vector3(w*0.27,3.10,0.22),PLANK,axes)
		_box(p+axes*Vector3(side*(w*0.5-0.09),1.41,0),Vector3(0.17,3.46,0.34),TEAK,axes)
	if not door:
		_box(p+Vector3.UP*0.37,Vector3(w*0.46,1.65,0.21),PLANK,axes)
		_box(p+Vector3.UP*1.14,Vector3(w*0.55,0.14,0.44),TEAK,axes)
	_box(p+Vector3.UP*2.83,Vector3(w*0.48,0.55,0.23),PLANK,axes)
	_box(p+Vector3.UP*3.13,Vector3(w,0.22,0.37),TEAK,axes)
	_detail=true
	for side:float in SIDES:
		_box(p+axes*Vector3(w*0.23*side,1.41,0),Vector3(0.13,2.96,0.29),TEAK,axes)
		if not door:
			_box(p+axes*Vector3(w*0.337*side,1.87,-0.146),Vector3(w*0.19,1.37,0.13),Color("536354"),axes)
			for y:float in [1.32,2.37]:
				_box(p+axes*Vector3(w*0.337*side,y,-0.22),Vector3(w*0.19,0.14,0.05),DRAB,axes)
		for i in 8:
			var width:=w*0.27
			var x:=w*side*0.365
			if i<3 and not door:
				x=w*side*0.25
				width=w*0.5
			_box(p+axes*Vector3(x,0.24+i*0.35,-0.112),Vector3(width,0.038,0.034),Color("735535"),axes)

func _house():
	for side:float in SIDES:
		for i in 3:
			_house_wall(Vector3((i-1)*4.0,0,side*3.89),4.0,PI if side>0 else 0.0,i==1 and side<0)
		for z:float in SIDES:
			_house_wall(Vector3(5.89*side,0,z*1.89),3.78,side*(-PI/2),false)
		_begin("山墙",0.41,"truss")
		for i in 5:
			var width:=6.89-i*1.42
			_box(Vector3(5.91*side,3.39+i*0.39,0),Vector3(0.18,0.39,width),PLANK)
		_box(Vector3(6.035*side,4.14,0),Vector3(0.17,1.97,0.19),TEAK)
	for i in 3:
		var x:=(i-1)*4.32
		for side:float in SIDES:
			_begin("瓦檐",0.43,"roof")
			var pitch:=Basis(Vector3.RIGHT,side*0.46)
			var roof:=Vector3(x,4.19,2.32*side)
			_box(roof,Vector3(4.32,0.23,5.18),CLAY.darkened(0.037*((i+1)%3)),pitch)
			_box(roof+pitch*Vector3(0,-0.117,side*2.46),Vector3(4.32,0.27,0.21),TEAK,pitch)
			if side>0:
				_rod(Vector3(x-2.16,5.375,0),Vector3(x+2.16,5.375,0),0.23,Color("713a2b"),8)
			_detail=true
			for r in 11:
				var p:=roof+pitch*Vector3((r-5)*0.391,0.115,0)
				_box(p,Vector3(0.156,0.083,5.16),CLAY.lightened(0.038+0.026*(r%3)),pitch)
			for j in 3:
				_box(roof+pitch*Vector3((j-1)*1.44,-0.151,0),Vector3(0.17,0.17,5.19),TEAK,pitch)

func _gable(a:Vector3,b:Vector3,z:float):
	# Triangular end of each arched roof course. Clip the collision box
	# against the same inclined plane so the outside corners are clear.
	var left:=Vector3(a.x,a.y-0.085,z)
	var right:=Vector3(b.x,b.y-0.085,z)
	var corner:=Vector3(a.x,right.y,z) if left.y>right.y else Vector3(b.x,left.y,z)
	var back:=Vector3.BACK*0.164
	_tri(left-back,right-back,corner-back,ZINC)
	_tri(left+back,corner+back,right+back,ZINC)
	_face(left-back,left+back,right+back,right-back,ZINC)
	_face(right-back,right+back,corner+back,corner-back,ZINC)
	_face(corner-back,corner+back,left+back,left-back,ZINC)
	var center:=(left+right)*0.5
	_shape(center,Vector3(4.08,absf(a.y-b.y),0.328),Basis.IDENTITY)
	_piece.shapes[-1].append(Plane(Vector3(a.y-b.y,4.08,0).normalized(),0))

func _hangar():
	# Side walls and high clerestory. Panels break independently at each bay.
	for side:float in SIDES:
		for i in 4:
			_begin("侧墙跨间",0.74)
			var p:=Vector3(side*15.83,0,i*6-9)
			_box(p+Vector3.UP*0.56,Vector3(0.56,2.34,6.0),STONE)
			_box(p+Vector3.UP*3.64,Vector3(0.28,3.85,5.99),ZINC)
			_box(p+Vector3.UP*6.28,Vector3(0.22,1.49,5.99),GLASS)
			_box(p+Vector3.UP*7.52,Vector3(0.31,1.08,5.99),IRON)
			var x:=side*0.14
			for dz:float in SIDES:
				_box(p+Vector3(0,4.02,dz*2.88),Vector3(0.54,8.17,0.23),IRON)
			_detail=true
			for j in 9:
				_box(p+Vector3(x*1.25,3.62,j*0.63-2.52),Vector3(0.142,3.90,0.105),Color("73827e"))
				_box(p+Vector3(x,6.29,j*0.63-2.52),Vector3(0.096,1.51,0.097),LIME)
			for y:float in [5.56,6.29,6.99]:
				_box(p+Vector3(x,y,0),Vector3(0.17,0.105,5.83),IRON)
		_begin("推拉门",0.63)
		var door:=Vector3(side*11.87,3.84,-11.82)
		_box(door,Vector3(7.74,8.51,0.28),Color("65705d"))
		for dx:float in SIDES:
			_box(door+Vector3(3.71*dx,0.2,0),Vector3(0.28,8.13,0.53),IRON)
		for j in 2:
			var offset:=Vector3(0,1.97+j*3.8,-11.98)+Vector3.RIGHT*door.x
			_box(offset+Vector3.UP*1.97,Vector3(7.76,0.21,0.19),IRON)
			for dx:float in SIDES:
				_beam(offset+Vector3(-3.73,dx*1.85,0),offset+Vector3(3.73,-dx*1.85,0),0.167,ZINC)
		_detail=true
		for j in 12:
			_box(door+Vector3(j*0.6-3.3,0.22,-0.146),Vector3(0.08,7.89,0.069),DRAB)
	# Riveted barrel vault, sheet-by-sheet. The trusses coexist with the
	# curved skin, leaving the full centre aisle and entrance clear.
	for i in 8:
		var a:=Vector3(i*4.08-16.32,0,0)
		var b:=a+Vector3.RIGHT*4.08
		a.y=8.05+4.41*(1.0-pow(a.x/16.32,2))
		b.y=8.05+4.41*(1.0-pow(b.x/16.32,2))
		var pitch:=Basis(Vector3.BACK,atan2(b.y-a.y,4.08))
		var width:=a.distance_to(b)
		var mid:=(a+b)*0.5
		for side:float in SIDES:
			_begin("门楣" if side<0 else "后墙",0.69,"truss" if side<0 else "wall")
			var z:=side*11.82
			var y:=7.51 if side<0 else -0.5
			var h:=minf(a.y,b.y)-0.125-y
			_box(Vector3(mid.x,y+0.5*h,z),Vector3(4.08,h+0.08,0.35),ZINC)
			_gable(a,b,z)
			_box(Vector3(mid.x,7.74,z),Vector3(4.08,0.42,0.57),IRON)
			if absf(mid.x)<12:
				_box(Vector3(mid.x,8.77,z+side*0.19),Vector3(3.68,1.28,0.12),GLASS)
				for m in 4:
					_box(Vector3(mid.x-1.11+m*0.74,8.77,z+side*0.28),Vector3(0.091,1.30,0.08),ZINC)
			_beam(Vector3(a.x,y,z),Vector3(a.x,a.y,z),0.49,IRON)
			_beam(Vector3(a.x,y,z),Vector3(b.x,b.y,z),0.28,IRON)
		for j in 4:
			_begin("拱顶钢板",0.61,"roof")
			var p:=mid+Vector3.BACK*(j*6.21-9.315)
			_box(p,Vector3(width+0.055,0.26,6.21),Color("788482").lightened(0.021*((j+i)%3)),pitch)
			_box(p+pitch*Vector3(0,-0.34,-2.62),Vector3(width+0.31,0.56,0.32),IRON,pitch)
			_detail=true
			for rib in 3:
				_box(p+pitch*Vector3(width*(rib-1)/3.0,0.145,0),Vector3(0.083,0.097,6.20),ZINC,pitch)


func _fuel():
	# Three independent drums with dished rims, vent caps and inspection ladders.
	for i in 3:
		_begin("储油罐 %d" % (i+1),0.69,"tank")
		var p:Vector3=[Vector3(-3.74,0,2.24),Vector3(3.74,0,2.24),Vector3(0,0,-2.61)][i]
		var height:=6.79 if i==2 else 5.57
		var h:=p+Vector3.UP*height
		_rod(p-Vector3.UP*0.52,p+Vector3.UP*0.38,2.91,STONE,18)
		_rod(p+Vector3.UP*0.37,h,2.61,Color("a49f83") if i!=1 else ZINC,22)
		_rod(h-Vector3.UP*1.35,h-Vector3.UP*0.84,2.644,RUST,22)
		_rod(h-Vector3.UP*0.18,h+Vector3.UP*0.12,2.71,IRON,22)
		_rod(h+Vector3.UP*0.087,h+Vector3.UP*0.33,2.50,ZINC,22)
		_rod(h,h+Vector3.UP*0.91,0.28,IRON,8)
		_rod(h+Vector3.UP*0.89,h+Vector3.UP*1.05,0.52,RUST,10)
		_detail=true
		for fraction:float in [0.14,0.43,0.67]:
			var q:=p.lerp(h,fraction)
			_rod(q,q+Vector3.UP*0.087,2.655,IRON,22)
		var heading:=Basis(Vector3.UP,PI if i==2 else (-0.55 if i==0 else 0.55))
		var ladder:=p+heading.z*2.85
		for side:float in SIDES:
			var rail:=ladder+heading.x*side*0.34
			_rod(rail,rail+Vector3.UP*(height+0.98),0.058,IRON,5)
			for offset:float in [0.11,0.82]:
				var pin:=rail+Vector3.UP*height*offset
				_rod(pin,pin-heading.z*0.42,0.052,IRON,4)
		for j in floori(height/0.393):
			var step:=ladder+Vector3.UP*(j*0.393+0.38)
			_rod(step-heading.x*0.34,step+heading.x*0.34,0.039,LIME,4)
		var port:=h-heading.z*1.55
		_rod(port+Vector3.UP*0.28,port+Vector3.UP*0.59,0.58,IRON,12)
		_rod(port+Vector3.UP*0.57,port+Vector3.UP*0.66,0.53,STONE,12)

func _tree(variant:int):
	_begin("椰树",0.30,"trunk")
	var height:=7.4+variant*0.79
	var root:=Vector3.ZERO
	_rod(Vector3.DOWN*0.62,Vector3.UP*0.05,0.28,ASH,7)
	var head:=Vector3(1.47, height,0.68)
	_piece.crown=head
	var prev:=root
	for i in range(1,5):
		var u:=i*0.25
		var p:=root.lerp(head,u)
		p.z+=0.54*sin(PI*u)
		p.x+=sin(PI*u)*(0.65+0.09*variant)
		_rod(prev,p,0.267-0.037*i,Color("806343").darkened((i%2)*0.12),6)
		prev=p
	# Leaves are open to fire. Each frond curves away from the crown and
	# carries a folded spine, with a warmer underside visible from below.
	for i in 13:
		var az:=2.40*i+variant
		var dir:=Vector3(cos(az),0,sin(az))
		var across:=Vector3.UP.cross(dir)
		var length:=(3.91-0.13*i)*(1+0.16*sin(1.69*i))
		var up:=1.52+0.16*i
		var tip:=head+dir*length+Vector3.UP*(up-3.58)
		var paint:=Color("516637").lightened(0.048*(i%4))
		var joint:=head+dir*length*0.49+Vector3.UP*(up*0.68)
		var left:=joint-across*0.54-Vector3.UP*0.27
		var right:=joint+across*0.54-Vector3.UP*0.27
		for side:float in SIDES:
			var edge:=left if side<0 else right
			var a:=head if side<0 else tip
			var b:=tip if side<0 else head
			_tri(a,joint,edge,paint.darkened(0.29))
			_tri(joint,b,edge,paint.darkened(0.29))
			_tri(joint,a,edge,paint)
			_tri(b,joint,edge,paint)
		_detail=true
		for j in 3:
			var a:=joint.lerp(tip,j*0.23)
			var b:=joint.lerp(tip,j*0.23+0.24)
			var fray:=b+across*(0.62-0.14*j)*(-1 if i%2 else 1)-Vector3.UP*0.49
			_tri(a,b,fray,paint)
			_tri(b,a,fray,paint)
		_detail=false


# Blast exposure is measured to the closest actual plate, not a site's
# origin. A hollow arch and the gaps between tanks do not absorb impacts.
func _surface_distance(point:Vector3,part:Dictionary)->float:
	var dist:=INF
	for shape in part.shapes:
		var q:Vector3=shape[0]*point
		var half_size:Vector3=shape[1].size*0.5
		if shape[2]>0:
			var r:=maxf(0,Vector2(q.x,q.z).length()-shape[2])
			dist=minf(dist,Vector2(r,maxf(0,absf(q.y)-half_size.y)).length())
		else:
			var gap:=(q.abs()-half_size).max(Vector3.ZERO).length()
			if shape.size()>3: gap=maxf(gap,shape[3].distance_to(q))
			dist=minf(dist,gap)
	return dist

func blast(p:Vector3,radius:float,power:float,hit:Array=[])->int:
	if radius<=0 or power<=0: return 0
	var destroyed:=0
	var extent:=Vector3.ONE*radius
	var candidates:=_near(p-extent,p+extent)
	if hit.size()==3 and hit[1].id not in candidates:
		candidates=candidates.duplicate()
		candidates.append(hit[1].id)
	for i in candidates:
		var site:Dictionary=sites[i]
		var direct:bool=hit.size()==3 and hit[1].id==i
		if site.kind=="heap":
			if not site.dead and (direct or site.bounds.grow(radius).has_point(p)):
				var heap:Dictionary=site.parts[0]
				var falloff:float=1.0 if direct else maxf(0.,1.-_surface_distance(site.inv*p,heap)/radius)
				heap.hp-=power*falloff
				if heap.hp<=0:
					heap.dead=true
					site.dead=true
					var frame:Transform3D=site.pile.get_instance_transform(site.slot)
					frame.basis.y*=.12
					site.pile.set_instance_transform(site.slot,frame)
					destroyed+=1
			continue
		if site.kind=="landmark":
			if monuments!=null and not site.dead and (direct or site.bounds.grow(radius).has_point(p)):
				destroyed+=monuments.damage(site,p,radius,power,hit[2] if direct else {})
			continue
		if not direct and not site.bounds.grow(radius).has_point(p): continue
		var local:Vector3=site.inv*p
		var broken:=0
		for part in site.parts:
			if part.dead: continue
			var struck:bool=direct and hit[2].id==part.id
			var amount:=power*1.33
			if not struck:
				if not part.bounds.grow(radius).has_point(local): continue
				var fraction:=1.0-_surface_distance(local,part)/radius
				if fraction<=0: continue
				var attenuation:=1.83 if site.kind in ["cave","bunker"] else 1.04
				amount=power*pow(fraction,attenuation if power>=1.6 else 2.73)
				if power<1.6: amount*=0.80
				if power<0.2: amount*=0.20
			if amount<0.007: continue
			var was_intact:bool=part.hp>0.48*part.max_hp
			part.hp-=amount
			if part.hp<=0:
				_break(site,part,p,power)
				broken+=1
			elif was_intact and part.hp<=0.48*part.max_hp and site.kind not in ["tree","poplar"]:
				_dirty[i]=true
		if broken>0:
			destroyed+=broken+_support(site,p)
			if urban!=null and Blocks.housing(site.kind):urban.mark(site)
		# Terrain deformation follows the hit, so settle old wrecks next tick.
		if power>=0.70 and site.kind not in ["tree","poplar"] and not _dirty.has(i): _dirty[i]=false
	return destroyed

func _break(site:Dictionary,part:Dictionary,impact:Vector3,power:float):
	part.dead=true
	part.hp=0.0
	var p:Vector3=site.frame*part.bounds.get_center()
	if site.kind in ["tree","poplar"]:
		var away:Vector3=site.pos-impact
		away.y=0
		if away.length_squared()<0.01: away=Vector3.RIGHT.rotated(Vector3.UP,_rng.randf_range(-PI,PI))
		_fallen.append({"site":site,"age":0.0,"axis":Vector3.UP.cross(away).normalized()})
		return
	_dirty[site.id]=true
	if site.kind=="fuel":
		secondary.append(p)
		_ignite(p,site.id,2.1,31.0)
	elif site.kind=="stores" and power>0.6:
		_ignite(p,site.id,0.84,8.0)
	elif site.kind in ["house","hangar","tower","airframe","post","shed","tenement","ruin","farm","factory","archway","wreck"] and power>=0.7:
		_ignite(p,site.id,1.22 if site.kind=="house" else 1.56,13.0)
	_scatter(p,impact,site,part,power)

# Trace surviving load paths through roof sheets and trusses. Breaking one
# wall need not bring down a whole roof, but an unsupported span must fall.
func _support(site:Dictionary,impact:Vector3)->int:
	if urban!=null and Blocks.housing(site.kind):return urban.support(site,impact)
	var free:=[]
	var fixed:=[]
	var supports:=0
	var roof:=0
	var lost_roof:=0
	for part in site.parts:
		if part.role in ["roof","truss"]:
			if part.role=="roof":
				roof+=1
				if part.dead: lost_roof+=1
			if not part.dead: free.append(part)
		else:
			supports+=1
			if not part.dead: fixed.append(part)
	if roof==0:
		site.dead=fixed.is_empty()
		return 0
	var failed:bool=fixed.size()<=0.35*supports or lost_roof>=0.76*roof
	if not failed:
		var next:=0
		while next<fixed.size() and not free.is_empty():
			var joint:AABB=fixed[next].bounds.grow(0.13)
			for i in range(free.size()-1,-1,-1):
				if joint.intersects(free[i].bounds):
					fixed.append(free[i])
					free.remove_at(i)
			next+=1
	if failed:
		site.dead=true
		for piece in fixed:
			if piece.hp<0.44*piece.max_hp: free.append(piece)
	for section in free: _break(site,section,impact,0.44)
	return free.size()

func _ignite(p:Vector3,id:int,size:float,life:float):
	var spacing_sq:=9.0 if size>2.0 else 104.0
	for fire in _burns:
		if fire.id==id and Vector2(fire.pos.x-p.x,fire.pos.z-p.z).length_squared()<spacing_sq:
			fire.life=maxf(fire.life,life)
			return
	if _burns.size()>=7: _burns.pop_front()
	# Stagger plume cycles and spread them away from regular panel centres.
	var scatter:=1.52 if sites[id].kind=="hangar" else 0.53
	p+=Vector3.RIGHT.rotated(Vector3.UP,_flicker.randf()*TAU)*_flicker.randf_range(0.25,scatter)
	_burns.append({"pos":p,"id":id,"size":size*_flicker.randf_range(0.64,1.14),
		"life":life,"clock":_flicker.randf_range(0.0,0.22)})

# Airborne chips are bounded even when a whole row of roofs comes down.
# Permanent rubble is batched back into the single mesh for each building.
func _scatter(p:Vector3,impact:Vector3,site:Dictionary,part:Dictionary,power:float):
	var limit:=12 if g!=null and g.get("low_spec")==true else 24
	if _debris.size()>=limit: return
	var kind:String=site.kind
	var panel:bool=part.role=="roof"
	# Non-contact roof sheets can peel away from the newly opened hole.
	# Keep some slots in reserve for them even if the walls fail first.
	if panel and not part.bounds.grow(0.55).has_point(site.inv*impact):
		var key:=kind+"_"+str(site.id%3)+"_"+str(part.id)
		if not _fragments.has(key):
			var intact:=part.duplicate()
			intact.dead=false
			intact.hp=intact.max_hp
			_fragments[key]=_assemble([intact])
		var slab:=MeshInstance3D.new()
		slab.mesh=_fragments[key]
		slab.transform=site.frame
		add_child(slab)
		var axis:=Vector3.RIGHT.rotated(Vector3.UP,_rng.randf_range(-PI,PI))
		var vel:Vector3=(p-impact).normalized()*minf(power,1.3)+Vector3.DOWN*1.1
		_debris.append({"node":slab,"v":vel,"pivot":part.bounds.get_center(),
			"spin":axis*_rng.randf_range(0.52,1.48),"life":2.4,"bounce":false})
	limit=limit*2/3
	if _debris.size()>=limit: return
	if not _fragments.has(kind):
		var block:=BoxMesh.new()
		var mat:=StandardMaterial3D.new()
		mat.albedo_color=TEAK if kind=="house" else (IRON if kind in ["fuel","hangar"] else STONE)
		block.material=mat
		_fragments[kind]=block
	for j in mini(limit-_debris.size(),2 if power<0.8 else 4):
		var node:=MeshInstance3D.new()
		node.mesh=_fragments[kind]
		node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var along:=_rng.randf_range(0.4,1.33)
		node.scale=Vector3(along,0.14,0.46) if panel or kind=="house" else Vector3(0.27,0.23,0.33)*along
		var angle:=_rng.randf_range(-PI,PI)
		var side:=Vector3.RIGHT.rotated(Vector3.UP,angle)
		node.position=p+side*_rng.randf_range(0.13,0.68)
		node.rotation=Vector3(0,angle,angle*0.5)
		add_child(node)
		var speed:=sqrt(power)*_rng.randf_range(2.4,6.1)
		var vel:=((p-impact).normalized()+side)*speed
		vel.y=_rng.randf_range(1.6,4.7) if power>=0.7 else -0.5
		_debris.append({"node":node,"v":vel,"pivot":Vector3.ZERO,"spin":side*6.37+Vector3.UP*angle,"life":2.35,"bounce":true})

func _ground(site:Dictionary,local:Vector3)->Vector3:
	var world:Vector3=site.frame*local
	local.y=terrain.height_at(world)-site.pos.y
	return local

# A torn cross-section rather than an intact box with a darker material.
func _stub(p:Vector3,size:Vector3,paint:Color):
	var foot:=[]
	var crest:=[]
	for corner:Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
		var v:=Vector3(corner.x*size.x*0.5,0,corner.y*size.z*0.5)
		foot.append(p+v-Vector3.UP*0.31)
		crest.append(p+v*_chips.randf_range(0.71,0.98)+Vector3.UP*size.y*_chips.randf_range(0.48,1.21))
	for i in 4:
		var k:=(i+1)%4
		_face(foot[i],crest[i],crest[k],foot[k],paint)
		_tri(p+Vector3.UP*size.y*0.59,crest[k],crest[i],paint.darkened(0.31))

func _remains(site:Dictionary,part:Dictionary):
	_chips.seed=9125+site.id*211+part.id
	var box:AABB=part.bounds
	var p:=_ground(site,box.get_center())
	var steel:bool=site.kind in ["hangar","fuel","obstacle","tower","airframe","shed"]
	var wood:bool=site.kind in ["house","stores"]
	var axis:=Vector3.RIGHT if box.size.x>box.size.z else Vector3.BACK
	var material:=IRON if steel else (TEAK if wood else DRAB)
	match part.role:
		"bags":
			_stub(p,Vector3(1.63,0.18,0.75),Color("867553"))
		"hedgehog":
			_beam(p+Vector3(-1.28,0.06,0.23),p+Vector3(0.85,0.44,-0.75),0.18,IRON)
			_beam(p+Vector3(0.38,0,1.23),p+Vector3(-0.49,0.27,-0.71),0.21,ASH)
		"tank":
			_rod(p-Vector3.UP*0.22,p+Vector3.UP*0.24,2.92,ASH,16)
			for i in range(10):
				var angle:=TAU*i/12.0
				var arc:=Vector3.RIGHT.rotated(Vector3.UP,angle)
				var h:=_chips.randf_range(0.27,0.81)
				_box(p+arc*2.50+Vector3.UP*(h*0.5+0.11),Vector3(0.11,h,1.39),ASH,
					Basis(Vector3.UP,angle)*Basis(Vector3.BACK,-0.23))
		"roof","truss":
			var tilt:=Basis(Vector3.UP,_chips.randf_range(-0.74,0.74))*Basis(Vector3.RIGHT,0.12)
			var scrap:=CLAY.darkened(0.31) if wood else material
			_box(p+Vector3.UP*0.11,Vector3(box.size.x*0.67,0.25,1.27),scrap,tilt)
			_beam(p-axis*1.18,p+axis*1.5+Vector3.UP*0.45,0.21,ASH)
		_:
			var span:=maxf(box.size.z,box.size.x)
			var n:=maxi(1,ceili(span/1.53))
			for j in n:
				var patch:=_ground(site,p+axis*span*((j+0.5)/n-0.5))
				var dims:=box.size-axis*span*(1.0-0.94/n)
				dims.y=0.38 if not wood else 0.22
				_stub(patch,dims,material)
				if j%2==0:
					_beam(patch,patch+axis*0.46+Vector3.UP*_chips.randf_range(0.44,1.14),
						0.142 if wood else 0.087,ASH)
	_detail=true
	for i in 4:
		var angle:=_chips.randf_range(-PI,PI)
		var r:=_chips.randf_range(0.33,1.88)
		var q:=_ground(site,p+Vector3.RIGHT.rotated(Vector3.UP,angle)*r)
		_box(q+Vector3.UP*0.068,Vector3(r*0.51,0.184,0.36),material.darkened(_chips.randf_range(0,0.33)),
			Basis(Vector3.UP,angle)*Basis(Vector3.BACK,_chips.randf_range(-0.33,0.33)))
	part.wreck=_take_geometry()

func _settle(site:Dictionary):
	var undermined:=false
	var needs_mesh:bool=_dirty[site.id]
	for part in site.parts:
		if part.dead:
			needs_mesh=true
			continue
		if not part.has("seat"): continue
		var world:Vector3=site.frame*part.bounds.get_center()
		if terrain.height_at(world)<part.seat-0.86:
			_break(site,part,world,0.45)
			undermined=true
	if undermined: _support(site,site.pos)
	elif not needs_mesh: return
	_rubble=true
	for part in site.parts:
		if part.dead: _remains(site,part)
	_rubble=false
	if urban!=null and Blocks.housing(site.kind):urban.detach(site)
	site.node.mesh=_assemble(site.parts)

func _fall_angle(tree:Dictionary,frame:Transform3D)->float:
	# Account for the palm's built-in lean and the new slope under its crown.
	var axis:Vector3=tree.axis
	var crown:Vector3=frame.basis*tree.site.parts[0].crown
	var offset:=axis.cross(crown).y
	var lean:=atan2(offset,crown.y)
	var drop:=Basis(axis,PI*0.5+lean)*crown
	var rise:float=terrain.height_at(frame.origin+drop)-frame.origin.y+0.59
	return acos(clampf(rise/Vector2(offset,crown.y).length(),-0.44,0.55))+lean

func step(d:float):
	if monuments!=null:monuments.advance(d)
	if not _dirty.is_empty():
		for i in _dirty.keys(): _settle(sites[i])
		_dirty.clear()
	for i in range(_fallen.size()-1,-1,-1):
		var tree:Dictionary=_fallen[i]
		tree.age+=d
		var q:=minf(1,tree.age/1.13)
		var pose:Transform3D=tree.site.frame
		pose.origin.y=terrain.height_at(pose.origin)
		pose.basis=Basis(tree.axis,_fall_angle(tree,pose)*q*q)*pose.basis
		tree.site.node.transform=pose
		if q>=1: _fallen.remove_at(i)
	for i in range(_debris.size()-1,-1,-1):
		var chunk:Dictionary=_debris[i]
		var node:MeshInstance3D=chunk.node
		chunk.life-=d
		chunk.v.y-=9.81*d
		var center:Vector3=node.transform*chunk.pivot+chunk.v*d
		node.rotation+=chunk.spin*d
		node.position=center-node.basis*chunk.pivot
		var ground:float=terrain.height_at(center)+0.085
		if center.y<ground:
			if chunk.bounce and chunk.v.y< -1.7:
				chunk.bounce=false
				chunk.v*=Vector3(0.47,-0.29,0.47)
				node.position.y=ground
			else: chunk.life=0
		if chunk.life<=0:
			node.queue_free()
			_debris.remove_at(i)
	for i in range(_burns.size()-1,-1,-1):
		var fire:Dictionary=_burns[i]
		fire.life-=d
		if fire.life<=0:
			_burns.remove_at(i)
			continue
		fire.clock-=d
		if fire.clock<=0:
			fire.clock=_flicker.randf_range(0.17,0.38)
			var p:Vector3=fire.pos
			p+=Vector3.RIGHT.rotated(Vector3.UP,_flicker.randf()*TAU)*fire.size*_flicker.randf_range(0.08,0.52)
			p.y=terrain.height_at(p)-fire.size*0.19
			if g!=null and g.get("fx")!=null:
				g.fx.smoke(p,fire.size*_flicker.randf_range(0.72,1.18)*clampf(fire.life/3.0,0.28,1.0),true)

# Offset courses of bulging sacks follow five independently breached arcs.
func _sandbags():
	for bay in range(-2,3):
		_begin("沙袋垛",0.57,"bags")
		var x:=bay*1.57
		var yaw:=-atan(0.168*x)
		var rot:=Basis(Vector3.UP,yaw)
		var center:=Vector3(x,0,x*x*0.084)
		var length:=1.62/cos(yaw)
		_shape(center+Vector3.UP*0.47,Vector3(length,1.08,0.69),rot)
		for row in 4:
			var odd:=row%2
			for i in 2+odd:
				var half:=odd==1 and i!=1
				var w:=length*(0.25 if half else 0.50)
				var u:=(i-1)*0.375 if odd else (i-0.5)*0.5
				var tilt:=float((i+row+bay+3)%3-1)
				var p:=center+rot*Vector3(length*u,0.074+row*0.254,0.039*tilt)
				var tint:=Color("aa9366").darkened((3-row)*0.036+0.067*(tilt+1.0))
				var curve:=rot*Basis(Vector3.UP,0.068*tilt)
				var xx:=curve.x*w*0.5
				var yy:=Vector3.UP*0.153
				var zz:=curve.z*(0.40-row*0.032)
				var rim:=[p-xx-zz,p+xx-zz,p+xx+zz,p-xx+zz]
				var top:=[]
				var base:=[]
				for q:Vector3 in rim:
					top.append(p.lerp(q,0.76)+yy)
					base.append(p.lerp(q,0.78)-yy)
				for j in 4:
					var k:=(j+1)%4
					_face(base[j],rim[j],rim[k],base[k],tint.darkened(0.18))
					_face(rim[j],top[j],top[k],rim[k],tint)
				_face(top[3],top[2],top[1],top[0],tint.lightened(0.075))
				_face(base[0],base[1],base[2],base[3],tint.darkened(0.2))

func _stores():
	_begin("弹药箱",0.39)
	for row in 3:
		for i in (1 if row==2 else 2):
			var p:=Vector3(-1.73+row*0.044,0.259+row*0.51,i*0.93-0.42+row*0.1)
			var axes:=Basis(Vector3.UP,row*0.063-0.04)
			_box(p,Vector3(1.43,0.49,0.88),PLANK.darkened(i*0.14),axes)
			for side:float in SIDES:
				_box(p+axes.x*side*0.52,Vector3(0.091,0.525,0.915),TEAK,axes,false)
			_detail=true
			_box(p-axes.z*0.448,Vector3(0.38,0.173,0.032),LIME,axes)
			_box(p+axes.z*0.448,Vector3(0.29,0.13,0.032),DRAB,axes)
			_detail=false
	_begin("帆布货垛",0.48)
	var tarp:=Color("5b674d")
	_box(Vector3(0,0.62,0.15),Vector3(1.83,1.48,2.1),tarp)
	for side:float in SIDES:
		var rot:=Basis(Vector3.BACK,-side*0.42)
		var fold:=Vector3(0.46*side,1.44,0.15)
		_box(fold,Vector3(1.062,0.18,2.23),tarp.lightened(0.052),rot)
		for z:float in [-0.48,0.77]:
			_box(Vector3(side*0.92,0.64,z),Vector3(0.061,1.33,0.088),LIME,Basis.IDENTITY,false)
			_box(Vector3(fold.x,1.54,z),Vector3(1.04,0.043,0.088),LIME,rot,false)
		_detail=true
		for i in 6:
			_box(Vector3(side*0.915,0.59,i*0.34-0.67),Vector3(0.061,1.17,0.045),DRAB)
		_detail=false
	_begin("燃料桶",0.37)
	for i in 3:
		var p:Vector3=[Vector3(1.53,0,-0.61),Vector3(2.16,0,0.02),Vector3(1.46,0,0.68)][i]
		_rod(p-Vector3.UP*0.08,p+Vector3.UP*1.14,0.396,IRON if i!=1 else RUST,12)
		_detail=true
		for y:float in [0.19,0.76,1.09]:
			_rod(p+Vector3.UP*y,p+Vector3.UP*(y+0.058),0.417,ASH,10)
		_rod(p+Vector3(0.21,1.13,0),p+Vector3(0.21,1.21,0),0.082,ZINC,6)
		_detail=false

# Three orthogonal rolled-steel beams. Their flanges have separate hit
# volumes so a shot between the legs passes through to the beach.
func _obstacle():
	_begin("交叉钢梁",0.81,"hedgehog")
	var p:=Vector3.UP*0.83
	for i in 3:
		var heading:=Basis(Vector3.UP,TAU*i/3.0)
		var axes:=heading*Basis(Vector3.RIGHT,acos(1.0/sqrt(3.0)))
		_box(p,Vector3(0.079,3.33,0.269),Color("6b5343"),axes)
		for side:float in SIDES:
			_box(p+axes.z*0.141*side,Vector3(0.235,3.36,0.054),IRON,axes)
			_detail=true
			_box(p+axes.y*0.33+axes.z*0.173*side,Vector3(0.291,0.43,0.057),ASH,axes)
			for h:float in [0.23,0.43]:
				_rod(p+axes.y*h+axes.z*0.18*side,p+axes.y*h+axes.z*0.23*side,0.037,ZINC,5)
			_detail=false

# A timber-and-soil gun revetment. Gaps between these emplacements
# stay open for infantry and mobile armour. Each bay can be breached.
func _revetment():
	var earth:=Color("857050")
	for j in range(-2,3):
		var facing:=Basis(Vector3.UP,-j*0.47)
		var p:=facing*Vector3(0,0,-6.6)
		_begin("防爆土堤",1.03)
		_box(p+Vector3.UP*0.18,Vector3(3.4,1.63,2.66),earth.darkened(0.17),facing)
		_box(p+Vector3.UP*1.24,Vector3(3.32,0.76,1.95),earth,facing)
		var slope:=facing*Basis(Vector3.RIGHT,-0.59)
		_box(p+facing*Vector3(0,0.59,-1.39),Vector3(3.8,2.05,0.82),earth,slope)
		_detail=true
		for k in 5:
			var line:=p+facing*Vector3(0,0.22+k*0.29,1.21)
			_rod(line-facing.x*1.51,line+facing.x*1.51,0.16,TEAK,6)
		for side:float in SIDES:
			var post:=p+facing*Vector3(side,0,1.39)
			_rod(post,post+Vector3.UP*1.63,0.13,PLANK,6)

# The cabin, balcony, concrete feet and signal mast follow the same
# structural load paths as the hangar so unsupported spans collapse.
func _tower():
	for x:float in SIDES:
		for z:float in SIDES:
			_begin("塔基立柱",1.38)
			var foot:=Vector3(x*2.68,0,z*2.68)
			_box(foot+Vector3.UP*0.48,Vector3(1.81,2.16,1.81),STONE)
			_box(foot+Vector3.UP*5.14,Vector3(0.67,10.42,0.67),DRAB)
			_detail=true
			for step in 2:
				var start:=foot+Vector3.UP*(1.45+4.31*step)
				_beam(start,start+Vector3(-x*5.36,4.3,0),0.21,IRON)
				_beam(start,start+Vector3(0,4.3,-z*5.36),0.21,IRON)
				_box(start,Vector3(0.88,0.32,0.88),ZINC)
	_begin("环形观察台",1.04,"truss")
	_box(Vector3.UP*10.51,Vector3(9.38,0.54,9.38),DRAB)
	_detail=true
	for j in 4:
		var rot:=Basis(Vector3.UP,PI*0.5*j)
		for k in 7:
			_box(rot*Vector3(k*1.52-4.56,11.22,4.59),Vector3(0.09,1.0,0.09),IRON,rot)
		for y:float in [11.13,11.74]:
			_box(rot*Vector3(0,y,4.59),Vector3(9.24,0.09,0.09),ZINC,rot)
	# A stair wraps around the inside of the tower.
	for j in 4:
		var rot:=Basis(Vector3.UP,PI*0.5*j)
		for k in 11:
			var step:=rot*Vector3(-2.1+k*0.4,0.16+j*2.58+k*0.235,-1.84)
			_box(step,Vector3(0.48,0.18,1.17),TEAK,rot)
	for j in 4:
		var rot:=Basis(Vector3.UP,PI*0.5*j)
		_begin("指挥室玻璃窗",0.58,"truss")
		_box(rot*Vector3(0,11.41,3.0),Vector3(6.15,1.29,0.33),LIME,rot)
		_box(rot*Vector3(0,13.06,3.09),Vector3(6.34,2.13,0.17),GLASS,rot*Basis(Vector3.RIGHT,0.092))
		_detail=true
		for k in 6:
			_box(rot*Vector3(k*1.244-3.11,13.06,3.12),Vector3(0.14,2.16,0.31),IRON,rot*Basis(Vector3.RIGHT,0.092))
		_box(rot*Vector3(0,12.04,3.08),Vector3(6.3,0.14,0.48),DRAB,rot)
	_begin("管制室顶棚",0.72,"roof")
	_box(Vector3.UP*14.25,Vector3(7.42,0.39,7.42),IRON)
	_box(Vector3.UP*14.52,Vector3(6.53,0.24,6.53),ZINC)
	_begin("信号桅杆",0.46,"truss")
	_rod(Vector3.UP*14.54,Vector3.UP*20.4,0.17,IRON,8)
	_box(Vector3.UP*18.88,Vector3(4.65,0.13,0.15),ZINC)
	_detail=true
	for x:float in SIDES:
		_beam(Vector3(x*2.61,14.61,0),Vector3.UP*19.4,0.052,IRON)
		_box(Vector3(x*1.97,18.15,0),Vector3(0.61,1.31,0.083),RUST)
		_box(Vector3(x*1.97,18.15,0),Vector3(0.63,0.45,0.097),LIME)

# Staggered toe boards, stockpiled soil and a covered bay. Keep each 6 m
# stretch independent so a shell tears a gap in a single firing position.
func _trench():
	for j in range(-2,3):
		var angle:=float(j%2)*0.39
		var facing:=Basis(Vector3.UP,angle)
		var offset:=Vector3(5.78*j,0,0 if j%2==0 else 1.05*signi(j))
		for side:float in SIDES:
			_begin("壕堑土垒",0.79)
			var at:=offset+facing.z*(side*1.91)
			var h:=1.28 if side<0 else 0.85
			_box(at+Vector3.UP*(h*0.5-0.28),Vector3(6.16,h+0.56,1.61),Color("675846"),facing)
			var slope:=facing*Basis(Vector3.RIGHT,-side*0.53)
			_box(at+facing.z*side*1.05+Vector3.UP*0.22,Vector3(6.11,0.73,2.2),Color("796b50"),slope)
			_box(at-facing.z*side*0.83+Vector3.UP*0.38,Vector3(5.96,1.1,0.16),TEAK,facing)
			_detail=true
			for u in range(-2,3):
				var post:=at+facing.x*(u*1.23)-facing.z*side
				_box(post+Vector3.UP*0.47,Vector3(0.16,1.1,0.14),PLANK,facing)
			if side<0:
				for k in 7:
					var bag:=at+facing.x*(k-3)*0.82
					_box(bag+Vector3.UP*(h+0.09),Vector3(0.78,0.29,0.62),Color("998663"),facing)
		if j==0:
			_begin("遮蔽木棚",0.41,"roof")
			_box(offset+Vector3.UP*1.22,Vector3(4.51,0.34,3.18),TEAK)

func _post():
	# A canvas squad camp. Each tent and its supplies disappear separately.
	for j in 3:
		_begin("帆布营帐",0.32)
		var at:=Vector3((j-1)*8.3,0,1.1*(j%2))
		var cloth:=Color("697455") if j==1 else Color("7c8062")
		_box(at+Vector3.UP*0.54,Vector3(5.62,1.68,8.2),cloth.darkened(0.21))
		for side:float in SIDES:
			_box(at+Vector3(side*1.44,2.29,0),Vector3(3.74,0.19,8.73),cloth,Basis(Vector3.BACK,-0.54*side))
			var corner:=at+Vector3(2.88*side,1.39,-4.18)
			_tri(corner,at+Vector3(0,3.11,-4.15),at+Vector3(0,1.39,-4.16),cloth)
			_detail=true
			_beam(corner,corner+Vector3(0.75*side,-1.62,0),0.056,TEAK)
			_detail=false
		_detail=true
		_box(at+Vector3(0,0.97,-4.21),Vector3(1.36,1.94,0.05),Color("302e26"))
		for k in 3:_box(at+Vector3(k*0.88-1.1,0.44,5.12),Vector3(0.84,1.04,0.74),TEAK)
	_begin("补给木箱",0.34)
	for k in 5:
		_box(Vector3(k*1.7-3.4,0.62,-8),Vector3(1.6,1.28,1.27),PLANK.darkened(0.14*k))

func _shed():
	# Corrugated ammunition sheds with independent bays and arch ribs.
	for bay in range(-2,3):
		_begin("钢板棚跨",0.51)
		var root:=Vector3(0,0,bay*5.4)
		for j in 8:
			var rot:=Basis(Vector3.BACK,(j-3.5)*PI/8.0)
			var p:=root+rot.y*5.03+Vector3.UP*0.36
			_box(p,Vector3(2.06,0.21,5.4),Color("70796f").darkened(0.055*(bay+2)),rot)
			_detail=true
			_box(p+Vector3.BACK*2.58,Vector3(2.07,0.34,0.17),IRON,rot)
			_detail=false
		for side:float in SIDES:
			_box(root+Vector3(side*5.04,0.14,0),Vector3(0.45,1.38,5.43),STONE)
	for side:float in SIDES:
		_begin("仓舍门",0.57)
		_box(Vector3(0,1.79,side*13.44),Vector3(7.66,4.24,0.22),TEAK)
		_box(Vector3(0,4.44,side*13.44),Vector3(4.46,1.15,0.22),DRAB)
		_detail=true
		_box(Vector3(0,1.73,side*13.59),Vector3(3.44,3.45,0.18),IRON)

func _parked():
	# Grounded, unmarked airframes under maintenance have no live AI slot.
	var skin:=Color("626e66")
	_begin("机身",0.39)
	_rod(Vector3(0,1.62,-3.93),Vector3(0,1.16,2.02),0.72,skin,10)
	_rod(Vector3(0,1.24,1.05),Vector3(0,0.73,5.38),0.38,skin,8)
	_rod(Vector3(0,1.66,-4.37),Vector3(0,1.54,-3.36),0.88,IRON,10)
	_rod(Vector3(0,2.12,-1.06),Vector3(0,1.91,0.77),0.44,GLASS,8)
	_box(Vector3(0,1.52,4.86),Vector3(0.19,2.02,1.54),skin,Basis(Vector3.RIGHT,-0.22))
	_box(Vector3(0,0.87,4.46),Vector3(4.22,0.18,1.42),skin)
	_detail=true
	_box(Vector3(0,1.63,-4.46),Vector3(3.37,0.13,0.15),ASH,Basis(Vector3.BACK,0.43))
	_rod(Vector3(-0.12,0.23,5.02),Vector3(0.12,0.23,5.02),0.25,ASH)
	for side:float in SIDES:
		_begin("主翼",0.36,"roof")
		var rot:=Basis(Vector3.UP,-side*0.076)*Basis(Vector3.BACK,side*0.094)
		_box(Vector3(side*2.29,1.38,-0.86),Vector3(4.61,0.32,2.13),skin,rot)
		_box(Vector3(side*5.07,1.64,-0.64),Vector3(1.46,0.21,1.54),skin,rot)
		_rod(Vector3(side*1.81,0.41,-1.49),Vector3(side*1.52,1.33,-1.16),0.09,IRON)
		_rod(Vector3(side*1.65,0.42,-1.49),Vector3(side*1.97,0.42,-1.49),0.44,ASH,10)
		_detail=true
		_box(Vector3(side*3.52,1.68,-0.75),Vector3(0.42,0.036,2.03),Color("be9240"),rot)

# The monument shells belong to the scenery mesh. Insert only the surveyed
# volumes in the same broad phase as walls, so sight and shells agree.
func eastern(land):
	if land.code=="berlin":
		urban=Blocks.new(self)
		monuments=preload("res://berlin_collapse.gd").new(self)
		terrain.monuments=monuments
	for entry in East.solids(land.code):
		var size:Vector2=entry[1]
		var h:float=entry[3]
		var p:Vector3=land.point(entry[0].x,entry[0].y)
		var frame:=Transform3D(Basis(Vector3.UP,entry[2]),p)
		var box:=AABB(Vector3(-size.x*0.5,-0.25,-size.y*0.5),Vector3(size.x,h+0.25,size.y))
		var shell:={"id":0,"label":"石砌主体","role":"stone","dead":false,"hp":INF,"max_hp":INF,
			"bounds":box,"shapes":[[Transform3D.IDENTITY,box,0.0]]}
		_register({"kind":"landmark","label":"地标建筑","pos":p,"dead":false,"id":sites.size(),
			"parts":[shell],"node":null,"frame":frame,"inv":frame.inverse(),"bounds":frame*box},frame*box)
	if monuments!=null:monuments.prepare()
	var city:bool=land.code=="berlin"
	var scars:=[[-537,-530],[-527,-473],[-556,-416],[-417,-333],[-356,-298],[-341,-155],[-279,-130],[-233,-87],[-161,6],[-239,63],[-110,49],[-181,-74],[-43,182],[-307,214],[-544,-504]] if city else [[923,-417],[922,-351],[608,-140],[513,-185],[101,-124],[164,-286],[-137,-183],[-344,-516],[-166,-234],[-23,-194],[1584,-479]]
	for mark in scars:
		var p:Vector3=land.point(mark[0],mark[1])
		if not terrain.blocked(p):terrain.crater(p,6.3,1.05)
	for entry in East.fortifications(land.code):
		var s:=place(entry[0],land.point(entry[1].x,entry[1].y),entry[2])
		if s.kind=="ruin" and s.id%28==0 and _burns.size()<4:
			_ignite(s.pos+s.frame.basis.z*6.6,s.id,1.78,63.0)
			land._plume(s.pos,true)

	if urban!=null:urban.finish()

func rubble_speed(p:Vector3)->float:
	if urban==null:return 1.0
	return minf(urban.speed(p),monuments.speed(p))

func obstructed(p:Vector3,pad:=1.0)->bool:
	var foot:=Vector3(pad,0.1,pad)
	for i in _near(p-foot,p+foot):
		var s:Dictionary=sites[i]
		if not s.bounds.grow(pad).has_point(p):continue
		if s.kind=="landmark" and monuments!=null:
			if monuments.obstructs(s,p,pad):return true
			continue
		var q:Vector3=s.inv*(p+Vector3.UP*0.58)
		for part in s.parts:
			if not part.dead and part.bounds.grow(pad).has_point(q):return true
	return false

func _roadblock():
	for i in 3:
		_begin("碎砖路障",0.54,"wall")
		var x:=(i-1)*2.0
		_box(Vector3(x,0.46,0),Vector3(1.99,1.12,1.06),Color("745647"))
		for j in 8:
			_box(Vector3(x-0.8+j*0.23,1.06+sin(j)*0.12,0.16*cos(j*4)),Vector3(0.39,0.24,0.74),
				CLAY.darkened(0.15+0.24*(j%2)),Basis(Vector3.UP,sin(j))*Basis(Vector3.RIGHT,0.35),false)
		_beam(Vector3(x-0.96,0.22,0.5),Vector3(x+0.91,1.29,0.56),0.14,TEAK)
		_beam(Vector3(x+0.86,0.14,-0.53),Vector3(x-0.89,1.52,-0.47),0.14,IRON)

func _poplar(variant:int):
	_begin("树干",0.26,"trunk")
	var high:=6.6+variant*1.43
	_piece.crown=Vector3.UP*high
	_rod(Vector3.DOWN*0.53,Vector3.UP*high,0.19,Color("594d3d"),7)
	for j in 9:
		var angle:=j*2.4+variant
		var size:=1.55-0.058*j
		var p:=Vector3(cos(angle)*size,high*(0.58+0.062*j),sin(angle)*size)
		_rod(Vector3.UP*(p.y-2.3),p,0.066,TEAK,4,false)
		var tone:=Color("63633c").darkened(0.09*(j%3))
		if variant==2 and j%3!=0:continue
		var peak:=p+Vector3.UP*size*1.73
		for n in 5:
			var a:=p+Vector3.RIGHT.rotated(Vector3.UP,n*TAU/5)*size*0.83
			var b:=p+Vector3.RIGHT.rotated(Vector3.UP,(n+1)*TAU/5)*size*0.83
			_tri(a,b,peak,tone.lightened(n%3*0.032))
			_tri(b,a,p-Vector3.UP*0.9,tone.darkened(0.18))

# Windows and cornices share their own wall panel's damage. A ruined
# facade starts with missing sections. Each surviving bay has collision.
func _masonry(kind:String,variant:int):
	var farm:=kind=="farm"
	var ruin:=kind=="ruin"
	var w:=11.0 if farm else 16.0
	var d:=8.0 if farm else 13.0
	var levels:=1 if farm else 4
	var story:=3.45
	var plaster:Color=[Color("b9a282"),Color("b6aa92"),Color("a68876")][variant]
	if ruin:plaster=plaster.darkened(0.27)
	for side in 4:
		var rot:=Basis(Vector3.UP,PI*0.5*side)
		var width:=w if side%2==0 else d
		var depth:=(d if side%2==0 else w)*0.5-0.22
		var count:=(3 if farm else 4) if side%2==0 else (2 if farm else 3)
		var dx:=width/count
		for bay in count:
			var x:=(bay+0.5)*dx-width*0.5
			var n:=levels if not ruin else (bay*3+side*2+variant*3+1)%5
			_begin("临街墙段" if side==0 else "承重墙段",0.92 if not ruin else 0.56)
			var height:=n*story if n>0 else 0.62
			var mid:=rot*Vector3(x,0,depth)
			var tint:=plaster.darkened(0.035*((side+bay)%3))
			_box(mid+Vector3.UP*(height*0.5-0.12),Vector3(dx,height+0.24,0.44),tint,rot)
			_box(mid+rot*Vector3(0,0.26,0.05),Vector3(dx,0.66,0.55),tint.darkened(0.43),rot,false)
			if n<levels:
				for j in 6:
					var top:=rot*Vector3((j-2.5)*dx/6,height+0.08,0)
					_box(mid+top,Vector3(dx/6,0.35+0.58*absf(sin(j+bay)),0.48),Color("724b39"),rot,false)
			for floor_num in n:
				var y:=story*floor_num
				var origin:=mid+rot*Vector3(0,y,0.227)
				var door:bool=floor_num==0 and bay==1 and side==0
				var glass:=Color("231f1c") if ruin or door else Color("303337")
				var base:=0.04 if door else 0.96
				var span:=1.93 if door else 1.38
				# Flat dark recesses stay in the inexpensive far mesh.
				var a:=origin+rot*Vector3(-span*0.5,base,0)
				var b:=origin+rot*Vector3(span*0.5,base,0)
				_face(a,b,b+Vector3.UP*(2.86-base),a+Vector3.UP*(2.86-base),glass)
				_detail=true
				if not ruin:
					_box(origin+rot*Vector3(0,(base+2.86)*0.5,0.028),Vector3(0.08,2.86-base,0.07),tint.darkened(0.39),rot)
					_box(origin+rot*Vector3(0,2.23,0.023),Vector3(span,0.07,0.07),tint.darkened(0.32),rot)
				_box(origin+rot*Vector3(0,base-0.06,0),Vector3(span+0.31,0.14,0.26),tint.lightened(0.14),rot)
				_box(origin+rot*Vector3(0,3.04,0),Vector3(span+0.32,0.17,0.19),tint.lightened(0.08),rot)
				_box(origin+rot*Vector3(0,3.38,0),Vector3(dx,0.12,0.16),tint.darkened(0.11),rot)
				_detail=false
	if ruin:return
	for j in 2:
		var side:=1.0 if j==0 else -1.0
		var pitch:=0.45 if farm else 0.26
		var ridge:=levels*story
		_begin("斜屋面",0.52,"roof")
		_box(Vector3(0,ridge+tan(pitch)*d*0.25,d*side*0.25),Vector3(w+0.5,0.27,(d*0.5+0.54)/cos(pitch)),
			Color("744d40") if farm or variant==0 else Color("535151"),Basis(Vector3.RIGHT,side*pitch))
		for s in [-1,1]:
			var corner:=Vector3(s*w*0.5,ridge,0)
			var a:=corner+Vector3.BACK*d*side*0.5
			var b:=corner+Vector3.UP*tan(pitch)*d*0.5
			_tri(corner,a,b,plaster)
			_tri(corner,b,a,plaster)
		_box(Vector3(side*w*0.24,ridge+1.22,d*side*0.21),Vector3(0.85,2.45,0.7),Color("725348"))
