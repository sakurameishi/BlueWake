extends SceneTree
const Flight=preload("res://flight.gd")
const Approach=preload("res://approach.gd")
const DT:=1.0/60.0

class Base:
	var pos:=Vector3(800,0,1200)
	var vel:=Vector3.ZERO
	var sinking:=false
	func usable()->bool:return true

class Harness:
	var home:=Base.new()
	var f:=Flight.new()
	var guidance:=true
	func landing_base():return home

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

func cycle(model:int,slot:int,jp:bool,land:bool,runway:bool):
	var g:=Harness.new()
	var ap:=Approach.new(g)
	var airfield:=runway and not land
	if not runway:g.home.vel=Vector3.FORWARD*11
	var f=g.f
	f.variant=model
	f.runway=runway
	f.japanese=jp
	f.respot(g.home)
	var label:="%s %d jp=%s land=%s runway=%s"%[Flight.VARIANTS[model],slot,jp,land,runway]
	check(f.variant==model and f.ammo==Flight.stores(model,0,false,runway),label+" respot")
	var ammo:=Flight.stores(model,slot,land,airfield)
	check(ammo.gun>0 and ammo.gun<=720 and ammo.rocket<=8 and ammo.torpedo<=1 and ammo.bomb<=4,label+" capacity")
	check(not Flight.store_name(model,slot,land,airfield).is_empty(),label+" name")
	if land or model==1:check(ammo.torpedo==0,label+" no torpedo")
	if airfield:check(ammo==Flight.RUNWAY_AMMO,label+" air combat")
	f.ammo=ammo
	f.power=1
	f.operate(KEY_B,g.home)
	for i in 900:
		g.home.pos+=g.home.vel*DT
		f.step(DT,g.home,0,0,0,0.85,false,false)
		if f.state!="deck":break
	check(f.state=="air" and f.launches==1 and f.speed>=f.rotation_speed() and f.vel.y>0,label+" takeoff")
	for i in 120:
		g.home.pos+=g.home.vel*DT
		f.step(DT,g.home,0,0,0,0,false,false)
	check(f.p.y>Flight.HEIGHT+4 and f.state=="air" and f.stall<0.15,label+" climb")
	# Reposition at the approach gate with the undercarriage retracted.
	f.respot(g.home,true)
	f.ammo=ammo
	f.p=ap.point()+Vector3(15,0,0)
	f.pitch=0
	f.speed=65
	f.vel=f.forward()*f.speed
	f.flaps=0
	f.gear=0
	f.hook=0
	f.attitude()
	check(ap._reason().is_empty(),label+" approach gate")
	for i in 3200:
		ap.update(DT)
		if ap.going_around:break
		g.home.pos+=g.home.vel*DT
		f.step(DT,g.home,0,0,0,0,false,ap.wheel_brake(),g.guidance)
		ap.after_step()
		if f.state in ["parked","dead"]:break
	check(f.state=="parked" and f.recoveries==1 and (runway or f.cable>=0),label+" landing "+f.state+" "+f.reason)

func unrotated(model:int,runway:bool):
	var home:=Base.new()
	if not runway:home.vel=Vector3.FORWARD*11
	var f:=Flight.new()
	f.variant=model
	f.runway=runway
	f.respot(home)
	f.power=1
	f.operate(KEY_B,home)
	for i in 1500:
		home.pos+=home.vel*DT
		f.step(DT,home,0,0,0,0,false,false)
		if f.state=="dead":break
	check(f.launches==0 and f.state=="dead","cannot take off without rotating")

func figures(model:int,manual:bool)->Vector3:
	var home:=Base.new()
	var f:=Flight.new()
	f.variant=model
	f.respot(home,true)
	f.p.y=1500
	f.pitch=0
	f.target_p=0
	f.power=1
	f.speed=100
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.hook=0
	f.hook_cmd=0
	f.ammo={"gun":480,"rocket":0,"bomb":0,"torpedo":0}
	f.attitude()
	f.set_manual(manual)
	var vs:=f.stall_speed()
	for i in 3600:f.step(DT,home,0,0,0,0,false,false)
	var top:=f.speed
	for i in 34:f.step(DT,home,0,1,0,0,false,false)
	print(Flight.VARIANTS[model]," direct=",manual," clean stall=%.1f km/h level=%.1f km/h bank=%.1f deg"%[vs*3.6,top*3.6,rad_to_deg(f.bank)])
	return Vector3(vs,top,absf(f.bank))

func run():
	check(Flight.stores(0,0)==Flight.FULL,"original fighter")
	check(Flight.stores(1,0).bomb==4 and Flight.stores(2,0).torpedo==1,"role loadouts")
	for n in range(1,5):
		var rack:=Flight.bomb_port(n)
		check((rack.x<0)==(n%2==0) and (absf(rack.x)>3)==(n>2),"release order")
	for model in 3:
		for runway in [true,false]:unrotated(model,runway)
		var f:=Flight.new()
		f.variant=model
		f.respot(Base.new())
		var full:=f.rotation_speed()
		if model==1:f.ammo.bomb-=1
		else:f.ammo.torpedo-=1
		check(f.rotation_speed()<full and f.ammo!=Flight.stores(model,0),"release reduces wing loading")
	for jp in [false,true]:
		for model in 3:
			for slot in 3:
				cycle(model,slot,jp,false,false)
				cycle(model,slot,jp,true,false)
				cycle(model,slot,jp,false,true)
				cycle(model,slot,jp,true,true)
	for manual in [false,true]:
		var prev:=figures(0,manual)
		for model in [1,2]:
			var next:=figures(model,manual)
			check(prev.x<next.x and prev.y>next.y and prev.z>next.z and next.z>0,"handling progressively heavier")
			prev=next
	print("AIRCRAFT PHYSICS ",count-failures,"/",count)
	quit(1 if failures else 0)
