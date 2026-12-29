extends RefCounted
# Simulation coordinates stay in the ship/aircraft frame, independent of the
# camera's floating origin. Heading zero faces north, positive turns east.
const SIZE:={"tank":Vector3(3.05,2.77,6.12),"rifle":Vector3(0.82,1.88,0.82),
	"aa":Vector3(3.88,2.63,3.8),"landing":Vector3(3.6,2.22,11.3)}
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
var reload:=0.0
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
var mount:Node3D
var gun:Node3D
var muzzle:Node3D
var _left:Node3D
var _right:Node3D
var _volume:AABB

func setup(parent:Node3D,models,type:String,american:bool,allied:bool,p:Vector3,angle:float,index:int):
	serial=index
	kind=type
	us=american
	friendly=allied
	pos=p
	heading=angle
	route_side=1.0 if serial%2 else -1.0
	label={"tank":"中型坦克","aa":"双联高炮","rifle":"步兵","landing":"登陆艇"}[kind]
	var size:Vector3=SIZE[kind]
	_volume=AABB(Vector3(-0.5*size.x,-0.1,-0.5*size.z),size)
	model=models.build(kind,us)
	parent.add_child(model)
	model.transform=Transform3D(Basis(Vector3.UP,-heading),p)
	if kind in ["tank","aa"]:
		mount=model.get_node("Turret")
		gun=mount.get_node("Gun")
		muzzle=gun.get_node("Muzzle")
	elif kind=="rifle":
		muzzle=model.get_node("Muzzle")
		_left=model.get_node("LegL")
		_right=model.get_node("LegR")

func aim_point()->Vector3:
	return pos+Vector3.UP*SIZE[kind].y*0.55

func contact(a:Vector3,b:Vector3,pad:float)->Variant:
	var inv:=model.basis.transposed()
	var hit=_volume.grow(pad).intersects_segment(inv*(a-pos),inv*(b-pos))
	if hit==null: return null
	return model.transform*hit

func barrel()->Vector3:
	if mount!=null: return model.transform*(mount.transform*(gun.transform*muzzle.position))
	return model.transform*muzzle.position if muzzle!=null else aim_point()

func train(point:Vector3,d:float)->bool:
	if dead or turret<=0: return false
	var dir:=point-aim_point()
	if mount==null:
		if kind!="rifle": return false
		heading=rotate_toward(heading,atan2(dir.x,-dir.z),d*4.8)
		model.rotation.y=-heading
		return absf(wrapf(heading-atan2(dir.x,-dir.z),-PI,PI))<0.24
	var local:=model.basis.transposed()*dir
	var yaw:=atan2(-local.x,-local.z)
	var pitch:=clampf(atan2(local.y,Vector2(local.x,local.z).length()),-0.18,1.47 if kind=="aa" else 0.44)
	mount.rotation.y=rotate_toward(mount.rotation.y,yaw,d*(2.62 if kind=="aa" else 0.85))
	gun.rotation.x=move_toward(gun.rotation.x,pitch,d*1.6)
	return absf(wrapf(mount.rotation.y-yaw,-PI,PI))<0.11 and absf(gun.rotation.x-pitch)<0.14

func pose(terrain,d:float):
	if kind=="landing":
		model.transform=Transform3D(Basis(Vector3.UP,-heading),pos)
		return
	pos.y=maxf(0.0,terrain.height_at(pos))
	var basis:=Basis(Vector3.UP,-heading)
	if kind in ["tank","aa"]:
		var fore:Vector3=-basis.z*1.84
		var side:Vector3=basis.x*1.04
		var tilt:=atan2(terrain.height_at(pos+fore)-terrain.height_at(pos-fore),3.68)
		var roll:=atan2(terrain.height_at(pos+side)-terrain.height_at(pos-side),2.08)
		basis=basis*Basis(Vector3.RIGHT,clampf(tilt,-0.5,0.5))*Basis(Vector3.BACK,clampf(roll,-0.4,0.4))
	elif kind=="rifle":
		gait+=d*vel.length()*3.77
		var step_size:=sin(gait)*minf(vel.length()*0.22,0.62)
		_left.rotation.x=step_size
		_right.rotation.x=-step_size
	model.transform=Transform3D(basis,pos)

func hurt(amount:float,impact:Vector3,models)->bool:
	if dead or amount<=0.0: return false
	suppressed=maxf(suppressed,minf(2.6,amount*5.0))
	if kind=="tank":
		var local:=model.basis.transposed()*(impact-pos)
		if local.y>1.49:
			turret=maxf(0,turret-amount*1.9)
		elif absf(local.x)>1.03 or local.y<0.72:
			tracks=maxf(0,tracks-amount*2.15)
	hp=maxf(0.0,hp-amount)
	if hp>0: return false
	dead=true
	vel=Vector3.ZERO
	target=null
	if kind=="rifle":
		model.rotation.x=PI*0.49
		model.position.y+=0.19
	else:
		models.burn(model)
		for passenger in cargo: passenger.queue_free()
		cargo.clear()
		burn_time=18.0
	return true

func release():
	target=null
