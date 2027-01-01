extends RefCounted
# Sandbox and campaign use the same input mapping, optics and HUD.
const Armor=preload("res://armor.gd")
const Guns=preload("res://tank_guns.gd")
var guns=Guns.new("")
var gun_mode:=0
const PRIMARY:=1
const AUXILIARY:=2
var _pressed:=0
var _switch_lock:=false
var release_needed:=false
var bore_blocked:=false
const Display=preload("res://vehicle_hud.gd")
var g
var l
var u
var hud
var yaw:=0.0
var pitch:=0.0
var scope:=false
var _masked_tube:GeometryInstance3D
var _tube_shadow:GeometryInstance3D.ShadowCastingSetting
var magnify:=false
var speed:=0.0
var turn:=0.0
var shell:="ap"
var store:={}
var cooldown:=0.0
var supply:=0.0
var wreck_time:=0.0
var kick:=0.0
var range_m:=0.0
var impact:=Vector3.ZERO
var replay:Dictionary={}
var replay_age:=4.0
var replay_number:=0
var alert:=""
var alert_time:=0.0
var _alert_cd:=0.0
var _ray_time:=0.0
var _base:Vector3
var depots
var posts:=0
var unsafe:=0
var in_service:=0
var _survey_due:=0.0
var _safety_time:=0.0
var _throttle:=0.0
var _touch:=0.0
var hit_bearing:=0.0
var exchange_ready:=false
var _previous_parts:Dictionary={}
var _shots:=0
var _turret_aim:Vector3

func _init(game):
	g=game
	l=g.land
	hud=Display.new(self)

func deploy(id:String):
	var us:bool=not g.japanese
	var where:Vector3
	var toward:Vector3
	var post:int
	if l.east:
		var start:=preload("res://east_layout.gd").spawn(l.code,int(g.japanese))
		where=l.point(start.x,start.y)
		post=0 if us else 8
		toward=l.zones[1 if us else 7]-where
		toward.y=0
		toward=toward.normalized()
	else:
		var beach:Dictionary=l.front.beaches[1]
		var advance:Vector3=beach.inland
		where=beach.edge+advance*(56 if us else 244)
		toward=advance if us else -advance
		post=beach.i
	# Follow the supplied front on later lives instead of appearing on a
	# captured beach. Keep away from the runway, water, buildings and traffic.
	if l.clock>15 and not l.east:
		var best:=-INF
		for i in l.zones.size():
			if l.owners[i]!=us or not l.front.supplied[int(us)].has(i):continue
			var gap:float=l.zones[i].distance_to(l.zones[mini(l.phase,8)])
			var score:float=-absf(gap-350)
			if score<=best:continue
			best=score
			post=i
			var direction:Vector3=l.zones[mini(l.phase,8)]-l.zones[i]
			direction.y=0
			if direction.length()>1:toward=direction.normalized()
			where=l.zones[i]-toward*72
	var safest:=-INF
	var spot:=where
	for n in 94:
		var at:=where+Vector3(cos(n*2.4),0,sin(n*2.4))*sqrt(n)*7
		at.y=l.terrain.height_at(at)
		if not l.front._open(at,"tank"):continue
		if absf(l.terrain.height_at(at+toward*4)-at.y)>1.8:continue
		var gap:=1000.0
		for other in l._near(at,130):
			if other.dead:continue
			var dist:float=other.pos.distance_to(at)
			if dist<(7.0 if other.kind!="rifle" else 3.1):
				gap=-1
				break
			if not other.friendly:gap=minf(gap,dist)
		if gap<0:continue
		if gap>safest:
			safest=gap
			spot=at
		if gap>115:break
	yaw=atan2(toward.x,-toward.z)
	u=l.spawn("tank",us,spot,yaw,false,id)
	l.driver=u
	guns=Guns.new(id)
	u.auxiliaries=guns
	gun_mode=0
	_clear_fire()
	guns.step(0,u.armor,u.pos,u.model.basis,u.mount.rotation.y,u.gun.rotation.x,u.gun_axis())
	guns.pose(u.model)
	u.post=post
	u.reload=0.0
	u.mg_cooldown=0.0
	_previous_parts=u.armor.parts.duplicate()
	if l.rear_depot==Vector3.INF:
		# A pilot may first choose armour after the front has advanced.
		l.rear_depot=u.pos if l.clock<=15 or l.east else _rear_position(beach_start(us))
	_base=l.rear_depot
	store=Armor.loadout(id)
	shell="ap" if store.has("ap") else "mg"
	g.f.state="ground"
	g.f.vel=Vector3.ZERO
	g.f.rpm=0
	g.f.speed=0
	g.f.reason=""
	g.f.message_time=0
	g.guidance=false
	g.navigate=false
	g.view=0
	g.cockpit.hide()
	g.cockpit.sight.sleep()
	if g.aircraft!=null:g.aircraft.hide()
	g.guns_safe=true
	g.selected=l
	g.war.last_hit=""
	g.war.hit_time=0
	l.last_armor.clear()
	_sync()
	_install_depots()
	_service_area(.0,true)
	if not g.combat:
		g.combat=true
		if not l.east:
			g.raids.start(g)
			g.launch_support()
			g.wing.enable_rotation()
	g.ops.radio("前线  /  "+u.label+" 已抵达集结区")
	observe()

func _sync():
	g.f.p=u.pos+Vector3.UP*u.spec.size.y*0.7
	g.f.heading=u.heading
	g.f.vel=u.vel
	g.f.speed=absf(speed)

func engine_rate()->float:return clampf(absf(speed)/u.spec.speed*0.74+absf(turn)*0.14+absf(_throttle)*0.18,0,1)
func powered()->bool:return not u.dead and u.armor.parts.engine>0

func event(ev):
	if ev is InputEventMouseMotion:
		if not u.dead:
			var gain:float=0.0021*g.controls.mouse_gain*(0.32 if scope else 1.0)*(0.5 if magnify else 1.0)
			steer_sight(ev.relative*gain)
		return
	var a:String=g.keys.action(ev,"armor")
	if a in ["pause","leave_flight","chart","flight_settings","swap_vehicle"]:_clear_fire()
	if g.online!=null and g.online.active:
		match a:
			"pause","leave_flight":
				g.online.leaving=true
				g.online.roster=false
				g.guns_safe=true
				return
			"chart":
				g.online.roster=not g.online.roster
				g.guns_safe=true
				return
			"flight_settings":
				message("沙盒对战中无法改键，请返回机库调整")
				return
			"swap_vehicle":
				if exchange_ready:g.online.select_vehicle(-2)
				else:message("在安全的己方补给区停车停火 7 秒后换乘")
				return
		if g.online.state.winner>=0 or u.dead:return
	match a:
		"trigger","coax":
			# Buffer a press even if the button is released before physics.
			# A held input produces no new edge when changing stations.
			if not u.dead and (not g.guns_safe or _switch_lock):
				if a=="trigger":_pressed|=PRIMARY
				elif not guns.stations.is_empty():_pressed|=AUXILIARY
		"pause","leave_flight":g.pause_game()
		"sound":g.pilot.toggle_sound()
		"quality":g.pilot.toggle_quality()
		"flight_settings":g.open_controls()
		"chart":
			if not u.dead:g.open_chart()
		"scope":
			if not u.dead:
				scope=not scope
				magnify=false
		"armor_zoom":magnify=not magnify
		"mg_station":cycle_station()
		"cycle_shell","ap","he":
			if not store.has("ap"):return
			var choice:String=("he" if shell=="ap" else "ap") if a=="cycle_shell" else a
			if choice==shell:return
			shell=choice
			# Switching cannot bypass a reload in progress.
			u.reload=maxf(u.reload,minf(1.25,u.spec.reload*0.6))
			cooldown=u.reload
			g.sound.play("select",0.55)

func selected_station()->Dictionary:
	if gun_mode<=0 or gun_mode>guns.stations.size():return {}
	return guns.stations[gun_mode-1]

func sight_axis()->Vector3:
	var station:=selected_station()
	return u.gun_axis() if station.is_empty() else station.dir

func cycle_station():
	if u.dead or guns.stations.is_empty():return
	# Keep the point under the optic, not a parallel ray from the next
	# mount. A lower bow gun otherwise hits the road short of that point.
	var previous:=sight_axis()
	var point:=Vector3.INF
	if scope:
		observe()
		var old:=selected_station()
		var port:Vector3=u.barrel() if old.is_empty() else old.muzzle
		if not bore_blocked and range_m<1800:point=port+previous*range_m
	gun_mode=(gun_mode+1)%(guns.stations.size()+1)
	# Enter at the actual bore direction. The rear gun on a Japanese tank
	# faces away from the turret, so copying the old aim would be misleading.
	_point_sight(sight_axis())
	if point!=Vector3.INF:
		var next:=selected_station()
		var pivot:Vector3=u.model.transform*(u.mount.transform*u.gun.position) if next.is_empty() else next.origin
		var line:=pivot.direction_to(point)
		# No target tracking or teleporting a mount. Send one aim command
		# only if the new gun is facing the same way and can reach it.
		if previous.dot(sight_axis())>.97 and previous.dot(line)>.97:
			var old_yaw:=yaw
			var old_pitch:=pitch
			_point_sight(line)
			steer_sight(Vector2.ZERO)
			var actual:=-(Basis(Vector3.UP,-yaw)*Basis(Vector3.RIGHT,pitch)).z
			if actual.dot(line)<.999999:
				yaw=old_yaw
				pitch=old_pitch
	_clear_fire()
	_switch_lock=true
	g.guns_safe=true
	observe()
	g.sound.play("select",0.55)

func _clear_fire():
	_pressed=0
	_switch_lock=false
	release_needed=false

# A new click following G is a shot even in the same physics frame. Keep
# the interlock for a trigger held across G and for pause/roster changes.
func _fire_input(j:int)->int:
	var held:=0
	if g.keys.down("trigger",j):held|=PRIMARY
	if not guns.stations.is_empty() and g.keys.down("coax",j):held|=AUXILIARY
	var pressed:=_pressed
	_pressed=0
	if g.guns_safe:
		if not _switch_lock or pressed==0 or held&~pressed:
			g.guns_safe=held!=0
			release_needed=g.guns_safe
			if not g.guns_safe:_switch_lock=false
			return 0
		g.guns_safe=false
	_switch_lock=false
	release_needed=false
	return held|pressed

func _point_sight(dir:Vector3):
	yaw=atan2(dir.x,-dir.z)
	pitch=clampf(asin(clampf(dir.y,-1.0,1.0)),-0.39,1.495)

func steer_sight(delta:Vector2):
	yaw=wrapf(yaw+delta.x,-PI,PI)
	pitch=clampf(pitch-delta.y*(-1 if g.controls.invert_y else 1),-0.39,1.495 if u.spec.aa or gun_mode>0 else 0.66)
	var station:=selected_station()
	if station.is_empty():
		if u.vehicle in ["stug3","isu152"]:
			var stop:=Armor.traverse(u.vehicle)
			yaw=u.heading+clampf(wrapf(yaw-u.heading,-PI,PI),-stop,stop)
		return
	# Keep the reticle within the selected station's travel, including on
	# uneven terrain. Otherwise a long drag against the stop leaves a large
	# dead zone in the opposite direction, most obvious through a gunsight.
	var base:Basis=u.model.basis
	var arc:Vector3=station.arc
	if station.key=="coax":arc=Vector3(PI,-0.18,0.44)
	elif station.key!="bow":base=base*u.mount.basis
	var local:=base.transposed()*(-(Basis(Vector3.UP,-yaw)*Basis(Vector3.RIGHT,pitch)).z)
	var offset:=wrapf(atan2(-local.x,-local.z)-station.zero,-PI,PI)
	var train:float=station.zero+clampf(offset,-arc.x,arc.x)
	var tilt:=clampf(asin(clampf(local.y,-1.0,1.0)),arc.y,arc.z)
	_point_sight(-(base*Basis(Vector3.UP,train)*Basis(Vector3.RIGHT,tilt)).z)

func axis(a:String,b:String,pad:int)->float:
	return clampf(float(g.keys.held(a))-float(g.keys.held(b))+g.keys.pad(a,pad)-g.keys.pad(b,pad),-1,1)

func message(s:String):
	alert=s
	alert_time=2.4

func _clear(at:Vector3,forward:Vector3)->bool:
	var p:Vector3=u.pos
	var half:float=u.spec.size.z*0.45
	var wide:float=u.spec.size.x*0.42
	var nose:Vector3=at+forward*half
	if l.terrain.height_at(nose)<-0.4:return false
	if l.east and (l.terrain.blocked(nose) or l.terrain.blocked(at)):return false
	var lift:=Vector3.UP*0.63
	var lateral:=forward.cross(Vector3.UP)*wide
	for k in [-1,0,1]:
		var check_at:Vector3=nose+lateral*k
		var y:float=l.terrain.height_at(check_at)
		if absf(y-p.y)>half*0.68+0.4 or (l.east and l.terrain.blocked(check_at)):return false
		check_at.y=y
		if not l.forts.trace(at+lift+lateral*k,check_at+lift,0.29).is_empty():return false
	for other in l._near(at,9):
		if other==u or other.kind in ["rifle","landing"] or other.dead:continue
		var gap:Vector3=other.pos-at
		if absf(gap.y)<3 and gap.length_squared()<(half+2.0)**2 and forward.dot(gap)>0:return false
	return true

func move(d:float,throttle:float,steer:float,braking:bool,repair:bool):
	var parts:Dictionary=u.armor.parts
	var heavy:bool=u.vehicle in ["pershing","is2","isu152"]
	var top:float=u.spec.speed
	var scale:float=u.armor.speed_factor()
	if l.east:scale*=l.forts.rubble_speed(u.pos)
	var grade:float=-u.model.basis.z.y*signf(throttle)
	_throttle=throttle
	var braking_now:bool=braking or repair or scale==0
	var want:=0.0 if braking_now else throttle*top*scale*(1.0 if throttle>0 else 0.42)*clampf(1.0-grade*1.7,0.21,1.09)
	var accel:=7.4 if braking_now or throttle*speed<0 else (2.4 if throttle==0 else (1.58 if heavy else 2.61))
	speed=move_toward(speed,want,d*accel)
	var rotate:float=steer*(0.65 if heavy else 1.01)*(1.0-0.58*absf(speed)/top)
	if parts.left<=0 or parts.right<=0:
		rotate=0.0 if maxf(parts.left,parts.right)<=0 else signf(parts.left-parts.right)*throttle*0.44
	if u.vehicle=="m16":rotate*=clampf(speed/2.6,-1,1)
	if parts.engine<=0 or repair or braking:rotate=0.0
	turn=move_toward(turn,rotate,d*3.55)
	u.heading=wrapf(u.heading+turn*d,-PI,PI)
	if u.vehicle in ["stug3","isu152"] and gun_mode==0:yaw=wrapf(yaw+turn*d,-PI,PI)
	var forward:=Vector3(sin(u.heading),0,-cos(u.heading))
	var at:Vector3=u.pos+forward*(speed*d)
	at.y=l.terrain.height_at(at)
	if speed!=0 and not _clear(at,forward*signf(speed)):
		if absf(speed)>1:g.sound.at("touch",at,0.54)
		speed=0
		at=u.pos
	u.vel=(at-u.pos)/maxf(d,0.001)
	u.pos=at
	u.pose(l.terrain,d)
	u.repairing=absf(speed)<0.06 and absf(turn)<0.025 and repair and u.armor.needs_repair()
	if u.repairing and _alert_cd<=0:
		g.sound.play("release",0.37)
		_alert_cd=1.3
	_supply(d)
	_sync()

func beach_start(us:bool)->Vector3:
	var b:Dictionary=l.front.beaches[1]
	return b.edge+b.inland*(56.0 if us else 244.0)

func _rear_position(where:Vector3)->Vector3:
	for j in 90:
		var point:=where+Vector3(cos(j*2.4),0,sin(j*2.4))*sqrt(j)*7
		point.y=l.terrain.height_at(point)
		if point.y>.4 and l.front._open(point,"tank"):return point
	return u.pos

func _install_depots():
	depots=preload("res://vehicle_depots.gd").new()
	g.world.add_child(depots)
	depots.setup(self)

func _threat(at:Vector3)->bool:
	for other in l._near(at,Armor.DANGER_RADIUS):
		if other.dead or other.us==u.us or other.kind=="landing":continue
		if Armor.near_depot(at,other.pos,Armor.DANGER_RADIUS):return true
	return false

func _service_area(d:float,force:=false):
	_survey_due-=d
	_safety_time-=d
	var mask:=0
	for i in l.front.supplied[int(u.us)]:
		if l.owners[i]==u.us and not l.neutral(i):mask|=1<<i
	if force or _survey_due<=0 or posts!=mask:
		posts=mask
		unsafe=0
		_survey_due=.5
		for i in l.zones.size():
			if posts&(1<<i) and _threat(l.zones[i]):unsafe|=1<<i
		if _threat(_base):unsafe|=1<<Armor.BASE_ID
	in_service=Armor.depot_status(u.pos,_base,l.zones,posts,unsafe)
	if in_service==1:
		if _safety_time<=0 or force or supply+d>=Armor.SERVICE_TIME:
			_safety_time=.12
			if _threat(u.pos):
				in_service=2
				_safety_time=0
	if depots!=null:depots.update(self)

func _supply_zone()->bool:
	_service_area(0,true)
	return in_service==1

func _supply(d:float):
	_service_area(d)
	if in_service!=1 or u.dead or u.armor.dead or u.armor.fire>0 or _touch>0 or absf(speed)>.1 or absf(turn)>.025 or u.repairing or u.reload>0 or u.mg_cooldown>0:
		supply=0
		return
	if _shots==0 and not u.armor.needs_repair() and u.armor.parts.ammo>=1.0 and u.armor.alive_crew()==u.spec.crew and store==Armor.loadout(u.vehicle):
		supply=0
		in_service=3
		return
	supply+=d
	if supply>=Armor.SERVICE_TIME-.00001:
		store=Armor.loadout(u.vehicle)
		u.armor.depot_repair()
		u.sync_armor()
		guns.refill()
		_shots=0
		supply=0
		in_service=3
		message("整备完成  /  弹药、车辆和乘员已补齐")

func aim(d:float):
	if gun_mode>0:steer_sight(Vector2.ZERO)
	var basis:=Basis(Vector3.UP,-yaw)*Basis(Vector3.RIGHT,pitch)
	_turret_aim=u.aim_point()-basis.z*2000
	if gun_mode==0 or selected_station().get("key","")=="coax":
		u.train(_turret_aim,d)
	guns.step(d,u.armor,u.pos,u.model.basis,u.mount.rotation.y,u.gun.rotation.x,-basis.z)
	guns.pose(u.model)

func belt_left()->int:
	if u.vehicle!="m16":return -1
	return Armor.quad_loaded(store.mg,u.reload>0 and cooldown>=Armor.QUAD_CHANGE)

func shoot(ammo:String)->bool:
	if not store.has(ammo) or u.dead or u.repairing:return false
	if ammo=="mg" and not guns.stations.is_empty():
		var fired:=false
		for i in guns.stations.size():
			if gun_mode!=0 and gun_mode!=i+1:continue
			if l.fire_station(u,i,0):
				_shots+=1
				fired=true
		store.mg=guns.stations[0].ammo
		if fired:supply=0.0
		return fired
	var cost:=4 if u.vehicle=="m16" else 1
	if store[ammo]<cost:
		message("弹药用尽  /  在己方补给区停车补弹")
		return false
	if not l.fire_driver(ammo,store[ammo]-cost):return false
	supply=0.0
	store[ammo]-=cost
	_shots+=1
	if ammo==shell:
		cooldown=u.reload
		kick=0.22 if u.spec.caliber<30 else 1.0
	return true

func observe():
	var station:=selected_station()
	var origin:Vector3=u.barrel() if station.is_empty() else station.muzzle
	var pivot:Vector3=u.model.transform*(u.mount.transform*u.gun.position) if station.is_empty() else station.origin
	bore_blocked=not l.trace(pivot,origin,.015,false).is_empty()
	var axis_v:=sight_axis()
	var distance:=1800.0
	var end:=origin+axis_v*distance
	var contact:Array=l.trace(origin,end,0.025,true,u.serial)
	range_m=origin.distance_to(contact[0]) if contact.size() else distance
	impact=origin+axis_v*minf(range_m,420.0)

func _inputs(d:float):
	var j:int=g.controls.joy_id()
	var keys=g.keys
	var trim:=Vector2(axis("turret_right","turret_left",j),axis("depress","elevate",j))
	if trim.length()>0.155:steer_sight(trim*(0.6 if scope else 1.7)*d*g.controls.pad_gain)
	var throttle:=axis("drive_forward","drive_reverse",j)
	var steer:=axis("drive_right","drive_left",j)
	move(d,throttle if absf(throttle)>0.13 else 0.0,steer if absf(steer)>0.15 else 0.0,keys.down("brake_track",j),keys.down("fix",j))
	aim(d)
	var fire:=_fire_input(j)
	if fire&PRIMARY and gun_mode==0:shoot(shell)
	if fire&AUXILIARY or (fire&PRIMARY and gun_mode>0):shoot("mg")

func step(d:float):
	_alert_cd-=d
	alert_time-=d
	g.f.message_time-=d
	kick=move_toward(kick,0.0,d*4.1)
	replay_age+=d
	if not u.dead:_inputs(d)
	for base in g.fields:base.step(d)
	for ship in g.ships:ship.update(d,g)
	g.airborne_units(d)
	g.war.step(d)
	l.step(d)
	g.ops.tick(d)
	g.wreckage.step(d,g.fx)
	g.fx.step(d,g.ships,g.cam.position)
	if g.ops.done:
		g.ops.grade()
		g._debrief("clear")
		return
	if g.f.mission_failed:
		g._debrief("lost")
		return
	if u.dead:
		wreck_time+=d
		scope=false
		speed=0
		if wreck_time>2.65:
			g.f.reason=u.label+" 已损失"
			g._debrief("reserve" if g.reserves!=0 else "lost")
		return
	if _previous_parts!=u.armor.parts:
		for key in _previous_parts:
			if _previous_parts[key]>u.armor.parts[key]:
				_touch=0.55
				g.sound.play("hit",0.65)
				break
		_previous_parts=u.armor.parts.duplicate()
	_touch-=d
	var last:Dictionary=l.last_armor
	if last.get("serial",0)>replay_number:
		replay_number=last.serial
		if last.has("entry") and (last.penetrated or replay_age>1.1 or replay.is_empty() or not replay.penetrated):
			replay=last
			replay_age=0.0
	_ray_time-=d
	if _ray_time<=0:
		_ray_time=0.095
		observe()

# The coaxial optic is beside the cannon, several metres behind its tip.
# Keep the physical bore, close cover and shadow. Only suppress the local
# barrel surface in the auxiliary sight, never the whole tank or a shared mesh.
func show_barrel():
	if is_instance_valid(_masked_tube):_masked_tube.cast_shadow=_tube_shadow
	_masked_tube=null

func _gun_view(cam:Camera3D,axis:Vector3):
	if _masked_tube!=u.gun and u.gun is GeometryInstance3D:
		show_barrel()
		_masked_tube=u.gun
		_tube_shadow=_masked_tube.cast_shadow
		_masked_tube.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	# The shared aircraft tracer has a radius of 0.126 m and an 8.4 m tail.
	# Cap its projected radius at one HUD pixel and keep the tail out of
	# the lens, including the first frame of a sandbox snapshot.
	var width_per_m:=tan(deg_to_rad(cam.fov)*0.5)/(405.*0.126)
	for shot in g.war.shots:
		if shot.k!="gun" or shot.team!=0 or not shot.model.visible:continue
		var depth:float=(shot.pos-cam.position).dot(axis)
		if depth<=0.:continue
		var size:Vector3=shot.model.scale
		var width:=minf(size.x,maxf(.001,depth*width_per_m))
		var length:=minf(size.z,maxf(.001,minf(depth*.06,1.5+depth*.01)/8.4))
		shot.model.scale=Vector3(width,width,length)

func look(d:float):
	g.cockpit.hide()
	if g.aircraft!=null:g.aircraft.hide()
	var cam:Camera3D=g.cam
	cam.near=0.38
	var axis_v:=sight_axis()
	if u.dead:scope=false
	if not scope or gun_mode==0:show_barrel()
	if scope:
		var station:=selected_station()
		var gun:=not station.is_empty()
		cam.fov=(19.0 if magnify else 40.0) if gun else (10.0 if magnify else (32.0 if u.spec.aa else 19.0))
		var pivot:Vector3=station.origin if gun else u.model.transform*(u.mount.transform*u.gun.position)
		var muzzle:Vector3=station.muzzle if gun else u.barrel()
		var stop:Array=l.trace(pivot,muzzle+axis_v*0.45,0.04,false)
		cam.position=muzzle+axis_v*0.04 if stop.is_empty() else stop[0]-axis_v*0.52
		var aim:Vector3=cam.position+axis_v*20.0+Vector3.UP*kick*0.09
		if gun and stop.is_empty():
			# The sight sits above and beside the bore. With a camera on
			# the axis, even a 400 m flight looks like a falling dot.
			var frame:=Basis.looking_at(axis_v,Vector3.UP if absf(axis_v.y)<.999 else Vector3.RIGHT)
			var lens:Vector3=cam.position+frame.y*.058-frame.x*.052
			if l.trace(cam.position,lens,.015,false).is_empty():
				aim=muzzle+axis_v*maxf(20.,range_m)
				cam.position=lens
		cam.look_at(g.to_global(aim))
		if gun:_gun_view(cam,axis_v)
	else:
		var focus:Vector3=u.pos+Vector3.UP*(u.spec.size.y*0.84)
		var dist:float=(u.spec.size.z*0.85+8.5)*(0.91 if magnify else 1.0)
		var look_pitch:=clampf(pitch,-0.36,1.43 if gun_mode>0 else 1.15)
		var b:=Basis(Vector3.UP,-yaw)*Basis(Vector3.RIGHT,look_pitch)
		var ray:Vector3=-b.z
		var sight:Vector3=focus+ray*22
		var offset:Vector3=b.y*(2.48+kick*0.18)-ray*dist
		if u.dead:
			offset=offset.rotated(Vector3.UP,wreck_time*0.33)*(1.0+wreck_time*0.18)
			sight=focus
		var at:=focus+offset
		var wall:Array=l.trace(focus,at,0.2,false)
		if not wall.is_empty():at=wall[0]-offset.normalized()*0.36
		at.y=maxf(at.y,l.terrain.height_at(at)+0.7)
		cam.position=at
		cam.fov=41 if magnify else 59
		cam.look_at(g.to_global(sight))
