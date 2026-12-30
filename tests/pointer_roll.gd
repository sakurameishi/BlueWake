extends SceneTree
const Pointer=preload("res://pointer_roll.gd")
const Flight=preload("res://flight.gd")
const Match=preload("res://net_match.gd")
const Wire=preload("res://net_protocol.gd")
const D=1.0/60
var f
var pointer
var home={"pos":Vector3.ZERO,"sinking":false,"vel":Vector3.FORWARD*11}
var controls={"key_gain":0.8,"pad_gain":0.8}
var guidance:=false
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(valid:bool,msg:String):
	checks+=1
	if not valid:
		failed+=1
		print("FAIL ",msg)

func place(plane,jp:bool):
	plane.state="air"
	plane.p=Vector3(0,1600,0)
	plane.brakes=false
	plane.gear=0
	plane.gear_cmd=0
	plane.flaps=0
	plane.flap_cmd=0
	plane.power=1
	plane.speed=115
	plane.japanese=jp
	plane.vel=plane.forward()*plane.speed
	plane.attitude()

func begin(jp:=false):
	guidance=false
	f=Flight.new()
	f.respot(home)
	place(f,jp)
	pointer=Pointer.new(self)

func advance(x:=0.0,y:=0.0):
	var axes:Vector2=pointer.step(D,Vector2(x,y),0.0)
	f.step(D,home,0,axes.x,0,-axes.y,true,false)

func run():
	begin()
	pointer.point(deg_to_rad(5)/0.00168,0)
	var peak:=0.0
	for i in 360:
		advance()
		peak=maxf(peak,absf(f.bank))
	check(not pointer.active and peak<deg_to_rad(12) and absf(rad_to_deg(f.heading)-5)<0.4,"small mouse correction")
	begin()
	pointer.point(920,-20)
	for i in 180:advance()
	check(not pointer.active and not f.manual_flight,"one sweep is a point command")
	begin()
	for i in 650:
		pointer.point(1,0)
		advance()
	check(not pointer.active and not f.manual_flight,"slow target tracking")
	begin()
	for i in 60:advance(0.8)
	check(not f.manual_flight and f.bank>0.2,"ordinary turn")
	for i in 120:advance()
	check(absf(f.bank)<0.1,"ordinary turn levels")
	begin()
	for i in 290:advance(0.25)
	check(not pointer.active,"partial stick")
	for jp in [false,true]:
		for side in [-1.0,1.0]:
			for mouse in [false,true]:
				begin(jp)
				var rotation:=0.0
				var inverted:=false
				var continuous:=true
				for i in 900:
					if mouse:pointer.point(side*9.0,0)
					var last:Basis=f.body
					advance(0 if mouse else side*0.8)
					inverted=inverted or f.body.y.y< -0.94
					continuous=continuous and last.y.dot(f.body.y)>0.992
					rotation+=side*D*f.roll_rate
				var label:="%s %s %d"%["JP" if jp else "US","mouse" if mouse else "stick",side]
				print(label," roll ",roundi(rad_to_deg(rotation))," altitude ",roundi(f.p.y))
				check(inverted and rotation>TAU*1.75,label+" sustained rotation")
				check(continuous and f.state=="air" and f.p.y>1200,label+" continuity")
				for i in 390:advance()
				check(not pointer.active and not f.manual_flight and absf(f.bank)<0.12,label+" release")
	begin()
	for i in 155:advance(0.8)
	pointer.point(-40,-85)
	for i in 380:advance()
	check(not pointer.active and f.pitch>0.07,"pitch aim through a roll")
	begin()
	for i in 220:advance(-0.8)
	pointer.level()
	for i in 360:advance(-0.8)
	check(not pointer.active and absf(f.bank)<0.02,"level command suppresses held input")
	for i in 60:advance()
	check(not pointer.active and absf(f.pitch)<0.01,"level command")
	for gain in [0.30,1.60]:
		begin()
		controls.pad_gain=gain
		var peak_angle:=0.0
		for i in 1400:
			advance(-gain)
			peak_angle-=f.roll_rate*D
		check(peak_angle>TAU,"minimum and maximum pad gain can finish a full roll")
		for i in 340:advance()
		check(not pointer.active and absf(f.bank)<0.12,"extreme gain release")
	controls.pad_gain=0.3
	controls.key_gain=0.3
	controls.roll_gain=0.3
	for mouse in [false,true]:
		begin()
		for i in 120:
			if mouse:pointer.point(12.0*0.09,0,0.09)
			advance(0.0 if mouse else 0.09)
		check(pointer.active and f.manual_flight and f.roll_rate>0 and f.roll_rate<0.25,"minimum device and roll gains still permit a slow roll")
		for i in 360:advance()
		check(not pointer.active and absf(f.bank)<0.12,"minimum combined gains allow recovery")
	controls.erase("roll_gain")
	controls.key_gain=0.8
	controls.pad_gain=0.8
	begin()
	f.set_manual(true)
	pointer.point(-12,-12)
	for i in 200:advance(0.8)
	check(f.manual_flight and not pointer.active,"manual mode untouched")
	begin()
	guidance=true
	for i in 240:advance(0.8)
	check(not pointer.active and not f.manual_flight,"approach director unaffected")
	for mode in ["air","fleet"]:round_trip(mode)
	print("POINTER ROLL ",checks-failed," / ",checks)
	quit(int(failed>0))

func round_trip(kind:String):
	var room=Match.new(kind)
	var a=room.players[room.join(101,0)]
	for seat in room.players.values():
		if seat.bot:seat.f.state="queued"
	begin()
	place(a.f,false)
	f.ammo=a.f.ammo.duplicate()
	var seen:=false
	var accepted:=true
	for i in 700:
		var x:=0.8 if i<415 else 0.0
		var axes:Vector2=pointer.step(D,Vector2(x,0),0)
		if i%2==0:
			var packet:=[0,a.seq+1,a.generation,f.target_h,f.target_p,f.power,axes.x,0,-axes.y,1,0,
				f.gear_cmd,f.flap_cmd,f.hook_cmd,0,0,0,0,a.loadout,0,0,int(f.manual_flight)]
			accepted=room.control(a.id,packet) and accepted
		f.step(D,home,0,axes.x,0,-axes.y,true,false)
		room.step(D)
		if not seen and a.f.manual_flight and a.f.track.y.y< -0.90:
			var snap:=Wire.decode(Wire.snapshot(room))
			var p=snap.planes[a.id-1]
			seen=p.manual and Wire.track_basis(p.q).y.y< -0.88 and Wire.valid_world(snap,room.tick,kind)
	check(accepted and seen,kind+" network inversion")
	check(not a.f.manual_flight and not pointer.active and absf(a.f.bank)<0.16,kind+" server accepted rollout")
