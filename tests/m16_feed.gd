extends SceneTree
# Run the same feed sequence through the island driver and the multiplayer
# authority. Count the live projectiles, not the sound or muzzle effects.
const Game=preload("res://game.gd")
const Driver=preload("res://driver.gd")
const Armor=preload("res://armor.gd")
const Ground=preload("res://sandbox_ground.gd")
const Plan=preload("res://sandbox_plan.gd")
const Combat=preload("res://net_combat.gd")
const Wire=preload("res://net_protocol.gd")
const DT:=1.0/60.0
const LOSSES:=[[],["gunner"],["loader"],["assistant"],["loader","assistant"],["gunner","loader","assistant"]]
const FACTORS:=[1.0,1.0,1.65,1.35,1.65*1.35,1.65*1.35]
var checks:=0
var failed:=0
var g
var sim
var combat
var u
var driver
var timer
var context:String

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",context," ",label)

func fire()->bool:
	return driver.shoot("mg") if sim==null else driver.fire(sim,u,combat,2)

func clear_rounds()->int:
	if sim!=null:
		var n:int=combat._live.size()
		combat._live.clear()
		return n
	var n:int=g.war.shots.size()
	for shot in g.war.shots:shot.model.queue_free()
	g.war.shots.clear()
	return n

func check_feed(total:int,belt:int):
	check(driver.store.mg==total,"total "+str(total))
	if sim==null:
		check(driver.belt_left()==belt,"belt "+str(belt))
	else:
		var row:Dictionary=sim.driver_state(1)
		check(row.store[2]==total and row.get("belt",-1)==belt,"snapshot "+str(belt))
		check(Wire._valid_seat({"s":"queued","role":"vehicle","car":row},0),"valid network state")
		check(row.reload==roundi(timer.reload*1000),"snapshot clock")

func crew(i:int):
	for member in u.armor.crew:
		u.armor.crew[member]=int(member not in LOSSES[i])

func cycle_tests():
	check_feed(3200,800)
	# The last loss pattern reproduces the report: driver and commander
	# alone are still able to operate the powered mount.
	for i in LOSSES.size():
		crew(i)
		driver.store.mg=3200
		timer.reload=0
		var fired:=0
		for tick in 180:
			timer.reload=maxf(0,timer.reload-DT)
			if fire():fired+=1
		var rounds:=clear_rounds()
		check(fired==36 and rounds==144,"three seconds "+str(LOSSES[i]))
		check_feed(3056,656)
		timer.reload=0
		driver.store.mg=2408
		check(fire() and is_equal_approx(timer.reload,.075),"penultimate volley")
		check_feed(2404,4)
		check(not fire(),"cycling prevents an extra volley")
		timer.reload=0
		check(fire() and clear_rounds()==8,"last two volleys")
		check(is_equal_approx(timer.reload,5.*FACTORS[i]),"handling "+str(LOSSES[i]))
		check_feed(2400,0)
		timer.reload=.001
		check(not fire(),"box change still in progress")
		check_feed(2400,0)
		timer.reload=0
		check_feed(2400,800)
		check(fire() and is_equal_approx(timer.reload,.075) and clear_rounds()==4,"cycle resumes immediately")
		check_feed(2396,796)
	check(u.armor.alive_crew()==2,"two survivors")
	# Fire one complete set of boxes without editing the inventory.
	driver.store.mg=3200
	var regular:=0
	for volley in 200:
		timer.reload=0
		if fire() and is_equal_approx(timer.reload,.075):regular+=1
	check(clear_rounds()==800 and regular==199,"only the 200th volley changes boxes")
	check_feed(2400,0)
	timer.reload=0
	driver.store.mg=4
	u.armor.parts.breech=0
	check(not fire() and clear_rounds()==0,"failed breech stops all barrels")
	check_feed(4,4)
	u.armor.parts.breech=1
	check(fire() and clear_rounds()==4 and timer.reload<=.0751,"no box change after last rounds")
	check_feed(0,0)
	timer.reload=0
	check(not fire() and clear_rounds()==0,"empty remains empty")
	if sim==null:driver._supply(7.)
	else:driver._supply(sim,u,7.)
	check_feed(3200,800)
	check(fire() and clear_rounds()==4,"rearmed gun")
	check_feed(3196,796)
	if sim!=null:
		driver.store.mg=804
		timer.reload=0
		crew(5)
		check(driver.fire(sim,u,combat,2,true) and clear_rounds()==4,"AI last volley from third set")
		check(is_equal_approx(timer.reload,5.*1.65*1.35),"AI also changes boxes")
		check_feed(800,0)
		timer.reload=0
		check(driver.fire(sim,u,combat,2,true) and clear_rounds()==4,"AI fresh boxes")
		check_feed(796,796)

func ai_tests():
	var l=g.land
	var ai=l.spawn("tank",true,g.fields[0].center,0,false,"m16")
	ai.armor.crew.loader=0
	var weapon:Dictionary=l._weapon(ai,"mg")
	for volley in 199:ai.armor.shot_delay()
	l._vehicle_shot(ai,weapon,ai.gun_axis(),1,true)
	check(is_equal_approx(ai.reload,8.25) and clear_rounds()==4,"AI changes empty boxes")
	ai.reload=0
	l._vehicle_shot(ai,weapon,ai.gun_axis(),1)
	check(is_equal_approx(ai.reload,.075) and clear_rounds()==4,"AI resumes after change")
	var tank=Armor.new("sherman")
	var full:float=tank.shot_delay()
	tank.crew.loader=0
	check(is_equal_approx(tank.shot_delay(),full*1.65),"manual shell loading still slower")
	tank.crew.gunner=0
	check(is_equal_approx(tank.shot_delay(),full*1.65*1.45),"manual gunner replacement still slower")

func run():
	context="campaign"
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	g.restart(false,false,"iwo")
	for unit in g.land.units:unit.dead=true
	g.land._index_units()
	driver=Driver.new(g)
	g.armor=driver
	driver.deploy("m16")
	u=driver.u
	timer=u
	cycle_tests()
	ai_tests()
	g.queue_free()
	await process_frame
	context="sandbox"
	var plan:=Plan.defaults()
	plan.map="okinawa"
	for team in plan.teams:
		team.rifle=0
		team.tank=0
		team.aa=0
	sim=Ground.new(plan)
	combat=Combat.new()
	combat.setup("fleet")
	combat.ground=sim
	var pilot:={"id":1,"team":0,"attacker":0,"quiet":0.,"input":[0,0,0,0,0,0,0,0,0,0,0,0]}
	check(sim.deploy_driver(pilot,"m16"),"deployment")
	u=sim.drivers[1]
	driver=u.motor
	timer=driver
	cycle_tests()
	print("M16 FEED ",checks-failed," / ",checks)
	quit(int(failed>0))
