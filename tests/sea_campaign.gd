extends SceneTree
# Mission transitions use real formations and damage. The test injects
# contact and ordnance events, not scripted win flags or a sped-up clock.
const Game=preload("res://game.gd")
const D:=1.0/60.0
var g
var checks:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",what)

func begin(id:String):
	g.restart(false,false,id)
	g.combat=true
	g.f.state="air"
	g.f.p=g.home.pos+Vector3(0,330,750)
	g.f.launches=1
	g.raids.start(g)
	check(g.planes.is_empty() and g.allies.all(func(a):return a.staged and not a.model.visible),"no airborne spawns "+id)

func launch_raid(source):
	var launched:=0
	var history:={}
	for tick in 60*58:
		g.raids.step(g,D)
		for a in g.planes:
			if a.dead or a.gone:continue
			if a not in history:
				check(a.roll_ship==source and source.usable() and source.local(a.pos).y<18,"raid starts on an intact deck")
				history[a]=true
			if a.roll_ship!=null:
				a.update(D,g)
				if a.roll_ship==null:
					launched+=1
					# Clear the fighter screen after watching each takeoff.
					if not a.bomber:a.gone=true
	check(g.raids.raid_orders.is_empty() and launched==history.size() and launched>=3,"raid launched in sequence")

func attacks(id:String):
	begin(id)
	var o=g.ops
	var wing=g.wing
	var first_ship=g.flagship
	var last_position:Vector3
	for n in 3:
		var ship=g.flagship
		check(o.stage==n+1 and not o.done and not o.counter,id+" fresh stage")
		if n:
			check(ship!=first_ship and ship.pos.distance_to(last_position)>5400,id+" distinct reinforcement")
			check(ship.pos.distance_to(g.f.p)>5500,id+" player clearance")
		last_position=ship.pos
		if id=="recon":
			check(not o.contact and not o.visible_target(ship),"unknown next contact")
			g.f.p=ship.pos+Vector3(0,270,1050)
			o.tick(D)
			check(o.contact and o.spotted_self,"personal identification unlocks the track")
		if id=="fleet":
			var vessel=g.fleet.guard
			for other in g.ships:
				if not other.friendly and other!=ship: other.sinking=true
			check(g.fleet._choose(vessel)<0,"guns reserve flagship for player")
		wing.deck_cd=0
		g.selected=ship
		check(wing.dispatch("strike") and o.attack_open,id+" ordered attack authorized")
		if id=="fleet":check(g.ships[g.fleet._choose(g.fleet.guard)]==ship,"surface support joins designated attack")
		for a in g.allies:
			if a.target==ship: a.gone=true
		ship.damage("engine",Vector3.ZERO,"torpedo")
		ship.damage("magazine",Vector3(0,0,-ship.length*0.27),"torpedo")
		ship.update(D,g)
		check(ship.sinking,id+" real damage sinks target")
		if n==2:break
		check(o.counter and not o.done and o.attackers.is_empty() and g.raids.pending()>=2,id+" counterattack booked without air spawn")
		var next=o._relief_ship
		check(next!=ship and next in g.ships,"live relief carrier")
		launch_raid(next)
		o.tick(D)
		check(g.flagship==ship and o.threat_count>0,id+" live attackers keep pressure on")
		for a in o.attackers: a.dead=true
		var shot=g.war.spawn("raid",g.home.pos+Vector3(0,45,150),Vector3.FORWARD*80,2,3)
		o.tick(D)
		check(o.counter,id+" last live weapon counts")
		g.war.shots.erase(shot)
		o.tick(D)
		check(g.flagship==next,"relief carrier is same hull")
		check(not o.counter and not o.attack_open and g.wing.bombers>=2 and g.wing.bombs>=4,id+" reserve attack pair")
	check(o.done and o.stage==3 and g.home==g.selected and g.navigate and g.reserves==2,id+" optional return with spares")

func escort():
	begin("escort")
	var o=g.ops
	for n in 3:
		check(o.stage==n+1 and not o.escort_released,"each flight needs a leader")
		var flight:=[]
		for a in g.allies:
			if a.vip:flight.append(a)
		check(flight.size()==2,"fresh pair")
		if flight.size()!=2:return
		check(flight[0].staged and flight[1].staged,"both bombers wait in line")
		var seen:={}
		for tick in 60*110:
			g.wing.step(D)
			for pilot in flight:
				if pilot.state=="launch":seen[pilot]=true
			if flight[0].state=="mission" and flight[1].state=="mission":break
		check(seen.size()==2 and flight[0].pos.y>60 and flight[1].pos.y>60,"VIPs roll and climb")
		var a=flight[0]
		a._strike(D,g)
		check(a.status=="等候领航" and not a.dropped,"no unattended bombing")
		if n==0:
			g.wing.dispatch("escort",true)
			var count:int=g.wing.fighters
			check(g.wing.dispatch("escort") and count==g.wing.fighters,"retask existing screen")
		else:
			g.f.p=g.home.pos+Vector3(0,300,-2800)
			a.pos=g.f.p+Vector3.RIGHT*460
			o.tick(D)
		check(o.escort_released,"pilot or order leads the group")
		flight[1].dead=true
		a.pos=g.home.pos+Vector3(0,235,-1400)
		a.dropped=true
		o.tick(D)
		check(o.done==(n==2),"at least one survivor in each of three groups")
	check(not o.bonus(),"partial rescue is not six survivors")

func patrol():
	begin("defend")
	var o=g.ops
	for index in o.RAID_TIMES.size():
		o.tick(o.RAID_TIMES[index]-o.run_time+D)
		check(o.wave==index+1 and o.threat_count>=2 and not o.done,"scheduled raids")
		launch_raid(g.flagship)
		for a in o.attackers:a.dead=true
		o.tick(D)
	check(o.attackers.size()==19 and g.flagship.reserve==0,"eight waves launched every bomber and screen")
	check(o.run_time>470 and not o.done,"passive kills alone do not end the last patrol")
	check(g.wing.dispatch("cap"),"patrol command")
	o.tick(D)
	check(o.done and o.engaged and g.f.aces==0,"command play succeeds without personal kills")
	begin("recon")
	g.wing.dispatch("scout",true)
	var scout=g.allies[0]
	scout.staged=false
	scout.pos=g.flagship.pos+Vector3.UP*360
	g.ops.tick(D)
	check(not g.ops.contact,"automatic scout asks for confirmation")
	check(g.wing.dispatch("scout") and g.allies.size()==1,"redirect scout")
	g.ops.tick(D)
	check(g.ops.contact and not g.ops.spotted_self,"authorized scout identifies carrier")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for side in [false,true]:
		g.japanese=side
		for id in ["strike","fleet","recon"]:
			attacks(id)
			await process_frame
		escort()
		patrol()
		await process_frame
	g.queue_free()
	await process_frame
	print("SEA CAMPAIGN ",checks-failures," / ",checks)
	quit(1 if failures else 0)
