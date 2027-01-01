extends RefCounted
## Physics shared by remote and local sandbox drivers. No scene nodes,
## player camera or client-authored state is used for hits or movement.
const Guns=preload("res://tank_guns.gd")
const Armor=preload("res://armor.gd")
const AMMO:=["ap","he","mg"]
const BARREL:={"sherman":2.516,"pershing":4.181,"ha_go":1.118,"chi_ha":1.883,"tk94":0.688,"m16":1.343,"ta_se":1.728}
var speed:=0.0
var turn:=0.0
var turret:=0.0
var barrel:=0.0
var hull:=Basis.IDENTITY
var cycle:=0.0
var reload:=0.0
var guns
var gun_mode:=0
var supply:=0.0
var ready:=false
var fixing:=false
var store:Dictionary
var shell:=0
var base:Vector3
var shots:=0
var hits:=0
var bearing:=0.0
var report:Dictionary={}
var _pivot:Vector3
var _axis:Vector3
var posts:=0
var unsafe:=0
var in_service:=0
var _survey_due:=0.0
var _last_hit:=0.

func _init(u,vehicle:String):
	u.vehicle=vehicle
	u.armor=Armor.new(vehicle)
	u.spec=Armor.TYPES[vehicle]
	store=Armor.loadout(vehicle)
	guns=Guns.new(vehicle)
	shell=0 if store.has("ap") else 2
	cycle=u.spec.reload
	var size:Vector3=u.spec.size
	# Same mount, trunnion and muzzle offsets as the seven rendered models.
	var quad:=vehicle=="m16"
	var tiny:=vehicle=="tk94"
	var width:=size.x*(0.268 if tiny else (0.325 if vehicle=="ha_go" else 0.348))
	var height:float=(size.y-u.spec.turret_y)*(0.869 if tiny else 0.781)
	_pivot=Vector3(0,u.spec.turret_y,size.z*(0.2 if quad else (0.23 if tiny else -0.08)))
	_axis=Vector3(0,height*0.527,-width*(0.907 if vehicle=="pershing" else 1.013)*0.943)
	if u.spec.aa:_axis=Vector3(0,0.697 if quad else 0.704,-0.047 if quad else -0.389)

static func _cm(p:Vector3)->Array:
	return [roundi(p.x*100),roundi(p.y*100),roundi(p.z*100)]

# Each gun has its own counter. Delayed frames can skip multiple bullets without
# ever replaying an old muzzle flash or kicking the main gun.
func gun_state()->Array:
	var result:=[]
	for s in guns.stations:
		result.append([roundi(s.yaw*10000),roundi(s.pitch*10000),s.ammo,s.belt,
			roundi(s.reload*1000),roundi(s.wait*1000),int(s.ready)|(int(s.on)<<1),s.shots])
	return result

# AI needs direction and flash edges only. Keep each packed integer below
# JSON's exact precision bound. Yaw wraps, pitch is signed around zero.
func gun_pose()->Array:
	var result:=[]
	for s in guns.stations:
		result.append((roundi(s.yaw*512/TAU)&511)|((roundi(s.pitch*256)+64)<<9)|((s.shots&31)<<18))
	return result

func state(u)->Dictionary:
	var parts:=[]
	for k in ["left","right","engine","turret","breech","ammo"]:
		parts.append(roundi(u.armor.parts[k]*1000))
	var mask:=0
	var bit:=1
	for k in u.armor.crew:
		if u.armor.crew[k]:mask|=bit
		bit<<=1
	var row:={"type":u.vehicle,"p":_cm(u.pos),"depot":_cm(base),"posts":posts,"unsafe":unsafe,"in_service":in_service,"h":roundi(u.heading*10000),"t":roundi(turret*10000),
		"b":roundi(barrel*10000),"speed":roundi(speed*100),"dead":u.hp<=0,"parts":parts,"crew":mask,
		"fire":roundi(u.armor.fire*1000),"repair":roundi(u.armor.repair*1000),"fix":fixing,
		"store":[store.get("ap",0),store.get("he",0),store.get("mg",0)],"shell":shell,
		"reload":roundi(reload*1000),"cycle":roundi(cycle*1000),"supply":roundi(supply*1000),
		"guns":gun_state(),"station":gun_mode,"ready":ready,"shots":shots,"hit":hits,"bearing":roundi(bearing*10000),"report":report}

	if u.vehicle=="m16":row.belt=Armor.quad_loaded(store.mg,row.reload>0 and cycle>=Armor.QUAD_CHANGE)
	return row

func replay(v,r:Dictionary):
	var fragments:=[]
	for p:Vector3 in r.fragments:fragments.append(_cm(p))
	report={"serial":report.get("serial",0)+1,"id":v.vehicle,"yaw":roundi(v.motor.turret*10000),
		"entry":_cm(r.entry),"exit":_cm(r.exit),"direction":_cm(r.direction),
		"spall_origin":_cm(r.get("spall_origin",r.entry)),"fragments":fragments,
		"penetrated":r.penetrated,"killed":r.killed,"face":r.face,"thickness":roundi(r.thickness),
		"penetration":roundi(r.penetration),"hit_parts":r.hit_parts,"note":r.note}

func interrupt():
	ready=false
	supply=0.0
	if in_service==3:in_service=1

func struck(u,dir:Vector3,owner:int,damage:bool):
	hits+=1
	_last_hit=.55
	bearing=atan2(-dir.x,dir.z)
	interrupt()
	if damage and u.driver>0:u.pilot.attacker=owner
	if u.armor.dead:
		speed=0
		turn=0
		fixing=false
		u.vel=Vector3.ZERO

func _clear(world,u,at:Vector3,forward:Vector3)->bool:
	if at.y<0.05:return false
	var half:float=u.spec.size.z*0.45
	var side:Vector3=forward.cross(Vector3.UP)*u.spec.size.x*0.42
	for k in [-1,0,1]:
		var a:Vector3=at+side*k
		var b:=a+forward*half
		b.y=world.terrain.height_at(b)
		if b.y< -0.4 or absf(b.y-u.pos.y)>half*0.68+0.4:return false
		if not world.forts.first(a+Vector3.UP*0.65,b+Vector3.UP*0.65).is_empty():return false
	for v in world._near(at,9):
		if u==v or v.kind==0 or v.hp<=0:continue
		var gap:Vector3=v.pos-at
		if absf(gap.y)<3 and gap.length_squared()<(half+2.0)**2 and forward.dot(gap)>0:return false
	return true

func _move(world,u,d:float,throttle:float,steer:float,brake:bool):
	var parts:Dictionary=u.armor.parts
	var heavy:bool=u.vehicle=="pershing"
	var top:float=u.spec.speed
	var scale:float=u.armor.speed_factor()
	var grade:float=-hull.z.y*signf(throttle)
	var braking:bool=brake or scale<=0
	var want:=0.0 if braking else throttle*top*scale*(1.0 if throttle>0 else 0.42)*clampf(1.0-grade*1.7,0.21,1.09)
	var accel:=7.4 if braking or throttle*speed<0 else (2.4 if throttle==0 else (1.58 if heavy else 2.61))
	speed=move_toward(speed,want,d*accel)
	var rotate:=steer*(0.65 if heavy else 1.01)*(1.0-0.58*absf(speed)/top)
	if parts.left<=0 or parts.right<=0:
		rotate=0.0 if maxf(parts.left,parts.right)<=0 else signf(parts.left-parts.right)*throttle*0.44
	if u.vehicle=="m16":rotate*=clampf(speed/2.6,-1,1)
	if parts.engine<=0 or brake:rotate=0
	turn=move_toward(turn,rotate,d*3.55)
	u.heading=wrapf(u.heading+turn*d,-PI,PI)
	var forward:=Vector3(sin(u.heading),0,-cos(u.heading))
	var at:Vector3=u.pos+forward*(speed*d)
	at.y=world.height(at)
	if speed!=0 and not _clear(world,u,at,forward*signf(speed)):
		speed=0
		at=u.pos
	u.vel=(at-u.pos)/maxf(d,0.001)
	u.pos=at
	pose(world,u)

func pose(world,u):
	hull=Armor.slope(world.terrain,u.pos,u.heading,u.spec.size)

func train(u,dir:Vector3,d:float)->bool:
	var local:=hull.transposed()*dir
	var yaw:=atan2(-local.x,-local.z)
	var pitch:=atan2(local.y,Vector2(local.x,local.z).length())
	var fast:bool=u.spec.aa
	if u.armor.parts.turret>0:
		turret=wrapf(rotate_toward(turret,yaw,d*(2.62 if fast else 0.85)),-PI,PI)
	barrel=move_toward(barrel,clampf(pitch,-0.18,1.47 if fast else 0.44),d*1.6)
	u.aim=wrapf(u.heading-turret,-PI,PI)
	u.raised=barrel
	return absf(wrapf(yaw-turret,-PI,PI))<0.025 and absf(pitch-barrel)<0.025

func origin(u)->Vector3:
	return u.pos+hull*(_pivot+Basis(Vector3.UP,turret)*_axis)

func fire_station(world,u,combat,index:int,ai:=false)->bool:
	if combat==null or fixing or u.hp<=0 or not guns.fire(index):return false
	var s:Dictionary=guns.stations[index]
	var spread:=0.006 if ai else (0.0016 if s.caliber>12 else 0.0023)
	var aim:=Basis.looking_at(s.dir,Vector3.UP if absf(s.dir.y)<0.99 else Vector3.RIGHT)
	var dir:Vector3=(s.dir+aim.x*world._rng.randf_range(-spread,spread)+aim.y*world._rng.randf_range(-spread,spread)).normalized()
	_round(world,u,combat,s.origin,s.muzzle,dir,s.velocity,s.caliber,"mg")
	if index==0:store.mg=s.ammo
	interrupt()
	return true

func _round(world,u,combat,axis:Vector3,port:Vector3,dir:Vector3,velocity:float,caliber:float,ammo:String):
	# The renderer does not decide whether a protruding barrel cleared cover.
	var wall:Array=world.forts.first(axis,port)
	if not wall.is_empty():port=wall[0]-dir*0.035
	var soil:Array=world._soil(axis,port)
	if not soil.is_empty():port=soil[0]-dir*0.035
	var s=combat._spawn("gun",u.team,u.driver,port,dir*velocity,clampf(2800.0/velocity,2.4,5.5))
	if s is Dictionary:
		s.vehicle=u.vehicle
		s.motor=self
		s.ammo_type=ammo
		s.caliber=caliber
		s.origin=port

func fire(world,u,combat,ammo:int,ai:=false)->bool:
	if combat==null or fixing or u.hp<=0 or ammo<0 or ammo>=AMMO.size():return false
	var name:String=AMMO[ammo]
	if ammo==2 and store.has("ap"):return fire_station(world,u,combat,0,ai)
	var quad:bool=u.vehicle=="m16"
	var cost:=4 if quad else 1
	if store.get(name,0)<cost:return false
	if reload>0 or u.armor.parts.breech<=0:return false
	var frame:=hull*Basis(Vector3.UP,turret)*Basis(Vector3.RIGHT,barrel)
	var axis:=origin(u)
	var muzzle:Vector3=axis-frame.z*BARREL[u.vehicle]
	var speed_m:float=u.spec.velocity
	var caliber:float=u.spec.caliber
	var spread:=0.0007
	if ai:spread=0.004 if u.spec.aa else 0.002
	for i in cost:
		var port:=muzzle
		var offset:=Vector3.ZERO
		if quad:
			offset=frame*Vector3(0.463 if i%2 else -0.463,0.186 if i<2 else -0.186,0)
			port+=offset
		var dir:Vector3=(-frame.z-offset/240+frame.x*world._rng.randf_range(-spread,spread)+frame.y*world._rng.randf_range(-spread,spread)).normalized()
		_round(world,u,combat,axis,port,dir,speed_m,caliber,name)
	store[name]-=cost
	cycle=u.armor.shot_delay(store[name])
	reload=cycle
	shots+=1
	u.flash=true
	interrupt()
	if not ai:combat._event("heavy" if caliber>=35 else "gun",muzzle,u.driver)
	return true

func locate(world,u):
	posts=0
	unsafe=0
	for i in world._supplied(u.team):
		posts|=1<<i
		if world.threatened(world.zones[i],u.team):unsafe|=1<<i
	if world.threatened(base,u.team):unsafe|=1<<Armor.BASE_ID
	_survey_due=.4

func _supply(world,u,d:float):
	_survey_due-=d
	_last_hit=maxf(0,_last_hit-d)
	if _survey_due<=0 or (not ready and supply+d>=Armor.SERVICE_TIME):locate(world,u)
	in_service=Armor.depot_status(u.pos,base,world.zones,posts,unsafe)
	if in_service==1 and not world.can_supply(u,base):
		in_service=2 if world.threatened(u.pos,u.team) else 4
	var busy:=false
	for s in guns.stations:
		if s.wait>0 or (s.ready and s.reload>0):busy=true
	if in_service!=1 or _last_hit>0 or fixing or absf(speed)>0.1 or absf(turn)>0.025 or reload>0 or busy or u.armor.fire>0 or u.armor.dead or u.hp<=0:
		interrupt()
		return
	supply=minf(Armor.SERVICE_TIME,supply+d)
	if supply>=Armor.SERVICE_TIME-.00001 and not ready:
		store=Armor.loadout(u.vehicle)
		u.armor.depot_repair()
		guns.refill()
		ready=true
		supply=Armor.SERVICE_TIME
	if ready:in_service=3

func tick(world,u,d:float,combat):
	var a:Dictionary=u.pilot
	var input:Array=a.input
	var live:bool=input.size() in [12,13] and a.quiet<=0.38
	var repair:bool=live and input[8]!=0
	_move(world,u,d,input[3] if live else 0,input[4] if live else 0,not live or input[7]!=0 or repair)
	fixing=absf(speed)<0.06 and absf(turn)<0.025 and repair and u.armor.needs_repair()
	if u.armor.step(d,fixing):
		struck(u,Vector3.DOWN,a.attacker,true)
		world._damage(u,2)
		return
	reload=maxf(0,reload-d)
	var dir:=-(hull*Basis(Vector3.UP,turret)*Basis(Vector3.RIGHT,barrel)).z
	if live:
		gun_mode=int(input[12]) if input.size()==13 else 0
		if gun_mode<0 or gun_mode>guns.stations.size():
			gun_mode=0
			live=false
	if live:
		var choice:=int(input[11])
		if choice!=shell and choice in [0,1] and store.has(AMMO[choice]):
			shell=choice
			reload=maxf(reload,minf(1.25,u.spec.reload*0.6))
		dir=-(Basis(Vector3.UP,-input[5])*Basis(Vector3.RIGHT,input[6])).z
		if gun_mode==0 or guns.stations[gun_mode-1].key=="coax":train(u,dir,d)
	guns.step(d,u.armor,u.pos,hull,turret,barrel,dir)
	if live and not repair:
		if input[9]!=0 and gun_mode==0:fire(world,u,combat,shell)
		if input[10]!=0 or (gun_mode>0 and input[9]!=0):
			for i in guns.stations.size():
				if gun_mode==0 or gun_mode==i+1:fire_station(world,u,combat,i)
	_supply(world,u,d)
