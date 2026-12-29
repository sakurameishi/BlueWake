extends SceneTree
const Game=preload("res://game.gd")
const Flight=preload("res://flight.gd")
const DT:=1.0/60.0
var g
var checks:=0
var errors:=0
func check(ok:bool,label:String):
	checks+=1
	if not ok:
		errors+=1
		print("FAIL ",label)

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func setup(japan:bool,heavy:bool,speed:float):
	g.maneuver.reset()
	g.pointer.reset()
	var f=g.f
	f.respot(g.home)
	f.state="air"
	f.p=Vector3(1400,1600,2400)
	f.heading=1.7
	f.target_h=1.7
	f.since_launch=12
	f.speed=speed
	f.power=1
	f.ammo=(Flight.FULL if heavy else Flight.RUNWAY_AMMO).duplicate()
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.japanese=japan
	f.attitude()

func fly(task:int,side:float):
	var a=g.maneuver
	var f=g.f
	var inverted:=false
	var travel:=0.0
	var entered:=false
	var dir:=0.0
	var last:Basis=f.body
	var continuous:=true
	for i in 2700:
		var go:bool=a.update(DT,task if i<81 else 0,side*0.8)
		if not go and entered:break
		if go:
			entered=true
			travel=maxf(travel,a.progress)
			dir+=f.roll_rate*DT
			inverted=inverted or f.track.y.y< -0.80
		f.step(DT,g.home,0,a.axes.x if go else 0.0,0,-a.axes.y if go else 0.0,true,false)
		continuous=continuous and last.y.dot(f.body.y)>0.99
		last=f.body
	var label:="%d / %.1f / %.1f"%[task,side,travel]
	check(entered and continuous and inverted and travel>5.95,label+" full passage")
	check(not f.manual_flight and not a.running and absf(f.pitch)<0.1 and absf(f.bank)<0.12,label+" level pointer restored")
	check(task==1 or dir*side>5.0,label+" roll direction")

func press(code:int,value:bool):
	var e:=InputEventKey.new()
	e.pressed=value
	e.keycode=code
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.restart(false)
	var a=g.maneuver
	var f=g.f
	for task in [1,2,3]:
		for jp in [false,true]:
			for heavy in [false,true]:
				for extra in [0.25,16.0,30.0]:
					setup(jp,heavy,a.SPEED[task]/3.6+extra)
					fly(task,-1 if heavy else 1)
	setup(false,false,140)
	f.p.y=250
	check(not a.check(1).is_empty(),"low altitude")
	f.p.y=1400
	f.speed=50
	check(not a.check(2).is_empty(),"low speed")
	f.speed=135
	f.gear_cmd=1
	check(not a.check(3).is_empty(),"gear")
	f.gear_cmd=0
	f.hp.left=0.4
	check(not a.check(1).is_empty(),"damage")
	setup(false,false,125)
	press(KEY_5,true)
	for i in 40:g.pilot.tick(DT)
	check(a.charge>0.60 and not a.running,"charge incomplete")
	g.ui.queue_redraw()
	await process_frame
	press(KEY_5,false)
	g.pilot.tick(DT)
	check(a.charge==0 and not a.running,"release abort")
	press(KEY_5,true)
	for i in 85:g.pilot.tick(DT)
	check(a.running and f.manual_flight and a.age>0.1,"charge engages")
	press(KEY_5,false)
	g.ui.queue_redraw()
	await process_frame
	g.flight_key(KEY_X)
	check(not a.running and f.manual_flight,"interrupt to pilot, no automatic snap")
	g.restart(false)
	check(not a.running and not a.latch and g.f.stick==Vector2.ZERO,"reset")
	g.free()
	print("ACRO ASSIST ",checks-errors," / ",checks)
	quit(int(errors>0))
