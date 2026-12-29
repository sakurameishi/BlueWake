extends SceneTree
# Exercise projectile collision and ship motion without relying on the HUD.
const Game=preload("res://game.gd")
const DT=1.0/60.0
var g
var count:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,note:String):
	count+=1
	if not ok: failed+=1
	print("OK " if ok else "FAIL ",note)

func target(kind:String):
	g.restart(true)
	return g.add_ship(kind,false,Vector3(0,0,-2000),0.19)

func tick(s):
	g.t+=DT
	g.frames+=1
	s.update(DT,g)
	g.war.step(DT)
	g.wreckage.step(DT,g.fx)
	g.fx.step(DT,g.ships,g.cam.position)

func torpedo(side:float,kind:String)->int:
	var s=target(kind)
	var x:Vector3=s.course.x*side
	# Test both the arming distance and a genuine air-to-water transition.
	var dud=g.war.spawn("torpedo",s.pos+x*(s.beam*0.5+2.0),-x*26,0,5)
	dud.wet=true
	for i in 10: tick(s)
	check(g.war.shots.is_empty() and s.parts.engine==1 and s.model._breaches.is_empty(),"unarmed fish leaves no breach")
	var aft:float=1.0 if kind=="cruiser" else -1.0
	var origin:Vector3=s.pos+x*374+s.course.z*(aft*s.length*0.11-61)
	var fish=g.war.spawn("torpedo",origin+Vector3.UP*11.1,-x*91,0,121)
	for i in 900:
		tick(s)
		if g.war.shots.is_empty():break
	check(fish.wet and fish.travel>=170 and s.parts.engine==0 and s.fire>0,"armed torpedo disables machinery")
	check(s.model._breaches.size()==1 and signf(s.model._breaches[0].position.x)==side,"hull mark on the struck side")
	var initial:float=s.flood
	for i in 80: tick(s)
	var here:Vector3=s.model.transform*Vector3(side*6,0,0)
	var there:Vector3=s.model.transform*Vector3(-side*6,0,0)
	check(s.vel.is_zero_approx() and here.y<there.y and s.flood>initial,"disabled, flooding, damaged rail lower")
	check(s.trim*aft>0,"trim favours the flooded end")
	var anchor:Vector3=g.wreckage._fires[0].anchor
	check(g.wreckage._fires[0].point.distance_to(s.model.transform*anchor)<0.005,"flames track tilted vessel")
	var onset:=-1
	for i in 2430:
		tick(s)
		if s.sinking and onset<0: onset=i
		if s.gone: break
	check(onset>=0 and s.gone and not s.model.visible and g.war.sinks==1,"one sinking and full submersion")
	check(s.flood>initial and s.fire==0 and not g.wreckage.burning_on(s),"submerged fire extinguished")
	for i in 75: tick(s)
	check(g.war.sinks==1 and g.wreckage._fires.is_empty(),"no lingering vessel fire sites")
	return onset

func run():
	seed(273001)
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for kind in ["battleship","cruiser"]:
		var port:=torpedo(-1.0,kind)
		var starboard:=torpedo(1.0,kind)
		check(port==starboard,kind+" mirror hits sink on same tick")
	var s=target("carrier")
	s.damage("engine",Vector3(15,0,0),"rocket")
	for i in 120: tick(s)
	var deck:=Vector3(7,16,-62)
	var ray:Array=s.segment(s.model.transform*(deck+Vector3.UP*8),s.model.transform*(deck-Vector3.UP*2),0)
	check(not ray.is_empty() and ray[0]=="deck" and ray[1].distance_to(deck)<0.01,"inclined deck hit box agrees with the mesh")
	g.war.spawn("bomb",s.model.transform*(deck+Vector3.UP*1.2),-s.model.basis.y*90,0,5)
	tick(s)
	var scar:Node3D=s.model.get_node("Scar")
	check(s.parts.deck==0 and not s.usable() and scar.visible and scar.position.distance_to(deck)<0.15,"bomb scar at actual deck impact and launches blocked")
	check(not g.home.model.get_node("Scar").visible,"pristine carrier does not share damaged instance")
	s=target("destroyer")
	for part in ["bridge","aa"]:
		var p:Vector3=s.boxes[part][0].get_center()
		for i in 2:
			g.war.spawn("rocket",s.model.transform*p,-s.model.basis.y*380,0,2)
			tick(s)
		check(s.parts[part]==0 and not s.sinking,"local rocket damage to "+part)
	check(s.parts.guns==1 and s.parts.engine>0,"other systems remain operable")
	var roll:float=s.roll_moment
	s.damage("magazine",Vector3(5,1,-27),"rocket")
	s.damage("magazine",Vector3(5,1,-27),"rocket")
	check(s.parts.magazine==0 and s.parts.guns==0 and s.roll_moment>roll,"magazine detonation disables guns")
	s.damage("deck",Vector3(-5,5,-5),"rocket")
	check(s.roll_moment>0,"later minor hit cannot invert a severe list")
	print("NAVAL ",count-failed," / ",count)
	g.queue_free()
	await process_frame
	await process_frame
	quit(int(failed>0))
