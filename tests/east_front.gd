extends SceneTree
# Use the campaign terrain, obstacle registry and vehicle simulation in the
# same coordinates as the game. Only the clock and test rosters are synthetic.
const Game=preload("res://game.gd")
const Armor=preload("res://armor.gd")
var g
var l
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,note:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",l.code," ",note)

func roster():
	var count:=[0,0]
	var models:=[{},{}]
	var outside:=0
	for u in l.units:
		if l.terrain.blocked(u.pos):outside+=1
		var side:=int(not u.us)
		if u.kind=="rifle":count[side]+=1
		if u.kind=="tank":
			models[side][u.vehicle]=models[side].get(u.vehicle,0)+1
	check(count==[252,252],"both battalions deployed")
	check(outside==0,"no actor starts in a river, landmark or outside the map")
	for side in 2:
		check(models[side].size()==3,"all armour classes")
		for id in Armor.EAST_ROSTERS[side]:check(models[side].get(id,0)>0,"missing "+id)
		check(models[side].get(Armor.EAST_ROSTERS[side][1],0)<=2,"limited reserve armour")
	check(l.transports.is_empty() and l.support==null and l._batteries.is_empty(),"no island support")
	check(l.neutral(2) and l.neutral(3) and not l.owners[7] and l.owners[1],"control at start")
	check(l.front.supplied[1].has(1) and not l.front.supplied[1].has(2),"uncaptured sector blocks supply")
	check(l.front.axes[1].has(2),"first axis")
	var started:int=l.front.march.size()
	l.front.regroup()
	check(l.front.march.size()>started,"more units sent on contact")
	for side in [true,false]:
		var losses:=0
		for u in l.units:
			if u.us==side and u.kind=="rifle" and not u.dead:
				u.dead=true
				losses+=1
			if losses==20:break
	l.clock=35.0
	l._index_units()
	l.front.regroup()
	check(l.front.pending.size()>=2,"new companies scheduled on both sides")
	var before:int=l.units.size()
	l.front.arrive(1.0/60)
	check(l.units.size()==before+1,"only one arrival per frame")
	for n in 50:l.front.arrive(1.0/60)
	check(l.units.size()==before+40 and l.wave_total>=2,"reinforcements fill vacancies")
	for i in range(before,l.units.size()):
		check(l.front.march.has(l.units[i].serial),"new arrivals start on the road")

func commands():
	var marker:Vector3=l.zones[2]
	for k in ["cover","flank","capture"]:
		check(l.command(k,marker),"accept "+k)
		check(l.order_name(2)==l.front.ORDERS[k] and l.phase==2,"show "+k)
	check(not l.command("capture",l.zones[8]),"rear base excluded")
	check(l.command("fire",marker) and l.barrages.size()==4,"field battery")
	check(not l.command("fire",marker) and l.fire_cd>0,"battery cooldown")
	l._salvos(5.0)
	check(g.war.shots.size()==4,"four shells in flight")
	for n in 240:g.war.step(1.0/60)
	check(g.war.shots.is_empty(),"indirect fire impacts")
	l.clock+=151
	l._cleanup()
	check(l.order_name(2)=="" and l.fire_cd>0,"movement order expiry")
	l._salvos(45)
	check(l.fire_cd==0,"battery reload independent of command lifetime")

func march(us:bool,from:int,to:int,kind:String):
	for u in l.units:u.dead=true
	l._index_units()
	l.front.march.clear()
	var path:PackedVector3Array=l.front.links[from][to]
	var start:Vector3=path[0]
	var axis:=path[1]-start
	var u=l.spawn(kind,us,start,atan2(axis.x,-axis.z))
	l.front.assign(u,to,path,from)
	var dry:=true
	for n in 3200:
		l.clock+=0.1
		l._drive(u,0.1)
		u.pose(l.terrain,0.1)
		if l.terrain.blocked(u.pos):dry=false
		if not l.front.march.has(u.serial):break
	check(dry,"never cuts across blocked water or buildings")
	check(u.pos.distance_to(l.zones[to])<l.radius(),"follow route %d-%d %s at %s"%[from,to,kind,str(u.pos-l.center)])
	return u

func victory():
	for u in l.units:u.dead=true
	l._index_units()
	l.clock=610.0
	for i in [2,3,4,5]:
		var u=l.spawn("rifle",true,l.zones[i],0.0)
		u.post=i
	for n in 300:l._progress(1.0)
	check(l.controlled(true)==4 and not l.neutral(2),"occupy with real infantry")
	check(l.front.supplied[1].has(2),"supply crosses captured point")
	if l.code=="berlin":
		check(l.hold_time==0 and not g.ops.done,"Reichstag is required")
		var a=l.spawn("tank",true,l.zones[7],0.0,false,"t3485")
		a.post=7
		for n in 242:l._progress(1)
	for n in 20:l._progress(1)
	check(l.hold_time>0 and not g.ops.done,"hold pending")
	var before:float=l.hold_time
	var extra=l.spawn("tank",false,l.zones[2],0.0,false,"pz4")
	extra.post=2
	l._progress(1)
	check(l.hold_time>before,"losing local superiority at a surplus point leaves enough other positions")
	var required:=7 if l.code=="berlin" else 3
	var tie=l.spawn("tank" if required==7 else "rifle",false,l.zones[required],0.0)
	tie.post=required
	l._progress(1)
	check(l.hold_time>before,"equal forces do not cancel the hold")
	var push=l.spawn("rifle",false,l.zones[required]+Vector3.RIGHT,0.0)
	push.post=required
	l._progress(1)
	check(l.owners[required] and l.control[required]>0.95,"flag has not flipped")
	check(l.hold_time==0 and not g.ops.done,"local superiority cancels the timer immediately")
	for n in 100:l._progress(1)
	check(l.hold_time==0 and not g.ops.done,"no victory while required point is denied")
	if l.code=="berlin":
		push.dead=true
		tie.dead=true
		for n in 89:l._progress(1)
		check(not g.ops.done and l.hold_time==89,"recapture starts a fresh 90-second count")
		l._progress(1)
		check(g.ops.done and not g.f.mission_failed,"attacker holds key points")
	else:
		l.clock=l.LIMIT
		l._progress(1)
		check(g.ops.done and not g.f.mission_failed,"defender wins on time")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=false
	for code in ["seelow","berlin"]:
		g.japanese=code=="seelow"
		g.restart(false,false,code)
		l=g.land
		g.combat=true
		g.f.p=l.zones[1]
		g.cam.position=g.f.p
		roster()
		commands()
		if code=="berlin":
			march(true,1,2,"tank")
			march(false,2,1,"rifle")
			march(true,6,7,"tank")
		else:
			march(true,1,3,"tank")
			march(false,4,2,"rifle")
		victory()
	g.queue_free()
	await process_frame
	print("EAST FRONT ",checks-failed," / ",checks)
	quit(int(failed>0))

