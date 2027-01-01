extends RefCounted
## Shared, renderer-independent secondary mounts. Local traverse (yaw)
## is relative to the hull for the bow and to the turret otherwise.
const Armor=preload("res://armor.gd")
const ROSTER:={
	"t3485":["coax","bow"],"is2":["coax","rear","roof"],"isu152":["roof"],
	"pz4":["coax","bow"],"panther":["coax","bow"],"stug3":["roof"],
	"sherman":["coax","bow","roof"], "pershing":["coax","bow","roof"],
	"ha_go":["bow","rear"], "chi_ha":["bow","rear"]
}
const LABELS:={"coax":"同轴机枪","bow":"车体机枪","roof":"车顶重机枪","rear":"炮塔后机枪"}
const PATHS:={"coax":"Turret/Coax","bow":"HullMG","roof":"Turret/AAMount/MachineGun","rear":"Turret/RearMG"}
const LENGTH:={"coax":0.686,"bow":0.583,"roof":1.316,"rear":0.544}
var stations:Array[Dictionary]=[]
var _spec:Dictionary
var _pivot:Vector3
var _at:=Vector3.ZERO
var _hull:=Basis.IDENTITY
var _turret:=0.0
var _tube:=0.0
var _barrel:=0.0
var _delta:=0.0
var _fixed_house:=false

func _init(id:String):
	if not ROSTER.has(id):return
	_spec=Armor.TYPES[id]
	_tube=_spec.get("tube",4.181 if id=="pershing" else 2.516)
	_pivot=Armor.pivot(id)
	_fixed_house=Armor.traverse(id)<PI
	for key:String in ROSTER[id]:
		var heavy:=key=="roof"
		var us:bool=_spec.us
		var operator:="radio" if key=="bow" else ("commander" if heavy or (key=="rear" and id=="chi_ha") else "gunner")
		var size:=100 if heavy else (250 if us else 20)
		var base:=PI if key=="rear" else 0.0
		var arc:Vector3={"coax":Vector3.ZERO,"roof":Vector3(180,-9,78),"bow":Vector3(22,-10,17),"rear":Vector3(33,-11,24)}[key]
		stations.append({"key":key,"label":LABELS[key],"operator":operator,
			"caliber":12.7 if heavy else (7.62 if us else 7.7),
			"velocity":890.0 if heavy else (830.0 if us else 730.0),
			"shots":0,"capacity":500 if heavy else 900,"size":size,"ammo":0,"belt":0,
			"cycle":5.0 if heavy else (3.6 if us else 1.85),"gap":0.12 if heavy else (0.095 if us else 0.115),
			"reload":0.0,"wait":0.0,"ready":true,"on":false,
			"yaw":base,"pitch":0.0,"zero":base,"arc":arc*(PI/180.0),
			"_yaw":base,"_pitch":0.0,"mount":mount(id,key),
			"origin":Vector3.ZERO,"muzzle":Vector3.ZERO,"dir":Vector3.FORWARD})
		if _spec.has("arc"):
			var s:=stations[-1]
			if not us:
				s.merge({"label":"车顶机枪" if heavy else LABELS[key],"caliber":7.92,
					"velocity":755.0,"size":50 if heavy else 150,"gap":0.075,
					"cycle":3.5,"capacity":600 if heavy else 1200},true)
			elif heavy:
				s.merge({"size":50,"capacity":250,"gap":0.105,"velocity":850.0},true)
			else:
				s.merge({"size":63,"velocity":840.0,"gap":0.1,"capacity":945},true)
				if key=="rear":s.operator="commander"
			if _fixed_house:s.operator="loader"
	refill()
	update_frame(Vector3.ZERO,Basis.IDENTITY,0.0)

# In the parent part's local coordinates. All three paths (mesh creation,
# camera and projectile simulation) use the same centres of rotation.
static func mount(id:String,key:String)->Vector3:
	var spec:Dictionary=Armor.TYPES[id]
	var h:float=spec.turret_y
	var ht:float=spec.size.y-h
	if spec.has("arc"):
		if key=="roof":
			if id=="is2":return Vector3(-0.49,ht+0.27,0.20)
			return Vector3(0.44,ht+0.19,-Armor.pivot(id).z-0.31)
		if key=="rear":return Vector3(0.0,ht*0.43,1.405)
		if key=="bow":
			var f:float=spec.size.z*0.5
			var z:float={"t3485":-0.741,"pz4":-0.723,"panther":-0.751}[id]
			return Vector3(0.57,h*0.812,f*z)
		if key=="coax":
			var axis:=gun_axis(id)
			return Vector3(-0.35 if id=="is2" else 0.33,axis.y+0.033,axis.z)
	var height:=ht*0.781
	var w:float=spec.size.x*(0.325 if id=="ha_go" else 0.348)
	match key:
		"coax":
			var front:=w*(0.907 if id=="pershing" else 1.013)
			return Vector3(minf(w*0.56,height*0.741)*0.653,height*0.527+0.033,-front*0.943)
		"bow":
			var half:float=spec.size.z*0.5
			var shelf:=h*0.627+0.068
			var upper:float=spec.size.x*(0.38 if id=="pershing" else 0.416)
			var nose:float=-half*(0.643 if spec.us else 0.799)
			var depth:=lerpf(-half*(0.882 if spec.us else 0.901),nose-0.054,inverse_lerp(shelf,h*0.94,h*0.825))
			return Vector3(upper*(0.393 if spec.us else -0.393),h*0.825,depth)
		"roof":return Vector3(-0.29,ht+0.293,0.312)
		"rear":
			if id=="ha_go":return Vector3(-0.172,height*0.54,w*0.913)
			return Vector3(-0.283,height*0.54,w*1.042)
	return Vector3.ZERO

static func gun_axis(id:String)->Vector3:
	var spec:Dictionary=Armor.TYPES[id]
	var depth:float={"is2":-1.05,"t3485":-0.95,"panther":-1.08,"pz4":-0.98,
		"isu152":0.0,"stug3":0.0}[id]
	return Vector3(0,(spec.size.y-spec.turret_y)*0.44,depth)

func refill():
	for s in stations:
		s.ammo=s.capacity
		s.belt=s.size
		s.reload=0.0
		s.wait=0.0

func fire(i:int)->bool:
	if i<0 or i>=stations.size():return false
	var s:=stations[i]
	if not s.ready or not s.on or s.wait>0 or s.reload>0 or s.belt<=0 or s.ammo<=0:return false
	s.shots+=1
	s.wait=s.gap
	s.ammo-=1
	s.belt-=1
	if s.belt==0 and s.ammo>0:s.reload=s.cycle
	return true

func update_frame(at:Vector3,hull:Basis,turret:float):
	_at=at
	_hull=hull
	_turret=turret
	for s in stations:_transform(s)

func _transform(s:Dictionary):
	var fixed:bool=s.key=="bow"
	var base:=_hull if fixed else _hull*Basis(Vector3.UP,_turret)
	s.origin=_at+base*s.mount if fixed else _at+_hull*_pivot+(_hull if _fixed_house else base)*s.mount
	s.dir=-(base*Basis(Vector3.UP,s.yaw)*Basis(Vector3.RIGHT,s.pitch)).z
	s.muzzle=s.origin+s.dir*LENGTH[s.key]

func pose(model:Node3D,skip_roof:=false):
	if stations.is_empty() or model==null or model.has_meta("scorched"):return
	for s in stations:
		if skip_roof and s.key=="roof":continue
		var node:=model.get_node_or_null(PATHS[s.key]) as Node3D
		if node==null:continue
		if s.key=="roof":
			if _fixed_house:
				var offset:Vector3=Basis(Vector3.UP,-_turret)*(s.mount-Vector3.UP*node.position.y)
				node.get_parent().position=offset
			node.get_parent().rotation.y=s.yaw
			node.rotation.x=s.pitch
		else:node.basis=Basis(Vector3.UP,s.yaw)*Basis(Vector3.RIGHT,s.pitch)

func step(d:float,armor,at:Vector3,hull:Basis,turret:float,barrel:float,dir:Vector3):
	_at=at
	_hull=hull
	_turret=turret
	_barrel=barrel
	_delta=d
	for i in stations.size():
		var s:=stations[i]
		s.ready=not armor.dead and armor.crew.get(s.operator,0)>0
		s.wait=maxf(0.0,s.wait-d)
		if s.ready and s.reload>0.0:
			s.reload=maxf(0.0,s.reload-d)
			if s.reload==0.0:s.belt=mini(s.size,s.ammo)
		s._yaw=s.yaw
		s._pitch=s.pitch
		aim(i,dir)

func aim(i:int,dir:Vector3):
	if i<0 or i>=stations.size():return
	var s:=stations[i]
	var base:=_hull if s.key=="bow" else _hull*Basis(Vector3.UP,_turret)
	var local:=base.transposed()*dir
	var y:=atan2(-local.x,-local.z)
	var p:=atan2(local.y,Vector2(local.x,local.z).length())
	var arc:Vector3=s.arc
	var offset:=wrapf(y-s.zero,-PI,PI)
	if s.key=="coax":
		s.pitch=_barrel
	elif s.ready:
		var turn:=2.52 if s.key=="roof" else 1.74
		# Park the opposite-facing ball mount at centre. Tracking a target
		# behind it would otherwise flip it from stop to stop at the seam.
		var park:bool=s.key!="roof" and absf(offset)>PI*0.5
		var traverse:float=s.zero if park else s.zero+clampf(offset,-arc.x,arc.x)
		var elevation:=0.0 if park else clampf(p,arc.y,arc.z)
		s.yaw=wrapf(rotate_toward(s._yaw,traverse,turn*_delta),-PI,PI)
		s.pitch=move_toward(s._pitch,elevation,1.98*_delta)
	_transform(s)
	s.on=s.key=="coax" or (dir.length_squared()>0.001 and s.dir.dot(dir.normalized())>0.99955)
	if s.key!="coax" and (absf(offset)>arc.x+0.00001 or p<arc.y-0.00001 or p>arc.z+0.00001):s.on=false
	if s.on and s.key!="bow":s.on=_clear(s)

# Muzzle positions can lie outside an obstruction. Check from the gun's
# pivot instead. Work in turret space for the tube, and hull space for
# the rear deck, so a slope never rotates the mask away from the hull.
func _clear(s:Dictionary)->bool:
	var dir:=-(Basis(Vector3.UP,s.yaw)*Basis(Vector3.RIGHT,s.pitch)).z
	if s.key=="roof":
		if _barrel<0.015 or s.pitch>=_barrel:return true
		var root:Vector3=Vector3(0,(_spec.size.y-_spec.turret_y)*0.44,0) if _fixed_house else stations[0].mount
		root.x=0.0
		if not _fixed_house:root.y-=0.033
		var tip:=root-Basis(Vector3.RIGHT,_barrel).z*_tube
		var socket:Vector3=Basis(Vector3.UP,-_turret)*s.mount if _fixed_house else s.mount
		var pair:=Geometry3D.get_closest_points_between_segments(socket,socket+dir*7,root,tip)
		return pair[0].distance_squared_to(pair[1])>0.135*0.135
	if dir.y>=-0.01:return true
	var first:Vector3=s.mount
	var yaw:=Basis(Vector3.UP,_turret)
	if s.key=="rear":
		# The stowage case protrudes above the engine deck.
		var a:=_pivot+yaw*first
		var half_length:float=_spec.size.z*0.5
		var case_width:float=_spec.size.x*0.47
		var box:=AABB(Vector3(-case_width*0.5,_pivot.y,half_length*0.68),Vector3(case_width,0.159,half_length*0.126))
		if box.intersects_segment(a,a+yaw*dir*5.5)!=null:return false
	var end:=_pivot+yaw*(first+dir*((first.y-0.03)/-dir.y))
	return absf(end.x)>_spec.size.x*0.39 or end.z < -_spec.size.z*(0.32 if _spec.us else 0.4) or end.z > _spec.size.z*0.41
