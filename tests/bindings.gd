extends SceneTree
const Game=preload("res://game.gd")
const Keys=preload("res://bindings.gd")
var g
var checks:=0
var failed:=0
func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(test:bool,label:String):
	checks+=1
	if not test:
		print("FAIL ",label)
		failed+=1

func send(code:int,pressed:=true):
	var ev:=InputEventKey.new()
	ev.pressed=pressed
	ev.keycode=code
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	g.pilot.event(ev)

func tap(code:int):
	send(code)
	send(code,false)

func tick(n:int):
	for i in n:g.pilot.tick(1.0/60)

func reset_plane():
	var f=g.f
	f.state="air"
	f.p=Vector3(0,1600,0)
	f.speed=130
	f.vel=Vector3.FORWARD*130
	f.power=0.8
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.bank=0
	f.pitch=0
	f.heading=0
	f.rudder_angle=0
	f.slip=0
	f.yaw_rate=0
	f.roll_rate=0
	f.pitch_rate=0
	f.manual_flight=false
	f.attitude()
	g.drive.reset(true)
	tick(1)

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	var k=g.keys
	for classic in [true,false]:
		k.preset(classic)
		check(not k.custom,"no conflicts in default preset")
		for i in k.groups.size():
			for id in k.rows(i):
				for c in 3:
					var token:int=k.slot(id,c)
					if token==0:continue
					check(k.allowed(id,token) and k.conflicts(id,c,token).is_empty(),id+" valid slot "+str(c))
	check(k.slot("pitch_up",0)==KEY_W and k.slot("pitch_down",0)==KEY_S,"pitch")
	check(k.slot("roll_left",0)==KEY_Q and k.slot("roll_right",0)==KEY_E,"bank")
	check(k.slot("yaw_left",0)==KEY_A and k.slot("yaw_right",0)==KEY_D,"pedals")
	var file:="user://test-bindings-"+str(OS.get_process_id())+".cfg"
	var disk=Keys.new(g,file)
	check(disk.bind("level",0,0) and disk.bind("level",2,0),"remove all leveling")
	check(disk.bind("pitch_down",0,KEY_W) and disk.slot("pitch_up",0)==0,"transfer")
	check(disk.bind("drop",1,-3) and disk.bind("shoot",2,-110),"alternate mouse and controller")
	disk=Keys.new(g,file)
	check(disk.hint("level")=="未绑定" and disk.slot("pitch_up",0)==0 and disk.slot("pitch_down",0)==KEY_W,"saved unbound")
	check(disk.slot("drop",1)==-3 and disk.slot("shoot",2)==-110,"persist remap")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	tap(KEY_1)
	check(g.mode=="flying" and g.drive.active and g.f.brakes,"default direct layout")
	check(g.cockpit.sight.gun,"new aircraft starts with cannon")
	tap(KEY_2)
	check(not g.cockpit.sight.gun and g.war.weapon=="rocket","direct rocket selection")
	tap(KEY_C)
	check(g.war.weapon=="bomb" and not g.zoom,"next weapon")
	tap(KEY_Z)
	check(g.war.weapon=="rocket" and not g.rear,"prev weapon")
	g.f.ammo.bomb=0
	tap(KEY_C)
	check(g.war.weapon=="torpedo","skip empty store")
	g.f.ammo.torpedo=0
	tap(KEY_Z)
	check(g.war.weapon=="rocket","skip empty store reverse")
	send(KEY_SHIFT)
	tick(90)
	var full:float=g.f.power
	send(KEY_SHIFT,false)
	send(KEY_CTRL)
	tick(36)
	send(KEY_CTRL,false)
	check(full>0.6 and g.f.power<full-0.15 and g.f.power>0,"gradual throttle")
	reset_plane()
	for code in [KEY_4,KEY_5,KEY_6]:
		send(code)
		tick(82)
		send(code,false)
		check(absf(g.f.bank)<0.02 and absf(g.f.pitch)<0.03 and not g.drive.leveling,"no automatic maneuver")
	for code in [KEY_W,KEY_S,KEY_Q,KEY_E,KEY_A,KEY_D]:
		reset_plane()
		send(code)
		tick(28)
		send(code,false)
		var reading:float=g.f.pitch if code in [KEY_W,KEY_S] else (g.f.bank if code in [KEY_Q,KEY_E] else g.f.heading)
		var sign_:int=1 if code in [KEY_W,KEY_E,KEY_D] else -1
		check(wrapf(reading,-PI,PI)*sign_>0.01,"axis "+OS.get_keycode_string(code)+" value "+str(reading))
	reset_plane()
	k.bind("roll_left",0,KEY_T)
	send(KEY_Q)
	tick(36)
	send(KEY_Q,false)
	check(absf(g.f.bank)<0.01,"old roll key inert")
	send(KEY_T)
	tick(42)
	send(KEY_T,false)
	tick(70)
	check(g.f.bank< -0.4,"remapped roll holds bank")
	k.bind("level",0,0)
	tap(KEY_X)
	tick(32)
	check(g.f.bank< -0.4 and not g.drive.leveling,"unbound level stays off")
	k.bind("level",0,KEY_7)
	tap(KEY_7)
	check(g.drive.leveling,"new key engages level")
	tick(340)
	check(absf(g.f.bank)<0.05 and not g.drive.leveling,"level complete")
	tap(KEY_R)
	check(not g.drive.active and not g.f.manual_flight,"mouse pointer available")
	tap(KEY_R)
	check(g.drive.active and g.f.manual_flight,"direct available")
	k.bind("pause",0,KEY_F6)
	tap(KEY_F1)
	check(g.mode=="flying","old pause inert")
	tap(KEY_F6)
	check(g.mode=="pause","pause remapped")
	tap(KEY_ESCAPE)
	k.bind("chart",0,KEY_M)
	tap(KEY_M)
	check(g.mode=="chart","open chart remapped")
	tap(KEY_M)
	check(g.mode=="flying","close chart remapped")
	g.restart(false,true)
	k.bind("school",0,KEY_F8)
	tap(KEY_9)
	check(g.mode=="hangar","old lesson key inert")
	tap(KEY_F8)
	check(g.school.active and g.hints.visible,"lesson via remap")
	k.bind("demo",0,KEY_7)
	tap(KEY_7)
	check(g.school.demo.playing,"demo remapped")
	tap(KEY_ESCAPE)
	k.preset(true)
	tap(KEY_1)
	check(not g.drive.active and k.slot("throttle_up",0)==KEY_W and k.slot("pitch_up",0)==KEY_UP,"classic layout")
	print("BINDINGS ",checks-failed," / ",checks)
	g.queue_free()
	await process_frame
	quit(int(failed>0))
