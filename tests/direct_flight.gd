extends SceneTree
const Drive=preload("res://direct_flight.gd")
const Flight=preload("res://flight.gd")
const Pointer=preload("res://pointer_roll.gd")
const Match=preload("res://net_match.gd")
const Wire=preload("res://net_protocol.gd")
const D:=1.0/60
var f
var drive
var pointer
var guidance:=false
var controls:={"key_gain":0.8,"pad_gain":0.8}
var checks:=0
var failed:=0
var home:={"pos":Vector3.ZERO,"sinking":false,"vel":Vector3.FORWARD*11}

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

func setup(jp:=false,bank:=0.0,pitch:=0.0,speed:=115.0):
	f=Flight.new()
	f.respot(home)
	f.state="air"
	f.japanese=jp
	f.p=Vector3(0,1750,0)
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.brakes=false
	f.power=0.85
	f.rpm=0.85
	f.speed=speed
	f.bank=bank
	f.pitch=pitch
	f.vel=f.forward()*speed
	f.attitude()
	guidance=false
	pointer=Pointer.new(self)
	drive=Drive.new(self)
	drive.reset(true)

func fly(x:=0.0,pull:=0.0,yaw:=0.0,boost:=false):
	var axes:Vector2=drive.step(D,Vector2(x,-pull),yaw)
	if not drive.active:axes=pointer.step(D,axes,yaw)
	f.step(D,home,0,axes.x,yaw,-axes.y,boost,false)

func recovery(jp:bool,bank:float,pitch:float,speed:float):
	setup(jp,bank,pitch,speed)
	var p:Vector3=f.p
	drive.level()
	check(f.p==p and f.pitch==pitch and f.bank==bank and drive.leveling,"level input alone cannot move plane")
	var t:=0.0
	var peak_step:=0.0
	while drive.leveling and t<15.0:
		var up:Vector3=f.body.y
		fly()
		if t>0:peak_step=maxf(peak_step,up.angle_to(f.body.y))
		t+=D
	var label:="%s bank %.1f pitch %.1f v %.0f"%["JP" if jp else "US",bank,pitch,speed]
	print(label," time ",snappedf(t,0.01)," residual ",Vector2(f.bank,f.pitch)," v ",roundi(f.speed))
	check(t<13.0 and absf(f.bank)<0.012 and absf(f.pitch)<0.008 and not drive.leveling,label+" recovery")
	check(peak_step<0.09 and drive.active and f.manual_flight and f.state=="air",label+" controls remain direct")

func maneuver(jp:bool,kind:int):
	setup(jp,0,0,140.0 if kind==1 else 122.0)
	f.ammo=Flight.RUNWAY_AMMO.duplicate()
	var inverted:=false
	var end:=1380 if kind==1 else (78+(294 if jp else 324) if kind==2 else 78+(264 if jp else 294))
	for i in end+60:
		var pull:bool=i<end and ((i<360 or i>=840) if kind==1 else (i<78 or kind==3))
		fly(0.8 if i>=78 and i<end and kind!=1 else 0.0,0.8 if pull else 0.0,0,kind==1 and i<end)
		inverted=inverted or f.track.y.y< -0.8
	print("maneuver ",jp," ",kind," final ",Vector2(f.bank,f.pitch)," m ",roundi(f.p.y))
	check(inverted and f.track.y.y>0.94 and f.state=="air" and drive.active and not drive.leveling,"full manual sequence "+str(kind))

func network(kind:String):
	var room=Match.new(kind)
	var a=room.players[room.join(101,0)]
	for seat in room.players.values():
		if seat.bot:seat.f.state="queued"
	setup()
	f.ammo=a.f.ammo.duplicate()
	a.f.state="air"
	a.f.p=f.p
	a.f.speed=f.speed
	a.f.power=f.power
	a.f.brakes=false
	a.f.gear=0
	a.f.gear_cmd=0
	a.f.flaps=0
	a.f.flap_cmd=0
	a.f.vel=f.vel
	a.f.attitude()
	var inverted:=false
	var accepted:=true
	var commanded:=false
	for i in 640:
		if inverted and not commanded:
			drive.level()
			commanded=true
		var axes:Vector2=drive.step(D,Vector2(0.8 if not commanded else 0.0,0),0)
		if i%2==0:
			var packet:=[0,a.seq+1,a.generation,f.target_h,f.target_p,f.power,axes.x,0,-axes.y,1,0,
				f.gear_cmd,f.flap_cmd,f.hook_cmd,0,0,0,0,a.loadout,0,0,int(f.manual_flight)]
			accepted=room.control(a.id,packet) and accepted
		f.step(D,home,0,axes.x,0,-axes.y,true,false)
		room.step(D)
		if not inverted and a.f.manual_flight and a.f.track.y.y< -0.94:
			var snap:=Wire.decode(Wire.snapshot(room))
			var p=snap.planes[a.id-1]
			inverted=p.manual and Wire.track_basis(p.q).y.y< -0.92 and Wire.valid_world(snap,room.tick,kind)
	check(accepted and inverted,kind+" inverted snapshot")
	check(a.f.manual_flight and drive.active and not drive.leveling and a.f.track.y.y>0.99,kind+" recovery over normal input channel")

func run():
	setup()
	f.respot(home)
	f.power=1
	f.operate(KEY_B,home)
	for i in 800:
		if f.state=="air":break
		fly()
	check(f.state=="air" and not f.manual_flight,"engage only after liftoff")
	var previous:String=f.message
	fly()
	check(drive.active and f.manual_flight and previous==f.message,"preserve departure warning")
	check(drive.toggle() and not drive.active and not f.manual_flight,"direct to pointer")
	for i in 84:fly(0.8)
	check(pointer.active and f.manual_flight,"pointer retains roll gesture")
	check(drive.toggle() and drive.active and not pointer.active and f.manual_flight,"take over pointer roll")
	drive.level()
	fly()
	check(drive.leveling,"level triggered")
	fly(0.0,-0.8)
	check(not drive.leveling and f.pitch_cmd<0.0,"push interrupts recovery")
	drive.level()
	fly(0.0,0.0,0.8)
	check(not drive.leveling,"pedal interrupts recovery")
	drive.level()
	var before:float=f.roll_cmd
	fly(-0.8)
	check(not drive.leveling and f.roll_cmd<before,"roll interrupts recovery")
	drive.level()
	f.state="queued"
	check(drive.step(D,Vector2.ZERO,0)==Vector2.ZERO and not drive.leveling,"queued")
	drive.reset(false)
	check(not drive.active and not drive.leveling,"replacement reset")
	setup(false,PI,0)
	fly()
	check(not drive.toggle() and drive.active and f.manual_flight,"unsafe pointer handover refused")
	setup(false,0,0,43.0)
	for i in 120:fly(0,0.8)
	check(f.stall>0.4 and f.p.y<1750,"low speed over-pull still stalls")
	setup()
	f.hp.left=0.4
	for i in 90:fly()
	check(absf(f.bank)>0.15,"wing damage still rolls aircraft")
	for jp in [false,true]:
		for direction in [-1.0,1.0]:
			setup(jp)
			for i in 42:fly(0.8*direction)
			var start:float=f.bank
			var rate:float=f.roll_rate
			fly()
			check(f.bank*direction>start*direction and absf(f.roll_rate)<=absf(rate),"roll inertia")
			for i in 32:fly()
			var settled:float=f.bank
			var alt:float=f.p.y
			for i in 95:fly()
			print("release ",jp," ",direction," ",rad_to_deg(start)," -> ",rad_to_deg(settled)," -> ",rad_to_deg(f.bank))
			check(absf(f.roll_rate)<0.01 and absf(f.bank-settled)<0.04 and direction*f.bank>0.38,"bank persists")
			check(f.p.y<alt and direction*f.heading>0.04,"gravity and turning lift still resolved")
		for test in [[0.85,0.48,110.0],[-1.32,-0.6,145.0],[PI,0.0,115.0],[2.6,1.15,110.0],[-1.05,-1.37,135.0],[0.4,0.05,58.0],[0.0,PI*0.5,95.0],[0.0,-PI*0.5,115.0]]:
			recovery(jp,test[0],test[1],test[2])
		for kind in [1,2,3]:maneuver(jp,kind)
	for kind in ["air","fleet"]:network(kind)
	print("DIRECT FLIGHT ",checks-failed," / ",checks)
	quit(int(failed>0))
