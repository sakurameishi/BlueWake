extends SceneTree
const Flight=preload("res://flight.gd")
const Room=preload("res://net_match.gd")
const DT:=1.0/60.0
class Base:
	var pos:=Vector3(800,0,1200)
	var vel:=Vector3.ZERO
	var sinking:=false
	func usable()->bool:return true

var f
var home
var count:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	count+=1
	if not ok:
		failures+=1
		print("FAIL ",label)

func setup(runway:bool,light:bool,jp:=false):
	home=Base.new()
	if not runway:home.vel=Vector3.FORWARD*11
	f=Flight.new()
	f.runway=runway
	f.japanese=jp
	f.respot(home)
	f.ammo=(Flight.RUNWAY_AMMO if light else Flight.FULL).duplicate()
	f.power=1
	f.operate(KEY_B,home)

func tick(pull:=0.0,assist:=false):
	home.pos+=home.vel*DT
	f.step(DT,home,0,0,0,pull,false,false,assist)

func lift(runway:bool,light:bool,jp:bool,mode:String):
	setup(runway,light,jp)
	var name:="%s %s %s %s"%["airport" if runway else "ship","light" if light else "full","JP" if jp else "US",mode]
	var pull:=0.0
	match mode:
		"stick":pull=0.09 # minimum device gain times minimum pitch gain
		"keyboard":pull=0.8
		"pointer":f.point(0,-120)
		"preloaded":pull=1.6
	var start:float=f.p.z-home.pos.z
	var requested:float=f.rotation_speed()
	var previous:=0.0
	var elapsed:=0.0
	while f.state=="deck" and elapsed<16:
		previous=f.speed
		tick(pull)
		elapsed+=DT
	var z:float=f.p.z-home.pos.z
	var remaining:float=z+(Flight.RUNWAY_HALF_LENGTH if runway else 127.0)
	print(name," t=%.2f v=%.1f km/h roll=%.1f m remaining=%.1f m"%[elapsed,f.speed*3.6,start-z,remaining])
	check(previous<requested and f.speed>=requested and f.state=="air" and f.launches==1,name+" waits for rotation airspeed")
	check(remaining>80 and f.pitch>0 and f.target_p>=0.115 and f.vel.y>0,name+" climbs before end")
	check(f.pitch_cmd>0,name+" elevator responds")
	var y0:float=f.p.y
	var peak:=0.0
	if mode=="preloaded":f.set_manual(true)
	for i in 120:
		tick()
		peak=maxf(peak,f.stall)
	check(peak<0.15,name+" no transient stall on stick release")
	check(f.state=="air" and f.p.y>y0+4 and f.launches==1,name+" departure clear")

func no_pull(runway:bool):
	setup(runway,runway)
	f.brakes=true
	for i in 240:tick(0.8)
	check(f.state=="deck" and f.ground_v==0 and f.pitch_cmd>0.5,"ground control check with brakes")
	f.brakes=false
	f.target_p=0.06
	for i in 1500:
		if f.state!="deck":break
		tick()
	check(f.launches==0,"released stick and small pointer elevation cannot launch")
	if runway:
		check(f.state=="dead" and f.reason=="冲出跑道" and f.p.z-home.pos.z < -Flight.RUNWAY_HALF_LENGTH,"unrotated runway overrun")
	else:
		check(f.state=="air" and f.p.z-home.pos.z < -127 and f.p.y>17 and f.vel.y<=0,"horizontal departure from the bow")
		for i in 240:
			tick()
			if f.state=="dead":break
		check(f.state=="dead" and f.p.y<=1.35 and f.launches==0,"impact only at sea level")

func off_bow(direct:bool,rescue:bool):
	setup(false,false)
	for i in 660:
		tick()
		if f.state!="deck":break
	if direct:f.set_manual(true)
	var y0:float=f.p.y
	for i in 30:tick()
	check(f.state=="air" and f.vel.y<0 and f.p.y<y0 and f.p.y>14,"time to recover after leaving the bow")
	var lowest:float=f.p.y
	if rescue and not direct:f.point(0,-120)
	for i in 210:
		var pull:float=f.progressive_pull(0.42,i*DT) if direct and rescue and i<72 else 0.0
		tick(pull)
		lowest=minf(lowest,f.p.y)
		if f.state=="dead":break
	print("off-bow direct=",direct," rescued=",rescue," minimum y=%.2f final y=%.2f"%[lowest,f.p.y])
	if rescue:
		check(f.state=="air" and f.p.y>y0 and f.launches==1,"late pull recovers without teleporting")
		check(lowest<y0-0.6 and lowest>1.35,"inertia continues during recovery")
	else:
		check(f.state=="dead" and f.p.y<=1.35 and f.launches==0,"uncommanded departure hits water")
		f.respot(home)
		f.power=1
		f.brakes=false
		for i in 600:
			tick(0.8)
			if f.state=="air":break
		check(f.state=="air" and f.launches==1 and f.vel.y>0,"replacement does not inherit bow drop")

func input_timeout(kind:String):
	# Local match only. Advance past rotation speed without a fresh pilot
	# packet, then send a low-sensitivity pull through the actual channel.
	var room=Room.new(kind)
	var seat=room.players[room.join(101,0)]
	var plane=seat.f
	var base=room.combat.ships[seat.team]
	var cmd:=[0,1,seat.generation,0.0,0.16,1.0,0,0,0,0,0,1,1,0,0,0,0,0,seat.loadout,0,0,0]
	check(room.control(seat.id,cmd.duplicate()),kind+" accepted pointer before timeout")
	for i in 500:
		base.pos+=base.vel*DT
		room._human(seat,DT)
		if plane.speed>plane.rotation_speed()+2.0:break
	check(plane.state=="deck" and plane.speed>plane.rotation_speed() and plane.launches==0,kind+" stale pointer cannot rotate")
	cmd[1]=2
	cmd[4]=0.0
	cmd[8]=0.09
	check(room.control(seat.id,cmd),kind+" accepted new pitch input")
	base.pos+=base.vel*DT
	room._human(seat,DT)
	check(plane.state=="air" and plane.launches==1 and plane.vel.y>0,kind+" fresh input permits rotation")

func runway_braking(assisted:bool):
	setup(true,true)
	f.state="air"
	f.p=home.pos+Vector3(0,Flight.HEIGHT+0.35,300)
	f.speed=53.0
	f.pitch=-0.057
	f.target_p=f.pitch
	f.power=0.3
	f.attitude()
	for i in 45:
		tick(0,assisted)
		if f.state!="air":break
	var cue:="自动刹车" if assisted else "按住轮刹"
	check(f.state=="rollout" and f.message.contains(cue),"runway touchdown cue: "+cue)

func run():
	for assisted in [false,true]:runway_braking(assisted)
	for runway in [false,true]:
		input_timeout("air" if runway else "fleet")
		for light in [false,true]:
			for jp in [false,true]:
				for mode in ["keyboard","stick","pointer","preloaded"]:lift(runway,light,jp,mode)
		no_pull(runway)
		setup(runway,false)
		var vs:float=f.rotation_speed()
		f.flaps=0
		f.flap_cmd=0
		check(f.rotation_speed()>vs+5,"clean wing requires higher rotation speed")
		vs=f.rotation_speed()
		f.hp.left=0.4
		check(f.rotation_speed()>vs,"damaged wing requires higher rotation speed")
		setup(runway,false)
		f.power=0.3
		for i in 3100:
			tick(0.8)
			if f.state=="dead":break
		check(f.state=="dead" and f.launches==0 and (runway or f.p.y<=1.35),"early pull cannot rescue insufficient power")
		setup(runway,false)
		f.state="rollout"
		f.p.z=home.pos.z+30
		f.ground_v=55.0+home.vel.z
		f.speed=55
		f.power=0.28
		tick()
		check(f.state=="rollout","normal landing cannot launch at approach speed")
		tick(0,true)
		check(f.state=="rollout","assisted landing waits for a go-around command")
		f.power=1
		tick()
		check(f.state=="air" and f.launches==1,"full throttle go-around")
	for direct in [true,false]:
		for rescue in [true,false]:off_bow(direct,rescue)
	print("MANUAL LAUNCH ",count-failures," / ",count)
	quit(int(failures>0))
