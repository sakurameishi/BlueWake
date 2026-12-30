extends SceneTree
# Headless 60 Hz check of both the aircraft/ship simulation and the actual cable vertices.
const Game=preload("res://game.gd")
const Flight=preload("res://flight.gd")
const DT=1.0/60.0
const EPS=0.004
var g
var side:=""
var count:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	count+=1
	if not ok: failures+=1
	print("PASS " if ok else "FAIL ",side,label)

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for jp in [false,true]:
		g.japanese=jp
		side="JP " if jp else "US "
		seed(27)
		g.restart(false)
		check(g.aircraft.japanese==jp and g.home.model._ally!=jp,"airframe and deck")
		check_fixed_wires()
		takeoff()
		arrest(false)
		arrest(true)
		bolter()
		manual_pass()
		await process_frame
	g.queue_free()
	await process_frame
	print("WIRES ",count-failures," / ",count)
	quit(0 if failures==0 else 1)

func advance(n:int):
	for i in n: g.simulate(DT)

# Only one of the N+1 fixed meshes may ever be visible. The set with the
# engaged wire omitted replaces the complete set from capture to release.
func correct_set(index:int,raised:bool)->bool:
	var m=g.home.model
	if m._active_wire!=index or m._wires.size()!=Flight.WIRES.size()+1: return false
	for i in m._wires.size():
		if m._wires[i].visible!=(raised and i==index+1): return false
	return g.cable_geo.get_surface_count()==(2 if index>=0 else 0)

func check_fixed_wires():
	var deck=g.home.model
	# Check the actual hardware separately from the hidden wire meshes.
	var hull:PackedVector3Array=deck.get_node("Hull").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var guides:=true
	for z in Flight.WIRES:
		for dir in [-1,1]:
			var forward:=false
			var aft:=false
			for v in hull:
				if absf(v.x-dir*Flight.PURCHASE_X)>0.05 or absf(v.y-Flight.WIRE_Y)>0.1: continue
				if absf(v.z-z)>0.25: continue
				if v.z<z-0.1: forward=true
				if v.z>z+0.1: aft=true
			guides=guides and forward and aft
	check(guides,"roller hardware straddles both ends of each wire")
	var valid:bool=deck._wires.size()==Flight.WIRES.size()+1
	for i in deck._wires.size():
		var line=deck._wires[i]
		valid=valid and line.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var vertices:PackedVector3Array=line.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for j in Flight.WIRES.size():
			for dir in [-1,1]:
				var purchase:=Vector3(dir*Flight.PURCHASE_X,Flight.WIRE_Y,Flight.WIRES[j])
				var found:=false
				for v in vertices:
					if v.distance_to(purchase)<Flight.WIRE_RADIUS+EPS:
						found=true
						break
				valid=valid and (found==(j!=i-1))
	check(valid,"all fixed sets terminate at both guide rollers and omit only the caught wire")

func takeoff():
	var f=g.f
	var stowed:=correct_set(-1,false)
	g.flight_key(KEY_B)
	for i in 720:
		var pull:=0.8 if f.p.z-g.home.pos.z-f.ground_v*DT < -82.0 else 0.0
		g.simulate(DT,0,0,0,pull,true)
		stowed=stowed and correct_set(-1,false)
		if f.state!="deck": break
	check(stowed and f.state=="air" and f.cable==-1 and f.p.z<g.home.pos.z,"launch with pendants below deck")

func check_v(pull:float,phase:String):
	var f=g.f
	if f.cable<0 or not correct_set(f.cable,true):
		check(false,phase+" missing two cable arms")
		return
	var origin:Vector3=g.home.pos+Vector3(0,Flight.WIRE_Y,Flight.WIRES[f.cable])
	var eye:Vector3=g.cable_mesh.to_local(g.aircraft._hook.to_global(Flight.HOOK_EYE))
	var apex:Vector3=origin.lerp(eye,pull)
	var aligned:bool=eye.distance_to(f.p+f.hook_eye())<EPS
	var anchored:=true
	for i in 2:
		var expected:Vector3=origin+Vector3.RIGHT*(2*i-1)*Flight.PURCHASE_X
		var vertices:PackedVector3Array=g.cable_geo.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
		if vertices.size()!=38:
			check(false,phase+" invalid tube cross section")
			return
		# Opposite samples of the eight-sided tube give its axis at either end.
		var base:Vector3=(vertices[0]+vertices[8])*0.5
		var elbow:Vector3=(vertices[1]+vertices[9])*0.5
		var tip:Vector3=(vertices[21]+vertices[29])*0.5
		var shoulder:=apex+Vector3.RIGHT*(2*i-1)*0.095
		aligned=aligned and elbow.distance_to(shoulder)<EPS
		for j in 9:
			aligned=aligned and vertices[1+j*2].distance_to(vertices[20+j*2])<EPS
		anchored=anchored and base.distance_to(expected)<EPS
		aligned=aligned and tip.distance_to(apex)<EPS
		if pull==1.0: aligned=aligned and tip.distance_to(eye)<Flight.WIRE_RADIUS+EPS
	check(anchored,phase+" V anchored to port and starboard guides")
	check(aligned,phase+" V follows hook, eye height %.4f, apex %.4f" % [eye.y,apex.y])

func arrest(training:bool):
	g.restart(training)
	var f=g.f
	var label:="training " if training else "combat "
	if training:
		check(not g.guidance and f.hook_cmd==0 and correct_set(-1,true),"training approach rigged even with hook up")
		g.flight_key(KEY_L)
		check(g.guidance and f.hook_cmd==1,"approach director engaged")
	else:
		# Join a straight, unassisted final on the active combat map.
		f.respot(g.home,true)
		g.sync_model()
		check(not g.practice and not g.guidance and correct_set(-1,true),"manual combat final raises wires")
	g.war.shoot()
	var remaining:int=f.ammo.gun
	var touchdown:=false
	var caught:=false
	var stable:=true
	for i in 2500:
		var old:float=f.p.z+f.hook_eye().z-g.home.pos.z
		g.simulate(DT)
		if f.state=="rollout":
			touchdown=true
			stable=stable and correct_set(-1,true)
		if f.state=="wire":
			if not caught:
				var jaw:float=f.p.z+f.hook_eye().z-g.home.pos.z
				var z:float=Flight.WIRES[f.cable]
				check(touchdown and old>=z-EPS and jaw<=z+EPS,label+"jaw crossed wire %d after contact" % [f.cable+1])
				caught=true
				check_v(1.0,label+"catch")
			stable=stable and correct_set(f.cable,true)
		if f.state in ["dead","parked","service"] or f.launches>1: break
	check(stable and caught and f.recoveries==1 and f.ground_v<0.06,label+"complete arrest")
	check_v(1.0,label+"parked")
	if training:
		check(g.mode=="clear" and f.state=="parked" and f.ammo.gun==remaining,"training scores actual landing before any service")
		return
	var independent:=true
	for line in g.flagship.model._wires: independent=independent and not line.visible
	check(independent,"arrestment does not raise the other carrier's pendants")
	check(remaining<Flight.FULL.gun and f.ammo.gun==remaining and f.state=="service",label+"blackout starts only after stopping")
	f.hp.left=0.28
	f.fuel=0.27
	g.reserves=1
	f.aces=3
	var battle=g.war
	var clock:float=g.seconds
	advance(8)
	check_v(smoothstep(0.75,1.0,f.timer),label+"retracting")
	advance(12)
	var y:float=g.home.model._wires[0].position.y
	check(f.state=="service" and correct_set(-1,true) and y<0 and y>16.0-Flight.WIRE_Y-Flight.WIRE_RADIUS,label+"V released before lowering")
	advance(39)
	check(f.state=="service" and correct_set(-1,false) and f.ammo.gun==remaining and f.hp.left<0.30,label+"not a frame early")
	advance(1)
	check(f.state=="deck" and f.cable==-1 and f.hook==0 and f.ammo.gun==Flight.FULL.gun and correct_set(-1,false),label+"ready for next sortie, wires hidden")
	check(f.hp.left==1 and f.fuel==1 and f.brakes and g.reserves==1 and f.aces==3 and g.war==battle and absf(g.seconds-clock-1)<0.001,label+"one second later, fresh aircraft and same combat")
	takeoff()

func bolter():
	g.restart(true)
	var f=g.f
	f.respot(g.home,true)
	g.flight_key(KEY_H)
	var rolled:=false
	var clean:=true
	for i in 2400:
		g.simulate(DT,0,0,0,0,f.state=="rollout")
		if f.state=="rollout":
			rolled=true
			clean=clean and f.hook==0 and correct_set(-1,true)
		if f.state=="dead" or f.launches>1: break
	advance(120)
	check(rolled and clean and f.state=="air" and f.launches==2 and f.recoveries==0 and f.cable==-1 and correct_set(-1,false),"hook-up bolter clears deck without a false catch")

func manual_pass():
	g.restart(true)
	var f=g.f
	f.p=g.home.pos+Vector3(0,48,180)
	f.pitch=0
	f.target_p=0
	f.power=0.29
	var lowering:=false
	var ok:=true
	for i in 480:
		g.simulate(DT)
		var z:float=f.p.z-g.home.pos.z
		var y:float=g.home.model._wires[0].position.y
		if z>41 and z<59 and y<0: lowering=true
		ok=ok and f.state=="air" and correct_set(-1,z>0)
	check(ok and lowering and f.p.z<g.home.pos.z and f.recoveries==0,"manual overflight lowers pendants without contact")
