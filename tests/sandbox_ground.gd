extends SceneTree
const Ground=preload("res://sandbox_ground.gd")
const View=preload("res://sandbox_ground_view.gd")
const Plan=preload("res://sandbox_plan.gd")
const Theatre=preload("res://theatre.gd")

class Replica:
	var world:=Node3D.new()
	var low_spec:=true
	var japanese:=false
	var fx
	var sound

class Combat:
	var shots:=[]
	var hits:=[]
	func _event(k,p,owner):hits.append([k,p,owner])
	func _spawn(k,team,owner,p,v,ttl):
		var shell:={"k":k,"team":team,"owner":owner,"p":p,"v":v,"ttl":ttl}
		shots.append(shell)
		return shell

var checks:=0
var errors:=0

func check(ok:bool,info:String):
	checks+=1
	if not ok:
		print("FAIL ",info)
		errors+=1

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	for code in ["iwo","okinawa"]:
		_scenario(code)
		_garrison(code)
	_malformed()
	print("SANDBOX GROUND ",checks-errors," / ",checks)
	quit(0 if errors==0 else 1)

func _scenario(code:String):
	var p:=Plan.defaults()
	p.map=code
	var sim=Ground.new(p)
	var game:=Replica.new()
	var view=View.new(game,p)
	var combat:=Combat.new()
	var first:=sim.snapshot()
	var packet=JSON.parse_string(JSON.stringify(first))
	var intact:=Ground.valid(packet)
	for i in first[1].size():
		if int(packet[1][i])!=first[1][i]:intact=false
	check(intact,"lossless snapshot")
	check(sim.forts.sites.size()>680,"surveyed positions")
	view.apply(packet)
	view.step(0.016)
	check(sim.strength==view.strength and sim.owners==view.owners,"replica state")
	check(sim.strength==[[252,10,5],[248,7,9]],"both rosters")
	check(sim.clear_strip(0,1) and sim.clear_strip(1,1) and not sim.clear_strip(0,0),"two defended airstrips")
	check(view._boats.size()==47 and sim.units[0].aboard,"first wave embarked")
	var tail=view._boats[46].model
	var gaps=packet.duplicate(true)
	gaps[2].remove_at(0)
	view.apply(gaps)
	check(view._boats[46].model==tail and not view._boats.has(0),"departures preserve hull identity")
	view.apply(packet)
	var start:Vector3=sim.units[0].pos
	sim.step(10.0,{},combat)
	check(sim.units[0].pos.distance_to(start)>67 and sim.units[0].aboard,"approach by sea")
	var strip:Vector3=sim.fields[0].center
	var old:float=sim.height(strip)
	check(absf(strip.y-old)<0.01,"graded surface")
	var bomb:={"k":"bomb","team":0,"owner":1}
	check(sim.impact(bomb,strip+Vector3.UP*50,strip-Vector3.UP*7,combat),"swept bomb")
	check(not sim.clear_strip(0,1) and sim.clear_strip(1,1),"one runway closed")
	check(sim.height(strip)<old-3.0,"server crater")
	view.apply(sim.snapshot())
	view.step(0.016)
	check(absf(sim.height(strip)-view.terrain.height_at(strip))<0.015,"matching craters")
	check(not sim.impact(bomb,Vector3(5000,20,0),Vector3(5000,-5,0),combat),"offshore pass-through")
	var gun=sim.units[-1]
	var old_aa:int=sim.strength[1][2]
	var aircraft:={"team":0,"f":{"state":"air","p":gun.pos+Vector3(14,160,60),"vel":Vector3(60,0,0)}}
	sim.step(3.0,{1:aircraft},combat)
	check(not combat.shots.is_empty(),"AA firing")
	check(sim.impact(bomb,gun.pos+Vector3.UP*60,gun.pos-Vector3.UP*5,combat),"anti-air position hit")
	check(sim.strength[1][2]<old_aa,"casualty counted")
	view.apply(sim.snapshot())
	check(view.strength==sim.strength,"casualty replicated")
	sim.step(32.4,{},combat)
	check(gun.hp>0 and sim.strength[1][2]<=old_aa,"scheduled reserves")
	sim.step(20.6,{},combat)
	check(sim.clear_strip(0,1) and absf(sim.height(strip)-old)<0.01,"runway reopens")
	check(sim.units.all(func(u):return not u.aboard) and sim.height(sim.units[0].pos)>0,"all waves ashore")
	view.apply(sim.snapshot())
	view.step(0.05)
	check(absf(view.terrain.height_at(strip)-old)<0.02,"repair replicated")
	sim.step(75.0,{},combat)
	check(sim.owners.has(0),code+" organic beach capture")
	check(sim._shot_id>0,"ground exchange")
	var data=JSON.parse_string(JSON.stringify(sim.snapshot()))
	view.apply(data)
	view.step(0.1)
	check(view.owners==sim.owners and view.strength==sim.strength,"movement replicated")
	check(sim.target(0).is_finite() and sim.target(1).is_finite(),"AI strike points")
	game.world.free()

func _garrison(code:String):
	var p:=Plan.defaults()
	p.map=code
	p.teams[0].beach=2
	p.teams[1].garrison=[0,0,0,0,0,0,0,0,3]
	p.teams[1].wave=0
	p.teams[0].rifle=5
	p.teams[0].tank=0
	p.teams[0].aa=0
	p.teams[1].rifle=0
	p.teams[1].tank=1
	p.teams[1].aa=0
	var sim:=Ground.new(p)
	check(sim.units.size()==6 and sim.units[-1].post==8,"sparse custom garrison")
	check(sim.units[0].post==Theatre.beaches(code)[2][2],"chosen landing sector")
	var tank=sim.units[-1]
	sim._damage(tank,4)
	sim.step(110,{},null)
	check(sim.strength[1]==[0,0,0],"no wave when disabled")
	for t in p.teams:
		t.rifle=256
		t.tank=16
		t.aa=12
	var full:=Ground.new(p)
	for i in Ground.MAX_EVENTS:full._mark(2,Vector3(i,10,11),true)
	var data:=full.snapshot()
	check(full.units.size()==568 and data[2].size()==60 and Ground.valid(data),"maximum roster and landing craft")
	check(JSON.stringify(data).length()<14336,"snapshot size bound")
	var berths:={}
	for b in full._boats:berths[b.dock]=true
	check(berths.size()==60,"every landing craft has a separate berth")
	# Force both directions across the old eight-bit array boundary.
	full.forts=Ground.Works.new()
	for u in full.units:u.hp=0.0
	var us=full.units[255]
	var jp=full.units[539]
	us.pos=full.fields[0].center
	jp.pos=us.pos+Vector3.FORWARD*45
	us.heading=0.0
	jp.heading=PI
	for u in [us,jp]:
		u.aboard=false
		u.hp=1.0
	full._index()
	full._fire(jp)
	full._fire(us)
	check(full._shots==[539|(255<<10),255|(539<<10)],"high-numbered riflemen exchange fire")
	full._changed=true
	var crossing:=full.snapshot().duplicate(true)
	check(Ground.valid(crossing),"wide tracer pair accepted")
	for invalid in [(568<<10),568,1<<20]:
		crossing[6]=[invalid]
		check(not Ground.valid(crossing),"out of roster firing index")
	var duplicate:=data.duplicate(true)
	duplicate[2][1]=duplicate[2][0]
	check(not Ground.valid(duplicate),"repeated boat identifier rejected")

func _malformed():
	var p:=Plan.defaults()
	var sim:=Ground.new(p)
	var packet:=sim.snapshot()
	check(not Ground.valid({}) and not Ground.valid([]),"missing payload")
	for pair in [[0,1],[1,-1],[2,60<<36],[4,1<<50],[6,999999],[7,-1]]:
		var corrupt:=packet.duplicate(true)
		corrupt[pair[0]]=[pair[1]]
		check(not Ground.valid(corrupt),"malformed slot "+str(pair[0]))
	var bad:=packet.duplicate(true)
	bad[1][0]=NAN
	check(not Ground.valid(bad),"nonfinite payload")
