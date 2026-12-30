extends SceneTree
# Fly each lesson using the ordinary stick inputs, without setting any
# attitude or position once the exercise has begun.
const Game=preload("res://game.gd")
const Flight=preload("res://flight.gd")
const D:=1.0/60.0
var g
var n:=0
var bad:=0

func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")

func check(value:bool,what:String):
	n+=1
	if not value:
		bad+=1
		print("FAIL ",what)

class Base:
	var pos=Vector3.ZERO
	var vel=Vector3.ZERO
	var sinking=false
	func usable():return true

func depart(runway:bool):
	var h=Base.new()
	h.vel=Vector3.FORWARD*(0 if runway else 11)
	var f=Flight.new()
	f.runway=runway
	f.respot(h)
	check(not f.set_manual(true),"cannot enable on deck")
	f.brakes=false
	for i in 1500:
		h.pos+=h.vel*D
		var pull:=0.8 if f.speed>=f.rotation_speed() else 0.0
		f.step(D,h,1,0,0,pull,true,false)
		if f.state=="air":break
	check(f.set_manual(true),"switch on liftoff")
	for i in 100:
		h.pos+=h.vel*D
		f.step(D,h,1,0,0,0,true,false)
		if f.state!="air":break
	check(f.state=="air" and f.manual_flight,"no gear bounce")

func fly(task:int,direction:float,wrong:=false):
	var s=g.school
	s.lesson(task)
	var f=g.f
	var rotation:=0.0
	var saw_vertical:=false
	var continuous:=true
	var safe:=false
	var slowest:=200.0
	for i in 1900:
		var a:=rad_to_deg(rotation)
		var x:=0.0
		var y:=0.0
		var boost:=false
		if task==1:
			y=0.8 if a<353 else 0.0
			if a>67 and a<290:y=0.4
			boost=a<182
		elif task==2 or wrong:
			if i<48:y=0.8
			elif a<348:x=0.8*direction
			if a>110 and a<250:y=-0.5
		else:
			if i<60:y=0.8
			elif a<344:
				x=0.8*direction
				y=0.56
			elif absf(f.bank)>0.10:x=clampf(-f.bank*1.8,-0.65,0.65)
		var last:Basis=f.body
		g.simulate(D,-1 if task==1 and a>=182 and f.power>0.27 else 0,x,0,y,boost,false)
		rotation+=(f.pitch_rate if task==1 else direction*f.roll_rate)*D
		slowest=minf(slowest,f.speed)
		saw_vertical=saw_vertical or absf(f.track.z.y)>0.999
		if f.track.y.y< -0.95 and not safe:safe=not f.set_manual(false)
		continuous=continuous and f.body.is_finite() and absf(f.track.determinant()-1)<0.001 and last.y.dot(f.body.y)>0.995
		if s.result!="":break
	var name:="%s/%d/%d"%["JP" if g.japanese else "US",task,direction]
	print(name," ",s.result," climb=",roundi(s.high)," m travel=",roundi(s.side)," m exit=",roundi(rad_to_deg(f.pitch)),"/",roundi(rad_to_deg(f.bank)),"/",roundi(rad_to_deg(f.heading))," min km/h=",roundi(3.6*slowest)," sweep=",roundi(rad_to_deg(s.angle)))
	check(continuous,name+" continuous attitude")
	check(safe and s.inverted,name+" inversion and exit gate")
	if task==1:check(saw_vertical,name+" vertical passage")
	if wrong:check(not s.passed and s.result.contains("只滚"),"axial roll is not a barrel roll")
	else:
		check(s.passed,name+" completed")
		check(f.manual_flight and f.set_manual(false),name+" can resume pointer after recovery")

func run():
	depart(false)
	depart(true)
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for japan in [false,true]:
		g.japanese=japan
		g.mode="hangar"
		g.choose(12)
		check(g.school.active and g.f.manual_flight,"training starts manual")
		var s=g.school
		var f=g.f
		for i in 120:g.simulate(D)
		check(not s.started and not s.passed and f.track.y.y>0.999,"no scripted maneuver")
		fly(1,1)
		for side in [-1,1]:
			fly(2,side)
			fly(3,side)
		fly(3,1,true)
		s.lesson(1)
		f.speed=98
		for i in 300:
			g.simulate(D,0,0,0,0.8,true)
			if s.result!="":break
		check(not s.passed and s.peak_stall>0.63,"slow hard pull separates")
		for i in 180:g.simulate(D,0,0,0,0,true)
		check(f.stall<0.05,"unloading clears separation")
		s.retry()
		for i in 50:g.simulate(D,0,0.8)
		for i in 65:g.simulate(D)
		check(absf(f.bank)>0.55 and absf(f.roll_rate)<0.01,"release stops roll without autolevel")
		s.retry()
		check(s.result=="" and not s.started and f.speed==140 and f.stall==0,"retry resets aircraft")
	g.restart(false,true)
	check(not g.school.active and not g.f.manual_flight,"hangar restores normal controls")
	g.free()
	print("ACRO ",n-bad," / ",n)
	quit(1 if bad else 0)
