extends SceneTree
# This test uses the game renderer and projectile pool together. No extra
# object should ever enter the simulation as a result of a visible streak.
const Game=preload("res://game.gd")
const STEP:=1.0/60.0
const ORIGIN:=Vector3(2010,510,-4300)
var g
var checks:=0
var failed:=0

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

func frame():
	g.war.step(STEP)
	g.fx.step(STEP,g.ships,g.cam.position)

func counts()->Vector2i:
	var b=g.fx._aa_batches
	return Vector2i.ZERO if b.is_empty() else Vector2i(b[0].visible_instance_count,b[1].visible_instance_count)

func burst(k:String,team:int,light:bool):
	var shot=g.war.spawn(k,ORIGIN,Vector3.FORWARD*(560.0 if light else 465.0),team,0.16)
	shot.aa_scale=0.10 if light else 0.28
	shot.field_mg=light
	var side:=Vector2i(1,0) if team==1 else Vector2i(0,1)
	frame()
	check(counts()==Vector2i.ZERO,"clear muzzle before followers")
	frame()
	check(counts()==side,"first delayed streak")
	frame()
	frame()
	check(counts()==2*side,"two distinct follow-ups on the correct side")
	check(g.war.shots.size()==1 and g.fx._aa_tracks.size()==1,"no extra live rounds")
	check(g.fx._aa_batches.size()==2,"reuse one batch per side")
	var path=g.fx._aa_tracks[0]
	check(path.light==light and path.axis.dot(Vector3.FORWARD)>0.999,"round type and axis")
	check(path.muzzle==ORIGIN and is_equal_approx(path.distance,shot.pos.distance_to(ORIGIN)),"resolved flight path")
	for i in 14:frame()
	check(g.war.shots.is_empty() and counts()==Vector2i.ZERO and g.fx._aa_tracks.is_empty(),"no lingering streak after impact")

func flyby(draw_tracers:bool)->Array:
	seed(471277)
	g.f.state="air"
	g.f.hp=g.f.HEALTH.duplicate()
	g.f.p=ORIGIN+Vector3(3,0,-51)
	var shot=g.war.spawn("aa",ORIGIN,Vector3.FORWARD*465,2,2.5)
	shot.aa_scale=0.28
	if not draw_tracers:shot.traced=true
	var outcome:=[]
	for i in 20:
		frame()
		outcome.append([g.war.shots.size(),g.f.hp.duplicate()])
	outcome.append(randi())
	return outcome

func run():
	g=Game.new()
	g.sim_only=true
	g.headless=true
	root.add_child(g)
	for code in ["iwo","okinawa"]:
		g.japanese=code=="okinawa"
		g.low_spec=g.japanese
		g.restart(false,false,code)
		check(g.fx._aa_batches.is_empty(),"no resources until firing")
		for k in ["enemy","escort","gun","aa","flak"]:
			g.war.spawn(k,ORIGIN,Vector3.UP*420,1 if k=="escort" else 2,0.10)
		for i in 12:frame()
		check(g.fx._aa_batches.is_empty(),"unmarked guns and ship AA unchanged")
		burst("aa",2,false)
		burst("enemy",2,true)
		burst("escort",1,true)
		burst("escort",1,false)
		burst("flak",2,false)
		var plain:=flyby(false)
		var drawn:=flyby(true)
		check(drawn==plain and g.f.hp!=g.f.HEALTH,"same hit tick, parts and RNG stream")
		check(g.fx._aa_tracks.is_empty() and counts()==Vector2i.ZERO,"no phantom strikes")
		await process_frame
	g.queue_free()
	await process_frame
	print("AA TRACERS ",checks-failed," / ",checks)
	quit(int(failed>0))
