extends SceneTree
# Compare the cockpit solution with real drops, from each rack, without
# placing a target at the predicted position or modifying flight inputs.
const Game=preload("res://game.gd")
const STEP:=1.0/60.0
var n:=0
var fails:=0
var g

func check(cond:bool,message:String):
	n+=1
	if not cond:
		fails+=1
		print("FAIL ",message)

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func open_water():
	var war=g.war
	var f=g.f
	f.vel=Vector3(10.03,-5.7,-88.24)
	f.speed=f.vel.length()
	f.pitch=-0.08
	f.bank=0.11
	for k in ["rocket","bomb","torpedo"]:
		war.weapon=k
		for i in f.ammo[k]:
			var tag:String=("JP " if g.japanese else "US ")+k+" "+str(i+1)
			f.p=Vector3(3500,122 if k!="torpedo" else 45,4150)
			f.body=Basis(Vector3.UP,-0.096)*Basis(Vector3.RIGHT,-0.36 if k=="rocket" else -0.054)*Basis(Vector3.BACK,-f.bank)
			var ammo=f.ammo.duplicate()
			var actual:=Vector3.INF
			var deck:=Vector3.INF
			var launch:Array=war.release_vectors()
			var target:Vector3=war.optical_impact()
			var reference:Vector3=war.optical_impact(16)
			check(ammo==f.ammo and war.shots.is_empty(),tag+" no side effect")
			war.heavy_cd=0.0
			war.drop()
			check(war.shots.size()==1 and f.ammo[k]==ammo[k]-1,tag+" single release")
			if war.shots.is_empty(): return
			var shot=war.shots[0]
			check(shot.pos==launch[0] and shot.v==launch[1],tag+" release vectors")
			var a:Vector3=shot.pos
			for tick in 2200:
				var ended:bool=war.advance(shot,STEP)
				var b:Vector3=shot.pos
				if a.y>=16 and b.y<16:
					deck=a.lerp(b,(a.y-16)/(a.y-b.y))
				if ended or shot.wet:
					actual=Vector3(b.x,0.1,b.z)
					break
				a=b
			check(target.distance_to(actual)<0.001,tag+" water "+str(target)+" "+str(actual))
			check(reference.distance_to(deck)<0.001,tag+" plane "+str(reference)+" "+str(deck))
			shot.model.queue_free()
			war.shots.clear()
	war.weapon="rocket"
	f.p=Vector3(650,1240,1850)
	f.vel=Vector3(0,0,-94)
	f.body=Basis.IDENTITY
	f.ammo.rocket=4
	check(not war.optical_impact().is_finite(),"expired rocket is hidden")

func land(code:String,variant:int):
	g.restart(false,false,code)
	g.change_airframe(variant)
	var f=g.f
	var war=g.war
	war.weapon="bomb"
	f.state="air"
	f.body=Basis.IDENTITY
	f.vel=Vector3.DOWN*107
	var point:Vector3=g.land.point(140,-93) if code=="iwo" else g.land.point(16,261)
	# Place the actual loaded model over the reference point. Outer and
	# inner racks differ in lateral position, height and fore/aft offset.
	var bombs:Array=g.aircraft._cargo.bomb
	var first:Node3D=bombs[-f.ammo.bomb]
	check(first.visible,code+" visible rack "+str(variant))
	f.p=point+Vector3.UP*120.0-first.position
	var predicted:Vector3=war.optical_impact()
	check(g.land.scars==0 and predicted.distance_to(point)<0.15,code+" intact surface")
	war.drop()
	if war.shots.is_empty():
		check(false,code+" missing drop")
		return
	var shot=war.shots[0]
	for i in 90:
		if war.advance(shot,STEP): break
	check(predicted.distance_to(shot.model.position)<0.001,code+" real terrain strike")
	shot.model.queue_free()
	war.shots.clear()
	# The second bomb leaves from the opposite rack. Move that rack over
	# the same location to verify that the new crater depth is respected.
	g.sync_model()
	var second:Node3D=bombs[-f.ammo.bomb]
	check(not first.visible and second.visible,code+" released rack "+str(variant))
	f.p=point+Vector3.UP*120.0-second.position
	var next:Vector3=war.optical_impact()
	check(g.land.scars==1 and next.is_finite() and next.y<predicted.y-3.6,code+" crater updates solution")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for nation in [true,false]:
		g.japanese=nation
		g.restart(true)
		open_water()
	for code in ["iwo","okinawa"]:
		for variant in 3:land(code,variant)
	print("OPTICAL IMPACT ",n-fails," / ",n)
	g.queue_free()
	await process_frame
	await process_frame
	quit(0 if fails==0 else 1)
