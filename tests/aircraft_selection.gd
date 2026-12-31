extends SceneTree
const Game=preload("res://game.gd")
const Plan=preload("res://sandbox_plan.gd")
const Flight=preload("res://flight.gd")
var g
var checks:=0
var failed:=0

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

func press(key:int):
	var ev:=InputEventKey.new()
	ev.keycode=key
	ev.physical_keycode=key
	ev.pressed=true
	g.pilot.event(ev)

func click(at:Vector2):
	var ev:=InputEventMouseButton.new()
	ev.position=at
	ev.button_index=MOUSE_BUTTON_LEFT
	ev.pressed=true
	g.bay.event(ev)

func pilot(kind:int,slot:int,land:=false):
	var expected:=Flight.stores(kind,slot,land)
	check(g.mode=="flying" and g.armor==null,"pilot role")
	check(g.f.variant==kind and g.aircraft.variant==kind,"airframe %d"%kind)
	check(g.loadout==slot and g.loadout_name()==Flight.store_name(kind,slot,land),"loadout %d"%slot)
	check(g.f.ammo==expected and g.ammo_max==expected,"stores "+str(g.f.ammo))

func tick_room():
	for i in 18:g.online.tick(1.0/60,0,0,0,0,false,false,false,false)

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	g.restart(false)
	var reserve:int=g.reserves
	for kind in [1,2,0]:
		press(KEY_P)
		pilot(kind,0)
		for slot in [1,2,0]:
			press(KEY_J)
			pilot(kind,slot)
	g.f.brakes=false
	press(KEY_P)
	pilot(0,0)
	g.f.brakes=true
	g.f.ground_v=4.0
	press(KEY_P)
	pilot(0,0)
	g.f.state="air"
	press(KEY_P)
	pilot(0,0)
	check(g.reserves==reserve,"selecting an airframe never spends a reserve")
	g.restart(false,true)
	for side in 2:
		g.japanese=side==1
		g.bay.open("okinawa" if side else "iwo")
		click(g.bay.row(0).get_center())
		click(g.bay.plane_rect(side+1).get_center())
		check(g.bay.plane==side+1,"click aircraft")
		g.bay.launch()
		pilot(side+1,0,true)
		g.restart(false,true)
		await process_frame
	var plan:=Plan.defaults()
	Plan.change_mode(plan,"fields")
	plan.map="okinawa"
	g.online.solo(plan,1)
	check(g.mode=="bay","solo roster")
	g.bay.select_plane(2)
	g.bay.launch()
	tick_room()
	pilot(2,0)
	check(g.online.local.get("variant")==2,"torpedo sortie acknowledged")
	press(KEY_P)
	press(KEY_P)
	press(KEY_J)
	tick_room()
	pilot(1,1)
	check(g.online.local.get("variant")==1 and g.online.local.get("load")==1,"authority acknowledges rapid selection")
	g.online.leave()
	g.queue_free()
	await process_frame
	print("AIRCRAFT SELECTION ",checks-failed," / ",checks)
	quit(int(failed>0))
