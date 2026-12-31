extends SceneTree
const Game=preload("res://game.gd")
const DT:=1.0/60
var g
var total:=0
var fail:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,why:String):
	total+=1
	if not ok:
		fail+=1
		print("FAIL ",why)

func key(code:int):
	var ev:=InputEventKey.new()
	ev.keycode=code
	ev.pressed=true
	g.sim_only=false
	g._input(ev)
	g.sim_only=true

func redraw():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func lost():
	g.armor.u.destroy(g.land.models)
	for n in 175:
		if g.mode!="flying":break
		g.simulate(DT)
		g.look(DT)

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	for japanese in [false,true]:
		g.japanese=japanese
		g.restart(false,true)
		key(KEY_7 if japanese else KEY_6)
		check(g.mode=="bay" and g.bay.options.size()==(5 if japanese else 4),"menu offers all classes")
		await redraw()
		key(KEY_ESCAPE)
		check(g.mode=="hangar","cancel before spending life")
		g.hangar.show_page(g.hangar.ISLANDS)
		g.hangar.activate(10 if japanese else 9)
		g.hangar.activate(g.hangar.START)
		key(KEY_DOWN)
		if japanese:key(KEY_DOWN)
		key(KEY_ENTER)
		var l=g.land
		var v=g.armor
		var u=v.u
		var vehicle:="tk94" if japanese else "pershing"
		check(g.mode=="flying" and g.combat and g.f.state=="ground" and not g.aircraft.visible,"active ground simulation")
		check(u==l.driver and u.vehicle==vehicle and u.friendly and u.us!=japanese,"pick "+vehicle)
		check(u.pos.y>0 and g.reserves==2 and not g.f.mission_failed,"valid spawn")
		var start:Vector3=u.pos
		for i in 70:v.move(DT,1,0,false,false)
		check(start.distance_to(u.pos)>0.6 and v.speed>1.0,vehicle+" drives away")
		var h:float=u.heading
		for i in 30:v.move(DT,0,1,false,false)
		check(absf(angle_difference(h,u.heading))>0.11,"differential steering")
		for i in 24:v.move(DT,0,0,true,false)
		check(absf(v.speed)<0.1,"braking")
		var prior:float=u.mount.rotation.y
		v.steer_sight(Vector2(0.7,-0.1))
		for i in 24:v.aim(DT)
		check(absf(u.mount.rotation.y-prior)>0.09,"independent turret")
		g.pad_button(JOY_BUTTON_RIGHT_STICK)
		check(v.magnify,"controller magnification")
		var mouse:=InputEventMouseButton.new()
		mouse.button_index=MOUSE_BUTTON_RIGHT
		mouse.pressed=true
		v.event(mouse)
		g.look(0)
		check(v.scope and g.cam.position.distance_to(u.barrel())<0.4,"gunner scope")
		await redraw()
		if not japanese:
			key(KEY_2)
			check(v.shell=="he" and u.reload>0 and not v.shoot("he"),"switch cannot bypass reload")
			u.reload=0
			check(v.shoot("mg") and v.store.mg==899,"coaxial")
		var count:int=v.store[v.shell]
		check(v.shoot(v.shell) and v.store[v.shell]==count-1 and not v.shoot(v.shell),"shot consumed once")
		key(KEY_O)
		check(g.mode=="chart","map access")
		key(KEY_ESCAPE)
		check(g.mode=="flying" and l.driver==u,"close map retains vehicle")
		key(KEY_F1)
		check(g.mode=="pause","ground pause")
		await redraw()
		key(KEY_ESCAPE)
		check(g.mode=="flying","resume driving")
		g.simulate(DT)
		l.control[1]=0.45
		l.hits=6
		var elapsed:float=l.clock
		lost()
		check(g.mode=="bay" and g.bay.retry and g.reserves==2,"wreck followed by choice")
		await redraw()
		g.bay.select(g.bay.options.size()-1)
		g.bay.launch()
		check(g.land==l and g.reserves==1 and l.hits>=6 and l.clock>elapsed and l.control[1]>0.32,"battle persists on replacement")
		check(l.driver.vehicle==("ta_se" if japanese else "m16"),"AA car")
		v=g.armor
		var n:int=v.store[v.shell]
		check(v.shoot(v.shell) and n-v.store[v.shell]==(1 if japanese else 4),"AA cartridge count")
		lost()
		g.bay.select(0)
		key(KEY_ENTER)
		check(g.armor==null and g.land==l and l.driver==null and g.reserves==0 and g.f.state=="deck" and g.aircraft.visible,"aircraft last life")
		g.f.die("test")
		g.mode="crash"
		g.crash.impact_time=1
		g.finish_crash()
		check(g.mode=="lost","no fourth life")
	g.queue_free()
	await process_frame
	print("DRIVER ",total-fail," / ",total)
	quit(int(fail!=0))
