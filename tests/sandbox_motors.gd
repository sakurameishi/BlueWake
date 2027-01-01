extends SceneTree
const Armor=preload("res://armor.gd")
const Plan=preload("res://sandbox_plan.gd")
const Ground=preload("res://sandbox_ground.gd")
const Combat=preload("res://net_combat.gd")
const Flight=preload("res://flight.gd")
const Wire=preload("res://net_protocol.gd")
const DT:=1.0/60.0
var passed:=0
var count:=0

func check(ok:bool,label:String):
	count+=1
	if ok:passed+=1
	else:print("FAIL ",label)

func seat(id:int)->Dictionary:
	return {"id":id,"team":0 if id<5 else 1,"attacker":0,"quiet":0.0,"input":[0,0,0,0,0,0,0,0,0,0,0,0]}

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	for code in ["iwo","okinawa"]:
		var plan:=Plan.defaults()
		plan.map=code
		var sim:=Ground.new(plan)
		for side in 2:
			var n:=0
			for u in sim.units:
				if u.team!=side or u.kind!=1:continue
				check(u.vehicle==Plan.vehicle(plan,side,n) and u.armor!=null,code+" distinct AI armor")
				n+=1
			var strike:=sim.target(side,9)
			var other:=sim.target(side,10)
			check(strike.distance_to(other)>55,code+" distributed strike "+str(side))
		var initial:Array=sim.snapshot()[1].duplicate()
		for id in range(1,9):
			var a:=seat(id)
			var ids:Array=Armor.ROSTERS[a.team]
			var vehicle:String=ids[(id-1)%ids.size()]
			check(sim.deploy_driver(a,vehicle),code+" deploy "+vehicle)
			if not sim.drivers.has(id):continue
			var u=sim.drivers[id]
			var state:=sim.driver_state(id)
			check(state.type==vehicle and u.pos.y>0.1 and not sim.forts.blocked(u.pos,1.8),code+" safe deployment")
			check(Wire._valid_seat({"role":"vehicle","s":"queued","car":state},a.team),code+" valid state")
			for j in range(1,id):
				if sim.drivers.has(j):check(sim.drivers[j].pos.distance_to(u.pos)>7.99,code+" separation")
		check(sim.snapshot()[1]==initial,code+" no change to army")
		check(not sim.deploy_driver(seat(1),"ta_se"),"wrong army forbidden")
		for i in range(1,9):sim.remove_driver(i)
		check(sim.driver_state(1).is_empty(),"leave no ghost")
		for t in plan.teams:
			t.rifle=0
			t.tank=0
			t.aa=0
		_run(Ground.new(plan))
		_combined(plan)
	_pressure()
	print("SANDBOX MOTORS ",passed," / ",count)
	quit(0 if passed==count else 1)

func _run(sim):
	var c:=Combat.new()
	c.setup("fleet")
	c.ground=sim
	# Run the ballistic checks on a graded, obstacle-free runway on each island.
	var pos:Vector3=sim.fields[0].center
	sim.forts=Ground.Works.new()
	var a:=seat(1)
	var b:=seat(5)
	check(sim.deploy_driver(a,"pershing") and sim.deploy_driver(b,"chi_ha"),"opposed drivers")
	var u=sim.drivers[1]
	var v=sim.drivers[5]
	u.pos=pos
	u.heading=0
	u.motor.base=pos
	v.pos=pos+Vector3(0,0,-40)
	v.heading=PI
	v.motor.pose(sim,v)
	a.input[3]=1.0
	for i in 90:sim.step(DT,{},c)
	check(u.motor.speed>2 and u.vel.z< -2 and u.pos.z<pos.z-1,"traction")
	a.quiet=0.39
	a.input[9]=1
	for i in 40:sim.step(DT,{},c)
	check(u.motor.speed==0 and c._live.is_empty(),"stale commands")
	a.quiet=0.0
	a.input[3]=0
	a.input[9]=0
	a.input[5]=1.0
	sim.step(DT,{},c)
	check(u.motor.turret<0 and u.motor.turret> -0.02,"traverse lag")
	a.input[5]=0.0
	a.input[6]=-0.026
	a.input[9]=1
	for i in 8:
		sim.step(DT,{},c)
		for j in range(c._live.size()-1,-1,-1):
			if c._advance(c._live[j],DT,{}):c._live.remove_at(j)
	a.input[9]=0
	var report:Dictionary=sim.driver_state(1).report
	check(u.motor.shots==1 and u.motor.store.ap==41 and u.motor.reload>8.5,"AP reload")
	check(not report.is_empty() and report.penetrated and Wire._valid_replay(report),"server replay "+str(report))
	check(v.motor.hits==1 and b.attacker==1,"damage ownership")
	sim.remove_driver(5)
	u.armor.parts.left=0.0
	u.armor.parts.engine=0.0
	u.armor.fire=12.0
	a.input[8]=1
	for i in 182:sim.step(DT,{},c)
	check(u.armor.fire==0 and u.armor.parts.engine==0,"extinguish first")
	for i in 362:sim.step(DT,{},c)
	check(u.armor.parts.engine==1 and u.armor.parts.left==1,"repair mobility")
	a.input[8]=0
	for i in 430:sim.step(DT,{},c)
	check(u.motor.ready and u.motor.store.ap==42,"rearms in safety")
	check(sim.deploy_driver(b,"chi_ha"),"enemy arrives")
	v=sim.drivers[5]
	v.pos=u.pos+Vector3(0,0,-80)
	sim.step(DT,{},c)
	check(not u.motor.ready and u.motor.supply==0,"threat interrupts safe change")
	# Place the centre of the returned two-metre panel on the ray,
	# rather than the seam where two independent wall pieces meet.
	var cover:Dictionary=sim.forts.place("wall",u.pos+Vector3(-1,0,-17),0)
	var start:Vector3=u.pos+Vector3.UP
	var end:Vector3=v.pos+Vector3.UP
	var previous:int=v.motor.hits
	var shot:={"k":"gun","team":0,"owner":1,"vehicle":"pershing","caliber":90,"ammo_type":"ap","origin":start}
	check(sim.impact(shot,start,end,c) and v.motor.hits==previous and cover.health<=0,"cover stops the first round")
	check(not sim.forts.first(start+Vector3.RIGHT*2,end+Vector3.RIGHT*2).is_empty(),"neighbour panel remains")
	check(sim.impact(shot,start,end,c) and v.motor.hits>previous,"breach opens line of fire")
	sim.remove_driver(5)
	var target:=4
	u.pos=sim.zones[target]
	u.post=0
	sim._capture(80.0)
	check(sim.owners[target]==0 and u.post==target,"human capture without AI slots")
	sim.remove_driver(1)
	for id in ["m16","ta_se"]:
		var pilot:=a if id=="m16" else b
		check(sim.deploy_driver(pilot,id),"mobile AA")
		var aa=sim.drivers[pilot.id]
		aa.pos=pos
		aa.heading=0
		aa.motor.pose(sim,aa)
		var foot=Ground.Unit.new()
		foot.kind=0
		foot.team=1-pilot.team
		foot.pos=pos+Vector3(0,0,-45)
		sim.units.append(foot)
		sim._index()
		var initial:int=aa.motor.store.get("mg",aa.motor.store.get("ap",0))
		aa.motor.barrel=-0.028
		check(aa.motor.fire(sim,aa,c,2 if id=="m16" else 0),"released rounds "+id)
		var cost:=4 if id=="m16" else 1
		check(c._live.size()==cost and initial-aa.motor.store.get("mg",aa.motor.store.get("ap",0))==cost,"weapons "+id)
		for s in c._live:
			for i in 6:
				if c._advance(s,DT,{}):break
		c._live.clear()
		check(foot.hp<=0,"AA ground hit "+id)
		sim.units.clear()
		sim._index()
		aa.motor.reload=0
		aa.motor.barrel=0.29
		var aircraft:=Flight.new()
		aircraft.state="air"
		aircraft.p=pos+Vector3(0,32,-100)
		aircraft.vel=Vector3.ZERO
		var pilot2:={"team":1-pilot.team,"f":aircraft,"attacker":0}
		var players:={9:pilot2}
		aa.motor.fire(sim,aa,c,2 if id=="m16" else 0)
		for s in c._live:
			for i in 12:
				if c._advance(s,DT,players):break
		check(pilot2.attacker==pilot.id,"AA air hit "+id)
		c._live.clear()
		sim.remove_driver(pilot.id)

func _combined(plan:Dictionary):
	var sim:=Ground.new(plan)
	var c:=Combat.new()
	c.setup("fleet")
	c.ground=sim
	var point:Vector3=sim.fields[0].center
	sim.forts=Ground.Works.new()
	for side in 2:
		var driver:=seat(side*4+1)
		check(sim.deploy_driver(driver,Armor.ROSTERS[side][0]),"column leader")
		var lead=sim.drivers[driver.id]
		lead.pos=point+Vector3(31,0,-21)
		var aa:=Ground.Unit.new()
		aa.kind=1
		aa.team=side
		aa.pos=point
		aa.motor=Ground.Motor.new(aa,"m16" if side==0 else "ta_se")
		sim._escort(aa,{})
		check(aa.escort==lead.index,"escort armor "+str(side))
		var aircraft:=Flight.new()
		aircraft.state="air"
		aircraft.p=point+Vector3(0,34,-102)
		aircraft.vel=Vector3.ZERO
		var target:={"team":1-side,"f":aircraft,"attacker":0}
		for i in 5:
			sim._armor_ai(aa,{11:target},c)
			if not c._live.is_empty():break
		check(not c._live.is_empty() and c._live[0].v.y>50 and c._live[0].team==side,"mobile AA serves column")
		check(sim.threatens_column(side,aircraft.p),"fighters cover ground troops")
		c._live.clear()
		var attacker:={"team":1-side,"id":13,"f":aircraft,"bot_turn":0.0,"rack_cd":0.0,"drop":false}
		aircraft.ammo.bomb=2
		aircraft.p=lead.pos+Vector3(0,197.2,600)
		aircraft.vel=Vector3(0,0,-95)
		c._strike(attacker)
		check(attacker.drop and attacker.weapon=="bomb","bombers release on opposing armor "+str(side))
		var ally:=seat((1-side)*4+1)
		sim.deploy_driver(ally,Armor.ROSTERS[1-side][0])
		var wing=sim.drivers[ally.id]
		wing.pos=lead.pos+Vector3(5,0,-7)
		attacker.drop=false
		attacker.bot_turn=0.0
		c._strike(attacker)
		check(not attacker.drop,"avoid close friendly units")
		sim.remove_driver(ally.id)
		var attack:=Ground.Unit.new()
		attack.kind=1
		attack.team=1-side
		attack.pos=lead.pos+Vector3(0,0,62)
		attack.motor=Ground.Motor.new(attack,Armor.ROSTERS[attack.team][0])
		for i in 9:
			sim._armor_ai(attack,{},c)
			if not c._live.is_empty():break
		for s in c._live:
			for i in 12:
				if c._advance(s,DT,{}):break
		check(lead.motor.hits>0,"AI engages enemy player with actual shell")
		c._live.clear()
		sim.remove_driver(driver.id)

func _pressure():
	var p:=Plan.defaults()
	for team in p.teams:
		for k in Plan.CAPS:team[k]=Plan.CAPS[k]
		team.bomber=4
		team.fighter=4
	var room:=preload("res://sandbox_match.gd").new(p)
	for id in range(1,9):
		var side:=0 if id<5 else 1
		check(room.join(40+id,side)==id and room.control(id,[0,1,room.players[id].generation,3+side]),"full crew "+str(id))
	for i in 75:
		if i%9==0:
			for id in range(1,9):
				room.control(id,[0,2+i,room.players[id].generation,0.32,0.1,id*0.21,0.16,0,0,1,0,0])
		room.step(DT)
	var frame:=Wire.decode(Wire.snapshot(room))
	check(Wire.valid_world(frame,room.tick,"sandbox") and frame.ground[1].size()==568 and room.ground.drivers.size()==8,"max ground and drivers")
	for i in 8:check(frame.planes[i].car.shots>1,"live synchronized ammo")
