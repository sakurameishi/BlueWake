extends SceneTree
# Exercise the island mounts at the actual 10 Hz ground update cadence.
const Game=preload("res://game.gd")
const Wingman=preload("res://wingman.gd")
const POINT=Vector3(2000,420,-4100)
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

func clear_shots():
	for s in g.war.shots: s.model.queue_free()
	g.war.shots.clear()

func battery(friendly:bool):
	var l=g.land
	var u=l.spawn("aa",friendly!=g.japanese,l.point(140,72),0)
	var enemy=g.planes[0]
	g.f.state="air"
	enemy.vel=Vector3.ZERO
	g.f.vel=Vector3.ZERO
	var initial:int=l.rng.state
	for distant in [false,true]:
		var aim:Vector3=u.pos+(Vector3(0,475,-560) if distant else Vector3(0,180,-185))
		g.f.p=aim
		enemy.pos=aim
		for i in 1200:
			u.reload-=0.1
			l._anti_air(u,0.1)
		var count:int=g.war.shots.size()
		var timed:=0
		var correct:=true
		for s in g.war.shots:
			correct=correct and s.team==(1 if friendly else 2) and is_equal_approx(s.aa_scale,0.28)
			if s.k=="flak": timed+=1
			else: correct=correct and s.k==("escort" if friendly else "aa")
		print("BATTERY ",l.code," friendly=",friendly," far=",distant," rounds=",count," timed=",timed)
		check(correct and count>=260 and count<=325,"paired, reduced-power fire at normal frame intervals")
		check((timed>0 and timed<count/10) if distant else timed==0,"only rare distant timed rounds")
		clear_shots()
	check(l.rng.state==initial,"AA does not change ground battle random sequence")
	g.f.state="deck"
	enemy.gone=true
	u.reload=0
	l._anti_air(u,1.0)
	check(g.war.shots.is_empty(),"do not fire at a lost track or parked pilot")
	g.f.state="air"
	enemy.gone=false
	u.turret=0
	l._anti_air(u,1.0)
	check(g.war.shots.is_empty(),"disabled mount ceases fire")

func integrity(plane)->float:
	var total:=0.0
	for value in plane.hp.values(): total+=value
	return total

func fire(kind:String,team:int,scale_aa:float):
	var s=g.war.spawn(kind,POINT-Vector3.RIGHT*50,Vector3.RIGHT*100,team,0.5)
	if scale_aa!=1.0: s.aa_scale=scale_aa
	g.war.step(0.2)
	g.war.step(0.2)
	g.war.step(0.15)

func damage():
	var f=g.f
	f.p=POINT-Vector3.RIGHT*30
	var full:=integrity(f)
	fire("flak",2,0.28)
	check(is_equal_approx(integrity(f),full),"no premature detonation beside an aircraft")
	f.p=POINT+Vector3.UP*10
	fire("aa",2,0.28)
	check(is_equal_approx(integrity(f),full),"expired tracer has no blast damage")
	fire("flak",2,0.28)
	var edge:=full-integrity(f)
	f.p=POINT
	var before:=integrity(f)
	fire("flak",2,0.28)
	var center:=before-integrity(f)
	check(edge>0 and edge<center and is_equal_approx(center,0.095*0.28),"timed bursts stop at the fuse point with fragment falloff")
	before=integrity(f)
	fire("aa",2,0.28)
	var direct:=before-integrity(f)
	before=integrity(f)
	fire("enemy",2,0.10)
	var mg:=before-integrity(f)
	before=integrity(f)
	fire("enemy",2,1.0)
	check(mg>0 and mg<center and center<direct and direct<0.05 and is_equal_approx(before-integrity(f),0.14),"MG, field AA and aircraft gun damage are distinct")
	f.state="deck"
	var wing=Wingman.new()
	wing.setup(g,"escort",null,1,false)
	wing.pos=POINT
	g.allies.append(wing)
	before=integrity(wing)
	fire("flak",2,0.28)
	check(integrity(wing)==before,"staged allies immune")
	wing.staged=false
	fire("aa",2,0.28)
	check(is_equal_approx(before-integrity(wing),0.41*0.28),"reduced direct damage to active wingman")
	var enemy=g.planes[0]
	enemy.pos=POINT
	before=integrity(enemy)
	fire("flak",1,0.28)
	check(is_equal_approx(before-integrity(enemy),0.26*0.28),"friendly time fuse affects hostile aircraft")
	before=integrity(enemy)
	fire("escort",1,1.0)
	check(is_equal_approx(before-integrity(enemy),0.26),"airborne escort unchanged")

func support():
	var cruiser=g.land.support
	g.planes[0].pos=cruiser.pos+Vector3.UP*400
	cruiser.aa_clock=0
	g.war.naval_fire(cruiser,0.1)
	check(g.war.shots.size()==1 and g.war.shots[0].aa_scale==0.24 and is_equal_approx(cruiser.aa_clock,2.65*1.45*0.4),"shore support cruiser")
	clear_shots()
	cruiser.parts.aa=0
	cruiser.aa_clock=0
	g.war.naval_fire(cruiser,0.1)
	check(g.war.shots.is_empty(),"disabled naval battery")
	g.planes[0].pos=g.home.pos+Vector3.UP*400
	g.home.aa_clock=0
	g.war.naval_fire(g.home,0.1)
	check(g.war.shots.size()==1 and not g.war.shots[0].has("aa_scale") and g.home.aa_clock==0.72,"carrier untouched")
	clear_shots()

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for code in ["iwo","okinawa"]:
		g.japanese=code=="okinawa"
		g.restart(false,false,code)
		g.new_enemy("fighter",g.land.center+Vector3.UP*400,PI,-1)
		battery(true)
		battery(false)
		damage()
		support()
		await process_frame
	g.queue_free()
	await process_frame
	print("ISLAND AA ",checks-failed," / ",checks)
	quit(int(failed>0))
