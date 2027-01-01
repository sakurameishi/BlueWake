extends "res://driver.gd"
## Client controls optics and sends intent. No projectile, damage or supply
## state is authored here, even when the room runs inside this process.
const AMMO:=["ap","he","mg"]
const Wire=preload("res://net_protocol.gd")
var _hits:=0
var _belt:=-1

func belt_left()->int:
	return _belt
var _main:=false
var _coax:=false
var _brake:=false
var _repair:=false

func enter(unit,row:Dictionary):
	u=unit
	l=g.online.ground
	guns=l.driver_guns[u.serial-1000]
	gun_mode=0
	store=Armor.loadout(u.vehicle)
	shell=AMMO[int(row.shell)]
	yaw=wrapf(u.heading-u.mount.rotation.y,-PI,PI)
	pitch=u.gun.rotation.x
	_hits=int(row.hit)
	_shots=int(row.shots)
	g.f.state="ground"
	g.f.rpm=0
	g.f.message_time=0
	g.guns_safe=true
	g.cockpit.hide()
	g.cockpit.sight.sleep()
	g.aircraft.hide()
	g.war.hit_time=0
	apply(row)
	_sync()
	observe()

func apply(row:Dictionary):
	speed=row.speed*0.01
	_belt=int(row.get("belt",-1))
	for key in store:store[key]=int(row.store[AMMO.find(key)])
	supply=row.supply*0.001
	exchange_ready=row.ready
	if row.has("depot"):
		_base=Wire.vec(row.depot)
		posts=int(row.get("posts",0))
		unsafe=int(row.get("unsafe",0))
		in_service=int(row.get("in_service",0))
		if depots==null:_install_depots()
		depots.update(self)
	cooldown=row.cycle*0.001
	if int(row.hit)>_hits:
		_hits=int(row.hit)
		hit_bearing=row.bearing*0.0001
		_touch=0.85
		g.sound.play("hit",0.7)
	if int(row.shots)>_shots:
		_shots=int(row.shots)
		kick=0.2 if u.spec.caliber<30 else 1.0
	var r:Dictionary=row.report
	if not r.is_empty() and int(r.serial)>replay_number:
		replay_number=int(r.serial)
		replay=r.duplicate(true)
		replay_age=0
		replay.label=Armor.TYPES[r.id].label
		replay.yaw=r.yaw*0.0001
		for field in ["entry","exit","direction","spall_origin"]:replay[field]=Wire.vec(r[field])
		for i in r.fragments.size():replay.fragments[i]=Wire.vec(r.fragments[i])
	if u.dead:
		scope=false
		speed=0
		exchange_ready=false

func cycle_station():
	super.cycle_station()
	_main=false
	_coax=false

func advance(d:float,locked:bool):
	alert_time-=d
	_touch=maxf(0,_touch-d)
	replay_age+=d
	kick=move_toward(kick,0.0,d*4.1)
	_sync()
	_ray_time-=d
	if u.dead:wreck_time+=d
	elif _ray_time<=0:
		_ray_time=0.1
		observe()
	if locked or u.dead:
		_throttle=0
		turn=0
		_main=false
		_coax=false
		_brake=true
		_repair=false
		g.guns_safe=true
		return
	if gun_mode>0:steer_sight(Vector2.ZERO)
	var j:int=g.controls.joy_id()
	var keys=g.keys
	var trim:=Vector2(axis("turret_right","turret_left",j),axis("depress","elevate",j))
	if trim.length()>0.155:steer_sight(trim*(0.6 if scope else 1.7)*d*g.controls.pad_gain)
	_throttle=axis("drive_forward","drive_reverse",j)
	turn=axis("drive_right","drive_left",j)
	if absf(_throttle)<=0.13:_throttle=0
	if absf(turn)<=0.15:turn=0
	_brake=keys.down("brake_track",j)
	_repair=keys.down("fix",j)
	var trigger:bool=keys.down("trigger",j)
	var coax:bool=keys.down("coax",j) and not guns.stations.is_empty()
	if g.guns_safe:
		g.guns_safe=trigger or coax
		return
	if gun_mode==0 and trigger and store[shell]<(4 if u.vehicle=="m16" else 1):message("弹药用尽  /  在己方补给区停车补弹")
	_main=_main or trigger
	_coax=_coax or coax

func packet(generation:int)->Array:
	var result:=[0,0,generation,_throttle,turn,yaw,pitch,int(_brake),int(_repair),int(_main),int(_coax),AMMO.find(shell),gun_mode]
	_main=false
	_coax=false
	return result
