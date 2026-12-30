extends SceneTree
# Drive physical keyboard and mouse events through the real player controller.
const Game=preload("res://game.gd")
const MODES=preload("res://optical_sight.gd").MODES
const DT:=1.0/60
var g
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		print("FAIL ",what)
		failed+=1

func send(ev):
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	g.pilot.event(ev)

func key_press(code:int,down:bool):
	var ev:=InputEventKey.new()
	ev.keycode=code
	ev.pressed=down
	send(ev)

func key(code:int):
	key_press(code,true)
	key_press(code,false)

func mouse(button:int,down:bool):
	var ev:=InputEventMouseButton.new()
	ev.button_index=button
	ev.pressed=down
	send(ev)

func wheel(button:int):
	mouse(button,true)
	mouse(button,false)

func step():
	g.pilot.tick(DT)
	g.look(0)

func fly():
	var f=g.f
	f.state="air"
	f.p=Vector3(270,40,-980)
	f.speed=90.0
	f.power=0.9
	f.vel=Vector3.FORWARD*f.speed
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.attitude()
	g.sync_model()
	step()

func selected()->int:
	return g.cockpit.sight.selected(g)

func fire_all():
	for i in 4:
		key(KEY_1+i)
		var k:String=MODES[i]
		check(selected()==i,"selection "+k)
		var expected:Dictionary=g.f.ammo.duplicate()
		expected[k]-=1
		g.war.heavy_cd=0.0
		var count:int=g.war.shots.size()
		mouse(MOUSE_BUTTON_LEFT,true)
		step()
		mouse(MOUSE_BUTTON_LEFT,false)
		step()
		check(g.f.ammo==expected,"only selected weapon expended "+k)
		check(g.war.shots.size()==count+1 and g.war.shots[-1].k==k,"projectile "+k)
		check(g.ammo_max==g.f.FULL,"HUD limit persists after firing "+k)

func aim():
	mouse(MOUSE_BUTTON_RIGHT,true)
	step()
	mouse(MOUSE_BUTTON_RIGHT,false)
	step()

func optics():
	var original:Dictionary=g.f.ammo.duplicate()
	for view in [0,1,2]:
		for zoom in [false,true]:
			g.view=view
			g.zoom=zoom
			aim()
			for i in 4:
				key(KEY_1+i)
				step()
				check(g.view==1 and g.zoom and g.cockpit.visible and g.cockpit.sight.mode==i,"live optic "+str(i))
				check(g.cockpit.sight.active_scope==(i==2),"downward glass only on bomb")
			aim()
			check(not g.pilot.aiming and g.view==view and g.zoom==zoom,"restore camera and zoom")
	check(g.f.ammo==original and g.war.shots.is_empty(),"right click never shoots")
	g.view=2
	g.zoom=false
	aim()
	key(KEY_O)
	check(not g.pilot.aiming and g.mode=="chart" and g.view==2 and not g.zoom,"chart closes sight")
	key(KEY_O)
	step()
	key(KEY_1)
	g.f.ammo.bomb=0
	wheel(MOUSE_BUTTON_WHEEL_UP)
	check(selected()==3,"reverse to torpedo")
	wheel(MOUSE_BUTTON_WHEEL_UP)
	check(selected()==1,"skip bombs")
	key(KEY_3)
	check(selected()==2,"select empty by key")
	g.f.ammo.bomb=original.bomb
	key(KEY_1)
	aim()
	g.restart(false)
	check(not g.pilot.aiming and g.view==0 and not g.zoom,"resets with sortie")
	fly()

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.restart(false)
	fly()
	check(selected()==0,"depart with guns")
	var power:float=g.f.power
	for i in range(1,5):
		wheel(MOUSE_BUTTON_WHEEL_DOWN)
		check(selected()==i%4,"forward wrap "+str(i))
	for i in range(1,5):
		wheel(MOUSE_BUTTON_WHEEL_UP)
		check(selected()==posmod(-i,4),"reverse wrap "+str(i))
	check(g.f.power==power,"no throttle drift")
	optics()
	fire_all()
	key(KEY_2)
	key(KEY_1)
	g.war.heavy_cd=0.0
	var gun:int=g.f.ammo.gun
	key_press(KEY_SPACE,true)
	step()
	key_press(KEY_SPACE,false)
	step()
	check(selected()==0 and g.f.ammo.gun==gun and g.f.ammo.rocket==6,"space releases last rack, keeps gun")
	for sortie in ["strike","iwo"]:
		g.restart(false,false,sortie)
		for n in 3:
			g.loadout=n
			g.apply_loadout()
			check(g.ammo_max==g.f.ammo,"fitted stores "+sortie+str(n))
			g.f.ammo.gun-=25
			check(g.ammo_max.gun==g.f.ammo.gun+25,"HUD independent of ammo "+sortie+str(n))
		if sortie=="iwo":
			key(KEY_4)
			check(selected()!=3,"land missions reject unavailable torpedo")
	g.queue_free()
	await process_frame
	print("WEAPON INPUT ",checks-failed," / ",checks)
	quit(0 if failed==0 else 1)
