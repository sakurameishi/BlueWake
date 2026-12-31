extends SceneTree
# Exact attitudes exercise both poles and the +/-180 degree roll seam.
# The separate manoeuvre tests drive the physics through live inputs.
const Game=preload("res://game.gd")
const DT:=1.0/60.0
var g
var checks:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",label)

func key(code:Key):
	var event:=InputEventKey.new()
	event.keycode=code
	event.pressed=true
	g.sim_only=false
	g._input(event)
	g.sim_only=true

func draw():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	await draw()
	g.hangar.activate(21)
	await draw()
	var button:Rect2=g.ui.button_rect(12)
	check(g.hangar.slots()==[5,12,27] and button.has_area() and g.ui.button_at(button.get_center())==12 and not button.intersects(g.ui.button_rect(5)),"separate training buttons")
	check(g.ui.button_rect(11)==Rect2(),"lobby hidden during training selection")
	g.hangar.back()
	key(KEY_9)
	check(g.school.active and g.f.manual_flight and g.mode=="flying","shortcut launches manual flight")
	for i in 3:
		key(KEY_1+i)
		check(g.school.number==i+1 and g.war.weapon=="rocket","lesson key leaves the weapon alone")
		await draw()
	for code in [KEY_O,KEY_TAB,KEY_N,KEY_L,KEY_R]:
		key(code)
	check(g.f.manual_flight and not g.guidance and not g.navigate and g.mode=="flying","no navigation or assisted mode during lessons")
	key(KEY_F1)
	await draw()
	g.choose(1)
	check(g.school.active and g.mode=="flying" and g.school.number==3,"paused retry keeps the lesson")
	var original:Basis=g.cam.basis
	g._chase_lag=0.06
	g.f.track=Basis(Vector3.RIGHT,PI*0.5)
	g.f.attitude()
	g.look(DT)
	key(KEY_T)
	check(g.cam.basis.is_equal_approx(original) and g.chase_heading==g.f.heading and g._chase_lag==0.0,"retry resets boom lag and horizon")
	for view in 6:
		for action in 3:
			await camera_sweep(view,action)
	g.f.die("结束练习")
	g.simulate(DT)
	check(g.mode=="flying" and not g.school.result.is_empty() and g.ops.stars==0,"no crash film or deck grade")
	key(KEY_T)
	check(g.f.state=="air" and g.f.manual_flight and g.school.result.is_empty(),"lesson retry")
	key(KEY_ESCAPE)
	check(g.mode=="hangar" and not g.school.active and not g.f.manual_flight,"lesson exit clears the flight")
	check(g.hangar.slots()==[5,12,27],"lesson exit returns to training")
	g.choose(12)
	g.pad_button(JOY_BUTTON_START)
	check(g.mode=="hangar" and not g.school.active,"controller exits the lesson")
	await normal_sortie()
	print("ACRO VIEW ",checks-failures," / ",checks)
	g.queue_free()
	await process_frame
	await process_frame
	quit(int(failures>0))

func camera_sweep(view:int,action:int):
	g.school.retry()
	g.view=1 if view in [1,5] else (2 if view==2 else 0)
	g.rear=view==3
	g.zoom=view>=4
	var f=g.f
	var stable:=true
	var aligned:=true
	var old:Transform3D
	for i in 181:
		var angle:=i*TAU/180.0
		match action:
			0: f.track=Basis(Vector3.RIGHT,angle)
			1: f.track=Basis(Vector3.BACK,-angle)
			2: f.track=Basis(Vector3.UP,0.28*(cos(angle)-1))*Basis(Vector3.RIGHT,0.36*sin(angle))*Basis(Vector3.BACK,angle)
		f.attitude()
		f.vel=-f.track.z*f.speed
		g.look(DT)
		var camera:Transform3D=g.cam.transform
		stable=stable and camera.is_finite() and absf(camera.basis.determinant()-1.0)<0.0001
		if i>0:
			stable=stable and camera.origin.distance_to(old.origin)<2.5 and old.basis.y.dot(camera.basis.y)>0.993
		if g.cockpit.visible:
			aligned=aligned and -camera.basis.z.dot(g.war.gun_dir())>0.99999 and camera.basis.y.dot(f.body.y)>0.99999
			aligned=aligned and g.cockpit._gyro.visible and not g.cockpit.sight.visible
		elif g.zoom:
			aligned=aligned and -camera.basis.z.dot(g.war.gun_dir())>0.999
		elif action==1 and i==90:
			aligned=aligned and camera.basis.y.dot(f.body.y)<-0.9
		if view==1 and i%45==0: await draw()
		old=camera
	var label:="view %d motion %d"%[view,action]
	check(stable,label+" continuous camera across poles and inverted")
	check(aligned,label+" cockpit gun line or external roll reference")

func normal_sortie():
	g.restart(true)
	var f=g.f
	f.speed=118
	f.p=Vector3(200,1100,-900)
	f.gear=0
	f.flaps=0
	f.bank=0.62
	f.vel=f.forward()*f.speed
	f.attitude()
	g.guidance=true
	key(KEY_R)
	check(g.guidance and not f.manual_flight,"mode cannot interrupt carrier approach")
	key(KEY_L)
	key(KEY_L)
	g.look(0)
	var previous:Vector3=g.cam.position
	key(KEY_R)
	g.look(DT)
	check(f.manual_flight and not g.guidance and g.cam.position.distance_to(previous)<0.01,"entry preserves chase framing")
	f.point(60,-30)
	check(f.stick.x>0 and f.stick.y>0,"mouse displacement on two axes")
	key(KEY_X)
	check(f.stick==Vector2.ZERO and f.bank>0.6 and g.drive.leveling,"start gradual leveling without snapping")
	key(KEY_L)
	check(not g.guidance and g.approach.armed and f.manual_flight,"manual flight keeps control outside gate")
	key(KEY_L)
	check(g.approach.armed,"single tap in direct flight")
	key(KEY_L)
	check(not g.approach.armed,"disarm in direct flight")
	f.track=Basis(Vector3.BACK,PI)
	f.attitude()
	key(KEY_R)
	check(f.manual_flight,"unsafe return to pointing refused")
	key(KEY_V)
	key(KEY_1)
	g.look(DT)
	check(g.cockpit.visible and g.cockpit.sight.visible and g.cam.basis.is_equal_approx(f.body),"inverted sortie retains cockpit and sight")
	await draw()
	f.track=Basis(Vector3.BACK,-0.3)
	f.attitude()
	g.look(DT)
	g.view=0
	g.look(DT)
	previous=g.cam.position
	key(KEY_R)
	g.look(DT)
	check(not f.manual_flight and g.cam.position.distance_to(previous)<0.05,"safe exit preserves chase framing")
	g.view=1
	g.look(DT)
	check(not g.cockpit._gyro.visible and g.cockpit._needles[2].visible,"ordinary bank card restored")
	await draw()
