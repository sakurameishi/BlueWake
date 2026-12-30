extends SceneTree
# Uses only Flight and the airport contract, like the standalone server.
const Flight=preload("res://flight.gd")
const DT:=1.0/60

class Base:
	var pos:=Vector3(900,0,5000)
	var vel:=Vector3.ZERO
	var sinking:=false
	var active:=true
	func usable()->bool: return active and not sinking

var base:=Base.new()
var checks:=0
var failures:=0

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",what)

func fly(f,boost:=false,brake:=false):
	f.step(DT,base,0,0,0,0,boost,brake)

func approach(x:float,z:float):
	var f=Flight.new()
	f.runway=true
	f.respot(base)
	f.state="air"
	f.launches=1
	f.brakes=false
	f.p=base.pos+Vector3(x,Flight.HEIGHT+0.36,z)
	f.speed=53
	f.pitch=-0.057
	f.target_p=f.pitch
	f.power=0.36
	f.ammo.gun=12
	f.ammo.rocket=1
	f.fuel=0.5
	f.hp.guns=0.45
	f.aces=2
	f.operate(KEY_H,base)
	f.attitude()
	return f

func departure(jp:bool):
	var f=Flight.new()
	f.runway=true
	f.japanese=jp
	f.respot(base)
	var start:Vector3=f.p
	check(f.state=="deck" and f.brakes and f.vel==Vector3.ZERO and start==base.pos+Vector3(0,Flight.HEIGHT,525),"stationary runway start")
	check(f.ammo.gun==720 and f.ammo.rocket==4 and not f.ammo.bomb and not f.ammo.torpedo,"fighter loadout")
	for i in 120: fly(f,true)
	check(f.brakes and f.p==start and f.ground_v==0,"locked brakes")
	f.operate(KEY_B,base)
	for i in 960:
		var pull:=0.8 if f.speed>=f.rotation_speed() else 0.0
		f.step(DT,base,0,0,0,pull,true,false)
		if f.state!="deck": break
	check(f.state=="air" and f.launches==1 and f.speed>=50 and start.z-f.p.z>100 and f.p.z>base.pos.z-630,"accelerate down the runway before rotation")
	for i in 180: fly(f,true)
	check(f.state=="air" and f.p.y>start.y+8,"climb out over the field")

func landing():
	var f=approach(28,154)
	var reached:=false
	for i in 80:
		fly(f)
		if f.state=="rollout": reached=true
	check(reached and f.state=="rollout" and f.cable==-1 and f.hook==0 and f.p.z-base.pos.z<99,"no island collision or wire capture")
	check(not f.begin_service(base) and f.ammo.gun==12,"no touch-and-go supply")
	var travelled:float=f.p.z
	for i in 480:
		fly(f,false,true)
		if f.state!="rollout": break
	check(f.state=="parked" and f.brakes and f.recoveries==1 and f.cable==-1 and f.ground_v==0 and travelled-f.p.z>90,"sustained braking to a full stop")
	check(f.begin_service(base),"runway stop permits exchange")
	for i in 59: fly(f)
	check(f.state=="service" and f.ammo.gun==12 and f.hp.guns<1,"no early exchange")
	fly(f)
	check(f.state=="deck" and f.ammo==Flight.RUNWAY_AMMO and f.fuel==1 and f.hp==Flight.HEALTH and f.hook==0,"new fighter after one second")
	check(f.recoveries==1 and f.launches==1 and f.aces==2 and f.p==base.pos+Vector3(0,Flight.HEIGHT,525),"pilot and base preserved")

func rejected():
	for kind in ["grass","short","overrun","gear","yaw","hard","base"]:
		var f=approach(37 if kind=="grass" else 0,685 if kind=="short" else (-599 if kind=="overrun" else 360))
		match kind:
			"gear":
				f.gear=0
				f.gear_cmd=0
			"yaw":
				f.heading=0.25
				f.target_h=f.heading
			"hard":
				f.pitch=-0.18
				f.target_p=f.pitch
			"base": base.active=false
		for i in 110:
			fly(f,false,true)
			if f.state=="dead": break
		check(f.state=="dead" and f.recoveries==0 and not f.begin_service(base) and f.ammo.gun==12,"rejected "+kind)
		base.active=true
	var escape=approach(0,300)
	for i in 30: fly(escape)
	check(escape.state=="rollout","go-around starts on the runway")
	for i in 60:
		fly(escape,true)
		if escape.state=="air": break
	check(escape.state=="air" and escape.launches==2 and not escape.recoveries and escape.ammo.gun==12,"full-throttle go-around")
	var water=approach(225,0)
	for i in 60: fly(water)
	check(water.state=="air" and water.p.y<Flight.DECK_Y,"sea outside airport")

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	departure(false)
	departure(true)
	landing()
	rejected()
	print("RUNWAY ",checks-failures," / ",checks)
	quit(int(failures>0))
