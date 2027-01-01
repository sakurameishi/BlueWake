extends SceneTree
# Real meshes, aiming arcs, deterministic bursts and team-specific damage.
const Game=preload("res://game.gd")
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

func exercise(kind:String,american:bool):
	var land=g.land
	var unit=land.spawn(kind,american,land.point(140,72),0,true)
	var enemy=g.planes[0]
	var us:bool=unit.friendly
	var team:=1 if us else 2
	var aim:Vector3=unit.pos+Vector3(32,59,-148)
	var before:int=land.mg_rounds[team]
	var initial:Transform3D=unit.model.transform
	var normal=land.spawn(kind,american,land.point(97,100),0)
	check(unit.mg_ready() and not normal.mg_ready(),"selective equipment "+kind)
	var gun_mesh:Mesh
	if kind=="rifle":
		var batch=land.models._companies["rifle_US_MG" if american else "rifle_JP_MG"]
		gun_mesh=batch._gun.mesh
		check(batch._members.any(func(member):return member.root==unit.model and member.gun==unit.mg_gun),"infantry mesh tracks the individual gun")
	else:gun_mesh=unit.mg_gun.mesh
	check(gun_mesh.get_surface_count()==1 and unit.mg_tip.get_parent()==unit.mg_gun,"visible pivot and muzzle")
	check(unit.mg_angles(unit.pos+Vector3.UP*100)==Vector2.INF and unit.mg_angles(unit.pos+Vector3(0,30,110))==Vector2.INF,"elevation and traverse limits")
	enemy.pos=aim
	enemy.vel=Vector3.ZERO
	g.f.p=aim
	g.f.state="air"
	g.f.vel=Vector3.ZERO
	for i in 7: land._close_air(unit,0.1)
	check(land.mg_rounds[team]==before,"friendly crossing inhibits fire")
	if us: g.f.state="deck"
	else: enemy.gone=true
	var state:int=land.rng.state
	for i in 6: land._close_air(unit,0.1)
	check(land.rng.state==state,"close AA does not consume ground engagement RNG")
	check(land.mg_rounds[team]==before+2 and unit.mg_cooldown>1.0 and unit.mg_cooldown<2.8,"short, paced burst "+kind)
	if land.mg_rounds[team]>before:
		var s:Dictionary=g.war.shots[-1]
		check(s.field_mg and s.team==team and s.k==("escort" if us else "enemy"),"tracer assigned to correct team")
		check(is_equal_approx(s.aa_scale,0.10),"light field MG damage is isolated from aircraft guns")
		check(s.model.position.distance_to(s.pos)<0.001 and s.v.y>0 and s.pos.y>unit.pos.y+1,"tracer starts above gun platform")
		g.cam.position=unit.pos
		g.war.advance(s,1.0/60)
		check(s.model.visible and s.model.scale.x<0.10 and s.model.scale.z<0.40 and (-s.model.basis.z).normalized().dot(s.v.normalized())>0.999,"short, aligned MG streak up close")
	check(initial==unit.model.transform and (kind=="rifle" or unit.mount.rotation==Vector3.ZERO),"main weapon and chassis independent")
	for i in 600: land._close_air(unit,0.1)
	var total:int=land.mg_rounds[team]-before
	check(total>=42 and total<=62,"sustained paired bursts over one minute "+kind+" "+str(total))
	unit.mg_cooldown=0
	aim=unit.pos+Vector3(0,56,-501)
	enemy.pos=aim
	g.f.p=aim
	before=land.mg_rounds[team]
	for i in 8: land._close_air(unit,0.1)
	check(land.mg_rounds[team]==before and unit.mg_gun.rotation.x==0,"range cutoff returns mount to rest")
	if kind=="tank":
		var base:Transform3D=unit.mg_frame()*unit.mg_gun.transform
		var point=unit.contact(base.origin+Vector3.UP,base.origin-Vector3.UP,0.0)
		check(point!=null and point.y>unit.pos.y+2.7,"roof gun has independent swept contact")
		if point!=null: unit.hurt(0.06,point,land.models)
		check(not unit.dead and unit.turret==1.0 and unit.tracks==1.0 and not unit.mg_ready(),"destroying pintle leaves main gun operable")
	else:
		unit.hurt(2.0,unit.aim_point(),land.models)
		check(not unit.mg_ready(),"disabled infantry cannot fire")
	enemy.gone=false
	enemy.pos=unit.pos+Vector3(20,50,-100)
	g.f.p=enemy.pos
	for i in 10: land._close_air(unit,0.1)
	check(land.mg_rounds[team]==before,"no post-damage fire")
	unit.dead=true
	normal.dead=true

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for low in [false,true]:
		g.low_spec=low
		g.restart(false,false,"iwo")
		g.new_enemy("fighter",g.land.center+Vector3.UP*400,PI,-1)
		var land=g.land
		land._wave()
		check(land.column.size()==(2 if low else 3) and land.transports[0].cargo.size()==(6 if low else 8),"scenario scaling")
		var armed:=0
		var rifles:=0
		for u in land.units:
			if u.kind=="rifle":
				rifles+=1
				if u.mg_ready(): armed+=1
		check(armed>0 and armed<rifles and rifles==(288 if low else 504),"mixed rifle squads")
		check(land.column[1].mg_ready() and not land.column[0].mg_ready(),"mixed tank platoon")
		for kind in ["rifle","tank"]:
			exercise(kind,true)
			exercise(kind,false)
		var shield=land.spawn("tank",true,land.point(140,80),0,true)
		var a:Vector3=shield.pos+Vector3(0,23,-120)
		var pos:Vector3=shield.pos+Vector3.FORWARD*25.0
		pos.y=land.terrain.height_at(pos)
		land.forts.place("hangar",pos,PI/2)
		check(not land.forts.trace(shield.mg_barrel(),a).is_empty(),"hangar side blocks sightline")
		g.planes[0].pos=a
		g.f.state="deck"
		var count:int=land.mg_rounds[1]
		for i in 12: land._close_air(shield,0.1)
		check(land.mg_rounds[1]==count,"hangar blocks tracer")
		for team in [1,2]:
			var soldier=land.spawn("rifle",team==2,land.point(140,120),0)
			land.hit([soldier.aim_point(),soldier],"gun",team,true)
			check(soldier.dead and land.air_hits[team]==1 and land.air_kills[team]==1 and land.hits==0,"air strike credit stays with its side")
	g.queue_free()
	await process_frame
	print("FIELD AA ",checks-failed," / ",checks)
	quit(0 if failed==0 else 1)
