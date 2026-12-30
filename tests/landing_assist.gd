extends SceneTree
const DT:=1.0/60
var g
var count:=0
var passed:=0
func _initialize():
	call_deferred("run")

func check(ok:bool,label:String):
	count+=1
	if ok:passed+=1
	else:print("FAIL ",label)

func key(code:int,down:bool):
	var ev:=InputEventKey.new()
	ev.pressed=down
	ev.keycode=code
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func final_leg(x:=38.0,z:=1600.0,speed:=65.0,direct:=true):
	g.approach.reset()
	g.drive.reset(direct)
	g.pointer.reset()
	var f=g.f
	f.respot(g.home,true)
	f.p=g.home.pos+Vector3(x,136,z)
	f.speed=speed
	f.pitch=0
	f.target_p=0
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.hook=0
	f.hook_cmd=0
	f.vel=f.forward()*speed
	f.attitude()
	if direct:f.set_manual(true)

func run():
	g=preload("res://game.gd").new()
	g.sim_only=true
	root.add_child(g)
	g.restart(true)
	var f=g.f
	check(not g.approach.armed and not g.guidance,"default off")
	check(g.keys.slot("pitch_up",2)==-203 and g.keys.slot("pitch_down",2)==-202,"pull back to rotate")
	g.flight_key(KEY_N)
	g.pilot.tick(DT)
	check(not g.guidance and f.hook_cmd==0,"navigation alone cannot deploy gear")
	for trial in ["lateral","fast","low","high","late","heading","bank","slow","inverted"]:
		final_leg()
		match trial:
			"lateral": f.p.x+=200
			"fast": f.speed=100
			"low": f.p.y-=65
			"high": f.p.y+=70
			"late": f.p.z=g.home.pos.z+290
			"heading": f.heading=1
			"bank": f.bank=1
			"slow": f.speed=40
			"inverted": f.bank=PI
		g.flight_key(KEY_L)
		check(not g.guidance and g.approach.armed and f.hook_cmd==0 and f.gear_cmd==0 and f.manual_flight,"wait "+trial)
		g.flight_key(KEY_L)
		check(not g.approach.armed and not g.ops.assisted,"only arming is not assisted "+trial)
	final_leg()
	f.hp.hook=0
	g.flight_key(KEY_L)
	check(not g.approach.armed and not g.guidance,"broken hook refused")
	f.hp.hook=1
	for direct in [true,false]:
		final_leg(15,1600,65,direct)
		g.flight_key(KEY_L)
		check(g.guidance and not f.manual_flight and not g.drive.active and g.ops.assisted,"capture")
		g.flight_key(KEY_L)
		check(not g.guidance and g.drive.active==direct and f.manual_flight==direct,"restore pilot mode")
		g.flight_key(KEY_L)
		if direct:
			key(KEY_W,true)
			g.pilot.tick(DT)
			key(KEY_W,false)
		else:
			var motion:=InputEventMouseMotion.new()
			motion.relative=Vector2(28,0)
			g.pilot.event(motion)
		check(not g.guidance and g.drive.active==direct,"pilot override")
	for trial in ["damaged","unstable","throttle"]:
		final_leg()
		g.flight_key(KEY_L)
		if trial=="damaged":f.hp.gear=0
		elif trial=="unstable":
			f.p=g.home.pos+Vector3(20,32,250)
		else:key(KEY_SHIFT,true)
		g.pilot.tick(DT)
		key(KEY_SHIFT,false)
		check(g.approach.going_around and f.power>0.99 and f.target_p>0,"wave off "+trial)
		for i in 720:
			g.pilot.tick(DT)
			if not g.guidance:break
		check(f.state=="air" and not g.guidance and g.drive.active and f.vel.y>0,"return after climb "+trial)
		f.hp.gear=1
	for jp in [false,true]:
		g.japanese=jp
		g.restart(true)
		f=g.f
		final_leg(50,1890,66,not jp)
		g.flight_key(KEY_L)
		check(g.approach.armed and not g.guidance and g.selected==g.home and g.navigate,"standby")
		var cnt:=0
		while g.approach.armed and cnt<300:
			cnt+=1
			g.pilot.tick(DT)
		check(cnt>20 and g.guidance and f.gear_cmd==1 and f.flap_cmd==1 and f.hook_cmd==1,"capture crossing gate")
		var rolled:=false
		var trapped:=false
		for i in 3400:
			g.pilot.tick(DT)
			rolled=rolled or f.state=="rollout"
			trapped=trapped or f.state=="wire"
			if f.state in ["dead","parked"] or g.mode!="flying":break
		print("FINAL ",jp," gate frames=",cnt," wire=",f.cable+1," state=",f.state," mode=",g.mode)
		check(rolled and trapped and f.cable>=0 and f.state=="parked" and f.ground_v<0.06,"roll, catch, stop")
		check(g.mode=="clear" and g.ops.assisted and not g.guidance and not g.approach.armed,"training graded")
	g.free()
	print("LANDING ASSIST ",passed," / ",count)
	quit(0 if passed==count else 1)
