extends SceneTree
# Reproduce the departure, forward air support, and recovery portions of
# each island sortie with the regular flight and combat integrators. The
# carrier and service continue in the same mission, including all casualties.
# Capture and victory timelines are exercised separately by land.gd.
const Game=preload("res://game.gd")
const DT:=1.0/60
var g
var errors:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	if not ok:
		print("FAIL ",label)
		errors+=1

func run():
	var args=OS.get_cmdline_user_args()
	var completed:=0
	var total:=0
	for code in ["iwo","okinawa"]:
		for side in ["us","jp"]:
			if args.size()>0 and (args.size()<2 or code!=args[0] or side!=args[1]):continue
			var init:=errors
			g=Game.new()
			g.sim_only=true
			root.add_child(g)
			g.japanese=side=="jp"
			seed(int(args[2]) if args.size()>2 else 27)
			g.restart(false,false,code)
			await run_sortie()
			print(code," ",side," hits=",g.land.hits," shots=",g.land.ground_rounds,
				" aa=",g.land.flak_rounds," time=",roundi(g.seconds)," damage=",g.land.broken)
			total+=1
			if errors==init:completed+=1
			g.queue_free()
			await process_frame
	print("ISLAND SORTIES ",completed," / ",total)
	quit(0 if total>0 and completed==total else 1)

func run_sortie():
	var l=g.land
	var f=g.f
	check(l!=null and l.zones.size()==9 and f.state=="deck" and f.ammo.bomb==2 and not g.ops.done,"armed at start")
	g.open_chart()
	await redraw()
	for i in 9:
		g.chart.cycle(1)
		check(l.pending and l.locked.distance_to(l.zones[i])<3,"address each front")
	g.chart.key(KEY_R)
	check(not l.pending,"restore dynamic request")
	g.close_chart()
	check(g.planes.is_empty() and g.airborne_allies()==0,"no patrols airborne before takeoff")
	g.flight_key(KEY_B)
	for i in 650:
		g.simulate(DT,0,0,0,0.65 if f.speed>=50 else 0.0,true)
		if f.state=="air":break
	check(f.launches==1 and f.state=="air","manual departure")
	g.flight_key(KEY_G)
	g.flight_key(KEY_F)
	for i in 70:g.simulate(0.05)
	check(g.combat and l.ground_rounds[1]>0 and l.ground_rounds[2]>0 and l.orders.all(func(order):return order.is_empty()),"both armies fire before orders")
	check(g.planes.size()==1 and g.wing.launches==1,"one friendly and one hostile rolling")
	if g.planes.size()==1 and not g.allies.is_empty():
		var enemy=g.planes[0]
		var island_pilot=g.allies[0] if g.japanese else enemy
		check(island_pilot.airbase>=0 and g.fields[island_pilot.airbase].traffic==island_pilot and island_pilot.vel.length()>2,"defender accelerates on actual runway")
		if g.japanese:
			check(enemy.roll_ship==g.flagship and enemy.chassis.wheel_angle.length()>0.1,"US deck launch with rotating wheels")
		else:
			check(g.allies[0].state=="launch" and g.allies[0].airbase<0,"carrier launch from US flight deck")
	# Start the attack pass on a straight approach to a ground target.
	# Both the bombsight and the bomb itself must intersect the new airfield.
	var target=g.fields[0]
	f.p=target.world(Vector3(0,176,970))
	f.speed=98
	f.heading=target.heading
	f.bank=0
	f.pitch=0
	f.pitch_rate=0
	f.target_p=0
	f.target_h=f.heading
	f.power=0.45
	f.vel=f.forward()*f.speed
	f.attitude()
	g.sync_model()
	g.flight_key(KEY_2)
	var released:=false
	var initial:int=l.scars
	for i in 810:
		if not released and target.local(f.p).z<780:
			var aim:Vector3=g.war.optical_impact()
			if target.local(aim).z<90:
				g.war.drop()
				released=f.ammo.bomb==1
		g.simulate(DT)
		if i%60==0:await process_frame
		if released and target.repairs>0:break
	check(released and l.scars>initial and target.repairs>0 and not target.operational(),"a real bomb closes runway and craters ground")
	check(f.state=="air" and not g.ops.done and g.mode=="flying","support pass survives")
	g.open_chart()
	g.chart.click(g.chart.map_point(l.zones[4]))
	g.chart.map_zoom(true)
	await redraw()
	check(g.chart.map_point(l.locked).distance_to(g.chart.AREA.get_center())<1,"zoom follows target")
	g.chart.map_zoom(false)
	var dest:Vector3=l.zones[1]
	check(l.command("infantry",dest) and l.command("armor",dest) and l.command("fire",l.zones[2]),"optional map orders")
	g.close_chart()
	# Recovery checkpoint astern. Keep battle time, weapons and damage.
	f.p=g.home.pos+Vector3(6,136,1600)
	f.speed=66
	f.pitch=0
	f.target_p=0
	f.heading=0
	f.target_h=0
	f.bank=0
	f.pitch_rate=0
	f.roll_rate=0
	f.vel=f.forward()*f.speed
	f.attitude()
	g.navigate=false
	g.flight_key(KEY_N)
	g.flight_key(KEY_L)
	check(g.guidance and not f.runway,"home carrier remains available")
	var trapped:=false
	var service:=false
	for i in 3400:
		g.simulate(0.05 if f.p.z-g.home.pos.z>350 else DT)
		if f.state=="wire" and f.cable>=0:trapped=true
		if f.state=="service":service=true
		if f.state in ["deck","dead"]:break
		if i%120==0:await process_frame
	check(trapped and service and f.state=="deck" and f.ammo.bomb==2,"wire then replacement at sea")
	check(g.land==l and l.clock>42 and l.orders[1].has("tank") and l.fire_cd<=0 and l.wave_total>0 and not g.ops.done,"campaign continued during recovery")

func redraw():
	g.ui.queue_redraw()
	await process_frame
	await process_frame
