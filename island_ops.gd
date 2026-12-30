extends "res://ground_battle.gd"
# Compressed historical scenarios. The fleet travels north on an open sea
# lane to the west, even during long sorties or repeated rearming cycles.
const Terrain=preload("res://island.gd")
const Forts=preload("res://fortifications.gd")
const Models=preload("res://ground_models.gd")
const SECTORS={"iwo":["黑沙滩","元山机场","北部高地"],"okinawa":["西岸村庄","谷地公路","首里山脊"]}
const STAFF={"infantry":"步兵","armor":"坦克","fire":"舰炮"}
# Control is determined by live ground strength, independent of destructible scenery.
const RADIUS:=87.0
const CAPTURE:=82.0
const BREAKTHROUGH:=190.0
const HOLD:=288.0
# Each new thrust enters from outside the objective. The last reserve
# must travel to the line before the sector can be secured.
const THRUSTS:={"iwo":[0,79,156,232],"okinawa":[0,73,161,228]}
const FRONT:=435.0
var push:=0
var committed:=false
var committed_by:=""
var results:Array[String]=[]
var reinforced:=false
var first_help:=-100.0
var last_effect:=-100.0
var pending_orders:={}
var rallied:={}
var assault_clock:=0.0
var under_pressure:=false
var rally_reserve:=true
var last_probe:=0.0
var probe_count:=0
var support_clock:=0.0
var reliefs:=0
var wave_total:=0
var attackers:=0
var defenders:=0
var phase:=0
var zones:Array=[]
var objectives:Array=[]
var transports:Array=[]
var column:Array=[]
var destinations:={}
var support
var fire_cd:=0.0
var barrages:=[]
var tick:=0
var accumulator:=0.0
var capture_time:=0.0
var wave_ready:=false
var expanded:=true
var designations:=0
var ordered:={}
var locked:=Vector3.ZERO
var pending:=false
var sector_time:=0.0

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
	if code=="iwo":
		zones=[point(-64,675),point(39,-45),point(-46,-530)]
	else:
		zones=[point(-90,600),point(120,50),point(-30,-510)]
	_layout()
	# The cruiser remains in its bombardment station, clear of the approach.
	support=g.add_ship("cruiser",true,center+Vector3(1350,0,1130),0.0)
	support.speed_order=0.0
	support.vel=Vector3.ZERO
	for i in 3:
		var x:float=[-143,12,126][i]
		var boat=spawn("landing",true,point(x,1090+26*i),0)
		transports.append(boat)
		for j in (8 if expanded else 6):
			var passenger:Node3D=models.build("rifle",true,j==2)
			boat.model.add_child(passenger)
			passenger.position=Vector3(-0.57 if j%2==0 else 0.57,0.31,-3.69+floori(j/2.0)*1.78)
			boat.cargo.append(passenger)
		var z:float=zones[i].z-center.z
		var sx:float=zones[i].x-center.x
		var guard_count:=8 if expanded else 6
		for j in guard_count:
			var lateral:=sx-39+float(j)*75.0/(guard_count-1)
			spawn("rifle",false,point(lateral,z-8-4*(j%2)),PI,j==1 or (expanded and j==6)).post=i
		spawn("tank",false,point(sx+48,z-63),PI,i!=1).post=i
		# Player-controlled defenders cover both approaches to each sector.
		if g.japanese: spawn("tank",false,point(sx-48,z-63),PI,i==1).post=i
		spawn("aa",false,point(sx-49,z-18),PI)
	# Defenders have forward armour, but their aircraft also face AA on
	# the beach. The landing force brings its own mobile batteries.
	g.new_enemy("fighter",center+Vector3(530,395,-830),PI,-1)
	locked=goal()
	_count_forces()
	_brief()

func _brief():
	var order:="守住" if g.japanese else "攻占"
	g.ops.radio(order+sector()+"  /  "+("三处全失才会战败，注意敌军突破。" if g.japanese else "先掩护登陆，随后击退反攻。"))

# A request alone cannot decide a battle. Check casualties at impact and
# count a rally once the living unit is actually on the line.
func _commit(at:Vector3,method:String):
	if phase>=zones.size() or at.distance_squared_to(zones[phase])>FRONT*FRONT:return
	last_effect=sector_time
	if not committed:
		committed=true
		committed_by=method
		first_help=sector_time
		support_clock=minf(support_clock,3.0)
		g.ops.radio("前线  /  "+method_text(method)+"，预备队开始增援"+sector()+"。")
	elif not reinforced and push>=3 and sector_time-first_help>=12.0:
		reinforced=true
		support_clock=minf(support_clock,3.0)
		g.ops.radio("前线  /  "+method_text(method)+"，接下来稳住"+sector()+"。")

func method_text(method:String)->String:
	return {"pilot":"命中确认","ground":"友机命中","fire":"舰炮命中","tank":"坦克到位","rifle":"步兵到位"}[method]

func _check_orders():
	for group in pending_orders.keys():
		if clock-pending_orders[group]<6.0:continue
		var point_:Vector3=destinations[group]
		if point_.distance_to(zones[phase])>RADIUS:continue
		for u in units:
			if not u.friendly or u.dead or u.kind!=group or u.post!=phase:continue
			if group=="tank" and (u.turret<=0 or u.tracks<=0):continue
			if u.pos.distance_to(zones[phase])>RADIUS or u.pos.distance_to(point_)>74:continue
			# Do not spend a second formation's arrival on the same instant.
			if committed and push>=3 and sector_time-first_help<12:continue
			rallied[group]=point_
			pending_orders.erase(group)
			_commit(u.pos,group)
			break

func designated_hit(contact:Array,kind:String,team:int,cas:bool)->String:
	var before:=friendly_hits
	var note:=super.hit(contact,kind,team,cas)
	if team==1 and friendly_hits>before:
		_commit(contact[0],"ground" if cas else "fire")
	return note

func hit(contact:Array,kind:String,team:int,cas:=false)->String:
	var before:=hits
	var before_units:=pilot_hits
	var note:=super.hit(contact,kind,team,cas)
	# Attacking a beach fort can open the advance. Defenders must hit
	# landing troops instead of bombing their own cover.
	if team==0 and hits>before and (not g.japanese or pilot_hits>before_units):
		_commit(contact[0],"pilot")
	return note

func _place(kind:String,x:float,z:float,yaw:=0.0):
	var p:=point(x,z)
	if p.y<1.1: return null
	return forts.place(kind,p,yaw)

func _layout():
	for i in 3:
		var at:Vector3=zones[i]-center
		var primary:="bunker"
		if i==1: primary="hangar" if code=="iwo" else "fuel"
		var target=forts.place(primary,zones[i],PI)
		objectives.append(target)
		for s:float in [-1,1]:
			for j in 3:
				_place("wall",at.x+s*(18+j*12),at.z+14+s*j,s*0.082)
			var flank:=176 if code=="iwo" and i==1 and s>0 else 112
			_place("bunker",at.x+s*flank,at.z+rng.randf_range(-43,6),PI+s*0.29)
		if code=="iwo" and i==1:
			for z in [-266,-182,54]:
				_place("hangar",34,z,PI/2)
				_place("house",-31,z+18,PI/2)
			for z in [-173,-145,33]: _place("fuel",-18,z)
		else:
			var n:=4 if code=="iwo" else 10
			for j in n:
				var s:=1 if j%2==0 else -1
				var x:=at.x+s*(69+rng.randf_range(-9,9))
				_place("house",x,at.z-j*13-42,rng.randf_range(-0.25,0.25))
			_place("fuel",at.x+100,at.z-67)
	if code=="iwo":
		for q in [Vector2(-343,642),Vector2(-412,557),Vector2(-337,477),Vector2(385,542)]:
			_place("bunker",q.x,q.y,PI)
	# Mixed groves leave firing lanes and the actual airstrip clear.
	for cluster in (7 if code=="iwo" else 19):
		var seed_x:=rng.randf_range(245,725)*(-1 if cluster%2==0 else 1)
		var seed_z:=rng.randf_range(-920,695)
		if code=="iwo" and seed_z>290: continue
		for i in (4 if code=="iwo" else 9):
			_place("tree",seed_x+rng.randf_range(-76,76),seed_z+rng.randf_range(-85,85),rng.randf_range(-PI,PI))

	_dress()

func _dress():
	# Protect the runway and the three centreline approaches. Peripheral
	# revetments, stores and orchard walls are real, destructible cover.
	var random:=RandomNumberGenerator.new()
	random.seed=30466
	for zone in zones:
		var p:Vector3=zone-center
		for side:float in [-1,1]:
			for j in 3:
				_place("sandbags",p.x+side*(64+j*7.7),p.z+23.0+j*2.7,side*0.31)
			for j in 4:
				var x:=p.x+side*(81+13*(j%2))
				var z:=p.z-21-19*floori(j/2.0)
				if code=="iwo" and absf(x-140)<34.0 and absf(z)<350: continue
				_place("stores",x,z,random.randf_range(-0.6,0.6))
			if code=="okinawa":
				for j in 14:
					var z:=p.z-random.randf_range(24,178)
					var x:=p.x+side*random.randf_range(89,146)
					_place("tree",x,z,random.randf_range(0,TAU))
				for j in 7:
					_place("wall",p.x+side*55,p.z-46-j*12,PI*0.5)
				for j in 5:
					var x:=p.x+side*(146+j*18)
					var z:=p.z-65+random.randf_range(-5,5)
					_place("house",x,z,random.randf_range(-0.1,0.1))
					_place("tree",x+7,z+6)
			elif p.z<0.0 and p.z> -300:
				for j in 9:
					_place("stores",6+side*8,-285+j*42,random.randf_range(-0.15,0.15))
				for j in 4:
					_place("sandbags",side*70-80,-110+j*18,PI*0.5)
	# Obstacles are set in staggered rows so squads can use gaps between them.
	for i in range(-18,19):
		var x:=i*18.0+random.randf_range(-5,5)
		if minf(absf(x+143),minf(absf(x-12),absf(x-126)))<15: continue
		_place("obstacle",x,894+random.randf_range(-16,8),random.randf_range(-1,1))
		if i%2==0: _place("obstacle",x+6,874+random.randf_range(-4,8),random.randf_range(-1,1))

func sector()->String:
	return SECTORS[code][mini(phase,2)]

func goal()->Vector3:
	if phase>=3: return g.home.pos
	if g.japanese:
		var threat=null
		var nearest:=INF
		for u in units:
			if u.dead or not u.us or u.kind not in ["rifle","tank"]: continue
			var distance:float=u.pos.distance_to(zones[phase])
			if distance>580: continue
			if u.kind=="tank": distance-=185
			if distance<nearest:
				nearest=distance
				threat=u
		if threat!=null: return threat.aim_point()
		for craft in transports:
			if not craft.dead and craft.pos.z>center.z+976: return craft.aim_point()
	return zones[phase]+Vector3.UP*1.3

func objective()->String:
	if phase>=3:
		if not g.japanese:return "已攻占全部据点"
		return "三处阵地全部失守" if results.count("lost")==3 else "防守结束  ·  守住 %d/3 处"%results.count("held")
	var action:String=("守住" if g.japanese else "攻占")+sector()
	var progress:="登陆中"
	if wave_ready:
		var wave:="第%d/4波"%push
		if g.japanese: progress=wave+"  已失 %d 处"%results.count("lost")
		elif capture_time>=CAPTURE: progress=wave+"  巩固阵地"
		else: progress=wave+"  占领 %d%%"%floori(capture_time/CAPTURE*100)
	return "%d/3  %s  ·  %s"%[phase+1,action,progress]

func rule_text()->String:
	if g.japanese:return "突破累积 %d 秒则失守，三处全失才败。"%BREAKTHROUGH
	return "圈内占优累积 %d 秒，击退反扑后夺下据点。"%CAPTURE

func action_text()->String:
	if phase>=3:return objective()
	if wave_ready and (defenders if g.japanese else attackers)==0 and rally_reserve:
		return "圈内暂无我军，调步兵或坦克增援。"
	if not committed:return "支援前线，命中敌军，或调步兵、坦克进圈。"
	if not reinforced and push>=3:
		if rallied.size()>=2:return "圈内换防至少 45 米，或打击反扑的敌军。"
		return "反击中，再打击敌军，或调另一支部队进圈。"
	if not reinforced:return "第三波起再次支援，掩护地面部队稳住阵地。"
	return "支援已到，保持圈内优势。坦克计 3，步兵计 1。"

func status_line()->String:
	if phase>=3:return objective()
	var strengths:="圈内 我 %d  敌 %d"%([defenders,attackers] if g.japanese else [attackers,defenders])
	if g.japanese and capture_time>0:
		return strengths+"  突破 %d%%"%floori(capture_time/BREAKTHROUGH*100)
	if not committed:return strengths+"  待支援"
	if push>=3 and not reinforced:return strengths+"  需再支援"
	if push>0 and push<4:return strengths+"  下波约%d秒"%ceili(maxf(0,THRUSTS[code][push]-assault_clock))
	return strengths+("  稳固阵线" if _advantage() else "  争夺中")

func command(kind:String,at:Vector3)->bool:
	if phase>=3 or not kind in STAFF: return false
	var y:float=terrain.height_at(at)
	if y<0.24 and kind!="fire":
		g.ops.radio("陆战队  /  请选择陆地集结点")
		return false
	if absf(at.x-center.x)>1310 or absf(at.z-center.z)>1700: return false
	at.y=maxf(0,y)
	if kind=="fire":
		if support.sinking or support.parts.guns<=0 or fire_cd>0:
			g.ops.radio("炮术长  /  主炮未就绪")
			return false
		fire_cd=18
		support.target=at
		var anchor:=at
		if g.japanese:
			for vehicle in column:
				if not vehicle.dead and at.distance_to(vehicle.pos)<7.0:
					anchor+=vehicle.vel*clampf(support.pos.distance_to(at)/248.0,7.8,12.0)
					anchor.y=maxf(0.0,terrain.height_at(anchor))
					break
		for i in 3:
			barrages.append({"time":0.16+i*0.37,"p":anchor+Vector3((i-1)*6.8,0,abs(i-1)*5.7),"i":i})
		g.ops.radio("炮术长  /  收到坐标，三发齐射，注意避开落区")
	else:
		var group:="tank" if kind=="armor" else "rifle"
		# Repeating an unchanged marker neither renews the order nor
		# converts a unit already credited here into fresh support.
		destinations[group]=at
		var repeat:bool=rallied.has(group) and at.distance_to(rallied[group])<45.0
		if repeat:
			pending_orders.erase(group)
		else:
			pending_orders[group]=clock
		if wave_ready and at.distance_to(zones[phase])<=RADIUS:
			_request_relief(group,at)
			repeat=repeat and rallied.has(group)
		if repeat and push>=3 and not reinforced:
			g.ops.radio("前线  /  此处已集结过，请在圈内换防至少 45 米。")
		else:
			g.ops.radio("前线"+STAFF[kind]+"  /  收到，向指定位置机动")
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

func _landings(d:float):
	for u in transports:
		if u.dead: continue
		var ahead:Vector3=u.pos+Vector3.FORWARD*7.0
		if u.pos.z>center.z+951.0 and terrain.height_at(ahead)<0.12:
			u.pos.z-=d*6.92
			u.pose(terrain,d)
		else:
			var ramp:Node3D=u.model.get_node("Ramp")
			ramp.rotation.x=move_toward(ramp.rotation.x,-1.54,d*0.88)
			if ramp.rotation.x> -1.32 or u.cargo.is_empty(): continue
			u.unload+=d
			for troop in u.cargo:
				troop.position.z=maxf(-5.4,troop.position.z-3.6*d)
			if u.unload<0.55: continue
			u.unload=0.0
			for j in 2:
				var passenger:Node3D=u.cargo.pop_front()
				passenger.queue_free()
				var x:float=u.lane+passenger.position.x
				var z:float=u.pos.z-center.z-6.75
				while z>891 and point(x,z).y<0.52: z-=0.5
				spawn("rifle",true,point(x,z),0,passenger.has_node("AAMount"))
			if u.cargo.is_empty():
				spawn("aa",true,point(u.lane-21,886),0)
	if not wave_ready and clock>32.0:
		_wave()

func _wave():
	wave_ready=true
	push=1
	wave_total+=1
	column.clear()
	var at:Vector3=zones[phase]-center
	var advance:=minf(880,at.z+334)
	var armor_count:=3 if expanded else 2
	for i in armor_count:
		var q:=point(at.x+float(i-1)*35.0,advance+15*i)
		column.append(spawn("tank",true,q,0,i==1))
		if phase>0:
			for j in 3: spawn("rifle",true,q+Vector3(6+j*2,0,j*6),0,j==0 and i%2==0)
	if phase>0: spawn("aa",true,point(at.x-89,advance+37),0)
	# Keep the enlarged assault column answerable: one mobile reserve per
	# sector drives in from behind the line, never directly onto the flag.
	if expanded and g.japanese:
		spawn("tank",false,point(at.x-24,at.z-118),PI).post=phase
		for i in 3:
			spawn("rifle",false,point(at.x+18+i*5,at.z-93),PI).post=phase
		g.ops.radio("守备队  /  坦克和步兵正从后方增援"+sector())
	for u in units:
		if u.post<0 and u.kind in ["tank","rifle"]:u.post=phase
	if not pending: locked=goal()
	if committed:
		g.ops.radio(("前哨  /  敌军正向"+sector()+"推进" if g.japanese else "先遣队  /  目标"+sector()+"，掩护步兵和坦克占领据点"))
	else:
		_brief()

func _count_forces():
	attackers=0
	defenders=0
	for u in units:
		if u.dead or u.kind not in ["tank","rifle"]: continue
		var offset:Vector3=u.pos-zones[phase]
		if offset.x*offset.x+offset.z*offset.z>RADIUS*RADIUS: continue
		# A disabled main gun no longer wins a flag by parking on it.
		if u.kind=="tank" and u.turret<=0:continue
		var strength:=3 if u.kind=="tank" and u.tracks>0 else 1
		if u.us: attackers+=strength
		else: defenders+=strength

func _reserves(us:bool,armor:int,infantry:int,flank:int):
	var at:Vector3=zones[phase]-center
	var forward:=1 if us else -1
	var reserve:bool=us!=g.japanese
	var depth:=128 if reserve else 216+14*(push%3)
	var z:=minf(854.0,at.z+forward*depth)
	for i in armor+infantry:
		var tank:=i<armor
		var x:=at.x+flank*(62.0+phase*13)+((i%4)-1.5)*16.0
		var entry:=point(x,z+forward*(i/4)*14)
		# Do not put replacements inside an earlier crater or intact wall.
		for k in 14:
			if entry.y>0.5 and forts.trace(entry+Vector3.UP*0.6,entry+Vector3.UP*2.6,1.4 if tank else 0.4).is_empty(): break
			entry=point(x+flank*(k+1)*7.0,z)
		if entry.y<=0.5: continue
		var u=spawn("tank" if tank else "rifle",us,entry,0 if us else PI,i==armor+1 or (i==0 and push==3))
		u.post=phase
		if us and tank:column.append(u)

func _counterattack():
	push+=1
	wave_total+=1
	var flank:=1 if (phase+push+int(code=="iwo"))%2==0 else -1
	var armor:=2 if expanded and push==4 else 1
	var infantry:=6 if expanded else 4
	_reserves(g.japanese,armor,infantry,flank)
	var bearing:="东" if flank>0 else "西"
	bearing+="南" if g.japanese else "北"
	g.ops.radio("%s  /  第 %d 波，敌军从%s推进，坦克 %d 辆。"%[sector(),push,bearing,armor])
	if push==3 and not reinforced:
		# An order given on the previous attack cannot silently qualify
		# for both halves. Its destination still stands.
		pending_orders.clear()
		g.f.notify(sector()+"  /  敌军反扑，需再次支援",5.0)
	if not pending: locked=goal()

# If a depleted sector has no combat-capable unit to move and no enemy
# left to hit, the player can still call the last reserve from outside.
func _request_relief(group:String,at:Vector3):
	if not rally_reserve or (reinforced and _advantage()):return
	for u in units:
		if not u.friendly or u.dead or u.post!=phase or u.kind!=group:continue
		if group=="rifle" or (u.tracks>0 and u.turret>0):return
	var n:=units.size()
	_reserves(not g.japanese,1,4,1 if at.x>zones[phase].x else -1)
	if units.size()>n:
		rally_reserve=false
		rallied.erase(group)
		pending_orders[group]=clock

func _support(d:float):
	support_clock-=d
	if support_clock>0:return
	var strength:=0
	var armor:=0
	for u in units:
		if not u.friendly or u.dead or u.kind not in ["rifle","tank"]: continue
		if u.pos.distance_to(zones[phase])>205.0 or u.post>phase:continue
		if u.kind=="tank":
			if u.tracks>0 and u.turret>0: armor+=1
		else:strength+=1
	var pressured:=attackers>defenders if g.japanese else attackers<defenders
	if armor>=2 and strength>=6 and not pressured:
		support_clock=6.0
		return
	# A screening force buys time. The offensive reserve depends on
	# actual help at the front, including after the counterattack.
	var allowance:=5 if reinforced else (3 if committed else 1)
	if reliefs>=allowance:
		support_clock=8.0
		if rally_reserve:return
		if not g.japanese and attackers==0 and strength+armor==0:
			for u in units:
				if u.us and not u.dead and u.post==phase and (u.kind=="rifle" or (u.kind=="tank" and u.turret>0 and u.tracks>0)):return
			g.f.fail("登陆部队耗尽")
		return
	reliefs+=1
	support_clock=44.0 if pressured else 58.0
	_reserves(not g.japanese,2 if armor==0 and committed else 1,6 if committed and (strength<6 or pressured) else 3,1 if reliefs%2==0 else -1)
	g.ops.radio("预备队  /  坦克与步兵正赶往"+sector()+"。")

func _advantage()->bool:
	return defenders>attackers if g.japanese else attackers>defenders

func _progress(d:float):
	if phase>=3 or not wave_ready or g.f.mission_failed:return
	sector_time+=d
	_count_forces()
	_check_orders()
	# Advance the assault schedule faster only while battlefield conditions
	# justify it. Breakthrough and occupation use real elapsed time.
	var winning:=_advantage()
	var pace:=1.0
	if committed and winning:
		pace=1.24 if sector_time-last_effect<=46.0 else 1.09
	assault_clock+=d*pace
	if push>0 and push<4 and assault_clock>=THRUSTS[code][push]:
		_counterattack()
	_support(d)
	var limit:=BREAKTHROUGH if g.japanese else CAPTURE
	var change:=-0.65
	if attackers>defenders: change=1.0
	elif attackers==defenders and attackers>0: change=0.0
	if not g.japanese and not committed:change=0
	capture_time=clampf(capture_time+d*change,0.0,limit)
	if g.japanese and capture_time>=limit:
		_finish_sector("lost")
		return
	if g.japanese and not under_pressure and capture_time>=limit*0.60:
		under_pressure=true
		g.ops.radio("警报  /  "+sector()+"即将被突破，优先打击圈内敌军！")
	elif capture_time<limit*0.35:under_pressure=false
	if push==4 and not reinforced and assault_clock>=HOLD:
		# A quiet front gets a limited flank probe, so a pilot who missed
		# the fourth wave can still intervene without relying on the map.
		var opposing:=attackers if g.japanese else defenders
		if opposing<6 and probe_count<2 and sector_time-last_probe>90.0:
			last_probe=sector_time
			probe_count+=1
			_reserves(g.japanese,1,4,1 if probe_count==1 else -1)
			g.ops.radio("观察哨  /  敌军正从侧翼接近"+sector()+"，请求支援。")
	if not reinforced or push<4 or assault_clock<HOLD or not winning:return
	if not g.japanese and capture_time<limit:return
	_finish_sector("held" if g.japanese else "taken")

func _finish_sector(result:String):
	var previous:=sector()
	results.append(result)
	phase+=1
	capture_time=0
	sector_time=0
	assault_clock=0
	support_clock=0
	reliefs=0
	committed=false
	committed_by=""
	reinforced=false
	under_pressure=false
	last_probe=0
	probe_count=0
	rally_reserve=true
	first_help=-100
	last_effect=-100
	pending_orders.clear()
	rallied.clear()
	destinations.clear()
	pending=false
	var report:String={"lost":"失守","held":"守住","taken":"攻占"}[result]
	if phase>=zones.size():
		locked=g.home.pos
		if results.count("lost")==zones.size():
			g.f.fail("三处阵地全部失守")
			return
		g.ops.complete()
		g.ops.radio("前线  /  "+previous+report+"，"+objective()+"。")
		return
	var fallen:=result=="lost"
	var msg:=previous+report+("，退守" if fallen else "，转向")+sector()
	g.f.notify(msg,6.0)
	# Keep wrecks and terrain damage. Rear garrisons remain in place until
	# their own fight, and pending salvos still land where ordered.
	var retained:=[]
	for u in units:
		if not u.dead or u.burn_time>0.0 or u.kind=="landing":
			retained.append(u)
		else:
			u.release()
			u.model.queue_free()
	units=retained
	g.raids.land_reserve+=6 if expanded else 4
	_count_forces()
	_wave()
	g.ops.radio(("警报" if fallen else "前线")+"  /  "+msg+"。")

func _drive(u,d:float):
	var defend:bool=not u.us
	var group:String=u.kind
	var custom:bool=u.friendly and destinations.has(group)
	# Orders move the front line, leaving the next sector's garrison in place.
	if defend and u.post>phase:
		u.vel=Vector3.ZERO
		return
	var dest:Vector3=destinations[group] if custom else zones[phase]
	if not custom and defend:
		if u.pos.distance_to(dest)>275:
			u.vel=Vector3.ZERO
			return
		dest+=Vector3(0,0,-38)
	# Friendly armour holds firing lanes on each flank. Infantry take the
	# centre. An explicit rally point always takes precedence.
	if u.friendly and not custom:
		if not committed and not defend:
			dest.z+=146.0
		elif group=="tank":
			dest.z+=26.0 if not defend else 15.0
		elif defend:
			dest.z+=32.0
	var spread:float=(float(u.serial%9)-4)*4.2
	if group=="tank":
		spread=(float(u.serial%3)-1)*24.0
		if u.friendly and not custom:
			spread=clampf(u.lane-(dest.x-center.x),-46.0,46.0)
	# A sector rally must not bunch the defensive line into a single
	# bomb-sized group on the bunker itself.
	if custom and defend and dest.distance_to(zones[phase])<15.0:
		spread=clampf(u.lane-(dest.x-center.x),-54.0,54.0)
		dest.z-=16.0+float(u.serial%3)*12.0
	dest.x+=spread
	dest.z+=float(u.serial%5)*3.8
	if u.pos.distance_to(dest)<12.0 or u.tracks<=0:
		u.vel=Vector3.ZERO
	else:
		_move_unit(u,d,dest,5.5 if group=="tank" else 2.55)

func step(d:float):
	clock+=d
	forts.step(d)
	while not forts.secondary.is_empty():
		hit([forts.secondary.pop_back()],"fuel",1)
	_salvos(d)
	if phase>=3 or g.mode=="crash": return
	accumulator+=d
	if accumulator<0.095: return
	var delta:=accumulator
	accumulator=0.0
	tick+=1
	_landings(delta)
	for u in units:
		if u.dead:
			_remains(u,delta)
			continue
		if u.kind=="landing": continue
		# Retain visible garrisons in won sectors without running pathfinding
		# for every previous squad for the rest of the sortie.
		if u.kind!="aa" and (u.post>phase or u.post<phase-1 or (phase>0 and u.post<phase and u.pos.distance_squared_to(zones[phase])>420.0*420.0)):
			u.vel=Vector3.ZERO
			u.target=null
			continue
		u.reload-=delta
		u.suppressed-=delta
		if u.kind=="aa":
			_anti_air(u,delta)
		else:
			if (tick+u.serial)%9==0: _scan(u)
			_drive(u,delta)
			if u.mg_mount!=null: u.pose(terrain,0.0)
			var watching:bool=u.mg_mount!=null and _close_air(u,delta)
			if not watching or u.kind=="tank": _fire(u,delta)
		u.pose(terrain,delta)
	_progress(delta)
	if not pending: locked=goal()
