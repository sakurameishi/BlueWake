extends SceneTree
# Exercise the pilot input path and measure rendered mesh vertices in the
# aircraft's own frame. Neither the camera nor world roll can flip the result.
const Game=preload("res://game.gd")
const DT:=1.0/60.0
const KEYS:=[KEY_A,KEY_D,KEY_UP,KEY_DOWN]
const MOVES:=[Vector2.LEFT,Vector2.RIGHT,Vector2.UP,Vector2.DOWN]
const EPS:=0.004

# Substitute only the sampled device, keeping the real dead zone, gain,
# inversion, pilot tick, flight dynamics and control-surface linkage.
class TestControls:
	extends "res://controls.gd"
	var pad:=Vector2.ZERO
	func joy_id()->int: return 0

class TestBindings:
	extends "res://bindings.gd"
	func pad(id:String,_device:int)->float:
		var raw:Vector2=g.controls.pad
		match slot(id,2):
			-200:return maxf(0,-raw.x)
			-201:return maxf(0,raw.x)
			-202:return maxf(0,-raw.y)
			-203:return maxf(0,raw.y)
		return 0.0

var g
var checks:=0
var failed:=0
var nation:=""
var tips:={}

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",nation," ",label)

func key(code:Key,pressed:bool):
	var ev:=InputEventKey.new()
	ev.keycode=code
	ev.pressed=pressed
	# Parsed only inside this headless Godot instance.
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func tap(code:Key):
	g.sim_only=false
	key(code,true)
	key(code,false)
	g.sim_only=true

func tick(count:int):
	for i in count:
		g.pilot.tick(DT)

func level():
	var f=g.f
	f.respot(g.home)
	f.state="air"
	f.brakes=false
	f.p=Vector3(500,800,-600)
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.power=0.56
	f.speed=88
	f.vel=f.forward()*f.speed
	f.attitude()
	g.sync_model()

func probe(node:MeshInstance3D,side:int):
	var axis:Vector3=node.get_meta("hinge_axis")
	var vertices:PackedVector3Array=node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var longest:=0.0
	var tip:=Vector3.ZERO
	for v in vertices:
		# Remove sweep along the hinge before finding the furthest aft edge.
		var arm:float=v.z-axis.z*axis.dot(v)
		if arm>longest:
			longest=arm
			tip=v
	check(node.get_parent()==g.aircraft and node.visible and node.position.x*side>0 and longest>0.15,
		"%s has an independent trailing edge"%node.name)
	tips[node]=tip

func dy(node:MeshInstance3D)->float:
	var tip:Vector3=tips[node]
	return (node.basis*tip).y-tip.y

func pair(nodes:Array)->Vector2:
	return Vector2(dy(nodes[0]),dy(nodes[1]))

func neutral()->bool:
	return pair(g.aircraft._ailerons).length()<EPS and pair(g.aircraft._elevators).length()<EPS

func mouse(delta:Vector2):
	var event:=InputEventMouseMotion.new()
	event.relative=delta
	g.sim_only=false
	g._input(event)
	g.sim_only=true

func operate(device:String,i:int):
	if device=="keyboard":
		key(KEYS[i],true)
	elif device=="mouse":
		mouse(MOVES[i]*370)
	else:
		g.controls.pad=MOVES[i]*Vector2(0.89,-0.89) # Pull the physical stick back to pitch up.
	tick(18)
	if device=="keyboard": key(KEYS[i],false)
	g.controls.pad=Vector2.ZERO

func directions(i:int,label:String,reversal:=false):
	var a:=pair(g.aircraft._ailerons)
	var e:=pair(g.aircraft._elevators)
	var sign_:float=MOVES[i].x if i<2 else -MOVES[i].y
	if i<2:
		check(a.x*sign_< -0.02 and a.y*sign_>0.02,label+" rolling wing up, opposite down "+str(a))
		check(e.length()<EPS,label+" elevators neutral")
	else:
		check(e.x*sign_>0.012 and e.y*sign_>0.012,label+" elevators move together "+str(e))
		check(a.length()<EPS,label+" ailerons neutral")
	if g.f.state=="air" and not reversal:
		var angle:float=g.f.bank if i<2 else g.f.pitch
		check(angle*sign_>0.001,label+" airframe follows input")

func deck():
	var f=g.f
	var initial:Vector3=f.p-g.home.pos
	var resting:=pair(g.aircraft._flaps)
	check(neutral() and resting.x< -0.15 and resting.y< -0.15,"reset with both flaps down")
	for i in KEYS.size():
		var label:="deck "+OS.get_keycode_string(KEYS[i])
		var surfaces:Array=g.aircraft._ailerons if i<2 else g.aircraft._elevators
		key(KEYS[i],true)
		tick(1)
		var onset:=pair(surfaces).length()
		tick(17)
		key(KEYS[i],false)
		directions(i,label)
		check(onset<pair(surfaces).length()*0.8,label+" progressive deflection")
		check(f.brakes and f.state=="deck" and (f.p-g.home.pos).distance_to(initial)<0.002 and
			f.bank==0 and f.pitch==0 and f.heading==0,label+" no motion relative to deck")
		check(pair(g.aircraft._flaps).is_equal_approx(resting),label+" flaps unaffected")
		tick(24)
		check(neutral(),label+" recenters")
	tap(KEY_F)
	tick(110)
	check(pair(g.aircraft._flaps).length()<EPS,"deck flaps retract")

func flaps():
	level()
	var nodes:Array=g.aircraft._flaps
	tap(KEY_F)
	tick(40)
	var partial:=pair(nodes)
	tick(70)
	var down:=pair(nodes)
	check(down.x< -0.15 and down.y< -0.15 and absf(down.x-down.y)<0.01,"symmetric flap deployment")
	check(partial.x< -0.03 and partial.y< -0.03 and partial.x>down.x and partial.y>down.y,"partial deployment")
	check(neutral(),"flaps independent of ailerons and elevators")
	operate("keyboard",1)
	check(pair(nodes).is_equal_approx(down),"full flaps held during roll")
	directions(1,"air with flaps down")
	g.pad_button(JOY_BUTTON_DPAD_UP)
	tick(40)
	var rising:=pair(nodes)
	check(rising.x>down.x and rising.x< -0.03 and rising.y>down.y and rising.y< -0.03,"partial retraction")
	tick(70)
	check(pair(nodes).length()<EPS and g.f.flaps==0,"pad retracts flaps")
	level()
	g.f.speed=116
	tap(KEY_F)
	tick(16)
	check(g.f.flap_cmd==0 and pair(nodes).length()<EPS,"overspeed blocks deployment")

func travel_limit():
	for roll in [true,false]:
		level()
		var nodes:Array=g.aircraft._ailerons if roll else g.aircraft._elevators
		var label:="aileron" if roll else "elevator"
		# Compare the two real mesh rotations over consecutive 60 Hz
		# ticks. Full-scale linkage travel is 0.36 or 0.43 radians.
		var limit:=0.13*(0.36 if roll else 0.43)+0.0001
		var delta:=Vector2.RIGHT*520 if roll else Vector2.UP*420
		for leg in 2:
			mouse(delta if leg==0 else -2*delta)
			var entering:float=g.f.roll_rate if roll else g.f.pitch_rate
			var peak:=0.0
			for i in 17:
				var before:Array=[nodes[0].basis,nodes[1].basis]
				tick(1)
				for s in 2:
					var relative:Basis=before[s].transposed()*nodes[s].basis
					var distance:float=relative.get_rotation_quaternion().get_angle()
					peak=maxf(peak,distance)
			check(peak<=limit,label+" %s peak single-tick travel %.4f rad"%["onset" if leg==0 else "reversal",peak])
			directions((1-leg) if roll else (2+leg),label+" after movement",leg==1)
			if leg==1:
				# On reversal the surfaces cross neutral while the airframe
				# still has angular momentum in its previous direction.
				var leaving:float=g.f.roll_rate if roll else g.f.pitch_rate
				check(leaving<entering,label+" reversal brakes previous rotation")
				tick(80)
				var angle:float=g.f.bank if roll else g.f.pitch
				check(angle< -0.02,label+" airframe follows after inertia decays")

func arrest():
	# Join a straight final less than a metre above the moving deck.
	# Leave a nonzero command at touchdown to catch a frozen air pose.
	var f=g.f
	f.respot(g.home,true)
	f.p=g.home.pos+Vector3(0,f.HEIGHT+0.45,98)
	g.sync_model()
	mouse(Vector2.DOWN*245)
	key(KEY_D,true)
	var moved:=false
	for i in 24:
		tick(1)
		if f.state!="air": break
		moved=moved or (pair(g.aircraft._ailerons).length()>0.02 and pair(g.aircraft._elevators).length()>0.02)
	key(KEY_D,false)
	check(moved and f.state=="rollout","deflected approach touches down")
	for i in 45:
		tick(1)
		if f.state!="rollout": break
	tick(24)
	check(f.state=="wire" and f.cable>=0 and neutral(),"hook engaged with surfaces centered")
	for i in 200:
		tick(1)
		if f.state!="wire": break
	tick(24)
	check(f.state=="service" and f.recoveries==1 and f.brakes and is_zero_approx(f.ground_v) and neutral(),"stopped with surfaces centered during blackout")
	tick(36)
	check(f.state=="deck" and f.brakes and f.recoveries==1 and neutral(),"replacement aircraft starts with centered surfaces")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.controls=TestControls.new(g)
	g.keys=TestBindings.new(g)
	g.keys.preset(true) # This suite exercises pointer deflections on the classic layout.
	for jp in [false,true]:
		g.japanese=jp
		nation="JP" if jp else "US"
		g.restart(false)
		tips.clear()
		for nodes in [g.aircraft._ailerons,g.aircraft._elevators,g.aircraft._flaps]:
			probe(nodes[0],-1)
			probe(nodes[1],1)
		deck()
		for device in ["keyboard","mouse","pad"]:
			for i in KEYS.size():
				level()
				var label:String=device+" "+OS.get_keycode_string(KEYS[i])
				operate(device,i)
				directions(i,label)
				check(pair(g.aircraft._flaps).length()<EPS,label+" no flap coupling")
				tap(KEY_X)
				tick(230)
				check(neutral(),label+" returns to trim")
			level()
			g.controls.invert_y=true
			operate(device,2)
			directions(2 if device=="keyboard" else 3,device+" inverted pitch")
			g.controls.invert_y=false
		flaps()
		travel_limit()
		arrest()
		level()
		operate("keyboard",0)
		var cached:Mesh=g.aircraft._ailerons[0].mesh
		tips.clear()
		g.restart(false)
		check(g.aircraft._ailerons[0].mesh==cached and g.aircraft._ailerons[0].basis.is_equal_approx(Basis.IDENTITY),
			"cached geometry does not retain prior deflection")
	g.queue_free()
	await process_frame
	print("FLIGHT SURFACES ",checks-failed," / ",checks)
	quit(0 if failed==0 else 1)
