extends SceneTree
# Deterministic headless checks for controls, both sides, flight and cannon mounts.
const Game=preload("res://game.gd")
const Flight=preload("res://flight.gd")
const Wing=preload("res://wingman.gd")
const DT=1.0/60.0
const SORTIES=["strike","defend","escort","recon"]
var g
var checks:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",label)

func send(ev:InputEvent):
	g.sim_only=false
	g._input(ev)
	g.sim_only=true

func key(code:Key):
	var ev:=InputEventKey.new()
	ev.keycode=code
	ev.pressed=true
	send(ev)

func mouse(delta:Vector2):
	var ev:=InputEventMouseMotion.new()
	ev.relative=delta
	send(ev)

func click(pos:Vector2,pressed:bool):
	var ev:=InputEventMouseButton.new()
	ev.button_index=MOUSE_BUTTON_LEFT
	ev.position=pos
	ev.pressed=pressed
	send(ev)

func menu_button(button:JoyButton):
	var ev:=InputEventJoypadButton.new()
	ev.button_index=button
	ev.pressed=true
	send(ev)

func draw():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	check(not g.japanese and g.mode=="hangar","US side on first boot")
	await check_controls()
	var record_ids:={}
	for jp in [false,true]:
		g.restart(false,true)
		if jp: key(KEY_P)
		check(g.japanese==jp and g.mode=="hangar","side selection in hangar")
		await draw()
		for i in SORTIES.size():
			if i>0: g.restart(false,true)
			key(KEY_1+i)
			check_sortie(jp,SORTIES[i])
			record_ids[g.record_id(g.ops.id)]=true
			if i==0:
				check_dynamics()
				check_turns()
				check_chase()
				check_guns()
	check(record_ids.size()==8,"independent mission records by side")
	g.restart(false,true)
	key(KEY_P)
	check(not g.japanese,"return to US side")
	g.pad_button(JOY_BUTTON_X)
	check(g.japanese and g.mode=="hangar","select Japanese side by gamepad")
	for next_slot in [20,23,0,28]:
		check(g.mode=="hangar" and g.japanese and g.hangar.slots()[0]==next_slot,"gamepad launch step "+str(next_slot))
		g.pad_button(JOY_BUTTON_A)
	check(g.mode=="flying" and g.japanese and g.ops.id=="strike","launch selected side by gamepad")
	print("HANDLING ",checks-failures," / ",checks)
	g.queue_free()
	await process_frame
	await process_frame
	quit(int(failures>0))

func check_sortie(jp:bool,op:String):
	var label:=("JP " if jp else "US ")+op
	check(g.mode=="flying" and g.ops.id==op and g.f.state=="deck",label+" enters mission")
	check(g.home.friendly and g.home.model._ally!=jp and g.home.label.contains("朝凪" if jp else "曙光"),label+" home carrier")
	check(g.flagship!=null and not g.flagship.friendly and g.flagship.model._ally==jp,label+" hostile carrier")
	check(g.japanese==jp and g.f.japanese==jp and g.aircraft.japanese==jp,label+" player and flight model")
	for s in g.ships:
		check(s.model._ally==(s.friendly!=jp),label+" naval markings "+s.label)
	key(KEY_P)
	check(g.japanese==jp and g.mode=="flying",label+" side locked in mission")
	g.pad_button(JOY_BUTTON_A)
	for i in 720:
		var pull:=0.8 if g.f.state=="deck" and g.f.speed>=g.f.rotation_speed() else 0.0
		g.simulate(DT,0,0,0,pull,true)
		if g.combat or g.f.state=="dead": break
	check(g.combat and g.f.state=="air" and g.f.launches==1,label+" deck launch enables combat")
	check(g.planes.is_empty(),label+" no airborne enemies at takeoff")
	for tick in 80:g.simulate(DT)
	check(g.planes.size()==1 and g.planes[0].roll_ship==g.flagship,label+" first hostile on deck")
	for a in g.planes:
		check(a.model.japanese!=jp,label+" hostile "+a.kind)
	if op=="escort": check(g.allies.size()>=2,label+" escort formation")
	for a in g.allies:
		check(a.model.japanese==jp,label+" friendly aircraft")

func check_controls():
	var c=g.controls
	key(KEY_F2)
	check(g.mode=="controls","open controls from hangar")
	await draw()
	var initial:float=c.mouse_gain
	key(KEY_RIGHT)
	check(c.mouse_gain>initial,"adjust mouse gain")
	menu_button(JOY_BUTTON_DPAD_DOWN)
	menu_button(JOY_BUTTON_DPAD_RIGHT)
	check(c.key_gain>c.DEFAULTS[1],"controller navigates settings")
	var slider:Rect2=c.slider_rect(2)
	click(slider.get_center(),true)
	click(slider.end+Vector2.RIGHT*20,false)
	check(c.pad_gain==c.MAXIMUM[2],"slider handles release beyond end")
	key(KEY_R)
	check(c.mouse_gain==initial and c.key_gain==c.DEFAULTS[1] and c.pad_gain==c.DEFAULTS[2],"restore default gains")
	key(KEY_ESCAPE)
	check(g.mode=="hangar","return from settings to hangar")
	check(c.stick(Vector2.RIGHT*c.deadzone*0.95)==Vector2.ZERO,"ignore stick drift")
	var half:Vector2=c.stick(Vector2.RIGHT*(0.5+0.5*c.deadzone))
	check(half.x>0 and half.x<0.5 and half.y==0,"fine stick response")
	check(c.stick(Vector2.ONE).is_equal_approx(Vector2.ONE.normalized()),"radial limit preserves diagonals")
	g.restart(false)
	key(KEY_F2)
	key(KEY_B)
	check(g.mode=="controls" and g.f.brakes,"settings block flight commands")
	for i in 4: key(KEY_DOWN)
	key(KEY_HOME)
	check(is_equal_approx(c.pitch_gain,0.3),"keyboard pitch slider")
	menu_button(JOY_BUTTON_DPAD_DOWN)
	menu_button(JOY_BUTTON_DPAD_RIGHT)
	check(is_equal_approx(c.roll_gain,1.05),"controller roll slider")
	var yaw_bar:Rect2=c.slider_rect(6)
	click(yaw_bar.get_center(),true)
	click(yaw_bar.end,false)
	check(is_equal_approx(c.yaw_gain,1.6),"mouse rudder slider")
	var wheel:=InputEventMouseButton.new()
	wheel.button_index=MOUSE_BUTTON_WHEEL_DOWN
	wheel.position=yaw_bar.get_center()
	wheel.pressed=true
	send(wheel)
	check(is_equal_approx(c.yaw_gain,1.55),"wheel over rudder slider")
	await draw()
	key(KEY_R)
	check(c.pitch_gain==1 and c.roll_gain==1 and c.yaw_gain==1,"restore neutral axis gains")
	key(KEY_DOWN)
	key(KEY_ENTER)
	check(c.invert_y,"invert from settings")
	menu_button(JOY_BUTTON_B)
	check(g.mode=="flying","close settings with gamepad")
	var f=g.f
	g.drive.reset(false) # Verify the pointer preset independently of direct controls.
	var up:=Vector2(0.25,-0.5)
	var pad:Vector2=g.steering(Vector2.ZERO,up)
	var keys:Vector2=g.steering(up,Vector2.ZERO)
	mouse(up*60)
	var inverted:=Vector2(f.target_h,f.target_p)
	c.restore_defaults()
	f.target_h=0
	f.target_p=0
	mouse(up*60)
	check(f.target_h>0 and f.target_p>0 and inverted.is_equal_approx(Vector2(f.target_h,-f.target_p)),"invert mouse pitch alone")
	check(g.steering(Vector2.ZERO,up).is_equal_approx(Vector2(pad.x,-pad.y)) and absf(pad.y)>0,"invert stick pitch alone")
	check(g.steering(up,Vector2.ZERO).is_equal_approx(keys) and absf(keys.y)>0,"keyboard independent of pitch inversion")
	c.pad_gain*=0.5
	check(g.steering(Vector2.ZERO,up).is_equal_approx(Vector2(pad.x,-pad.y)*0.5),"controller gain applied to steering")
	c.key_gain*=0.5
	check(g.steering(up,Vector2.ZERO).is_equal_approx(keys*0.5),"keyboard gain applied to steering")
	c.mouse_gain*=0.5
	f.target_h=0
	f.target_p=0
	mouse(up*60)
	check(Vector2(f.target_h,f.target_p).is_equal_approx(Vector2(inverted.x,-inverted.y)*0.5),"mouse gain applied to pointing")
	c.pitch_gain=0.55
	c.roll_gain=1.35
	c.yaw_gain=0.45
	var axes:=Vector2(1.35,0.55)
	check(g.steering(up,Vector2.ZERO).is_equal_approx(keys*0.5*axes),"device and axis gains compose on keyboard")
	check(g.steering(Vector2.ZERO,up).is_equal_approx(Vector2(pad.x,-pad.y)*0.5*axes),"device and axis gains compose on stick")
	check(is_equal_approx(g.pilot.pedal_axis(true,false,0),-0.45*c.key_gain),"keyboard pedals use rudder gain")
	check(is_equal_approx(g.pilot.pedal_axis(false,false,0.5),0.5*0.45*c.pad_gain),"stick pedals use rudder gain")
	f.target_h=0
	f.target_p=0
	mouse(up*60)
	check(Vector2(f.target_h,f.target_p).is_equal_approx(Vector2(inverted.x,-inverted.y)*0.5*axes),"mouse pitch and roll gains are independent")
	c.key_gain=1.6
	c.yaw_gain=1.6
	check(is_equal_approx(g.pilot.pedal_axis(false,true,1.0),1.6) and is_equal_approx(g.steering(Vector2.RIGHT,Vector2.ZERO).x,1.6),"combined gains stay inside command range")
	c.restore_defaults()
	g.pad_button(JOY_BUTTON_BACK)
	check(g.mode=="chart","gamepad opens chart")
	g.pad_button(JOY_BUTTON_A)
	check(g.wing.deck_cd>0,"gamepad dispatches air patrol")
	g.pad_button(JOY_BUTTON_BACK)
	check(g.mode=="flying" and g.guns_safe,"chart closes with trigger interlock")
	g.pad_button(JOY_BUTTON_A)
	check(not f.brakes,"gamepad disengages wheel brakes")
	g.pad_button(JOY_BUTTON_RIGHT_SHOULDER)
	check(not g.cockpit.sight.gun and g.war.weapon=="rocket","cycle away from cannon")
	g.pad_button(JOY_BUTTON_RIGHT_SHOULDER)
	check(g.war.weapon=="bomb","cycle stores forward")
	g.pad_button(JOY_BUTTON_LEFT_SHOULDER)
	check(g.war.weapon=="rocket","cycle stores back")
	f.state="air"
	g.pad_button(JOY_BUTTON_X)
	g.pad_button(JOY_BUTTON_Y)
	g.pad_button(JOY_BUTTON_DPAD_UP)
	check(f.gear_cmd==0 and f.hook_cmd==1 and f.flap_cmd==0,"gamepad landing configuration")
	g.pad_button(JOY_BUTTON_B)
	check(f.target_p==0 and f.target_h==f.heading,"gamepad levels aircraft")
	g.pad_button(JOY_BUTTON_START)
	check(g.mode=="pause","gamepad pause")
	g.pad_button(JOY_BUTTON_Y)
	check(g.mode=="controls","gamepad opens controls from pause")
	menu_button(JOY_BUTTON_B)
	check(g.mode=="pause","settings restore paused state")
	g.pad_button(JOY_BUTTON_START)
	check(g.mode=="flying","gamepad resumes flight")

func airborne(f=Flight.new()):
	f.japanese=g.japanese
	f.respot(g.home)
	f.state="air"
	f.brakes=false
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.power=0.5
	f.p=Vector3(120,900,-540)
	f.speed=100
	f.vel=f.forward()*f.speed
	f.attitude()
	return f

func advance(f,ticks:int,turn:=0.0,rudder:=0.0)->float:
	var peak:=0.0
	for i in ticks:
		f.step(DT,g.home,0,turn,rudder,0,false,false)
		peak=maxf(peak,absf(f.bank))
	return peak

func check_turns():
	var side:="JP " if g.japanese else "US "
	# Flight.point receives mouse movement after the device gain has been applied.
	for degrees in [2.0,5.0,-2.0,-5.0]:
		var aim=airborne()
		var goal:=deg_to_rad(degrees)
		aim.point(goal/0.00168,0)
		var peak:=advance(aim,300)
		check(peak<deg_to_rad(5 if absf(degrees)==2 else 12),side+"small mouse aim %d° peak bank %.2f°" % [degrees,rad_to_deg(peak)])
		check(absf(aim.heading-goal)<deg_to_rad(0.3),side+"settles on mouse heading %d° in five seconds" % degrees)
	var right:float=g.steering(Vector2.RIGHT,Vector2.ZERO).x
	var f=airborne()
	advance(f,60,right)
	var release:float=f.heading
	check(release>0 and f.bank>0,side+"D starts a right turn")
	advance(f,120)
	var drift:=absf(wrapf(f.heading-release,-PI,PI))
	check(absf(f.bank)<deg_to_rad(3) and drift<deg_to_rad(9),side+"D release bank %.2f° drift %.2f°" % [rad_to_deg(f.bank),rad_to_deg(drift)])
	var half:float=g.steering(Vector2.ZERO,g.controls.stick(Vector2.RIGHT*0.5)).x
	f=airborne()
	var pad_peak:=advance(f,480,half)
	check(f.heading>0 and pad_peak<deg_to_rad(45),side+"held half stick peak %.2f°" % rad_to_deg(pad_peak))
	advance(f,120)
	check(absf(f.bank)<deg_to_rad(3),side+"neutral stick levels wings")
	for sign_ in [-1.0,1.0]:
		f=airborne()
		var rudder_peak:=advance(f,180,0,sign_*g.controls.key_gain)
		check(f.heading*sign_>0 and rudder_peak<deg_to_rad(8),side+"rudder %d trims heading without steep bank" % sign_)
		f=airborne()
		f.heading=deg_to_rad(179*sign_)
		f.target_h=f.heading
		f.vel=f.forward()*f.speed
		f.attitude()
		f.point(deg_to_rad(5*sign_)/0.00168,0)
		var wrap_peak:=advance(f,300)
		check(wrap_peak<deg_to_rad(12) and absf(f.heading+deg_to_rad(176*sign_))<deg_to_rad(0.3),side+"short turn across heading wrap %d" % sign_)
	f=airborne()
	advance(f,30,right)
	advance(f,1)
	var left:float=f.heading-deg_to_rad(5)
	f.point(-deg_to_rad(5)/0.00168,0)
	advance(f,300)
	check(absf(f.heading-left)<deg_to_rad(0.3),side+"mouse takes over immediately after D release")

	# Small alternating corrections must not wind the plane into a bank.
	f=airborne()
	var peak:=0.0
	for i in 24:
		f.point((65 if i%2==0 else -65)*g.controls.mouse_gain,0)
		peak=maxf(peak,advance(f,15))
	advance(f,180)
	check(peak<deg_to_rad(8) and absf(f.heading)<deg_to_rad(0.2),side+"rapid left/right fine aiming")
	var prior:=0.0
	for gain in [0.3,0.8,1.0,1.3,1.6]:
		f=airborne()
		advance(f,240,gain)
		check(f.bank>prior,side+"higher key/stick gain increases sustained bank at %.1f"%gain)
		prior=f.bank

func check_chase():
	var f=airborne(g.f)
	f.heading=deg_to_rad(178)
	f.target_h=f.heading
	g.look(0)
	f.point(650,0)
	var smooth:=true
	for i in 135:
		advance(f,1)
		g.look(DT)
		var lag:=wrapf(f.heading-g.chase_heading,-PI,PI)
		if lag < -0.0001 or lag>0.071 or not g.cam.position.is_finite(): smooth=false
	check(smooth and f.heading<0 and f.heading-g.chase_heading>0.01,"chase follows through heading wrap")
	var nose:Vector3=g.war.gun_dir()
	check(nose.dot(f.forward().cross(Vector3.UP))>0.01,"nose leads velocity into a banked right turn")
	g.zoom=true
	g.look(DT)
	check(g.chase_heading==f.heading and g.cam.basis.z.dot(-nose)>0.999,"zoom tracks guns directly")
	g.zoom=false
	g.view=1
	g.look(DT)
	check(g.cam.basis.z.dot(-nose)>0.9999,"cockpit axis follows the guns")
	g.view=0
	g.look(0)

func check_dynamics():
	var f=airborne()
	f.point(800,-500)
	check(f.bank==0 and f.pitch==0 and f.roll_rate==0 and f.pitch_rate==0,"point changes aim without snapping airframe")
	advance(f,1)
	check(f.roll_rate>0 and f.roll_rate<0.1 and f.pitch_rate>0 and f.pitch_rate<0.05,"bounded initial angular acceleration")
	advance(f,23)
	var bank:float=f.bank
	var pitch:float=f.pitch
	f.point(-1400,1000)
	advance(f,3)
	check(f.bank>bank and f.pitch>pitch,"opposite command cannot instantly reverse angular momentum")
	advance(f,38)
	check(f.roll_rate<0 and f.pitch_rate<0,"aileron and elevator reversal takes effect")
	f.respot(g.home)
	check(f.roll_rate==0 and f.pitch_rate==0,"respot clears angular momentum")
	var level=airborne()
	var loaded=airborne()
	var light=airborne()
	light.ammo.torpedo=0
	light.ammo.rocket=0
	light.ammo.bomb=0
	loaded.point(800,0)
	light.point(800,0)
	advance(loaded,48)
	advance(light,48)
	check(loaded.bank>0.2 and loaded.bank<deg_to_rad(60),"loaded 100 m/s aircraft needs over 0.8 s to reach 60 degrees")
	check(light.bank>loaded.bank,"released ordnance improves roll response")
	advance(loaded,90)
	check(loaded.bank>=deg_to_rad(60),"sustained command reaches 60 degrees")
	advance(loaded,102)
	advance(level,240)
	check(loaded.heading>0.30 and loaded.speed<level.speed-1.0,"sustained level turn costs energy")

func follow(model:Node3D,kind:String,particles:int):
	var flash=model.get_node_or_null("MuzzleFlash")
	check(flash!=null and flash.visible and not g.war.shots.is_empty(),kind+" fired")
	if flash==null or g.war.shots.is_empty(): return
	var shot=g.war.shots[-1]
	var local:Vector3=flash.position
	var origin:Vector3=flash.global_position
	check(shot.k==kind and g.to_global(shot.pos).distance_to(origin)<0.002,kind+" tracer starts at barrel")
	check(flash.has_node("Flame") and flash.has_node("Glow"),kind+" flame and halo")
	for i in 3:
		model.position+=Vector3.FORWARD*180*DT
		model.basis=Basis(Vector3.UP,0.035)*model.basis*Basis(Vector3.BACK,0.03)
		g.war.step(DT)
		check(flash.visible and flash.global_position.distance_to(model.to_global(local))<0.002,kind+" flash follows bank and yaw")
	check(origin.distance_to(flash.global_position)>8 and g.to_global(shot.pos).distance_to(flash.global_position)>15,kind+" independent projectile")
	check(g.fx._particles.size()==particles,kind+" no stationary flash")
	g.war.step(DT)
	check(not flash.visible,kind+" flash expires")

func check_guns():
	# Keep the same flight instance that hostile fighters acquired on takeoff.
	airborne(g.f)
	g.f.speed=180
	g.f.heading=0.6
	g.f.pitch=-0.07
	g.f.bank=0.1
	g.f.attitude()
	g.f.vel=g.f.forward()*180
	var ports:={}
	for i in 6:
		g.sync_model()
		var n:int=g.fx._particles.size()
		g.war.shoot()
		follow(g.aircraft,"gun",n)
		var flash=g.aircraft.get_node_or_null("MuzzleFlash")
		if flash!=null: ports[flash.position.x]=true
		g.f.p=g.aircraft.position
		g.f.body=g.aircraft.basis
	check(ports.size()==6,"six wing gun stations")
	g.combat=true
	for previous in g.planes:previous.gone=true
	var enemy=g.new_enemy("fighter",Vector3(-820,415,-3540),PI,1)
	g.f.p=enemy.pos+Vector3.BACK*410
	g.f.vel=Vector3.ZERO
	enemy.attack_time=0
	var particles:int=g.fx._particles.size()
	enemy._fighter(g,DT)
	follow(enemy.model,"enemy",particles)
	var wing=Wing.new()
	wing.setup(g,"cap",null,0,false)
	wing.pos=Vector3(120,350,-540)
	wing.vel=Vector3.FORWARD*135
	wing.model.position=wing.pos
	wing.staged=false
	wing.model.visible=true
	enemy.pos=wing.pos+Vector3.FORWARD*510
	enemy.vel=Vector3.BACK*85
	particles=g.fx._particles.size()
	wing._fighter(DT,g)
	follow(wing.model,"escort",particles)
