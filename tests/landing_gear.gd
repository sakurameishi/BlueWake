extends SceneTree
# Check the meshes in aircraft and deck coordinates, including the moving
# carrier. A wheel that follows the aircraft without turning must fail.
const Game=preload("res://game.gd")
const Flight=preload("res://flight.gd")
const DT:=1.0/60.0
const REST:=Vector3(0.11,0.11,0.065)
var g
var side:=""
var tests:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	tests+=1
	if not ok:
		failed+=1
		print("FAIL ",side," ",label)

func run():
	g=Game.new()
	g.headless=true
	g.sim_only=true
	root.add_child(g)
	for jp in [false,true]:
		g.japanese=jp
		side="JP" if jp else "US"
		seed(27)
		g.restart(true)
		if not g.aircraft.has_method("set_undercarriage"):
			check(false,"missing moving undercarriage")
			continue
		check(g.aircraft.japanese==jp and g.aircraft._wheels.size()==3,"three independent wheels")
		launch()
		cycle()
		one_wheel_first(0 if jp else 1)
		approach()
		probe_crossing("valid",1.0,0.0,0.0,1.0,true)
		probe_crossing("half down",0.5,0.0,0.0,1.0,false)
		probe_crossing("short of lock",0.95,0.0,0.0,1.0,false)
		probe_crossing("past roller",1.0,Flight.PURCHASE_X+0.7,0.0,1.0,false)
		probe_crossing("above cable",1.0,0.0,1.5,1.0,false)
		probe_crossing("damaged hook",1.0,0.0,0.0,0.0,false)
		await process_frame
	g.queue_free()
	await process_frame
	print("LANDING GEAR ",tests-failed," / ",tests)
	quit(0 if failed==0 else 1)

func advance(n:int):
	for i in n: g.simulate(DT)

func wheel_frame(i:int)->Transform3D:
	return g.aircraft.global_transform.affine_inverse()*g.aircraft._wheels[i].global_transform

func rolling()->bool:
	for i in 3:
		var wheel:=wheel_frame(i)
		var axle:Vector3=Flight.AXLES[i]+Vector3.UP*g.f.strut[i]
		if wheel.origin.distance_to(axle)>0.004: return false
		var marker:=Vector3.UP.rotated(Vector3.RIGHT,-g.f.wheel_angle[i])
		if marker.dot(wheel.basis.y)<0.9999 or wheel.basis.x.x<0.9999: return false
	return true

# Test actual tread vertices, not just the nominal radius or an axle proxy.
func clearance(node:MeshInstance3D)->float:
	var local:Transform3D=g.world.global_transform.affine_inverse()*node.global_transform
	var low:=INF
	var vertices:PackedVector3Array=node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for v in vertices:
		low=minf(low,(local*v).y)
	return low-g.home.pos.y-Flight.DECK_Y

func planted(phase:String):
	for i in 3:
		var tyre:MeshInstance3D=g.aircraft._wheels[i]
		var gap:=clearance(tyre)
		check(tyre.is_visible_in_tree() and absf(gap)<0.009,phase+" wheel %d gap %.4f m" % [i,gap])

func launch():
	var f=g.f
	f.respot(g.home)
	g.sync_model()
	advance(24)
	check(f.speed>5 and f.wheel_angle.is_zero_approx() and f.wheel_speed.is_zero_approx(),
			"ship motion alone cannot turn the tyres")
	check(f.strut.distance_to(REST)<0.007 and rolling(),"static oleo load")
	planted("static")
	g.flight_key(KEY_B)
	var sampled:=false
	for tick in 720:
		var pull:=0.8 if f.speed>=f.rotation_speed() else 0.0
		g.simulate(DT,0,0,0,pull,true)
		if f.state!="deck": break
		if not sampled and f.ground_v>18:
			sampled=true
			planted("takeoff roll")
			var old:=wheel_frame(0).basis
			g.simulate(DT,0,0,0,0,true)
			var angle:=old.y.signed_angle_to(wheel_frame(0).basis.y,old.x)
			check(angle<0 and rolling(),"forward rotation about the axle")
			for i in 3:
				check(absf(f.wheel_speed[i]*Flight.RADII[i]-f.ground_v)<1.5,
						"wheel %d matches deck-relative velocity" % i)
	check(sampled and f.state=="air" and f.wheel_speed.x>0,"residual spin at liftoff")
	var coast:float=f.wheel_speed.x
	advance(35)
	check(f.wheel_speed.x<coast and f.strut.length()<0.01,"coast and unload after liftoff")

func cycle():
	var f=g.f
	f.respot(g.home,true)
	g.sync_model()
	var deployed:Vector3=g.aircraft.to_local(g.aircraft._hook.to_global(Flight.HOOK_EYE))
	g.flight_key(KEY_G)
	g.flight_key(KEY_H)
	advance(34)
	var middle:Vector3=g.aircraft.to_local(g.aircraft._hook.to_global(Flight.HOOK_EYE))
	advance(28)
	for i in 3:
		var frame:=wheel_frame(i)
		check(g.aircraft._wheels[i].is_visible_in_tree() and frame.origin.distance_to(Flight.AXLES[i])>0.15,
				"wheel %d traverses an arc" % i)
	check(wheel_frame(0).basis.x.y*wheel_frame(1).basis.x.y<0,"main legs fold in opposite directions")
	advance(75)
	var raised:Vector3=g.aircraft.to_local(g.aircraft._hook.to_global(Flight.HOOK_EYE))
	check(raised.y>middle.y and middle.y>deployed.y and raised.y-deployed.y>0.7,"tailhook travels up")
	for tyre in g.aircraft._wheels:
		check(not tyre.is_visible_in_tree(),"wheel enclosed when retracted")
	g.flight_key(KEY_G)
	g.flight_key(KEY_H)
	advance(137)
	check(f.gear==1 and rolling() and f.strut.length()<0.01,"extended wheels unloaded in flight")
	var lowered:Vector3=g.aircraft.to_local(g.aircraft._hook.to_global(Flight.HOOK_EYE))
	check(lowered.distance_to(deployed)<0.005,"hook returns to full extension")

# Approach in a shallow bank. The low tyre must touch first, without a
# single-frame jump to level attitude or both wheels spinning in mid-air.
func one_wheel_first(low:int):
	var f=g.f
	f.respot(g.home,true)
	f.p=g.home.pos+Vector3(0,Flight.HEIGHT+0.4,107)
	f.bank=-0.11 if low==0 else 0.11
	f.attitude()
	g.sync_model()
	var before:Basis=f.body
	for tick in 16:
		before=f.body
		g.simulate(DT)
		if f.state!="air": break
	var high:=1-low
	var gap:=clearance(g.aircraft._wheels[low])
	var other:=clearance(g.aircraft._wheels[high])
	check(f.state=="rollout" and absf(gap)<0.009 and other>0.15,"low main touches first in bank")
	check(f.wheel_speed[low]>0 and f.wheel_speed[high]==0 and f.strut[low]>0 and f.strut[high]==0,
			"only the loaded main spins up and compresses")
	check(before.y.angle_to(g.aircraft.basis.y)<0.025 and absf(g.aircraft.basis.x.y)>0.06,
			"first contact preserves approach attitude")
	advance(26)
	check(f.strut.x>0 and f.strut.y>0 and absf(g.aircraft.basis.x.y)<0.01 and rolling(),
			"opposite main settles onto deck")

# The tip should sit inside a real open jaw. Probe both arms of the bent
# wire against the metal triangles as the pull direction changes.
func hook_fit(phase:String):
	var hook:MeshInstance3D=g.aircraft._hook
	var geo:Array=hook.mesh.surface_get_arrays(0)
	var verts:PackedVector3Array=geo[Mesh.ARRAY_VERTEX]
	var index:PackedInt32Array=geo[Mesh.ARRAY_INDEX]
	var to_hook:Transform3D=hook.global_transform.affine_inverse()*g.cable_mesh.global_transform
	var eye:Vector3=to_hook*(g.f.p+g.f.hook_eye())
	var segments:=PackedVector3Array()
	var centered:bool=g.cable_geo.get_surface_count()==2
	for i in g.cable_geo.get_surface_count():
		var points:PackedVector3Array=g.cable_geo.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		if points.size()!=38:
			check(false,phase+" missing shoulder at hook")
			return
		var tip:=to_hook*((points[-17]+points[-9])*0.5)
		centered=centered and tip.distance_to(eye)<0.005
		for start in [0,20]:
			for n in range(start,start+16,2):
				var a:=to_hook*points[n]
				var b:=to_hook*points[n+1]
				segments.append(b.move_toward(a,0.45))
				segments.append(b)
	check(centered,phase+" actual wire passes through jaw centre")
	var clear:=true
	var above:=false
	var below:=false
	var backstop:=false
	for j in range(0,index.size(),3):
		var a:=verts[index[j]]
		var b:=verts[index[j+1]]
		var c:=verts[index[j+2]]
		above=above or Geometry3D.segment_intersects_triangle(eye,eye+Vector3.UP*0.25,a,b,c)!=null
		below=below or Geometry3D.segment_intersects_triangle(eye,eye+Vector3.DOWN*0.25,a,b,c)!=null
		backstop=backstop or Geometry3D.segment_intersects_triangle(eye,eye+Vector3.BACK*0.25,a,b,c)!=null
		for k in range(0,segments.size(),2):
			if Geometry3D.segment_intersects_triangle(segments[k],segments[k+1],a,b,c)!=null:
				clear=false
				break
	check(above and below and backstop,phase+" jaw surrounds cable on three sides")
	check(clear,phase+" no cable penetration of jaw")
	var gap:=clearance(hook)
	check(gap>-0.006 and gap<0.04,phase+" hook shoe clears deck %.4f m" % gap)

func approach():
	g.restart(true)
	var f=g.f
	g.flight_key(KEY_H)
	g.flight_key(KEY_L)
	var peak:=Vector3.ZERO
	var spin:=Vector3.ZERO
	var on_wire:=0
	var linked:=true
	var lowest:=INF
	var previous:Basis=f.body
	var first:=true
	for tick in 2500:
		previous=f.body
		g.simulate(DT)
		if f.state=="dead": break
		if f.state=="air": continue
		if first:
			check(previous.z.angle_to(g.aircraft.basis.z)<0.02 and f.p.y>Flight.HEIGHT,
					"pitch and height remain continuous at touchdown")
			check(f.strut.z>0 and f.wheel_speed.z>0 and absf(clearance(g.aircraft._wheels[2]))<0.009,
					"tailwheel spin follows tyre contact on the assisted approach")
			first=false
		linked=linked and rolling()
		peak=peak.max(f.strut)
		spin=spin.max(f.wheel_speed)
		for i in 3:
			var p:Vector3=g.world.to_local(g.aircraft._wheels[i].global_position)
			lowest=minf(lowest,p.y-Flight.RADII[i]-Flight.DECK_Y-g.home.pos.y)
		if f.state=="wire":
			on_wire+=1
			if on_wire==1: hook_fit("capture")
			if on_wire==36: hook_fit("under tension")
		if f.state=="parked": break
	check(f.state=="parked" and on_wire>=36,"full recovery")
	check(linked and lowest>-0.009,"wheel transforms follow struts without deck penetration")
	check(peak.x>REST.x+0.015 and peak.y>REST.y+0.015 and peak.z>REST.z,
			"touchdown compresses suspension beyond static load "+str(peak))
	check(spin.x>50 and spin.y>50 and spin.z>50,"touchdown spins three tyres")
	advance(25)
	check(f.strut.distance_to(REST)<0.007 and f.wheel_speed.length()<0.5,"rebound and stop")
	planted("arrested")

# Move the same jaw across the first wire in one real physics tick.
# Keeping the along-deck crossing identical isolates each rejection rule.
func probe_crossing(label:String,angle:float,x:float,height:float,hp:float,want:bool):
	var f=g.f
	f.respot(g.home)
	f.state="rollout"
	f.brakes=false
	f.ground_v=36
	f.speed=f.ground_v-g.home.vel.z
	f.hook=angle
	f.hook_cmd=angle
	f.hp.hook=hp
	f.p=g.home.pos+Vector3(x,Flight.HEIGHT+height,Flight.WIRES[0]+0.38)
	f.p.z-=f.hook_eye().z
	g.sync_model()
	g.simulate(DT)
	var caught:bool=f.state=="wire" and f.cable==0 and g.cable_geo.get_surface_count()==2
	check(caught if want else (f.cable==-1 and g.cable_geo.get_surface_count()==0),"sweep "+label)
