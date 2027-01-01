extends RefCounted
## Render replica only. The host owns movement, fire, captures and casualties.
const Guns=preload("res://tank_guns.gd")
const Terrain=preload("res://island.gd")
const Plan=preload("res://sandbox_plan.gd")
const Ground=preload("res://sandbox_ground.gd")
const Theatre=preload("res://theatre.gd")
const Layout=preload("res://island_layout.gd")
const Works=preload("res://fortifications.gd")
const Unit=preload("res://ground_unit.gd")
const Models=preload("res://ground_models.gd")

var g
var code:String
var center:=Vector3.ZERO
var terrain
var forts
var zones:=[]
var objectives:=[]
var owners:=[1,1,1,1,1,1,1,1,1]
var control:=[0,0,0,0,0,0,0,0,0]
var strength:=[[0,0,0],[0,0,0]]
var repairs:=[0,0]
var units:=[]
var models=Models.new()
var drivers:={}
var driver_guns:={}
var _ai_guns:={}
var _last_guns:=[]
var _drive_targets:={}
var _plan:Dictionary
var _boats:={}
var _last_boats:=[]
var _boat_yaw:=0.0
var _event_id:=0
var _shot_id:=0
var _targets:=[]
var _last:=[]
var _trails:=[]
var _new:=true

func _init(game,plan:Dictionary):
	g=game
	_plan=plan
	code=plan.map
	if code=="sea":return
	terrain=Terrain.new()
	terrain.old_impacts=false
	g.world.add_child(terrain)
	terrain.build(code,Vector3.ZERO)
	forts=Works.new()
	g.world.add_child(forts)
	forts.setup(g,terrain)
	for v:Vector2 in Theatre.posts(code):zones.append(point(v.x,v.y))
	Layout.new().build(self)
	var dir:Vector2=Theatre.beaches(code)[plan.teams[0].beach][1]
	_boat_yaw=atan2(-dir.x,-dir.y)

func point(x:float,z:float)->Vector3:
	var p:=Vector3(x,0,z)
	p.y=maxf(0,terrain.height_at(p))
	return p

var _poses:=""
func apply(data:Array,postures:=""):
	if data.is_empty() or terrain==null:return
	for i in 9:
		owners[i]=int(data[0][i])>>7
		control[i]=int(data[0][i])&127
	repairs=data[7]
	var logs:Array=data[4]
	var terrain_changed:=_event_id!=int(data[3])
	for i in range(maxi(0,_event_id-int(data[3])+logs.size()),logs.size()):_blast(int(logs[i]))
	_event_id=int(data[3])
	var changed:bool=_last!=data[1]
	if changed or terrain_changed or postures!=_poses:
		_update_units(data[1],terrain_changed,changed,postures)
		_poses=postures
		_last=data[1]
	if _last_guns!=data[8]:
		_apply_ai_guns(data[8])
		_last_guns=data[8]
	if _last_boats!=data[2]:
		_update_boats(data[2])
		_last_boats=data[2]
	var shots:Array=data[6]
	if not _new:
		for i in range(maxi(0,_shot_id-int(data[5])+shots.size()),shots.size()):
			_tracer(int(shots[i])&Ground.SLOT_MASK,int(shots[i])>>Ground.SLOT_BITS)
	_shot_id=int(data[5])
	_new=false

func _blast(encoded:int):
	var k:=(encoded>>32)&7
	if k>=6:
		terrain.repair_strip(k*2-10)
		return
	var p:=Ground._point(encoded)
	p.y=((encoded>>35)&2047)*0.125
	# Rifle / gun events are sent only when the server has destroyed
	# the contact. Open that segment, not the rest of the parapet.
	var broken:int=forts.blast(p,.83,2.1) if k==0 else forts.blast(p,Ground.BLAST[k],Ground.FORCE[k])
	if (encoded>>46)&1:
		var pit:Vector2=Ground.PIT[k]
		terrain.crater(p,pit.x,pit.y)
	if not _new and g.fx!=null:
		g.fx.earth_hit(p,Ground.BLAST[k]*0.48,code=="iwo")
		if broken>0:g.fx.smoke(p,4.2,true)

func _update_units(rows:Array,terrain_changed:=false,changed:=true,postures:=""):
	strength=[[0,0,0],[0,0,0]]
	while units.size()>rows.size():
		units.pop_back().model.queue_free()
		_targets.pop_back()
	var vehicles:=[0,0]
	for i in rows.size():
		var bits:=int(rows[i])
		var team:=(bits>>32)&1
		var kind:=(bits>>33)&3
		var dead:=bool((bits>>35)&1)
		var flash:=bool((bits>>50)&1) and changed
		if not dead:strength[team][kind]+=1
		var vehicle_index:int=vehicles[team]
		if kind==1:vehicles[team]+=1
		# Fixed roster indices let ongoing interpolation keep its destination
		# across snapshots. A crater or a repaired runway invalidates height
		# and slope even if no packed coordinates have changed.
		var posture:=postures.unicode_at(i)-48 if kind==0 and i<postures.length() else 0
		if not terrain_changed and not flash and i<_last.size() and int(_last[i])==bits and units[i].encounter.stance==posture:continue
		var mg:=bool((bits>>48)&1)
		var aboard:=bool((bits>>49)&1)
		var p:=Ground._point(bits)
		p.y=0.31 if aboard else maxf(0,terrain.height_at(p))
		var yaw:=((bits>>36)&63)*TAU/64.0
		var aim:=((bits>>42)&63)*TAU/64.0
		var high:=bool((bits>>51)&1)
		var k:String=Ground.KINDS[kind]
		var u=units[i] if i<units.size() else null
		if u!=null and ((u.dead and not dead) or u.kind!=k or u.us!=(team==0)):
			u.model.queue_free()
			u=null
		if u==null:
			var vehicle:=Plan.vehicle(_plan,team,vehicle_index) if kind==1 else ""
			_ai_guns.erase(i)
			u=Unit.new()
			u.setup(g.world,models,k,team==0,(team==1)==g.japanese,p,yaw,i,mg,vehicle)
			if i==units.size():
				units.append(u)
				_targets.append({})
			else:units[i]=u
		if u.pos.distance_squared_to(p)>100:u.pos=p
		if dead:
			if not u.dead:
				u.pos=p
				u.pose(terrain,0)
				if u.armor!=null:u.destroy(models)
				else:u.hurt(2,p,models)
				if k!="rifle" and not _new and g.fx!=null:g.fx.explode(p,4.8,false,true)
			continue
		# The host now keeps infantry facing the threat between bursts.
		# Pose a new shot before creating the tracer, including after a
		# dropped packet that left the model facing down the old road.
		if k=="rifle":
			u.encounter.stance=posture
			u.stance()
		if k=="rifle" and flash:
			u.heading=aim
			u.model.rotation.y=-aim
		_targets[i]={"p":p,"yaw":yaw,"aim":aim,
			"pitch":0.64 if high else 0.095,"aboard":aboard,"idle":false}
		if flash and not _new:
			if k=="tank":
				# AI vehicles fire through the ballistic simulation, outside
				# the infantry tracer stream and human seat event stream.
				var heavy:bool=u.spec.caliber>=35.0
				u.recoil=1.0 if heavy else 0.19
				var muzzle:Vector3=u.barrel()
				if g.fx!=null:g.fx.flash(muzzle,2.8 if heavy else 0.95)
				if g.sound!=null:g.sound.at("light" if heavy else "aa",muzzle,0.6)
			elif (k=="aa" or mg) and g.fx!=null:g.fx.flash(u.barrel(),1.0)

func _pose_guns(u,rig):
	if u.dead or rig.stations.is_empty():return
	rig.update_frame(u.pos,u.model.basis,u.mount.rotation.y)
	rig.pose(u.model)

func _flash_station(s:Dictionary):
	if g.fx!=null:
		if g.fx.has_method("station_flash"):g.fx.station_flash(s)
		else:g.fx.flash(s.muzzle,0.44 if s.caliber>=12 else 0.29)
	if g.sound!=null:g.sound.at("aa",s.muzzle,0.61 if s.caliber>=12 else 0.39)

# AI poses arrive in the low-rate ground stream. Only new firing counters
# trigger muzzle flashes. Repeated snapshots must stay silent.
func _apply_ai_guns(rows:Array):
	for row in rows:
		var index:=int(row[0])
		var u=units[index]
		if u.dead or u.kind!="tank":continue
		var fresh:=not _ai_guns.has(index)
		if fresh:_ai_guns[index]=Guns.new(u.vehicle)
		var rig=_ai_guns[index]
		if rig.stations.size()!=row.size()-1:continue
		var fired:=[]
		for j in rig.stations.size():
			var bits:=int(row[j+1])
			var s:Dictionary=rig.stations[j]
			s.yaw=wrapf((bits&511)*TAU/512,-PI,PI)
			s.pitch=(((bits>>9)&511)-64)*0.00390625
			if not fresh and s.shots!=bits>>18:fired.append(s)
			s.shots=bits>>18
		_pose_guns(u,rig)
		for s in fired:_flash_station(s)

func _apply_station_state(u,rig,rows:Array,fresh:bool):
	if rig.stations.size()!=rows.size():return
	var fired:=[]
	for j in rows.size():
		var record:Array=rows[j]
		var s:Dictionary=rig.stations[j]
		s.yaw=record[0]*0.0001
		s.pitch=record[1]*0.0001
		s.ammo=int(record[2])
		s.belt=int(record[3])
		s.reload=record[4]*0.001
		s.wait=record[5]*0.001
		s.ready=(int(record[6])&1)!=0
		s.on=(int(record[6])&2)!=0
		if not fresh and int(record[7])>s.shots:fired.append(s)
		s.shots=int(record[7])
	_pose_guns(u,rig)
	for s in fired:_flash_station(s)

func _update_boats(rows:Array):
	# A departed boat leaves a hole in the roster. Never remap the
	# remaining hulls by array order when this occurs or a client joins late.
	var present:=0
	for raw in rows:
		var bits:=int(raw)
		var i:=bits>>36
		present|=1<<i
		var p:=Ground._point(bits)
		if not _boats.has(i):
			var boat:Node3D=models.build("landing",true)
			g.world.add_child(boat)
			boat.rotation.y=_boat_yaw
			boat.position=p
			_boats[i]={"model":boat,"p":p}
		_boats[i].p=p
		_boats[i].model.get_node("Ramp").rotation.x=-float((bits>>32)&15)*0.102
	for i in _boats.keys():
		if present&(1<<i):continue
		_boats[i].model.queue_free()
		_boats.erase(i)

func _tracer(a:int,b:int):
	if g.fx==null or a>=units.size() or b>=units.size() or _trails.size()>=48:return
	var u=units[a]
	var start:Vector3=u.barrel()
	var dir:Vector3=units[b].aim_point()-start
	if dir.length()<1.0 or dir.length()>560:return
	var tank:bool=u.kind=="tank"
	var node:Node3D=g.fx.tracer(u.kind)
	node.position=start
	node.basis=Basis.looking_at(dir,Vector3.UP if absf(dir.normalized().y)<0.99 else Vector3.RIGHT)
	var speed:=310.0 if tank else 530.0
	_trails.append({"node":node,"t":dir.length()/speed,"v":dir.normalized()*speed,"tank":tank})
	g.fx.flash(start,2.8 if tank else 0.58)
	if g.sound!=null:g.sound.at("light" if tank else "aa",start,0.62 if tank else 0.23)

func step(d:float):
	if terrain==null:return
	_step_drivers(d)
	forts.step(d)
	forts.secondary.clear()
	for key in _boats:
		var b:Dictionary=_boats[key]
		if b.model.position!=b.p:b.model.position=b.model.position.move_toward(b.p,7.15*d)
	for i in units.size():
		var u=units[i]
		if u.dead:
			if u.burn_time>0:
				u.burn_time-=d
				u.smoke_time-=d
				if u.smoke_time<0 and g.fx!=null:
					u.smoke_time=0.26
					g.fx.smoke(u.pos+Vector3.UP,1.8,true)
			continue
		var to:Dictionary=_targets[i]
		if to.idle:continue
		# Sleep only after a neutral frame. In particular, a stopped tank
		# still needs its final recoil reset and a runner its last foot pose.
		var settled:bool=u.pos==to.p and u.recoil==0.0 and absf(angle_difference(u.heading,to.yaw))<0.000001
		u.heading=rotate_toward(u.heading,to.yaw,d*4.8)
		var before:Vector3=u.pos
		var pace:float=7.2 if to.aboard else (u.spec.speed+0.8 if u.kind=="tank" else 5.6)
		u.pos=u.pos.move_toward(to.p,d*pace)
		u.vel=(u.pos-before)/maxf(d,0.0001)
		if to.aboard:u.model.transform=Transform3D(Basis(Vector3.UP,-u.heading),u.pos)
		else:u.pose(terrain,d)
		if u.mount!=null:
			settled=settled and absf(angle_difference(u.mount.rotation.y,u.heading-to.aim))<0.000001 and absf(u.gun.rotation.x-to.pitch)<0.000001
			u.mount.rotation.y=rotate_toward(u.mount.rotation.y,u.heading-to.aim,d*2.4)
			u.gun.rotation.x=move_toward(u.gun.rotation.x,to.pitch,d*1.4)
			if _ai_guns.has(i):_pose_guns(u,_ai_guns[i])
		to.idle=settled
	for i in range(_trails.size()-1,-1,-1):
		var t:Dictionary=_trails[i]
		t.node.position+=t.v*minf(d,t.t)
		t.t-=d
		if t.t<=0:
			if t.tank:g.fx.earth_hit(t.node.position,1.7,code=="iwo")
			t.node.queue_free()
			_trails.remove_at(i)

# Human vehicles have their own
# authoritative snapshots, including precise gun angles and the seat generation.
func apply_drivers(rows:Array):
	for row in rows:
		var id:=int(row.id)
		if id>8:break
		var prev:Dictionary=_drive_targets.get(id,{})
		var car:Dictionary=row.get("car",{})
		var u=drivers.get(id)
		if u!=null and (car.is_empty() or prev.gen!=row.gen or u.vehicle!=car.type):
			u.model.hide()
			u.model.queue_free()
			drivers.erase(id)
			driver_guns.erase(id)
			_drive_targets.erase(id)
			u=null
		if car.is_empty():continue
		var at:=Vector3(car.p[0],car.p[1],car.p[2])*0.01
		var angle:float=car.h*0.0001
		var fresh:bool=u==null
		if fresh:
			u=Unit.new()
			u.setup(g.world,models,"tank",row.team==0,(row.team==1)==g.japanese,at,angle,1000+id,false,car.type)
			u.pose(terrain,0.0)
			u.mount.rotation.y=car.t*0.0001
			u.gun.rotation.x=car.b*0.0001
			drivers[id]=u
			driver_guns[id]=Guns.new(car.type)
		elif car.shots>prev.shots:
			u.recoil=1.0
		_drive_targets[id]={"gen":row.gen,"p":at,"h":angle,"t":car.t*0.0001,"b":car.b*0.0001,
			"shots":car.shots,"speed":car.speed*0.01,"age":0.0}
		u.reload=car.reload*0.001
		u.repairing=car.fix
		u.armor.repair=car.repair*0.001
		u.armor.fire=car.fire*0.001
		var i:=0
		for k in ["left","right","engine","turret","breech","ammo"]:
			u.armor.parts[k]=car.parts[i]*0.001
			i+=1
		i=0
		for k in u.armor.crew:
			u.armor.crew[k]=(int(car.crew)>>i)&1
			i+=1
		u.sync_armor()
		if not car.dead:_apply_station_state(u,driver_guns[id],car.guns,fresh)
		if car.dead and not u.dead:
			u.armor.dead=true
			u.destroy(models)

func _step_drivers(d:float):
	for id in drivers:
		var u=drivers[id]
		if not u.dead:
			var to:Dictionary=_drive_targets[id]
			to.age+=d
			var v:Vector3=Vector3(sin(to.h),0,-cos(to.h))*to.speed
			var at:Vector3=to.p+v*minf(to.age,0.075)
			var factor:=minf(1.0,22*d)
			if at.distance_squared_to(u.pos)>16.0:factor=1
			u.pos=u.pos.lerp(at,factor)
			u.vel=v
			u.heading=lerp_angle(u.heading,to.h,factor)
			u.mount.rotation.y=lerp_angle(u.mount.rotation.y,to.t,factor)
			u.gun.rotation.x=lerpf(u.gun.rotation.x,to.b,factor)
			u.pose(terrain,d)
			_pose_guns(u,driver_guns[id])
		elif u.burn_time>0:u.burn_time-=d
		if (u.burn_time>0 or (not u.dead and u.armor.fire>0)) and g.fx!=null:
			u.smoke_time-=d
			if u.smoke_time<=0:
				u.smoke_time=0.24
				g.fx.smoke(u.pos+Vector3.UP*1.7,2.1,true)

# Camera clipping and range observation only. The server resolves live rounds.
func trace(a:Vector3,b:Vector3,pad:=0.0,with_units:=true,ignore_serial:=-1)->Array:
	var result:Array=terrain.trace(a,b,pad)
	var end:Vector3=b if result.is_empty() else result[0]
	var wall:Array=forts.trace(a,end,pad)
	if not wall.is_empty():
		result=wall
		end=wall[0]
	if not with_units:return result
	var bounds:=AABB(a,Vector3.ZERO).expand(end).grow(pad+7.0)
	var best:=a.distance_squared_to(end)+0.01
	for group in [units,drivers.values()]:
		for u in group:
			if u.dead or u.serial==ignore_serial or not bounds.has_point(u.pos):continue
			var hit=u.contact(a,end,pad)
			if hit!=null and hit.distance_squared_to(a)<best:
				result=[hit,u]
				best=hit.distance_squared_to(a)
	return result
