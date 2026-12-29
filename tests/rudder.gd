extends SceneTree
# Both carriers, the deck linkage, the banked body axes and the live gun line.
const Game=preload("res://game.gd")
const Flight=preload("res://flight.gd")
const D:=1.0/60
var g
var n:=0
var bad:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,msg:String):
	n+=1
	if not ok:
		bad+=1
		print("FAIL ",msg)

func step(f,count:int,roll:=0.0,pedal:=0.0):
	for i in count:
		f.step(D,g.home,0,roll,pedal,0,false,false)

func level(f):
	f.respot(g.home)
	f.state="air"
	f.p=Vector3(340,650,-700)
	f.speed=100
	f.gear=0
	f.gear_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.power=0.56
	f.vel=f.forward()*f.speed
	f.attitude()

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for jp in [false,true]:
		g.japanese=jp
		g.restart(false)
		var f=g.f
		var m=g.aircraft
		var node:MeshInstance3D=m._rudder
		var key:float=g.controls.key_gain
		var hinge:Vector3=node.get_meta("hinge_axis")
		var shape:PackedVector3Array=node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var tip:=Vector3.ZERO
		for p in shape:
			if p.z>tip.z: tip=p
		var rest:Vector3=node.position
		var fixed:Transform3D=m.get_node("airframe").transform
		check(node.get_parent()==m and tip.z>0.76,"independent moving mesh")
		check(node.material_override.disable_receive_shadows,"stable shading on moving rudder")
		check(g.pilot.right_axes(Vector2(0.06,-1))==Vector2.UP,"full throttle has independent pedal dead zone")
		check(g.pilot.right_axes(Vector2(0.9,0.07)).y==0,"pedal has independent throttle dead zone")
		check(g.pilot.pedal_axis(true,true,0)==0,"both pedals neutral")
		for side in [-1.0,1.0]:
			var pedal:float=g.pilot.pedal_axis(side<0,side>0,0)
			var analog:float=g.pilot.pedal_axis(false,false,g.pilot.right_axes(Vector2(side*0.52,0)).x)
			check(is_equal_approx(pedal,key*side) and analog*side>0 and absf(analog)<key,"key and stick direction")
			f.respot(g.home)
			step(f,1,0,pedal)
			check(f.rudder_angle*side>0 and absf(f.rudder_angle)<0.04,"finite servo speed")
			step(f,26,0,pedal)
			g.sync_model()
			check(f.bank==0 and f.heading==0 and f.p.x==g.home.pos.x and f.ground_v==0,"brakes on, no rotation")
			check(absf(node.basis.get_rotation_quaternion().get_angle()-absf(f.rudder_angle))<0.001,"physical angle drives visible rudder")
			check((node.basis*tip).x*side>0.25 and node.position==rest and (node.basis*hinge).distance_to(hinge)<0.0001,"tail edge moves about fixed hinge")
			check(m.get_node("airframe").transform==fixed,"fixed stabilizer")
			step(f,32)
			g.sync_model()
			check(node.basis.is_equal_approx(Basis.IDENTITY),"deck recenters")
			level(f)
			f.point(side*deg_to_rad(5)/0.00168,0)
			step(f,28)
			check(f.bank==0 and f.rudder_angle*side>0.12 and f.heading*side>0,"5 degree mouse request uses rudder only")
			step(f,272)
			check(absf(rad_to_deg(f.heading)-side*5)<0.08 and absf(f.rudder_angle)<0.004,"mouse settles")
			level(f)
			f.point(-side*deg_to_rad(4)/0.00168,0)
			step(f,60,0,pedal)
			g.sync_model()
			check(absf(f.bank)<0.0001 and f.manual_turn and f.heading*side>0.025 and f.slip*side>0.025,"pedal priority in level flight")
			check(g.war.gun_dir().dot(f.forward().cross(Vector3.UP))*side>0.02 and g.war.gun_dir().is_equal_approx(-m.basis.z),"barrels yaw with the nose ahead of flight path")
			var release:float=f.heading
			step(f,120)
			check(absf(f.slip)<0.0001 and f.rudder_angle==0 and absf(f.heading-release)<0.02 and f.heading*side>0.02,"release damps sideslip without undoing new heading")
			var healthy:float=f.heading*side
			level(f)
			f.hp.tail=0.35
			step(f,60,0,pedal)
			check(f.heading*side>0 and f.heading*side<0.55*healthy and absf(f.rudder_angle)<0.15,"damaged rudder has less authority")
			level(f)
			step(f,1,0,pedal)
			f.respot(g.home)
			g.sync_model()
			check(f.rudder_angle==0 and f.slip==0 and f.yaw_rate==0 and node.basis.is_equal_approx(Basis.IDENTITY),"service reset")
			for bank_sign in [-1.0,1.0]:
				level(f)
				step(f,120,0.9*bank_sign)
				var bank:float=f.bank
				var up:float=-f.body.z.y
				step(f,44,0,pedal)
				g.sync_model()
				var dy:float=g.war.gun_dir().y-up
				check(absf(bank)>0.88 and absf(f.bank-bank)<0.03,"pedal alone holds existing bank")
				check(dy*bank_sign*side< -0.024 and f.pitch*bank_sign*side< -0.005,"banked yaw moves nose and path vertically")
				check(f.rudder_angle*side>0.3,"pedal dominates rollout assist")
				step(f,160)
				check(absf(f.bank)<0.015 and absf(f.pitch)<0.004 and absf(f.slip)<0.0001,"release rolls out and settles")
				level(f)
				step(f,120,0.9*bank_sign)
				step(f,44,0.9*bank_sign,pedal)
				check(f.bank*bank_sign>0.85 and f.slip*side>0.025 and f.pitch*bank_sign*side< -0.005,"combined aileron and pedal")
				print("JP" if jp else "US"," bank ",rad_to_deg(f.bank)," pedal ",side," elevation ",rad_to_deg(asin(-f.body.z.y)))
		var shared:=node.mesh
		g.restart(false)
		check(g.aircraft._rudder.mesh==shared and g.aircraft._rudder.basis.is_equal_approx(Basis.IDENTITY),"cache reuses geometry, never deflection")
		# Rejoin off-axis with reduced directional authority. The landing
		# director can still call for a small bank, independently of mouse aim.
		for sign_ in [-1,1]:
			g.restart(true)
			var approach=g.f
			approach.p=g.home.pos+Vector3(36*sign_,54,578)
			approach.hp.tail=0.58
			approach.speed=52
			approach.heading=deg_to_rad(-15*sign_)
			approach.vel=approach.forward()*approach.speed
			approach.attitude()
			g.flight_key(KEY_H)
			g.toggle_ils()
			check(g.guidance,"approach accepted")
			for i in 1140:
				g.simulate(D)
				if approach.state!="air": break
			check(approach.state=="rollout","damaged approach crosses deck centreline under control")
			for i in 360:
				g.simulate(D)
				if approach.state=="parked": break
			check(approach.state=="parked" and approach.cable>=0,"damaged approach catches a wire")
	g.queue_free()
	await process_frame
	print("RUDDER ",n-bad," / ",n)
	quit(0 if bad==0 else 1)
