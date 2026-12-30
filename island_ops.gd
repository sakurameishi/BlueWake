extends "res://ground_battle.gd"
# A landing is already in progress. Nine simultaneous fights share the
# same terrain, ballistics and capture rules, including unattended sectors.
const Terrain=preload("res://island.gd")
const Forts=preload("res://fortifications.gd")
const Models=preload("res://ground_models.gd")
const Layout=preload("res://island_layout.gd")
const SECTORS={
	"iwo":["折钵山东麓","黑沙滩","东岸崖地","西岸台地","元山机场","采石场","西北岬","北部高地","东北山口"],
	"okinawa":["西岸村庄","登陆滩头","东岸补给站","谷地公路","读谷机场","石墙村","西侧高地","首里山脊","东部山道"]}
const POSTS:=[Vector2(-920,1850),Vector2(165,2150),Vector2(1360,1840),
	Vector2(-1410,240),Vector2(462,0),Vector2(1680,-125),
	Vector2(-1440,-2210),Vector2(120,-2880),Vector2(1270,-1960)]
const STAFF={"infantry":"步兵","armor":"坦克","fire":"舰炮"}
const RADIUS:=118.0
const LIMIT:=1920.0
const SECURE:=90.0
const CAPTURE:=149.0
const FRONT:=435.0
var phase:=1
var zones:Array[Vector3]=[]
var owners:Array[bool]=[]
var control:Array[float]=[]
var strength_us:Array[int]=[]
var strength_jp:Array[int]=[]
var results:Array[String]=[]
var flips:=0
var hold_time:=0.0
var objectives:Array=[]
var transports:Array=[]
var column:Array=[]
var destinations:={}
var support
var fire_cd:=0.0
var barrages:=[]
var tick:=0
var accumulator:=0.0
var wave_ready:=false
var expanded:=true
var designations:=0
var ordered:={}
var locked:=Vector3.ZERO
var pending:=false
var orders:Array[Dictionary]=[]
var support_until:Array[float]=[]
var rally_until:Array[float]=[]
var wave_time:Array[float]=[]
var post_flips:Array[int]=[]
var last_change:Array[float]=[]
var wave_total:=0
var _next_call:=33.0
var _next_check:=0.6
var _batteries:=[]
var _disabled:={}
var _next_cleanup:=0.0
var _last_tick:={}
var _landings_z:=[]
var _wave_id:=0
var _second_echelon:=false

func deploy(game,scenario:String):
	g=game
	code=scenario
	expanded=not g.low_spec
	mg_rng.seed=88419 if code=="iwo" else 88420
	rng.seed=19450219 if code=="iwo" else 19450401
	terrain=Terrain.new()
	add_child(terrain)
	terrain.build(code,center)
	models=Models.new()
	forts=Forts.new()
	add_child(forts)
	forts.setup(g,terrain)
	for i in POSTS.size():
		var coord:Vector2=POSTS[i]
		zones.append(point(coord.x,coord.y))
		owners.append(false)
		control.append(0.0)
		results.append("held" if g.japanese else "")
		strength_us.append(0)
		strength_jp.append(0)
		orders.append({})
		support_until.append(-1.0)
		rally_until.append(-1.0)
		wave_time.append(6.0+i*0.85)
		post_flips.append(0)
		last_change.append(-500.0)
	Layout.new().build(self)
	support=g.add_ship("cruiser",true,center+Vector3(3720,0,2980),0.0)
	support.speed_order=0
	support.vel=Vector3.ZERO
	for i in zones.size():
		for us in [true,false]:
			var count:=14 if expanded else 8
			for j in count:
				_deploy_unit(i,us,"rifle",j,64.0+16*floori(j/4.0),j%6==1)
			var tanks:=2 if expanded and (i<3 or (i<6)==us) else 1
			for j in tanks:
				_deploy_unit(i,us,"tank",j,101.0+9*j,(i+j+int(us))%3==0)
			if expanded or i<6:
				_add_battery(i,us,int(us))
			if expanded and i in [1,4]:
				_add_battery(i,us,int(not us))
	for i in 3:
		var x:float=[-910,165,1360][i]
		var shore:=3650.0
		while shore>2100 and point(x,shore).y<0.6:shore-=2
		_landings_z.append(shore)
		var boat=spawn("landing",true,point(x,shore+185+17*i),0)
		boat.post=i
		transports.append(boat)
		for j in (8 if expanded else 6):
			var passenger:Node3D=models.build("rifle",true,j==2)
			boat.model.add_child(passenger)
			passenger.position=Vector3(-0.57 if j%2==0 else 0.57,0.31,-3.69+floori(j/2.0)*1.78)
			boat.cargo.append(passenger)
	g.new_enemy("fighter",center+Vector3(530,395,-830),PI,-1)
	_index_units()
	_count_forces()
	locked=goal()
	g.ops.radio("前线  /  "+rule_text())

# Disperse batteries behind both flanks. A replacement has to be hauled
# in after a loss and occupies an alternate firing position, not the crater.
func _add_battery(i:int,us:bool,side:int):
	var battery:={"i":i,"us":us,"side":side,"mount":null,"due":0.0,"slot":0}
	_batteries.append(battery)
	_emplace(battery)

func _emplace(battery:Dictionary):
	var axis:=1 if battery.us else -1
	var sign_x:=1 if battery.side==1 else -1
	var origin:Vector3=zones[battery.i]
	for k in 24:
		var t:float=(battery.slot+k)%8
		var x:float=origin.x+sign_x*(520.0-39*t)
		var z:float=origin.z+axis*(337.0+22*t-150*floori(k/8.0))
		var p:=Vector3(x,0,z)
		if absf(p.x-center.x-320)<85 and absf(p.z-center.z)<720:continue
		p.y=terrain.height_at(p)
		if p.y<1 or not forts.trace(p+Vector3.UP*0.5,p+Vector3.UP*3,1.8).is_empty():continue
		var u=spawn("aa",battery.us,p,0 if battery.us else PI)
		u.post=battery.i
		battery.mount=u
		battery.slot=(battery.slot+3)%8
		break
	battery.due=clock+12

func _deploy_unit(i:int,us:bool,kind:String,j:int,depth:float,mg:=false):
	var axis:=1 if us else -1
	var side:float=1 if j%2 else -1
	var tank:=kind=="tank"
	var dx:float=side*([37.0,82.0,48.0,94.0][(j/2)%4] if kind=="rifle" else 42)
	var pos:=Vector3.ZERO
	for k in 16:
		var offset:=Vector3(dx+side*float(k%4)*3,0,axis*(depth+(k/4)*6))
		if i==4:offset.x=clampf(offset.x,-80,104)
		pos=zones[i]+offset
		pos.y=terrain.height_at(pos)
		if pos.y<0.65:continue
		if forts.trace(pos+Vector3.UP*0.5,pos+Vector3.UP*2.6,1.4 if tank else 0.35).is_empty():break
	if pos.y<0.65:return null
	var u=spawn(kind,us,pos,0 if us else PI,mg)
	u.post=i
	return u

func _wave():
	if wave_ready:return
	wave_ready=true
	for i in (3 if expanded else 2):
		var u=_deploy_unit(1,true,"tank",i,200+i*18,i==1)
		if u!=null:column.append(u)

func _landings(d:float):
	if not wave_ready and clock>=32:_wave()
	for u in transports:
		if u.dead or u.cargo.is_empty():continue
		var z:float=_landings_z[u.post]
		if u.pos.z>center.z+z+5:
			u.pos.z-=d*6.92
			u.pose(terrain,d)
			continue
		var ramp:Node3D=u.model.get_node("Ramp")
		ramp.rotation.x=move_toward(ramp.rotation.x,-1.54,d*0.88)
		if ramp.rotation.x> -1.32:continue
		u.unload+=d
		for passenger in u.cargo:
			passenger.position.z=maxf(-5.4,passenger.position.z-3.6*d)
		if u.unload<0.55:continue
		u.unload=0.0
		for j in 2:
			var passenger:Node3D=u.cargo.pop_front()
			passenger.queue_free()
			var x:float=u.lane+passenger.position.x
			spawn("rifle",true,point(x,z-5.0),0,passenger.has_node("AAMount")).post=u.post

func sector()->String:
	return SECTORS[code][mini(phase,zones.size()-1)]

func goal()->Vector3:
	if phase>=zones.size():return g.home.pos
	var at:=zones[phase]
	var best:=INF
	var choice:=at+Vector3.UP*1.3
	for u in _near(at,FRONT):
		if u.friendly or u.dead:continue
		var cost:float=u.pos.distance_to(at)
		if cost>FRONT:continue
		if u.kind=="tank" and u.turret>0:cost-=193
		elif u.kind=="aa" and u.turret>0:cost-=110
		if cost<best:
			best=cost
			choice=u.aim_point()
	return choice

func objective()->String:
	var taken:=owners.count(true)
	if phase>=zones.size():
		if hold_time>=SECURE:return "全岛已被美军占领"
		return "美军未能稳住全岛" if taken==zones.size() else "日军守住 %d 处"%(zones.size()-taken)
	if taken==zones.size():
		return ("夺回任一区" if g.japanese else "稳住全岛")+"  ·  剩 %d 秒"%ceili(SECURE-hold_time)
	var action:="增援" if owners[phase]!=g.japanese else "夺取"
	var t:=ceili(maxf(0,LIMIT-clock))
	return "%s%s  ·  %d/%d  %02d:%02d"%[action,sector(),zones.size()-taken if g.japanese else taken,zones.size(),t/60,t%60]

func rule_text()->String:
	return "守到 32 分钟，阻止美军占稳全岛 90 秒。" if g.japanese else "32 分钟内占领全部九区，连续守住 90 秒。"

func action_text()->String:
	if phase>=zones.size():return objective()
	if support_until[phase]>clock:return "敌援受阻，掩护步坦巩固阵地。"
	if (strength_jp if g.japanese else strength_us)[phase]==0:return "圈内缺兵，派步兵和坦克夺回据点。"
	if owners[phase]!=g.japanese:return "反扑来袭，优先打击敌装甲和援军。"
	return "支援前线，炸开掩体，压制敌军反击。"

func status_line()->String:
	if phase>=zones.size():return objective()
	var us:=strength_us[phase]
	var jp:=strength_jp[phase]
	return "我 %d  敌 %d  ·  %d%%"%[jp if g.japanese else us,us if g.japanese else jp,roundi(100*(1.0-control[phase] if g.japanese else control[phase]))]

func _nearest(at:Vector3)->int:
	var index:=0
	var distance:=INF
	for i in zones.size():
		var offset:=zones[i].distance_squared_to(at)
		if offset<distance:
			index=i
			distance=offset
	return index

func _support_hit(at:Vector3):
	if phase>=zones.size():return
	var i:=_nearest(at)
	if zones[i].distance_squared_to(at)>FRONT*FRONT:return
	if support_until[i]<=clock:g.ops.radio(SECTORS[code][i]+"  /  命中确认，预备队向前推进。")
	# More reserves arrive in the latter half of the battle. Once the pilot
	# opens a position, these troops can sustain the garrison for longer.
	# Reinforcements still have to march into and fight for the objective.
	support_until[i]=clock+195.0+545.0*smoothstep(900.0,1125.0,clock)
	wave_time[i]=minf(wave_time[i],clock+2)

func designated_hit(contact:Array,kind:String,team:int,cas:bool)->String:
	var before:=friendly_hits
	var note:=hit(contact,kind,team,cas)
	if team==1 and friendly_hits>before:_support_hit(contact[0])
	return note

func hit(contact:Array,kind:String,team:int,cas:=false)->String:
	var before:=hits
	var before_units:=pilot_hits
	var note:=super.hit(contact,kind,team,cas)
	if g.field!=null:
		var downtime:float=g.field.repairs
		g.field.impact(contact[0],kind)
		if team==0 and g.field.us==g.japanese and g.field.repairs>downtime:
			if hits==before:hits+=1
			_support_hit(zones[g.field.INDEX])
			return "敌军机场  ·  "+g.field.damage+"受损"
	if team==0 and hits>before:
		var i:=_nearest(contact[0])
		if pilot_hits>before_units or owners[i]==g.japanese:_support_hit(contact[0])
	return note

func command(kind:String,at:Vector3)->bool:
	if phase>=zones.size() or not kind in STAFF:return false
	var y:float=terrain.height_at(at)
	if y<0.24 and kind!="fire":
		g.ops.radio("陆战队  /  请选择陆地集结点")
		return false
	if _outside(at,at):return false
	at.y=maxf(0,y)
	var i:=_nearest(at)
	if kind=="fire":
		if support.sinking or support.parts.guns<=0 or fire_cd>0:
			g.ops.radio("炮术长  /  主炮未就绪")
			return false
		fire_cd=18
		support.target=at
		var anchor:=at
		for vehicle in _near(at,10.0):
			if vehicle.friendly or vehicle.kind!="tank" or vehicle.dead or at.distance_to(vehicle.pos)>7:continue
			anchor+=vehicle.vel*clampf(support.pos.distance_to(at)/248.0,7.8,12.0)
			anchor.y=maxf(0.0,terrain.height_at(anchor))
			break
		for j in 3:
			barrages.append({"time":0.16+j*0.37,"p":anchor+Vector3((j-1)*6.8,0,abs(j-1)*5.7),"i":j})
		g.ops.radio("炮术长  /  收到坐标，三发齐射，注意避开落区")
	else:
		var group:="tank" if kind=="armor" else "rifle"
		destinations[group]=at
		orders[i][group]={"at":at,"expires":clock+158,"issued":clock,"arrived":false}
		g.ops.radio(SECTORS[code][i]+"  /  "+STAFF[kind]+"向标定点推进。")
	ordered[kind]=true
	designations+=1
	g.ambience.command_pending=true
	return true

func _salvos(d:float):
	fire_cd=maxf(0,fire_cd-d)
	for order in barrages.duplicate():
		order.time-=d
		if order.time>0: continue
		barrages.erase(order)
		if support.sinking or support.parts.guns<=0: continue
		var goal_pos:Vector3=order.p
		var ports:Array=support.model.salvo_origins(support.local(goal_pos))
		if ports.is_empty(): continue
		var a:Vector3=support.model.transform*ports[order.i%ports.size()]
		# Lofted naval fire has travel time and can be stopped by a nearer ridge.
		var t:=clampf(a.distance_to(goal_pos)/248.0,7.8,12.0)
		var v:Vector3=(goal_pos-a)/t+Vector3.UP*(4.905*(t+1.0/60.0))
		var salvo=g.war.spawn("shell",a,v,1,t+3.0)
		salvo.designated=true
		g.fx.broadside(a,v.normalized(),"cruiser")
		g.sound.at("medium",a)

func _count_forces():
	strength_us.fill(0)
	strength_jp.fill(0)
	for u in units:
		if u.dead or u.kind not in ["tank","rifle"] or (u.kind=="tank" and u.turret<=0):continue
		var i:int=u.post
		if i<0 or u.pos.distance_squared_to(zones[i])>RADIUS*RADIUS:i=_nearest(u.pos)
		if u.pos.distance_squared_to(zones[i])>RADIUS*RADIUS:continue
		var n:=3 if u.kind=="tank" and u.tracks>0 else 1
		if u.us:strength_us[i]+=n
		else:strength_jp[i]+=n
		if u.friendly and orders[i].has(u.kind):
			var order:Dictionary=orders[i][u.kind]
			if not order.arrived and clock-order.issued>=6 and u.pos.distance_squared_to(order.at)<75*75:
				order.arrived=true
				rally_until[i]=clock+154
				wave_time[i]=minf(wave_time[i],clock+2)

func _finish(us_won:bool):
	phase=zones.size()
	locked=g.home.pos
	pending=false
	if us_won!=g.japanese:g.ops.complete()
	else:g.f.fail("全岛失守" if us_won else "时间耗尽，未能控制全岛")

func _progress(d:float):
	if phase>=zones.size() or g.f.mission_failed:return
	if not _second_echelon and clock>=900.0:
		_second_echelon=true
		g.ops.radio("后备部队抵达  /  打击敌军，掩护增援接防。")
	_count_forces()
	var occupied:=not owners.has(false)
	for i in zones.size():
		var margin:=strength_us[i]-strength_jp[i]
		if margin==0:continue
		var us:=margin>0
		var pace:=clampf(0.53+0.065*absf(margin),0.56,1.29)
		if us!=g.japanese:
			if support_until[i]>clock:pace+=0.85
			if rally_until[i]>clock:pace+=0.40
		control[i]=clampf(control[i]+signi(margin)*pace*d/CAPTURE,0.0,1.0)
		if owners[i]==us or control[i]!=(1.0 if us else 0.0):continue
		owners[i]=us
		results[i]=("lost" if us else "held") if g.japanese else ("taken" if us else "")
		last_change[i]=clock
		post_flips[i]+=1
		flips+=1
		g.ops.radio("前线  /  "+SECTORS[code][i]+("已夺下，小心反扑。" if us!=g.japanese else "失守，请求空中支援！"))
	if owners.has(false) or not occupied:hold_time=0
	else:hold_time+=d
	if hold_time>=SECURE:_finish(true)
	elif clock>=LIMIT:_finish(false)

func _drive(u,d:float):
	var i:int=u.post
	if i<0:return
	var axis:=1 if u.us else -1
	var goal_pos:=zones[i]
	var tank:bool=u.kind=="tank"
	if u.friendly and orders[i].has(u.kind):goal_pos=orders[i][u.kind].at
	goal_pos.x+=clampf(u.lane-zones[i].x+center.x,-72,72)
	goal_pos.z+=axis*((43 if tank else 9)+float(u.serial%5)*5.4)
	# Keep the aircraft corridor free even when a custom rally point
	# is placed directly on the runway.
	if absf(goal_pos.z-center.z)<690 and absf(goal_pos.x-center.x-320)<60:
		goal_pos.x=center.x+320+(60 if u.pos.x>=center.x+320 else -60)
	if u.pos.distance_squared_to(goal_pos)<100 or u.tracks<=0:
		u.vel=Vector3.ZERO
	else:
		_move_unit(u,d,goal_pos,5.5 if tank else 2.55)

func _reserves(i:int):
	var men:=[0,0]
	var tanks:=[0,0]
	for u in units:
		if u.dead or u.post!=i:continue
		if clock<240 and u.pos.distance_squared_to(zones[i])>350*350:continue
		if u.kind=="rifle":men[int(u.us)]+=1
		if u.kind=="tank" and clock-float(_disabled.get(u.serial,clock))<15:tanks[int(u.us)]+=1
	_wave_id+=1
	wave_time[i]=clock+10.0+(i+_wave_id)%5
	var hit_line:bool=support_until[i]>clock
	var ordered_here:bool=rally_until[i]>clock
	var attack:bool=int((clock+i*53)/211.0)%2==0
	if clock-last_change[i]<97:attack=not owners[i]
	for team in 2:
		var us:=team==1
		var pressure:=int(us==attack)*2-1
		if hit_line:
			var strength:=3 if clock>=1125.0 else 2
			pressure+=strength if us!=g.japanese else -strength
		elif ordered_here:pressure+=1 if us!=g.japanese else -1
		# Overextension makes an unsupported all-island sweep fragile.
		if owners.count(true)>=6 and not hit_line:pressure+=-1 if us else 1
		pressure=clampi(pressure,-2,2)
		var n:=(15 if expanded else 9)+pressure*(3 if expanded else 2)
		var armor:=(2 if expanded and (pressure>0 or (pressure==0 and us)) else 1)
		if pressure<=-2 and _wave_id%3!=0:armor=0
		var depth:=176.0-pressure*19.0
		var arriving:=0
		if tanks[team]<armor:
			_deploy_unit(i,us,"tank",_wave_id,depth+6,(_wave_id+i)%3==1)
			arriving+=1
		for j in mini(n-men[team],6 if expanded else 4):
			_deploy_unit(i,us,"rifle",j+_wave_id,depth+8*(j/2),j==1)
			arriving+=1
		if arriving>0:wave_total+=1

func _dispatch():
	var request:=-INF
	var priority:=phase
	for i in zones.size():
		var hostile:bool=owners[i]==g.japanese
		var friends:=strength_jp[i] if g.japanese else strength_us[i]
		var enemies:=strength_us[i] if g.japanese else strength_jp[i]
		var score:=clampf(enemies-friends,-14,14)
		if hostile:score+=24
		if enemies==0:score-=6.0
		if rally_until[i]>clock:score-=10
		if support_until[i]>clock:score-=40 if clock>=900.0 else 21
		if i==4:score+=2
		if i==phase:score+=2
		if score>request:
			request=score
			priority=i
	if priority!=phase:
		phase=priority
		g.ops.radio(sector()+"  /  "+action_text())
	_next_call=clock+33.0

func _cleanup():
	for b in _batteries:
		if b.mount!=null:
			if b.mount.dead or b.mount.turret<=0:
				b.mount=null
				b.due=clock+110.0
		elif clock>=b.due:_emplace(b)
	var kept:=[]
	for u in units:
		if u.kind in ["tank","aa"] and not u.dead and (u.turret<=0 or u.tracks<=0):
			# A tracked casualty with an intact gun remains a firing position
			# until its crew withdraws. It no longer grants full capture weight.
			if not _disabled.has(u.serial):_disabled[u.serial]=clock
			elif clock-_disabled[u.serial]>=24.0:u.dead=true
		if not u.dead or u.burn_time>0 or u.kind=="landing":
			kept.append(u)
			continue
		u.release()
		u.model.queue_free()
		_last_tick.erase(u.serial)
		_disabled.erase(u.serial)
	units=kept
	for i in orders.size():
		for group in orders[i].keys():
			var order:Dictionary=orders[i][group]
			if order.expires>clock:continue
			if destinations.get(group)==order.at:destinations.erase(group)
			orders[i].erase(group)
	_next_cleanup=clock+6.0

func step(d:float):
	forts.step(d)
	while not forts.secondary.is_empty():
		hit([forts.secondary.pop_back()],"fuel",1)
	_salvos(d)
	if phase>=zones.size() or g.mode=="crash":return
	clock+=d
	accumulator+=d
	if accumulator<0.095:return
	var delta:=accumulator
	accumulator=0.0
	tick+=1
	if clock>=_next_cleanup:_cleanup()
	_index_units()
	_landings(delta)
	for i in zones.size():
		if clock>=wave_time[i]:_reserves(i)
	for u in units:
		if u.dead:
			_remains(u,delta)
			continue
		if u.kind=="landing":continue
		var near:bool=u.kind=="aa" or g.f.p.distance_squared_to(u.pos)<1100*1100
		var slot:int=tick+u.serial
		if not near and slot%3!=0:continue
		var dt:=minf(0.30,clock-float(_last_tick.get(u.serial,clock-delta)))
		_last_tick[u.serial]=clock
		u.reload-=dt
		u.suppressed-=dt
		if u.kind=="aa":
			_anti_air(u,dt)
		else:
			if slot%9==0:_scan(u)
			_drive(u,dt)
			if u.mg_mount!=null:u.pose(terrain,0.0)
			var watching:bool=u.mg_mount!=null and _close_air(u,dt)
			if not watching or u.kind=="tank":_fire(u,dt)
		u.pose(terrain,dt)
	if clock>=_next_check or clock>=LIMIT:
		_progress(clock-(_next_check-0.6))
		_next_check=clock+0.6
		if phase>=zones.size():return
		if clock>=_next_call:_dispatch()
		if not pending:locked=goal()
