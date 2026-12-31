extends SceneTree
# Exercise the shared driver view and its actual HUD draws for all seven types.
const Game=preload("res://game.gd")
const Armor=preload("res://armor.gd")
const Guns=preload("res://tank_guns.gd")
const DT:=1.0/60.0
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

func tap(key:int):
	var ev:=InputEventKey.new()
	ev.keycode=key
	ev.pressed=true
	g.armor.event(ev)

func draw_frame():
	var first:int=g.ui.draws
	g.look(0)
	g.ui.queue_redraw()
	await process_frame
	await process_frame
	check(g.ui.draws>first,"render instrument frame")

func inspect_vehicle(id:String):
	var v=g.armor
	v.deploy(id)
	var u=v.u
	var hud=v.hud
	var layout:Array=Guns.ROSTER.get(id,[])
	check(v.gun_mode==0 and v.selected_station().is_empty(),id+" starts with main weapon")
	check(hud._has_stations()==(not layout.is_empty()),id+" displays only applicable instruments")
	v.scope=false
	v.magnify=false
	v.pitch=0.0
	v.aim(DT)
	await draw_frame()
	if layout.is_empty():
		tap(KEY_G)
		check(v.gun_mode==0 and v.sight_axis().is_equal_approx(u.gun_axis()),id+" gun-only vehicle")
		return
	for i in layout.size():
		if i==0:tap(KEY_G)
		else:g.pad_button(JOY_BUTTON_DPAD_DOWN)
		var s:Dictionary=v.selected_station()
		var label:String=id+" "+layout[i]
		check(s.key==layout[i] and v.gun_mode==i+1,label+" selected")
		check(g.guns_safe,label+" latch trigger when switching")
		var main:Vector3=u.gun_axis()
		var axis:Vector3=s.dir
		var camera_dir:=-(Basis(Vector3.UP,-v.yaw)*Basis(Vector3.RIGHT,v.pitch)).z
		check(axis.dot(camera_dir)>0.99999,label+" enter facing actual bore")
		if s.key=="rear":
			check(main.dot(axis)<-0.5,label+" rear-facing observer")
		v.steer_sight(Vector2(0.15,-0.055))
		for j in 25:v.aim(DT)
		if s.key=="coax":check(main.dot(u.gun_axis())<0.999,label+" follows turret")
		else:check(main.is_equal_approx(u.gun_axis()),label+" turret holds")
		check(s.on and s.ready,label+" tracked")
		v.observe()
		check(v.impact.is_equal_approx(s.muzzle+s.dir*minf(420,v.range_m)),label+" measures from barrel")
		v.scope=true
		g.look(0)
		check(g.cam.position.distance_to(s.muzzle)<0.1,label+" optic follows gun")
		check((-g.cam.basis.z).dot(s.dir)>0.99999,label+" optical axis")
		check(absf(angle_difference(hud._view_heading(),atan2(s.dir.x,-s.dir.z)))<0.0001,label+" map and bearing")
		var fov:float=g.cam.fov
		tap(KEY_V)
		g.look(0)
		check(g.cam.fov<fov,label+" magnified optics")
		tap(KEY_V)
		s.belt=0
		s.reload=s.cycle*0.65
		check(hud._station_color(s)==hud.AMBER and "换弹" in hud._station_state(s),label+" reloading")
		await draw_frame()
		v.guns.refill()
		v.scope=false
		u.armor.crew[s.operator]=0
		v.aim(DT)
		check(hud._station_color(s)==hud.RED and hud._station_state(s)=="枪手阵亡",label+" gunner unavailable")
		await draw_frame()
		u.armor.crew[s.operator]=1
		v.aim(DT)
		if s.key in ["bow","rear","roof"]:
			v.steer_sight(Vector2(1.6,-1.4))
			check(hud._within_arc(s),label+" limited traverse")
			for j in 88:v.aim(DT)
			check(s.on,label+" can aim at stop")
			v.steer_sight(Vector2(-0.03,0.04))
			v.aim(DT)
			check(hud._within_arc(s),label+" returns from stop")
		if s.key=="bow":
			var yaw:float=v.yaw
			v.yaw=wrapf(u.heading+PI,-PI,PI)
			v.steer_sight(Vector2.ZERO)
			check(hud._within_arc(s),label+" turning vehicle restores legal aim")
			v.gun_mode=0
			v.yaw=wrapf(u.heading+PI,-PI,PI)
			v.aim(DT)
			check(hud._station_state(s)=="射界外",label+" out of arc")
			v.gun_mode=i+1
			v.yaw=yaw
	tap(KEY_G)
	check(v.gun_mode==0 and v.sight_axis().is_equal_approx(u.gun_axis()),id+" back to main gun")
	v.scope=true
	await draw_frame()
	check(g.cam.position.distance_to(u.barrel())<0.1,id+" main scope restored")
	v.scope=false

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	g.bay.open("iwo")
	g.bay.select(1)
	g.bay.launch()
	check(g.keys.slot("mg_station",0)==KEY_G and g.keys.slot("mg_station",2)==-112,"default buttons")
	g.keys.bind("mg_station",0,KEY_K)
	tap(KEY_G)
	check(g.armor.gun_mode==0,"rebound old key inactive")
	tap(KEY_K)
	check(g.armor.gun_mode==1,"custom key")
	g.keys.bind("mg_station",0,0)
	tap(KEY_K)
	check(g.armor.gun_mode==1,"unbound")
	g.keys.preset(false)
	for id in Armor.TYPES:
		g.japanese=not Armor.TYPES[id].us
		await inspect_vehicle(id)
	g.queue_free()
	await process_frame
	print("TANK GUN HUD ",checks-failed," / ",checks)
	quit(int(failed>0))
