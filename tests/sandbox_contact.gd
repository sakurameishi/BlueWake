extends SceneTree
# Isolate the authoritative ground tick on each island's actual runway.
const Ground=preload("res://sandbox_ground.gd")
const Plan=preload("res://sandbox_plan.gd")
var checks:=0
var failed:=0
var sim
var field:Dictionary
var frame:Basis

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	for code in ["iwo","okinawa"]:
		var plan:=Plan.defaults()
		plan.map=code
		sim=Ground.new(plan)
		field=sim.fields[0]
		frame=field.inv.transposed()
		approach()
		observation()
		pressure()
		squad()
		vehicles()
		refill()
	print("SANDBOX CONTACT ",checks-failed," / ",checks)
	quit(0 if failed==0 else 1)

func approach():
	reset()
	var tank=spawn(0,-6,191,"sherman")
	var wing=spawn(0,6,191,"sherman")
	var foot=spawn(0,0,185)
	var foe=spawn(1,0,-190,"chi_ha")
	for u in [tank,wing,foot]:
		u.road=PackedVector3Array([u.pos,u.anchor])
		u.leg=1
	sim.step(0.6,{},null)
	check(tank.locked==foe.index and tank.encounter.phase=="march" and tank.pos.distance_to(at(-6,191))>4.0,"distant fire does not beach armor")
	check(foot.encounter.alert(sim.elapsed) and foot.encounter.phase=="march" and foot.vel.length()>5.0,"long range report does not pin the column")
	foe.pos=at(0,9)
	sim._index()
	for u in [tank,wing]:
		sim._scan(u)
		sim._move(u,Ground.STEP)
	check(tank.encounter.phase=="advance" and wing.encounter.phase=="support","one armored element enters the perimeter")
	sim.elapsed=4.2
	for u in [tank,wing]:
		sim._scan(u)
		sim._move(u,Ground.STEP)
	check(tank.encounter.phase=="support" and wing.encounter.phase=="advance","armored support changes over")

func check(ok:bool,label:String):
	checks+=1
	if ok:return
	failed+=1
	print("FAIL ",sim.code," ",label)

func reset():
	sim.units.clear()
	sim._index()
	sim.forts=Ground.Works.new()
	sim.elapsed=0.2
	sim._regroup=0.0
	sim._replan=INF
	sim._waves=[INF,INF]
	sim._shot_id=0
	sim._shots.clear()
	sim.strength=[[0,0,0],[0,0,0]]

func at(x:float,z:float)->Vector3:
	return field.center+frame*Vector3(x,0,z)

func spawn(team:int,x:float,z:float,vehicle:=""):
	var u:=Ground.Unit.new()
	u.index=sim.units.size()
	u.team=team
	u.post=field.index
	u.pos=at(x,z)
	u.anchor=at(x,-240 if team==0 else 240)
	u.heading=field.heading+(PI if team==1 else 0.0)
	if not vehicle.is_empty():
		u.kind=1
		u.motor=Ground.Motor.new(u,vehicle)
		u.motor.pose(sim,u)
	sim.units.append(u)
	sim.strength[team][u.kind]+=1
	sim._index()
	return u

func observation():
	reset()
	var a=spawn(0,0,160)
	var b=spawn(1,0,90)
	sim.forts.place("wall",at(0,123),-field.heading)
	sim._scan(a)
	check(a.locked==-1 and not a.encounter.alert(sim.elapsed),"no wall vision")
	var c=spawn(1,26,47)
	c.aboard=true
	sim._scan(a)
	check(not a.encounter.alert(sim.elapsed),"embarked troops excluded")
	c.aboard=false
	sim._scan(a)
	check(a.locked==c.index and a.locked!=b.index,"shoot past hidden nearest target")
	var last:Vector3=a.encounter.point
	var seen:float=a.encounter.seen
	c.pos=at(0,44)
	sim.elapsed+=0.2
	sim._fire(a)
	check(sim._shot_id==0 and a.locked<0 and a.encounter.point==last,"recheck sight before fire")
	sim.elapsed=seen+2.1
	sim._scan(a)
	sim._move(a,Ground.STEP)
	check(a.encounter.phase=="search" and a.encounter.seen==seen,"short search, no hidden tracking")
	sim.elapsed=seen+7.2
	var origin:Vector3=a.pos
	sim._move(a,Ground.STEP)
	check(a.encounter.phase=="march" and origin.distance_to(a.anchor)>a.pos.distance_to(a.anchor),"resume orders")
	reset()
	a=spawn(0,0,135)
	sim.forts.place("wall",at(0,82),-field.heading)
	for i in 6:spawn(1,i*0.45,48-i*4)
	c=spawn(1,26,0)
	sim._scan(a)
	sim._scan(a)
	check(a.locked==c.index,"bounded scans rotate beyond a hidden row")

func pressure():
	reset()
	var a=spawn(0,0,-60)
	var b=spawn(1,0,-151)
	sim.forts.place("wall",at(9,-65),-field.heading)
	sim._scan(a)
	a.encounter.incoming(sim.elapsed,1.15)
	sim._move(a,Ground.STEP)
	check(a.encounter.phase=="evade" and a.encounter.refuge,"select intact lateral cover")
	for i in 13:
		sim.elapsed+=Ground.STEP
		sim._move(a,Ground.STEP)
	sim._scan(a)
	check(a.locked<0 and not sim._visible(a.pos+Vector3.UP*1.5,sim._eye(b)),"break contact behind cover")
	# Six independent panels now share the wall. Breach only the panel
	# on the actual sight line after the soldier finishes his dash.
	var eye:Vector3=a.pos+Vector3.UP*Ground.Contact.EYE[a.encounter.stance]
	var shield:Array=sim.forts.first(eye,sim._eye(b))
	check(not shield.is_empty(),"sight actually crosses a wall panel")
	if not shield.is_empty():shield[1].health=0
	check(sim.forts.sites.filter(func(panel):return panel.health>0).size()==5,"flanks remain solid")
	sim._scan(a)
	check(a.locked==b.index,"breach immediately opens sight")
	reset()
	a=spawn(0,0,70)
	spawn(0,0,44)
	b=spawn(1,0,-21)
	sim._scan(a)
	sim._fire(a)
	check(a.locked==b.index and sim._shot_id==0,"hold fire for crossing ally")
	sim._move(a,Ground.STEP)
	check(a.encounter.phase=="clear","shift to clear the lane")
	for i in 8:
		sim.elapsed+=Ground.STEP
		sim._move(a,Ground.STEP)
	sim._fire(a)
	check(sim._shot_id==1 and b.encounter.stress(sim.elapsed)>0,"resume fire and suppress")

func squad():
	reset()
	var left=spawn(0,-6,95)
	var right=spawn(0,6,95)
	var target=spawn(1,0,-60)
	for u in sim.units:u.cooldown=10.0
	sim.step(1.0,{},null)
	check(left.encounter.phase=="flank" and right.encounter.phase=="cover","one file covers the other")
	check(left.pos.distance_to(at(-6,95))>3.0 and right.pos.distance_to(at(6,95))<0.1,"only flanking file advances")
	sim._fire(left)
	check(sim._shot_id==0,"moving file leaves fire to its covering element")
	sim.step(3.6,{},null)
	check(right.encounter.phase=="flank" and left.encounter.phase=="cover","swap bounding roles")
	check(Ground.valid(sim.snapshot()),"formation uses existing ground snapshot")
	reset()
	left=spawn(0,0,100)
	right=spawn(0,20,100)
	target=spawn(1,0,-10)
	sim.forts.place("wall",at(0,50),-field.heading)
	sim.step(0.2,{},null)
	check(left.encounter.alert(sim.elapsed) and left.locked==-1 and left.encounter.point==right.encounter.point,"local report grants no fire permission")
	check(left.encounter.direct<0 and right.encounter.direct>0 and not left.flash,"reports stay secondhand")

func vehicles():
	reset()
	var scout=spawn(0,0,-50)
	var tank=spawn(1,0,-140,"chi_ha")
	sim._scan(scout)
	sim._fire(scout)
	sim._move(scout,Ground.STEP)
	check(scout.locked<0 and scout.encounter.vehicle and sim._shot_id==0,"rifles withhold fire against armor")
	check(scout.encounter.phase=="evade","infantry breaks away from armor")
	tank.motor.reload=3.0
	scout.pos=at(24,-54)
	sim._armor_ai(tank,{},null)
	check(absf(tank.motor.turret)>0.02 and tank.motor.reload>0,"train turret during reload")
	var before:Vector3=tank.pos
	var front:=Vector3(sin(tank.heading),0,-cos(tank.heading))
	tank.encounter.incoming(sim.elapsed,1.25)
	sim._move(tank,Ground.STEP)
	check(tank.encounter.phase=="evade" and (tank.pos-before).dot(front)<0,"reverse under pressure")

func refill():
	reset()
	var a=spawn(1,0,-130)
	spawn(0,0,0)
	sim._scan(a)
	a.encounter.incoming(sim.elapsed,1.2)
	sim._move(a,Ground.STEP)
	var old=a.encounter
	sim._damage(a,2.0)
	sim.elapsed+=10.0
	sim._waves[1]=0
	sim._reinforce(1)
	check(a.hp>0 and a.encounter!=old and a.locked<0 and a.encounter.phase=="march","fresh reserve has no stale target")
	check(a.encounter.stress(sim.elapsed)==0 and not a.encounter.alert(sim.elapsed),"reserve pressure cleared")
