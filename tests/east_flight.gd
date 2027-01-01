extends SceneTree
const Game=preload("res://game.gd")
const Base=preload("res://east_base.gd")
const DT:=1.0/60
var g
var failed:=0
var checks:=0
func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",label)

func draw():
	g.look(DT)
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func sortie(code:String,de:bool,design:int):
	g.japanese=de
	g.bay.open(code)
	g.bay.select_plane(design)
	await draw_bay()
	g.bay.launch()
	var base=g.home
	var f=g.f
	check(g.armor==null and f.east and f.runway and f.variant==design,"non-naval player")
	check(f.state=="deck" and f.brakes and g.aircraft.east and g.aircraft.japanese==de,"marked aircraft")
	check(g.fields.size()==2 and g.field==base and base.us!=de and base.usable(),"friendly airfield")
	for x in [-28,0,28]:
		for z in range(-530,531,50):
			var p:Vector3=base.world(Vector3(x,0,z))
			check(absf(g.land.terrain.height_at(p)-p.y)<0.03,"level strip at "+str(p))
	check(f.ammo==Base.stores(de,design,0) and f.ammo.torpedo==0,"eastern loadout")
	g.change_airframe()
	check(f.variant==1-design and f.ammo==Base.stores(de,1-design,0),"field switch")
	g.change_airframe()
	await draw()
	f.brakes=false
	f.power=1.0
	for i in 950:
		g.simulate(DT,1,0,0,0.65 if f.speed>=f.rotation_speed() else 0.0)
		if f.state!="deck":break
	check(f.state=="air","manual takeoff")
	f.gear_cmd=0
	f.flap_cmd=0
	f.target_p=0.18
	for i in 120:g.simulate(DT,1)
	print(code," ",de," ",design," takeoff ",f.state," altitude ",f.p.y-base.center.y)
	check(f.state=="air" and f.p.y-base.center.y>2.0,"climb clear")
	await draw()
	g.flight_key(KEY_N)
	check(g.navigate and f.runway and g.selected==base,"navigate to own field")
	g.flight_key(KEY_H)
	check(f.hook_cmd==0 and g.navigate,"no carrier hook on a field aircraft")
	await draw()
	g.flight_key(KEY_N)
	check(not g.navigate and f.runway and g.selected==g.land,"resume support")
	var prior:int=f.ammo.gun
	g.war.shoot()
	check(f.ammo.gun==prior-1,"cannon fire")
	if design==1:
		for store in ["rocket","bomb"]:
			if f.ammo[store]>0:
				g.war.weapon=store
				var release:Array=g.war.release_vectors()
				check(release[0].distance_to(f.p)<6 and release[1].length()>25,store+" port")
	g.open_chart()
	await draw_bay()
	g.close_chart()
	# Place the same aircraft at the standard approach fix, then fly the
	# complete automatic glide, tyre contact, braking and service interval.
	f.p=g.approach.point()
	f.speed=64
	f.heading=base.heading
	f.pitch=0
	f.bank=0
	f.target_p=0
	f.target_h=f.heading
	f.gear=0
	f.flaps=0
	f.vel=-base.basis.z*64
	f.attitude()
	g.flight_key(KEY_L)
	for i in 3200:
		g.simulate(DT)
		if g.mode!="flying" or f.state=="deck":break
	check(g.mode=="flying" and f.state=="deck" and f.recoveries>0,"recover "+str([f.state,f.reason,f.p,g.mode]))
	check(f.ammo==Base.stores(de,design,0) and f.fuel>0.99 and g.reserves==2,"service preserves allocation")
	await draw()
	g._debrief("reserve")
	g.bay.select(0)
	g.bay.launch()
	check(g.armor!=null and g.reserves==1 and not g.f.runway,"replace with armour")
	g.armor.u.dead=true
	g.armor.wreck_time=3.0
	g.simulate(DT)
	g.bay.select_plane(1)
	g.bay.launch()
	check(g.armor==null and g.reserves==0 and g.f.runway and g.f.variant==1,"return to flight")
	await draw()
	g.restart(false,true)

func draw_bay():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	for code in ["seelow","berlin"]:
		for de in [false,true]:
			await sortie(code,de,int(de) if code=="berlin" else int(not de))
	g.queue_free()
	await process_frame
	print("EAST FLIGHT ",checks-failed," / ",checks)
	quit(int(failed>0))

