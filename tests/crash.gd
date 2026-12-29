extends SceneTree
const Game=preload("res://game.gd")
const DT=1.0/60.0
var g
var errors:=0
var checks:=0

func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")

func verify(ok:bool,note:String):
	checks+=1
	if not ok: errors+=1
	print("OK " if ok else "FAIL ",note)

func airborne(p:Vector3,angle:float):
	var f=g.f
	f.state="air"
	f.launches=1
	f.p=p
	f.pitch=angle
	f.target_p=angle
	f.speed=107
	f.vel=f.forward()*f.speed
	f.attitude()
	g.sync_model()

func draw():
	g.look(DT)
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.restart(true)
	airborne(Vector3(1250,160,300),0.15)
	g.view=1
	g.f.hurt("left",1.1)
	g.simulate(DT)
	verify(g.mode=="crash" and g.crash.impact_time<0 and g.aircraft.visible and not g.cockpit.visible,"loss of control switches to external tracking")
	await draw()
	var initial:Vector3=g.f.p
	for i in 100: g.simulate(DT)
	verify(g.mode=="crash" and g.f.p.distance_to(initial)>145 and g.f.vel.y<0 and g.f.bank< -0.4,"forward momentum, roll and gravity")
	g.crash.skip()
	verify(g.mode=="crash" and g.crash.accelerating,"fast forward cannot skip collision")
	for i in 650:
		g.simulate(DT)
		if g.crash.impact_time>=0: break
	verify(g.crash.struck==null and g.wreckage.active_count()==1 and not g.aircraft.visible and g.crash.point.y==0,"sea contact generates spray and hides wreck")
	await draw()
	for i in 185: g.simulate(DT)
	verify(g.mode=="crash" and g.wreckage.active_count()==1,"camera stays through splash")
	for i in 85:
		if g.mode!="crash": break
		g.simulate(DT)
	verify(g.mode=="lost" and g.crash.report=="坠入海面","debrief follows water impact")
	await draw()
	for japan in [false,true]:
		g.japanese=japan
		g.restart(false)
		var ship=g.flagship
		airborne(ship.pos+Vector3(0,41,64),-0.61)
		for i in 90:
			g.simulate(DT)
			if g.mode!="flying": break
		verify(g.mode=="crash" and g.crash.struck==ship and g.crash.impact_time>=0,"direct ship collision "+str(japan))
		verify(ship.parts.deck==0 and ship.fire>0 and not ship.usable() and g.home.parts.deck==1,"real enemy deck disabled and burning")
		verify(g.wreckage.active_count()==1 and "甲板" in g.crash.report,"one explosion and component in debrief")
		var p:Vector3=g.crash.point
		await draw()
		for i in 120: g.simulate(DT)
		g.look(DT)
		var fire=g.wreckage._sites[0]
		verify(fire.point.distance_to(g.crash.point)<0.02 and g.wreckage.to_global(fire.point).distance_to(ship.model.to_global(fire.anchor))<0.02,"fire remains attached across render-origin shifts")
		verify(g.cam.is_position_in_frustum(g.to_global(g.crash.point)),"impact remains in camera view")
		verify(g.crash.point.distance_to(p)>0.5 and g.wreckage.active_count()==1,"debris site follows moving vessel")
		g.crash.skip()
		verify(g.mode=="lost" and g.ops.stars==0,"impact never awards a safe return")
		g.choose(0)
		verify(g.mode=="flying" and g.wreckage.active_count()==0 and g.f.state=="deck" and g.japanese==japan,"clean restart, same navy")
	g.restart(false)
	var target=g.ships[4]
	airborne(target.pos+Vector3(0,35,60),-0.56)
	g.f.hurt("tail",1.2)
	for i in 75:
		g.simulate(DT)
		if g.crash.impact_time>=0: break
	verify(g.crash.struck==target and target.fire>0 and target.parts.deck<1,"uncontrolled fall intersects a destroyer")
	g.restart(true)
	airborne(g.home.pos+Vector3(0,20,95),-0.23)
	for i in 40:
		g.simulate(DT)
		if g.mode=="crash": break
	verify(g.mode=="crash" and g.crash.struck==g.home and g.home.fire>0,"hard landing wrecks on friendly flight deck")
	g.restart(false,false,"escort")
	g.combat=true
	var a=g.planes[0]
	a.dead=true
	a.pos=g.home.pos+Vector3(0,21,36)
	a.vel=Vector3(0,-50,0)
	var b=g.allies[0]
	b.staged=false
	b.dead=true
	b.pos=g.flagship.pos+Vector3(0,21,36)
	b.vel=Vector3(0,-50,0)
	for i in 12:
		a.update(DT,g)
		b.step(DT,g,g.wing)
		g.wreckage.step(DT,g.fx)
	verify(a.gone and b.gone and g.wreckage.active_count()==2,"enemy and friendly wrecks collide once each")
	verify(g.home.fire>0 and g.flagship.fire>0 and g.mode=="flying","AI fires leave pilot in control")
	g.restart(false)
	g.f.fail("作战失败")
	g.simulate(DT)
	verify(g.mode=="lost" and g.wreckage.active_count()==0,"mission outcome never fakes a physical crash")
	print("CRASH ",checks-errors," / ",checks)
	g.queue_free()
	await process_frame
	await process_frame
	quit(int(errors>0))
