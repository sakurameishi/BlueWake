extends SceneTree
# Contact tests use the flat Iwo runway, actual launch ports, the normal
# aircraft dynamics and Combat's swept projectile/terrain collision.
const Game=preload("res://game.gd")
const Wingman=preload("res://wingman.gd")
const D:=1.0/60
var checks:=0
var failed:=0
var g

func check(ok:bool,msg:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",msg)

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func _aircraft(team:int,heavy:bool,p:Vector3):
	var a
	if team==1:
		a=Wingman.new()
		a.setup(g,"ground",null,1,false,heavy)
		g.allies.append(a)
		a.staged=false
		a.state="mission"
		a.speed=93 if heavy else 106
		a.pos=p
		a.vel=Vector3.FORWARD*a.speed
		a.model.visible=true
		a.model.position=p
	else:
		a=g.new_enemy("bomber" if heavy else "fighter",p,0,1.0)
		a.ground_attack=true
	return a

func _flight(team:int,heavy:bool):
	var land=g.land
	for u in land.units: u.dead=true
	for a in g.allies+g.planes: a.gone=true
	var x:=138.0 if team==1 else 185.0
	var p:Vector3=land.point(x,-130 if heavy else 95)
	var target=land.spawn("tank" if heavy else "aa",g.japanese==(team==1),p,PI)
	var air=_aircraft(team,heavy,p+Vector3(0,203 if heavy else 245,1530))
	var cover=land.spawn("rifle",target.us,p+Vector3(58,0,-94),PI)
	var hits:int=land.air_hits[team]
	var kills:int=land.air_kills[team]
	var start:Vector3=air.pos
	var release:=false
	var muzzle:=false
	var fell:=false
	var count:=0
	var attributed:=true
	var clear:=true
	var pass_ended:=false
	for i in 5400:
		g.frames+=1
		g.t+=D
		var size:int=g.war.shots.size()
		if team==1: air.step(D,g,g.wing)
		else: air.update(D,g)
		clear=clear and air.pos.y>land.terrain.height_at(air.pos)+6
		if g.war.shots.size()>size:
			var shot=g.war.shots.back()
			attributed=attributed and shot.team==team and shot.get("cas",false) and shot.wingman==(team==1)
			if shot.k=="bomb":
				count+=1
				release=release or (target.hp==1 and shot.pos.distance_to(target.pos)>300 and shot.v.dot(air.vel)>5000)
			if shot.k=="gun":
				var flash=air.model.get_node_or_null("MuzzleFlash")
				muzzle=muzzle or (flash!=null and flash.visible and shot.pos.distance_to(air.model.transform*flash.position)<3.0)
		for s in g.war.shots:
			if s.k=="bomb" and s.v.y< -20: fell=true
		g.war.step(D)
		g.fx.step(D,g.ships,g.cam.position)
		if air.cas.done and g.war.shots.is_empty():
			pass_ended=true
			break
	print("CAS team ",team," heavy ",heavy," shots ",air.cas.rounds," bombs ",count," contacts ",land.air_hits[team]-hits," kills ",land.air_kills[team]-kills," hp ",target.hp," elapsed ",air.age," s")
	check(attributed and clear and air.pos.distance_to(start)>100,"physical mission, correct attribution and terrain clearance")
	check(land.air_hits[team]>hits and target.hp<1,"live ordnance strikes hostile ground unit")
	check(muzzle and air.cas.rounds>0 and air.cas.rounds<=12,"limited strafing pass with attached muzzle flash")
	check(pass_ended and air.returning,"break away and return")
	if heavy:
		check(count==2 and release and fell and air.cas.left==0,"two racks released, inherited velocity, gravity, no instant damage")
		check(target.dead and land.air_kills[team]>kills,"tank destroyed by physical impact")
		if team==1: check(air.stores.bomb==0 and air.dropped,"actual stores expended")
	else:
		check(count==0 and air.cas.left==0 and not cover.dead,"fighter does not invent bombs")
	check(g.f.aces==0 and land.hits==0 and g.war.last_hit.is_empty(),"no pilot score for AI fire")

func _safety(team:int):
	var l=g.land
	for u in l.units: u.dead=true
	for a in g.allies+g.planes: a.gone=true
	# Keep both vehicles inside the active airfield's 485 m search area.
	var approach:Vector3=l.zones[4]-l.center
	var p:Vector3=l.point(approach.x+38,approach.z+54)
	var a=_aircraft(team,true,p+Vector3(0,203,550))
	var enemy=l.spawn("tank",g.japanese==(team==1),p,PI)
	var friendly=l.spawn("rifle",not enemy.us,p+Vector3.RIGHT*45,0)
	friendly.vel=Vector3.LEFT*3
	check(not a.cas._safe(a,g,team,a.pos,p,6.0,true),"wait for friendly infantry approaching the blast area")
	friendly.vel=Vector3.ZERO
	check(a.cas._safe(a,g,team,a.pos,p,6.0,true),"clear ground after troops stop")
	var other=_aircraft(team,false,a.pos.lerp(p,0.5))
	other.vel=Vector3.ZERO
	check(not a.cas._safe(a,g,team,a.pos,p,1.0,false),"friendly aircraft on gun line")
	other.pos=a.pos.lerp(p,0.5)+Vector3.UP*(0.125*9.81*36.0)
	check(not a.cas._safe(a,g,team,a.pos,p,6.0,true),"friendly plane crossing above drop chord")
	other.gone=true
	check(a.cas._safe(a,g,team,a.pos,p,1.0,false),"lane clear")
	var second=l.spawn("tank",enemy.us,p+Vector3(99,0,0),0)
	var wing=_aircraft(team,true,a.pos+Vector3(30,0,30))
	a.cas.guide(a,g,D,team)
	wing.cas.guide(wing,g,D,team)
	check(a.cas.target==enemy and wing.cas.target==second,"two pilots split targets")
	a.pos+=Vector3.BACK*1750
	enemy.dead=true
	a.cas.guide(a,g,D,team)
	check(a.cas.target==second,"pick a new target when naval fire destroys the first one en route")
	l.phase=l.zones.size()
	wing.cas.guide(wing,g,D,team)
	check(wing.cas.done and wing.cas.target==null,"no ground attacks after victory")
	l.phase=4

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.restart(false,false,"iwo")
	g.land.phase=4
	g.combat=true
	for team in [1,2]:
		_flight(team,true)
		_flight(team,false)
		_safety(team)
	g.queue_free()
	await process_frame
	await process_frame
	print("AIR SUPPORT ",checks-failed," / ",checks)
	quit(int(failed>0))
