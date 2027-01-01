extends SceneTree
const Armor=preload("res://armor.gd")
const Game=preload("res://game.gd")
const Driver=preload("res://driver.gd")
const Plan=preload("res://sandbox_plan.gd")
const Ground=preload("res://sandbox_ground.gd")
const Combat=preload("res://net_combat.gd")
const Wire=preload("res://net_protocol.gd")
const DT:=1./60.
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

func damage(a,guns):
	a.parts.left=0
	a.parts.breech=0
	a.parts.engine=.28
	a.parts.ammo=.35
	a.parts.turret=.16
	a.crew.loader=0
	a.crew.commander=0
	for s in guns.stations:
		s.ammo=43
		s.belt=4

func restored(a,guns,stock:Dictionary):
	check(stock==Armor.loadout("sherman"),"main and machine gun inventory")
	check(not a.needs_repair() and a.parts.ammo==1 and a.parts.breech==1,"mechanical repair")
	check(a.alive_crew()==5,"replacements at stations")
	check(guns.stations.size()>=2,"independent mounted guns")
	for s in guns.stations:
		check(s.belt==s.size and s.ammo==s.capacity and s.wait==0 and s.reload==0,"refill "+s.key)

func campaign():
	g.restart(false,false,"iwo")
	var l=g.land
	for old in l.units:old.dead=true
	l._index_units()
	var v=Driver.new(g)
	g.armor=v
	v.deploy("sherman")
	var u=v.u
	var origin:Vector3=v._base
	check(u.pos==origin and l.rear_depot==origin,"first assembly point")
	var sites:Array=v.depots.points
	check(sites.size()==10 and sites[9].base and sites[9].radius==30,"base and nine posts")
	for station in sites:
		check(station.node.is_inside_tree(),"workshop present "+str(station.id))
		check(Armor.near_depot(station.node.position,station.center,station.radius),"workshop in radius "+str(station.id))
	check(v.depots.here==9 and v.depots.nearest==9,"home guidance")
	v._supply(.5)
	check(v.supply==0 and v.in_service==3,"undamaged new tank needs no service")
	# A crew casualty alone is enough to begin service, before any shot.
	u.armor.crew.loader=0
	v._supply(2.)
	check(v.supply==2 and u.armor.crew.loader==0,"first hit without shooting")
	v.speed=.7
	v._supply(.1)
	check(v.supply==0,"starting to drive cancels progress")
	v.speed=0
	v._supply(3.)
	v.turn=.5
	v._supply(.1)
	check(v.supply==0,"turning cancels progress")
	v.turn=0
	v._supply(3.)
	v._touch=.3
	v._supply(.1)
	check(v.supply==0,"recent impact interrupts")
	v._touch=0
	v._supply(3.)
	check(v.shoot("ap") and v.supply==0,"main gun fire interrupts")
	v._supply(7.)
	check(v.supply==0,"cannot service while loading")
	u.reload=0
	v._supply(1.)
	check(v.shoot("mg") and v.supply==0,"mounted gun fire interrupts")
	u.mg_cooldown=0
	v.guns.step(.3,u.armor,u.pos,u.model.basis,u.mount.rotation.y,u.gun.rotation.x,u.gun_axis())
	damage(u.armor,v.guns)
	v.store.mg=v.guns.stations[0].ammo
	u.sync_armor()
	u.armor.fire=1.
	v._supply(7.)
	check(v.supply==0 and u.armor.parts.breech==0,"no rearm while burning")
	u.armor.fire=0
	u.repairing=true
	v._supply(7.)
	check(v.supply==0 and u.tracks==0,"manual repair and depot do not stack")
	u.repairing=false
	v._supply(6.95)
	var enemy=l.spawn("rifle",false,origin+Vector3.RIGHT*70,0)
	l._index_units()
	v._supply(.06)
	check(v.in_service==2 and v.supply==0 and u.tracks==0,"enemy arrives during final frame")
	v._supply(.5) # The remote-site survey runs twice per second.
	check(sites[9].status==2 and (v.unsafe&(1<<9))!=0,"base status matches threat")
	enemy.dead=true
	l._index_units()
	v._supply(6.99)
	check(u.armor.parts.breech==0 and v.supply>6.9,"interrupted service restarts from zero")
	v._supply(.01)
	restored(u.armor,v.guns,v.store)
	check(u.tracks==1 and u.turret==1 and v.in_service==3,"synchronise movement after repair")
	# Capture a far post without the connecting road, then restore the road.
	u.pos=l.zones[8]
	u.armor.parts.ammo=.3
	l.owners.fill(false)
	l.owners[8]=true
	l.front.rebuild()
	v._supply(7.)
	check(v.in_service==4 and v.supply==0 and sites[8].status==4,"isolated friendly post")
	l.owners.fill(true)
	l.front.rebuild()
	v._supply(1.)
	check(v.in_service==1 and sites[8].status==1 and v.supply==1,"connected post")
	l.owners[8]=false
	l.front.rebuild()
	v._supply(6.)
	check(v.in_service==4 and v.supply==0 and u.armor.parts.ammo<1,"capture cuts service")
	l.owners[8]=true
	l.front.rebuild()
	v._supply(7.)
	check(u.armor.parts.ammo==1 and v.supply==0,"retaking restores service")
	u.dead=true
	u.armor.dead=true
	u.armor.parts.engine=0
	v._supply(7.)
	check(u.armor.parts.engine==0 and u.armor.dead,"wreck not restored")

func snapshot(sim,id:int)->Dictionary:
	var row:Dictionary=sim.driver_state(id)
	check(Wire._valid_seat({"role":"vehicle","s":"queued","car":row},0),"network service state")
	return row

func sandbox():
	var plan:=Plan.defaults()
	plan.map="okinawa"
	for t in plan.teams:
		t.rifle=0
		t.tank=0
		t.aa=0
	var sim:=Ground.new(plan)
	var combat:=Combat.new()
	combat.setup("fleet")
	combat.ground=sim
	var pilot:={"id":1,"team":0,"quiet":0.,"attacker":0,"input":[0,0,0,0,0,0,0,0,0,0,0,0]}
	check(sim.deploy_driver(pilot,"sherman"),"allocate sandbox seat")
	var u=sim.drivers[1]
	var m=u.motor
	var home:Vector3=m.base
	check(Armor.near_depot(u.pos,home,30.),"initial supply zone")
	pilot.input[9]=1
	m.tick(sim,u,DT,combat)
	pilot.input[9]=0
	check(m.shots==1 and m.reload>0 and not m.ready,"live shot blocks switching")
	m.reload=0
	damage(u.armor,m.guns)
	m.store.mg=m.guns.stations[0].ammo
	for i in 120:m.tick(sim,u,DT,combat)
	var row:=snapshot(sim,1)
	check(row.supply==2000 and row.in_service==1 and not row.ready,"two seconds transmitted")
	check(row.depot==m._cm(home) and row.parts[4]==0,"transmitted centre and breach")
	m.struck(u,Vector3.LEFT,5,true)
	check(not m.ready and m.supply==0,"struck restarts timer")
	m.tick(sim,u,DT,combat)
	check(m.supply==0,"hit lock")
	for i in 60:m.tick(sim,u,DT,combat)
	check(m.supply>0,"safe countdown resumes")
	var foot=Ground.Unit.new()
	foot.team=1
	foot.kind=0
	foot.pos=home+Vector3.RIGHT*68.
	sim.units.append(foot)
	sim._index()
	for i in 30:m.tick(sim,u,DT,combat)
	row=snapshot(sim,1)
	check(row.in_service==2 and row.supply==0 and row.unsafe&(1<<9)!=0,"hostile station transmitted")
	sim.units.clear()
	sim._index()
	m.locate(sim,u)
	for i in 419:m.tick(sim,u,DT,combat)
	check(not m.ready and u.armor.parts.breech==0,"no early service at 419 ticks")
	m.tick(sim,u,DT,combat)
	row=snapshot(sim,1)
	check(row.ready and row.supply==7000 and row.in_service==3,"server authorises change at 420 ticks")
	restored(u.armor,m.guns,m.store)
	check(row.crew==31 and row.parts.all(func(x):return x==1000),"healthy state sent")
	pilot.input[3]=1.
	for i in 12:m.tick(sim,u,DT,combat)
	check(not m.ready and m.supply==0 and m.speed>.1,"driver input leaves ready state")
	pilot.input[3]=0
	m.speed=0
	u.pos=sim.zones[8]
	sim.owners.fill(1)
	sim.owners[8]=0
	m._supply(sim,u,1.)
	check(m.in_service==4 and m.supply==0,"authoritative isolated post")
	sim.owners.fill(0)
	m._supply(sim,u,1.)
	row=snapshot(sim,1)
	check(row.posts&(1<<8)!=0 and row.supply==1000 and row.in_service==1,"frontline feed")
	sim.owners[8]=1
	m._supply(sim,u,.02)
	check(m.supply==0 and m.in_service==4,"server denies stale ownership")
	sim.remove_driver(1)
	check(sim.deploy_driver(pilot,"m16") and sim.drivers[1].motor.base==home,"redeploy keeps rear depot")

func run():
	check(Armor.depot_status(Vector3(30,120,0),Vector3.ZERO,[],0,0)==1,"horizontal radius")
	check(Armor.depot_status(Vector3(30.1,0,0),Vector3.ZERO,[],0,0)==0,"outside radius")
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	campaign()
	g.queue_free()
	await process_frame
	sandbox()
	print("VEHICLE DEPOTS ",checks-failed," / ",checks)
	quit(int(failed>0))
