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
		check(o.counter and not o.done and not o.attackers.is_empty(),id+" counterattack replaces instant victory")
		o.tick(D)
		check(g.flagship==ship and o.threat_count>0,id+" live attackers keep pressure on")
		for a in o.attackers: a.dead=true
		var shot=g.war.spawn("raid",g.home.pos+Vector3(0,45,150),Vector3.FORWARD*80,2,3)
		o.tick(D)
		check(o.counter,id+" last live weapon counts")
		g.war.shots.erase(shot)
		g.f.p=g.home.pos+Vector3((-1 if n==0 else 1)*7300,300,-7400)
		o.tick(D)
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
		for a in o.attackers:a.dead=true
		o.tick(D)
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
