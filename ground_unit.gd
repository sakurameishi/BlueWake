extends RefCounted
# Simulation coordinates stay in the ship/aircraft frame, independent of the
# camera's floating origin. Heading zero faces north, positive turns east.
const SIZE:={"tank":Vector3(3.05,2.77,6.12),"rifle":Vector3(0.82,1.88,0.82),
	"at":Vector3(2.2,1.60,3.5),
	"aa":Vector3(3.88,2.63,3.8),"landing":Vector3(3.6,2.22,11.3)}
const Armor=preload("res://armor.gd")
var vehicle:=""
var armor
var piece
var spec:Dictionary={}
var repairing:=false
var recoil:=0.0
var _models
var _track_travel:=Vector2.ZERO
var _last_angle:=0.0
var model:Node3D
var kind:String
var label:String
var us:bool
var friendly:bool
var pos:Vector3
var vel:=Vector3.ZERO
var heading:=0.0
var hp:=1.0
var tracks:=1.0
var turret:=1.0
var dead:=false
var target
var encounter:=preload("res://ground_contact.gd").new()
var reload:=0.0
var volley:=0
var gait:=0.0
var burn_time:=0.0
var smoke_time:=0.0
var suppressed:=0.0
var lane:=0.0
var serial:int
var post:=-1
var cargo:=[]
var unload:=0.0
var blocked:=0.0
var route_side:=1.0
var detour:=Vector3.ZERO
var detour_until:=-1.0
var detour_next:=-1.0
var mount:Node3D
var gun:Node3D
var muzzle:Node3D
var _left:Node3D
var _right:Node3D
var _shin_l:Node3D
var _shin_r:Node3D
var _jacket:Node3D
var _face:Node3D
var _silhouette:Node3D
var _rest_tip:Vector3
var _last_stance:=0
var _volume:AABB
var auxiliaries
var mg_mount:Node3D
var mg_gun:Node3D
var mg_tip:Node3D
var mg_health:=1.0
var mg_cooldown:=0.0
var mg_follow:=false
var mg_firing:=false
const MG_BOX:=AABB(Vector3(-0.283,-0.165,-0.32),Vector3(0.411,0.372,0.603))

func setup(parent:Node3D,models,type:String,american:bool,allied:bool,p:Vector3,angle:float,index:int,mg:=false,vehicle_id:=""):
	serial=index
	kind=type
	us=american
	friendly=allied
	pos=p
	heading=angle
	route_side=1.0 if serial%2 else -1.0
	label={"tank":"中型坦克","at":"反坦克炮","aa":"双联高炮","rifle":"步兵","landing":"登陆艇"}[kind]
	var size:Vector3=SIZE[kind]
	if kind=="at":
		piece=preload("res://field_piece.gd").new()
		spec=Armor.FIELD_GUNS["zis2" if us else "pak40"]
		label=spec.label
		tracks=0
	# A sandbox replica uses the same geometry but receives damage from its host.
	if kind=="tank" and not vehicle_id.is_empty():
		vehicle=vehicle_id
		armor=Armor.new(vehicle)
		spec=Armor.TYPES[vehicle]
		label=spec.label
		size=spec.size
		_models=models
		_last_angle=angle
		if spec.aa or vehicle=="tk94": mg=false
	_volume=AABB(Vector3(-0.5*size.x,-0.1,-0.5*size.z),size)
	model=models.build(kind,us,mg,vehicle,parent if kind=="rifle" else null)
	if mg:
		mg_mount=model.get_node("Turret/AAMount" if kind=="tank" else "AAMount")
		mg_gun=mg_mount.get_node("MachineGun")
		mg_tip=mg_gun.get_node("Muzzle")
		if armor==null:label="高射机枪坦克" if kind=="tank" else "轻机枪手"
	parent.add_child(model)
	model.transform=Transform3D(Basis(Vector3.UP,-heading),p)
	if kind in ["tank","aa","at"]:
		mount=model.get_node("Turret")
		gun=mount.get_node("Gun")
		muzzle=gun.get_node("Muzzle")
	elif kind=="rifle":
		muzzle=mg_tip if mg else model.get_node("Muzzle")
		_left=model.get_node("LegL")
		_right=model.get_node("LegR")
		_shin_l=_left.get_node("Calf")
		_shin_r=_right.get_node("Calf")
		_face=mg_mount if mg else model.get_node("Body")
		_jacket=model.get_node("Jacket")
		_silhouette=model.get_node("Distant")
		_rest_tip=muzzle.position

# Leg and knee joints are independent. Rotate the jacket around the
# hips, but keep the eyes, arms and weapon aligned with the firing lane.
func stance():
	var mode:int=encounter.stance
	if mode==_last_stance:return
	_last_stance=mode
	var prone:=mode==2
	var low:=mode==1
	var hips:=Vector3(0,.16,.20) if prone else (Vector3(0,.50,.07) if low else Vector3(0,.92,0))
	var turn:=Basis(Vector3.RIGHT,-1.27 if prone else (-.22 if low else 0.0))
	_jacket.transform=Transform3D(turn,hips-turn*Vector3.UP*.92)
	var offset:=_jacket.transform*Vector3.UP*1.39-Vector3.UP*1.39
	_face.position=offset
	if mg_mount==null:muzzle.position=_rest_tip+offset
	_left.position=hips-Vector3.RIGHT*.1
	_right.position=hips+Vector3.RIGHT*.1
	_left.rotation=Vector3(-1.49,0,-.17) if prone else (Vector3(1.39,0,-.15) if low else Vector3.ZERO)
	_right.rotation=Vector3(-1.50,0,.21) if prone else (Vector3(-.20,0,.17) if low else Vector3.ZERO)
	_shin_l.rotation.x=-.14 if prone else (-1.48 if low else 0.)
	_shin_r.rotation.x=-.16 if prone else (-1.27 if low else 0.)
	_silhouette.transform=Transform3D(Basis(Vector3.RIGHT,-1.49),Vector3(0,.22,.86)) if prone else Transform3D(Basis().scaled(Vector3(1,.74,1)) if low else Basis.IDENTITY,Vector3.ZERO)

func aim_point()->Vector3:
	if kind=="rifle":return pos+Vector3.UP*encounter.CENTER[encounter.stance]
	if piece!=null:return pos+model.basis.y*1.15
	if armor!=null:return pos+model.basis.y*spec.size.y*0.49
	return pos+Vector3.UP*SIZE[kind].y*0.55

func contact(a:Vector3,b:Vector3,pad:float)->Variant:
	var inv:=model.basis.transposed()
	var hit
	if armor!=null:
		hit=armor.contact(inv*(a-pos),inv*(b-pos),pad,mount.rotation.y)
	elif piece!=null:
		hit=piece.contact(self,inv*(a-pos),inv*(b-pos),pad)
	else:
		var shape:AABB=encounter.volume() if kind=="rifle" and encounter.stance else _volume
		hit=shape.grow(pad).intersects_segment(inv*(a-pos),inv*(b-pos))
	if kind=="tank" and mg_ready():
		var frame:=mg_frame()*mg_gun.transform
		var to_gun:=frame.affine_inverse()
		var mount_hit=MG_BOX.grow(pad).intersects_segment(to_gun*a,to_gun*b)
		if mount_hit!=null:
			var point:Vector3=frame*mount_hit
			if hit==null or a.distance_squared_to(point)<a.distance_squared_to(model.transform*hit): return point
	if hit==null: return null
	return model.transform*hit

func mg_ready()->bool:
	return mg_mount!=null and not dead and mg_health>0 and turret>0

func mg_frame()->Transform3D:
	var base:=model.transform
	if mount!=null: base=base*mount.transform
	return base*mg_mount.transform

func mg_barrel()->Vector3:
	return (mg_frame()*mg_gun.transform)*mg_tip.position

func mg_angles(at:Vector3)->Vector2:
	var frame:=mg_frame()
	var axis:Vector3=frame*mg_gun.position
	var dir:=model.basis.transposed()*(at-axis)
	if mount!=null: dir=mount.basis.transposed()*dir
	var yaw:=atan2(-dir.x,-dir.z)
	var pitch:=atan2(dir.y,Vector2(dir.x,dir.z).length())
	if absf(yaw)>(2.7 if mount!=null else 1.21) or pitch<0.09 or pitch>(1.31 if mount!=null else 1.05):
		return Vector2.INF
	return Vector2(yaw,pitch)

func mg_turn(angles:Vector2,d:float)->bool:
	mg_mount.rotation.y=move_toward(mg_mount.rotation.y,angles.x,2.52*d)
	mg_gun.rotation.x=move_toward(mg_gun.rotation.x,angles.y,1.98*d)
	return absf(mg_mount.rotation.y-angles.x)<0.035 and absf(mg_gun.rotation.x-angles.y)<0.035

func barrel()->Vector3:
	if kind=="rifle" and mg_mount!=null: return mg_barrel()
	if mount!=null: return model.transform*(mount.transform*(gun.transform*muzzle.position))
	return model.transform*muzzle.position if muzzle!=null else aim_point()

func gun_axis()->Vector3:
	return -(model.basis*mount.basis*gun.basis).z

func train(point:Vector3,d:float)->bool:
	if dead or (armor==null and turret<=0): return false
	var dir:=point-aim_point()
	if mount==null:
		if kind!="rifle": return false
		heading=rotate_toward(heading,atan2(dir.x,-dir.z),d*4.8)
		model.rotation.y=-heading
		return absf(wrapf(heading-atan2(dir.x,-dir.z),-PI,PI))<0.24
	var local:=model.basis.transposed()*dir
	var yaw:=atan2(-local.x,-local.z)
	var flak:bool=kind=="aa" or (armor!=null and spec.aa)
	var pitch:=clampf(atan2(local.y,Vector2(local.x,local.z).length()),-0.18,1.47 if flak else 0.44)
	var limit:float=Armor.traverse(vehicle) if armor!=null else PI
	if piece!=null:
		if not piece.valid_target(self,point):return false
		limit=spec.arc
	var outside:=absf(yaw)>limit
	if outside and armor!=null and tracks>0 and vel.length_squared()<0.01 and armor.parts.engine>0:
		# Casemate guns can only bring distant targets into arc by pivoting
		# the hull. A broken track leaves just the gun's mechanical traverse.
		heading=rotate_toward(heading,atan2(dir.x,-dir.z),0.70*d*armor.speed_factor())
	if armor==null or armor.parts.turret>0:
		if limit<PI:mount.rotation.y=move_toward(mount.rotation.y,clampf(yaw,-limit,limit),d*0.52)
		else:mount.rotation.y=rotate_toward(mount.rotation.y,yaw,d*(2.62 if flak else 0.85))
	gun.rotation.x=move_toward(gun.rotation.x,pitch,d*1.6)
	if piece!=null:return not outside and absf(mount.rotation.y-yaw)<0.008 and absf(gun.rotation.x-pitch)<0.009
	return not outside and (armor==null or armor.parts.breech>0) and absf(wrapf(mount.rotation.y-yaw,-PI,PI))<0.11 and absf(gun.rotation.x-pitch)<0.14

func pose(terrain,d:float):
	if kind=="landing":
		model.transform=Transform3D(Basis(Vector3.UP,-heading),pos)
		return
	pos.y=maxf(0.0,terrain.height_at(pos))
	var basis:=Basis(Vector3.UP,-heading)
	if piece!=null:
		basis=Armor.slope(terrain,pos,heading,spec.size)
		recoil=move_toward(recoil,0,2.85*d)
		gun.position=Vector3.UP*1.15+gun.basis.z*0.52*recoil
	elif kind in ["tank","aa"]:
		var size:Vector3=spec.size if armor!=null else Vector3(1.04/0.38,0,1.84/0.32)
		var half_x:float=size.x*0.38
		basis=Armor.slope(terrain,pos,heading,size)
		if armor!=null and d>0.0:
			var travel:=vel.dot(-basis.z)*d
			var turning:=wrapf(heading-_last_angle,-PI,PI)*half_x
			_last_angle=heading
			_track_travel+=Vector2(travel+turning,travel-turning)
			_models.animate_vehicle(model,_track_travel.x,_track_travel.y,recoil,armor.parts.left<=0,armor.parts.right<=0)
			recoil=move_toward(recoil,0,4.8*d)
	elif kind=="rifle":
		stance()
		if encounter.stance==0:
			gait+=d*vel.length()*3.77
			var step_size:=sin(gait)*minf(vel.length()*0.22,0.62)
			_left.rotation.x=step_size
			_right.rotation.x=-step_size
			_shin_l.rotation.x=minf(0.,-step_size*.64)
			_shin_r.rotation.x=minf(0.,step_size*.64)
	model.transform=Transform3D(basis,pos)

# The existing map and AI read these two flags for mobility and firepower.
# Total health never determines the fate of an armoured vehicle.
func sync_armor():
	tracks=minf(armor.parts.left,armor.parts.right)
	turret=armor.parts.turret
	if mg_mount!=null and turret<=0:mg_gun.rotation.x=-0.26

func impact(impact_point:Vector3,direction:Vector3,distance:float,source:String,ammo_type:String,round_mm:=0.0)->Dictionary:
	if source!="blast" and mg_ready() and MG_BOX.grow(0.12).has_point((mg_frame()*mg_gun.transform).affine_inverse()*impact_point):
		mg_health=0.0
		mg_gun.rotation.x=-0.26
		return {"note":"车顶机枪已摧毁","penetrated":false,"killed":false}
	var local:Vector3=model.basis.transposed()*(impact_point-pos)
	var result:Dictionary=armor.strike(local,model.basis.transposed()*direction,distance,source,ammo_type,mount.rotation.y,round_mm)
	sync_armor()
	if armor.dead:destroy(_models)
	return result

func hurt(amount:float,where:Vector3,models)->bool:
	if dead or amount<=0.0:return false
	suppressed=maxf(suppressed,minf(2.6,amount*5.0))
	if armor!=null:
		impact(where,(aim_point()-where).normalized(),amount,"blast" if amount>0.3 else "gun","he" if amount>0.3 else "ap")
		return dead
	if piece!=null:
		piece.damage(self,where,amount,false,false,0.0)
		return destroy(models) if turret<=0 else false
	hp=maxf(0.0,hp-amount)
	if hp>0:return false
	return destroy(models)

func destroy(models)->bool:
	if dead:return false
	hp=0
	dead=true
	vel=Vector3.ZERO
	target=null
	if kind=="rifle":
		encounter.stance=0
		stance()
		model.rotation.x=PI*0.49
		model.position.y+=0.19
	else:
		if piece!=null:
			mount.get_node("Gunner").visible=false
			mount.get_node("Loader").visible=false
		models.burn(model)
		for passenger in cargo: passenger.queue_free()
		cargo.clear()
		burn_time=18.0
	return true

func release():
	target=null
