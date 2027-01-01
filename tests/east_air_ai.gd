extends SceneTree
const Game=preload("res://game.gd")
const D:=1.0/60.0
var g
var l
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,note:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",l.code," ",note)

func tick():
	g.frames+=1
	g.t+=D
	for base in g.fields:base.step(D)
	g.airborne_units(D)

func traffic():
	var a=g.east_air
	check(g.planes.is_empty() and g.allies.is_empty(),"no aircraft airborne at zero")
	var side:=int(g.japanese)
	g.f.state="deck"
	g.f.runway=true
	g.f.p=g.home.center
	var rolled:=[false,false]
	for n in 60*16:
		tick()
		var opposing=g.fields[1-side]
		var aircraft=opposing.traffic
		if opposing.stage=="depart" and aircraft!=null and aircraft.vel.length()>20 and aircraft.pos.y<opposing.center.y+3:
			rolled[1-side]=true
	check(g.home.traffic==null and g.allies.is_empty(),"player holds runway")
	g.f.state="ground"
	g.f.runway=false
	g.f.p=l.zones[0 if side==0 else 8]
	var clear:=[false,false]
	var stopped:=[false,false]
	var correct:=true
	var live:=[0,0]
	var recalled:=[false,false]
	for i in 60*236:
		tick()
		for j in 2:
			var base=g.fields[j]
			live[j]=maxi(live[j],a.active(j))
			if base.traffic!=null:
				var u=base.traffic
				if base.stage=="depart" and u.vel.length()>20 and u.pos.y<base.center.y+3:rolled[j]=true
				if base.stage=="brake" and u.vel.length()>10 and u.pos.y<base.center.y+2:stopped[j]=true
				if not u.model.east or u.model.japanese!=(j==1) or u.model.variant!=int(u.bomber):correct=false
			elif not recalled[j] and base.departures>0:
				for u in a._traffic(j):
					if u.dead or u.gone:continue
					clear[j]=u.pos.y>base.center.y+50
					recalled[j]=true
					u.returning=true
					if j==side:u.state="return"
					a.due[j]=1000
					break
		if a.recovered[0]>0 and a.recovered[1]>0:break
	check(correct,"right faction and variant on each side")
	for i in 2:
		check(rolled[i] and clear[i],"accelerate on runway before climbing side "+str(i))
		check(stopped[i] and a.recovered[i]==1,"approach, wheels and recovery side "+str(i))
		check(live[i]<=a.limit(i),"air count stays bounded")

func reserve_runway():
	# After a vehicle loss the player can request the runway at any point
	# of an AI sortie. Only aircraft on the ground clear to dispersal.
	var side:=int(g.japanese)
	var base=g.home
	var a=g.east_air
	base.step(4.0)
	a.due[side]=0.0
	tick()
	var pilot=base.traffic
	check(pilot!=null and base.stage=="depart","departure queued")
	if pilot==null:return
	a.reserve()
	check(base.traffic==null and pilot.gone,"taxi clear for replacement")
	for frame in 60*52:
		tick()
		if base.traffic==null or base._plane.state!="air":continue
		pilot=base.traffic
		break
	a.reserve()
	check(not pilot.gone and base.traffic==null and pilot.state=="climb","airborne departure continues")
	if pilot.gone:return
	for frame in 60*6:tick()
	pilot.rtb()
	tick()
	check(base.traffic==pilot and base.stage=="base","join approach")
	a.reserve()
	check(pilot.state=="waveoff" and not pilot.gone and base.traffic==null,"abort approach without losing aircraft")

func pressure():
	var a=g.east_air
	var saw_ground:=[false,false]
	var saw_guard:=[false,false]
	var contacts:=0
	var salvos:=0
	var max_air:=[0,0]
	var rare:=true
	for n in 60*97:
		var before:int=g.war.shots.size()
		tick()
		if n%30==0:
			for j in 2:
				max_air[j]=maxi(max_air[j],a.active(j))
				for pilot in a._traffic(j):
					if pilot.dead or pilot.gone:continue
					if pilot.bomber and (pilot.cas.target!=null or pilot.cas.passes>0):saw_ground[j]=true
					if not pilot.bomber and pilot.age>1:saw_guard[j]=true
					if j==int(g.japanese):
						if pilot.intercept_id>=0:contacts+=1
					elif pilot._target!=null:contacts+=1
			if l.code=="berlin" and g.t<27 and a.issued[1]>0:rare=false
		for i in range(before,g.war.shots.size()):
			var s:Dictionary=g.war.shots[i]
			if s.get("cas",false) and s.k=="bomb":salvos+=1
		g.war.step(D)
		g.fx.step(D,[],g.cam.position)
	print("East air ",l.code," max ",max_air," strike ",saw_ground," fighter ",saw_guard," tracking ",contacts," bombs ",salvos)
	check(rare and max_air[1]<=a.limit(1) and max_air[0]<=a.limit(0),"limited eastern air component")
	check(saw_ground[0] and saw_guard[0],"Soviet mixed patrol")
	check(saw_guard[1] and saw_ground[1],"German mixed patrol")
	check(a.limit(0)==a.limit(1) and a.limit(1)==(3 if l.code=="seelow" else 2),"equal theatre caps")
	check(contacts>0,"fighters engage the other side")

func machine_gun():
	for u in l.units:u.dead=true
	l._index_units()
	for plane in g.planes+g.allies:plane.gone=true
	var shooter=l.spawn("tank",not g.japanese,l.zones[1],0,false,"stug3" if g.japanese else "is2")
	var enemy=g.new_enemy("fighter",shooter.pos+Vector3(0,70,-126),PI,1.0,true)
	enemy.vel=Vector3.ZERO
	var before:int=l.mg_rounds[1]
	for i in 60:
		l.clock+=0.1
		l._support_guns(shooter,0.1)
	check(l.mg_rounds[1]>before,"roof gun engages aircraft with real belt")
	check(shooter.auxiliaries!=null and shooter.auxiliaries.stations[-1].shots>0,"roof gun ammo spent")
	var crew:String=shooter.auxiliaries.stations[-1].operator
	shooter.armor.crew[crew]=0
	before=l.mg_rounds[1]
	for i in 35:
		l.clock+=0.1
		l._support_guns(shooter,0.1)
	check(l.mg_rounds[1]==before,"roof operator casualty silences gun")

func init_battle(code:String,side:int):
	g.japanese=side==1
	g.restart(false,false,code)
	l=g.land
	g.combat=true
	g.f.state="ground"
	g.f.runway=false
	g.f.p=l.zones[0 if side==0 else 8]
	g.cam.position=g.f.p

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=false
	for code in ["seelow","berlin"]:
		init_battle(code,int(code=="berlin"))
		traffic()
		reserve_runway()
		init_battle(code,int(code=="seelow"))
		pressure()
		machine_gun()
	g.queue_free()
	await process_frame
	print("EAST AIR AI ",checks-failed," / ",checks)
	quit(int(failed>0))

