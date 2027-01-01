extends "res://ground_battle.gd"
# Troops land on the beaches and advance along connected approach roads.
const Terrain=preload("res://island.gd")
const Forts=preload("res://fortifications.gd")
const Models=preload("res://ground_models.gd")
const Layout=preload("res://island_layout.gd")
const Theatre=preload("res://theatre.gd")
const Front=preload("res://island_front.gd")
const East=preload("res://east_layout.gd")
const EastFront=preload("res://east_front.gd")
const SECTORS={
	"iwo":["折钵山口","东南滩头","一号机场","采石场","二号机场","382高地","西山脊","三号机场","北端岬角"],
	"okinawa":["读谷村","西岸滩头","读谷机场","比谢川渡口","嘉手纳机场","内陆高地","嘉数岭","浦添高地","首里"]}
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
var _group_cursor:=0
var wave_ready:=false
var expanded:=true
var designations:=0
var ordered:={}
var locked:=Vector3.ZERO
var pending:=false
var orders:Array[Dictionary]=[]
var support_until:Array[float]=[]
var rally_until:Array[float]=[]
var post_flips:Array[int]=[]
var last_change:Array[float]=[]
var wave_total:=0
var _next_call:=33.0
var _next_check:=0.6
var _batteries:=[]
var _disabled:={}
var _next_cleanup:=0.0
var _next_teams:=0.0
var _sectors:=[[],[],[],[],[],[]]
var _sector_cursor:=6
var _last_tick:={}
var front
var reports:=preload("res://ground_reports.gd").new()
var _second_echelon:=false
var _neutral:={}

func sector_names()->Array:
	return East.names(code) if east else SECTORS[code]

func key_posts()->Array:
	if not east:return range(zones.size())
	return [2,3,4,5,6,7] if code=="berlin" else [2,3,4,5,6]

func radius()->float:
	if not east:return RADIUS
	return 58.0 if code=="berlin" else 90.0

# Keep the original assembly area when subsequent lives spawn forward.
var rear_depot:=Vector3.INF

func neutral(i:int)->bool:
	return _neutral.has(i)

func controlled(us:bool)->int:
	var total:=0
	for i in key_posts():
		if not neutral(i) and owners[i]==us:total+=1
	return total

func order_name(i:int)->String:
	if not east or i<0 or i>=orders.size():return ""
	return front.order_name(i)

func deploy(game,scenario:String):
	g=game
	code=scenario
	east=code in ["seelow","berlin"]
	expanded=not g.low_spec
	mg_rng.seed=88419 if code=="iwo" else 88420
	rng.seed=19450219 if code=="iwo" else 19450401
	if east:
		rng.seed=19450416 if code=="seelow" else 19450430
		mg_rng.seed=rng.seed+101
	terrain=Terrain.new()
	add_child(terrain)
	terrain.build(code,center)
	models=Models.new()
	models.east=east
	forts=Forts.new()
	add_child(forts)
	forts.setup(g,terrain)
	var posts:Array=East.posts(code) if east else Theatre.posts(code)
	for coord:Vector2 in posts:
		zones.append(point(coord.x,coord.y))
		owners.append(false)
		control.append(0.0)
		results.append("held" if g.japanese else "")
		strength_us.append(0)
		strength_jp.append(0)
		orders.append({})
		support_until.append(-1.0)
		rally_until.append(-1.0)
		post_flips.append(0)
		last_change.append(-500.0)
	if east:
		phase=2
		_neutral={2:true,3:true}
		for i in zones.size():
			owners[i]=i<=1
			control[i]=0.5 if neutral(i) else float(owners[i])
			results[i]="held" if not neutral(i) and owners[i]!=g.japanese else ""
		forts.eastern(self)
		front=EastFront.new(self)
		front.deploy()
		_index_units()
		_count_forces()
		locked=goal()
		g.ops.radio("前线  /  "+rule_text())
		return
	Layout.new().build(self)
	var cruiser:=Theatre.cruiser(code)
	support=g.add_ship("cruiser",true,center+Vector3(cruiser.x,0,cruiser.y),0.0)
	support.speed_order=0
	support.vel=Vector3.ZERO
	front=Front.new(self)
	front.deploy()
	if g.japanese:
		# The US landing force needs a visible launch facility until it
		# holds a runway. Keep its supply route offshore for all 32 min.
		var route:=Vector3(5790,0,3450) if code=="iwo" else Vector3(-6980,0,-1090)
		g.flagship=g.add_ship("carrier",false,center+route,0.0)
		g.flagship.launch_clock=1.0
		g.flagship.speed_order=0.26
		g.flagship.vel*=g.flagship.speed_order
	_index_units()
	_count_forces()
	locked=goal()
	g.ops.radio("前线  /  "+rule_text())

func _add_battery(i:int,us:bool,at:Vector3):
	var battery:={"i":i,"us":us,"site":at,"mount":null,"due":0.0,"slot":0}
	_batteries.append(battery)
	_emplace(battery)

func _emplace(battery:Dictionary):
	battery.due=clock+12
	var i:int=battery.i
	var at:Vector3=battery.site
	if battery.slot>0:
		var us:bool=owners[i]
		if not front.supplied[int(us)].has(i):return
		if clock-last_change[i]<75:return
		battery.us=us
		at+=Vector3(cos(battery.slot*2.4),0,sin(battery.slot*2.4))*32
	var u=front.place("aa",battery.us,at,Vector3.FORWARD if battery.us else Vector3.BACK,i)
	if u==null:return
	battery.mount=u
	battery.slot+=1

func _wave():
	if wave_ready:return
	wave_ready=true
	for i in (3 if expanded else 2):
		var u=front.land_unit(front.beaches[i],"tank",i,17,25.0+i*5,i==1)
		if u!=null:column.append(u)

func _landings(d:float):
	if not wave_ready and clock>=32:_wave()
	for n in transports.size():
		var u=transports[n]
		if u.dead or u.cargo.is_empty():continue
		var beach:Dictionary=front.beaches[n]
		if (beach.edge-u.pos).dot(beach.inland)>5:
			u.pos+=beach.inland*(d*6.92)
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
			front.land_unit(beach,"rifle",j,5.0,passenger.position.x,passenger.has_node("AAMount"))

func sector()->String:
	return sector_names()[mini(phase,zones.size()-1)]

func goal()->Vector3:
	if east:return zones[mini(phase,zones.size()-1)]
	if phase>=zones.size():return g.home.pos
	var at:=zones[phase]
	var best:=INF
	var choice:=at+Vector3.UP*1.3
	for u in _near(at,FRONT):
		if u.friendly or u.dead:continue
		var cost:float=u.pos.distance_to(at)
		if cost>FRONT:continue
		if u.kind=="tank" and u.turret>0:cost-=193
		elif u.kind in ["aa","at"] and u.turret>0:cost-=110
		if cost<best:
			best=cost
			choice=u.aim_point()
	return choice

func objective()->String:
	if east:return front.objective()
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
	if east:return front.rule_text()
	return "守到 32 分钟，阻止美军占稳全岛 90 秒。" if g.japanese else "32 分钟内占领全部九区，连续守住 90 秒。"

func action_text()->String:
	if east:return front.action_text()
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
	if east:
		# A local breach helps only units that actually move into the point.
		if support_until[i]<=clock:g.ops.radio(sector_names()[i]+"  /  缺口已打开，步坦掩护跟进。")
		support_until[i]=clock+40.0
		front.next=minf(front.next,clock+2)
		return
	if support_until[i]<=clock:g.ops.radio(SECTORS[code][i]+"  /  命中确认，预备队向前推进。")
	# More reserves arrive in the latter half of the battle. Once the pilot
	# opens a position, these troops can sustain the garrison for longer.
	# Reinforcements still have to march into and fight for the objective.
	support_until[i]=clock+195.0+545.0*smoothstep(900.0,1125.0,clock)
	front.next=minf(front.next,clock+2)

func designated_hit(contact:Array,kind:String,team:int,cas:bool,shot:Dictionary={})->String:
	var before:=friendly_hits
	var note:=hit(contact,kind,team,cas,shot)
	if team==1 and friendly_hits>before:_support_hit(contact[0])
	return note

func hit(contact:Array,kind:String,team:int,cas:=false,shot:Dictionary={})->String:
	var before:=hits
	var before_units:=pilot_hits
	var note:=super.hit(contact,kind,team,cas,shot)
	for field in g.fields:
		var downtime:float=field.repairs
		field.impact(contact[0],"tank" if shot.get("ammo_type")=="he" and shot.get("caliber",0)>30 else kind)
		if team==0 and field.us==g.japanese and field.repairs>downtime:
			if hits==before:hits+=1
			_support_hit(zones[field.index])
			return "敌军机场  ·  "+field.damage+"受损"
	if team==0 and hits>before:
		var i:=_nearest(contact[0])
		if pilot_hits>before_units or owners[i]==g.japanese:_support_hit(contact[0])
	return note

func command(kind:String,at:Vector3)->bool:
	if east:return front.command(kind,at)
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
		# Selecting the map symbol designates the actual observation post.
		# Manual fire missions elsewhere retain the exact clicked coordinates.
		if at.distance_squared_to(zones[i])<1 and not objectives[i].dead:
			at=objectives[i].pos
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
		if east:
			# Off-map batteries. Simulate the descending arc and intersect
			# real roofs, walls, tree cover and terrain before applying damage.
			var aim:Vector3=order.p
			var start:Vector3=aim+order.offset
			var duration:float=2.65
			var fall:Vector3=(aim-start)/duration+Vector3.UP*(4.905*(duration+1.0/60.0))
			var round_=g.war.spawn("shell",start,fall,1,duration+1.0)
			round_.designated=true
			g.sound.at("medium",start)
			continue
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
	var range_sq:=radius()*radius()
	for u in units:
		if u.dead or u.kind not in ["tank","rifle"] or (u.kind=="tank" and u.turret<=0):continue
		var i:int=u.post
		if i<0 or u.pos.distance_squared_to(zones[i])>range_sq:i=_nearest(u.pos)
		if u.pos.distance_squared_to(zones[i])>range_sq:continue
		var n:=3 if u.kind=="tank" and u.tracks>0 else 1
		if u.us:strength_us[i]+=n
		else:strength_jp[i]+=n
		if u.friendly and orders[i].has(u.kind):
			var order:Dictionary=orders[i][u.kind]
			if not order.arrived and clock-order.issued>=6 and u.pos.distance_squared_to(order.at)<75*75:
				order.arrived=true
				rally_until[i]=clock+154
				front.next=minf(front.next,clock+2)

func _finish(us_won:bool):
	phase=zones.size()
	locked=zones[-1] if east else g.home.pos
	pending=false
	if us_won!=g.japanese:g.ops.complete()
	elif east:g.f.fail("苏军已稳固突破口" if us_won else "时间耗尽，未完成突破")
	else:g.f.fail("全岛失守" if us_won else "时间耗尽，未能控制全岛")

func _progress(d:float):
	if phase>=zones.size() or g.f.mission_failed:return
	if east:
		_count_forces()
		front.progress(d)
		return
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
	front.drive(u,d)

func _dispatch():
	if east:
		front.dispatch()
		_next_call=clock+33.0
		return
	var request:=-INF
	var priority:=phase
	for i in zones.size():
		if not front.axes[0].has(i) and not front.axes[1].has(i):continue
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
		if u==driver:
			kept.append(u)
			continue
		if u.kind=="aa" and not u.dead and u.turret<=0:
			# Mobile crews can repair. Only abandoned fixed positions expire.
			if not _disabled.has(u.serial):_disabled[u.serial]=clock
			elif clock-_disabled[u.serial]>=24.0:u.dead=true
		if not u.dead or u.burn_time>0 or u.kind=="landing":
			kept.append(u)
			continue
		u.release()
		u.model.queue_free()
		_groups[u.serial%_groups.size()].erase(u)
		front.march.erase(u.serial)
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

func _service(u,d:float):
	var armour=u.armor
	if u!=driver:
		u.repairing=armour.fire>0 or (armour.needs_repair() and (u.repairing or u.tracks<=0 or u.turret<=0 or armour.parts.breech<=0 or armour.parts.engine<=0))
		if u.repairing:u.vel=Vector3.ZERO
	var stopped:bool=u.vel.length_squared()<0.12
	if armour.step(d,stopped and u.repairing):
		u.destroy(models)
		_destroy_fx(u)
		return
	u.sync_armor()
	if armour.fire>0:
		u.smoke_time-=d
		if u.smoke_time<=0:
			u.smoke_time=0.22
			g.fx.smoke(u.pos+Vector3.UP*1.5,2.4,true)

func _coordinate_next():
	var roster:Array=_sectors[_sector_cursor]
	if not roster.is_empty():
		preload("res://ground_contact.gd").coordinate(clock,roster,false,driver)
		roster.clear()
	_sector_cursor+=1

func step(d:float):
	_street_probes=0
	forts.step(d)
	while not forts.secondary.is_empty():
		hit([forts.secondary.pop_back()],"fuel",1)
	_salvos(d)
	if phase>=zones.size() or g.mode=="crash":return
	clock+=d
	if driver!=null and not driver.dead:
		driver.reload-=d
		driver.mg_cooldown-=d
		driver.suppressed-=d
		_service(driver,d)
	accumulator+=d
	if not front.pending.is_empty():front.arrive(d)
	if _sector_cursor<_sectors.size():_coordinate_next()
	# Spread a 100 ms AI cycle over its first five physics frames. The last
	# frame updates the spatial index, landings and strategic orders. At
	# larger time steps drain every due group, even if several share a frame.
	var whole_cycle:=_group_cursor==0 and accumulator>=0.095
	if not whole_cycle:
		if not _incoming.is_empty() and accumulator<0.095:_arrivals()
		var due:=mini(_groups.size(),floori(accumulator*60.0+0.00001))
		while _group_cursor<due:
			_step_group(_groups[_group_cursor],tick+1,0.1)
			_group_cursor+=1
	if accumulator<0.095:return
	var delta:=accumulator
	accumulator=0.0
	_group_cursor=0
	tick+=1
	if clock>=_next_cleanup:_cleanup()
	_index_units()
	if not east:_landings(delta)
	if clock>=front.next:front.regroup()
	if clock>=_next_teams:
		# Team reports are local to one side of one sector. Keep every
		# such roster intact, but stagger independent sectors across frames.
		if whole_cycle:
			preload("res://ground_contact.gd").coordinate(clock,units,false,driver)
		else:
			for u in units:
				if u.dead or u==driver or u.kind not in ["rifle","tank"]:continue
				var sector:=posmod(2*int(u.post)+int(u.us),_sectors.size())
				_sectors[sector].append(u)
			_sector_cursor=0
			_coordinate_next()
		_next_teams=clock+1.0
	# A caller advancing a whole cycle in one call keeps the original order.
	if whole_cycle:_step_group(units,tick,delta)
	if clock>=_next_check or clock>=LIMIT:
		_progress(clock-(_next_check-0.6))
		_next_check=clock+0.6
		if phase>=zones.size():return
		if clock>=_next_call:_dispatch()
		if not pending:locked=goal()
		reports.update(self)
		if _next_call-clock>6.0:reports.callout(g,clock,sector_names())

func _step_group(group:Array,cycle:int,delta:float):
	for u in group:
		if u.dead:
			_remains(u,delta)
			continue
		if u.kind=="landing" or u==driver:continue
		var near:bool=u.kind=="aa" or g.f.p.distance_squared_to(u.pos)<1100*1100
		var slot:int=cycle+u.serial
		if not near and slot%3!=0:continue
		var dt:=minf(0.30,clock-float(_last_tick.get(u.serial,clock-delta)))
		_last_tick[u.serial]=clock
		# Local fire support suppresses enemy crews, without crediting a kill.
		var shaken:bool=not u.friendly and u.post>=0 and support_until[u.post]>clock and u.kind!="aa"
		u.reload-=dt*(0.58 if shaken else 1.0)
		u.suppressed-=dt
		if u.armor!=null:
			_service(u,dt)
			if u.dead:continue
			if u.repairing:
				u.pose(terrain,dt)
				continue
		if u.kind=="aa":
			_anti_air(u,dt)
		elif u.kind=="at":
			if slot%9==0:_scan(u)
			_fire(u,dt)
		else:
			if slot%9==0:_scan(u)
			_drive(u,dt)
			if u.kind=="rifle":
				u.encounter.settle(clock,u.vel.length_squared()>.01)
				u.stance()
			if u.mg_mount!=null:u.pose(terrain,0.0)
			var watching:bool=u.mg_mount!=null and _close_air(u,dt)
			if u.armor!=null and u.spec.aa:
				if not _mobile_aa(u,dt):_fire(u,dt)
			elif not watching or u.kind=="tank":_fire(u,dt)
			if u.armor!=null and (near or (east and u.vehicle in ["is2","isu152","stug3"])):_support_guns(u,dt)
		u.pose(terrain,dt)
