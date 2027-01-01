extends SceneTree
# Offline authority tests use the same packet codec and state machine as ENet.
const Plan=preload("res://sandbox_plan.gd")
const Room=preload("res://sandbox_match.gd")
const Wire=preload("res://net_protocol.gd")
const Armor=preload("res://armor.gd")
const DT:=1.0/60.0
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

func plan(map:String)->Dictionary:
	var p:=Plan.defaults()
	Plan.change_mode(p,"free")
	p.map=map
	for side in p.teams:
		for key in ["fighter","bomber","rifle","tank","aa","cruiser","battleship","destroyer"]:
			side[key]=0
	return p

func pick(r,id:int,choice:int)->bool:
	var seat:Dictionary=r.players[id]
	return r.control(id,Wire.read(Wire.small([0,seat.seq+1,seat.generation,choice])))

func controls(r,id:int)->Array:
	var a:Dictionary=r.players[id]
	return [0,a.seq+1,a.generation,0.0,0.7,0.0,0.2,0,0,1,0,0]

func frame(r)->Dictionary:
	var packet:=Wire.snapshot(r)
	var data:=Wire.decode(packet)
	check(Wire.valid_world(data,r.tick,"sandbox"),"accepted world tick %d"%r.tick)
	return data

func exchange():
	var r:=Room.new(plan("iwo"))
	r.join(101,0)
	r.join(102,0)
	var a:Dictionary=r.players[1]
	check(a.role=="select" and r._vacant(0),"selection does not take the deck")
	check(pick(r,1,-1) and not pick(r,1,-2),"idle at selection")
	check(not pick(r,1,4) and not pick(r,1,7),"reject unavailable models")
	check(not r.control(1,controls(r,1)),"driver controls not accepted at selection")
	check(pick(r,1,0) and a.f.state=="deck","carrier launch")
	var old_generation:int=a.generation
	check(not pick(r,1,1) and not pick(r,1,-2),"no exchange on the launch deck")
	a.age=27
	r.step(DT)
	check(a.f.state=="deck","idle selection never displaces a pilot")
	check(pick(r,2,0) and r.players[2].f.state=="queued","following pilot queues")
	# Simulate the completed arrest. Use the normal one-second service timer.
	a.f.state="parked"
	a.f.cable=1
	a.f.brakes=true
	a.f.recoveries=1
	a.f.ground_v=0
	r.step(DT)
	check(a.f.state=="service" and a.role=="air","service before selection")
	for i in 65:r.step(DT)
	check(a.role=="select" and a.f.recoveries==1 and a.deaths==0,"free selection after service")
	check(r.players[2].f.state=="deck","waiting pilot takes deck")
	check(not r.control(1,[0,100,old_generation,1]),"stale generation after service")
	check(pick(r,1,1),"exchange aircraft for tank")
	check(not pick(r,1,-2),"cannot exchange before safe resupply")
	var car:Dictionary=r.ground.driver_state(1)
	check(car.type=="sherman" and not car.ready,"assigned vehicle")
	for i in 430:r.step(DT)
	check(r.ground.driver_state(1).ready,"stationary resupply")
	check(pick(r,1,-2) and a.role=="select" and not r.ground.drivers.has(1),"release supplied vehicle")
	check(pick(r,1,3) and a.deaths==0,"switch to AA without loss")
	r.leave(101)
	check(not r.ground.drivers.has(1) and r.players[1].bot,"disconnect releases vehicle")
	check(r.join(201,0)==1 and r.players[1].role=="select","reused seat starts at selection")
	check(pick(r,1,0) and r.players[1].role=="air" and r.players[1].f.state=="queued","queue behind second pilot")
	r.combat.ships[0].parts.deck=0
	r.step(DT)
	check(r.players[1].role=="select" and not pick(r,1,0),"closed deck does not trap waiting pilot")
	check(pick(r,1,2) and r.ground.driver_state(1).type=="pershing","can choose tank when deck is closed")
	frame(r)

func respawn():
	var p:=plan("okinawa")
	p.teams[0].lives=2
	p.teams[1].lives=0
	var r:=Room.new(p)
	r.join(101,0)
	r.join(201,1)
	var a:Dictionary=r.players[1]
	var j:Dictionary=r.players[5]
	check(pick(r,1,2) and pick(r,5,4),"opposing drivers")
	var drive:=controls(r,1)
	check(r.control(1,drive) and not r.control(1,drive),"drop repeated drive packet")
	var u=r.ground.drivers[1]
	a.attacker=5
	u.hp=0.0
	r.step(DT)
	check(a.f.state=="dead" and a.deaths==1 and j.kills==1 and r.score[1]==1,"driver loss credited once")
	check(not pick(r,1,0) and pick(r,1,-1),"respawn delay only accepts heartbeat")
	check(frame(r).planes[0].car.dead,"wreck during delay")
	for i in 599:r.step(DT)
	check(a.role=="vehicle" and a.deaths==1 and a.wait>0,"full ten-second delay")
	r.step(DT)
	check(a.role=="select" and a.wait==0 and not r.ground.drivers.has(1),"vehicle loss opens selection")
	drive[1]=a.seq+100
	check(not r.control(1,drive) and pick(r,1,0),"old driving command cannot affect next aircraft")
	a.f.die("test")
	j.deaths=10
	r.ground.drivers[5].hp=0.0
	r.step(DT)
	check(a.spent and a.deaths==2 and not j.spent and j.deaths==11,"shared finite and unlimited lives")
	for i in 600:r.step(DT)
	check(not pick(r,1,1) and pick(r,1,-1) and pick(r,5,3),"out of lives spectates, unlimited can reselect")
	r.reset()
	check(r.players[1].role=="select" and r.players[1].deaths==0 and r.players[5].peer==201 and r.ground.drivers.is_empty(),"round restarts without stale drivers")
	var sea:=Room.new(plan("sea"))
	sea.join(102,0)
	check(sea.players[1].f.state=="deck" and not pick(sea,1,2),"sea pilots unchanged")
	frame(sea)

func optional_vehicle_data(data:Dictionary):
	var seat:Dictionary=data.planes[2]
	var car:Dictionary=seat.car
	check(car.has("belt") and car.belt==Armor.quad_loaded(int(car.store[2]),false),"M16 belt survives fragmented frame")
	check(car.has("depot") and car.has("posts") and car.has("unsafe") and car.has("in_service"),"supply state survives fragmented frame")
	check(not data.planes[0].car.has("belt"),"tank without a quad has no belt field")
	var old:=data.duplicate(true)
	for row in old.planes:
		if row.has("car"):
			for key in ["belt","depot","posts","unsafe","in_service"]:row.car.erase(key)
	var legacy:=Wire.decode(Wire.world(old))
	check(Wire.valid_world(legacy,data.tick,"sandbox"),"protocol 6 frame without belt or supply extensions")
	for pair in [["belt",0],["belt",800],["depot",[-515,0,37]],["posts",0],["posts",65535],
			["unsafe",0],["unsafe",1<<9],["unsafe",65535],["in_service",0],["in_service",4]]:
		var partial:Dictionary=legacy.planes[2].duplicate(true)
		partial.car[pair[0]]=pair[1]
		if pair[0]=="belt":
			partial.car.store[2]=2400
			partial.car.cycle=roundi(Armor.QUAD_CHANGE*1000)
			partial.car.reload=partial.car.cycle if pair[1]==0 else 0
		check(Wire._valid_seat(partial,0),"optional vehicle field "+str(pair))
	for pair in [["belt",804],["belt",-4],["belt",2],["belt",null],["depot",[0,0]],["depot",[0,"0",0]],
			["posts",-1],["posts",65536],["posts",1.5],["unsafe",-1],["unsafe",65536],["unsafe",2.5],
			["in_service",-1],["in_service",5],["in_service",true]]:
		var bad:=seat.duplicate(true)
		bad.car[pair[0]]=pair[1]
		check(not Wire._valid_seat(bad,0),"invalid vehicle field "+str(pair))
	var shortage:=seat.duplicate(true)
	shortage.car.store[2]=4
	shortage.car.belt=8
	check(not Wire._valid_seat(shortage,0),"belt cannot exceed remaining rounds")
	var tank:Dictionary=data.planes[0].duplicate(true)
	tank.car.belt=0
	check(not Wire._valid_seat(tank,0),"no belt extension on non-M16 seats")

func controls_and_wire():
	var p:=Plan.defaults()
	for side in p.teams:
		for k in Plan.CAPS:side[k]=Plan.CAPS[k]
		side.bomber=4
		side.fighter=4
	var r:=Room.new(p)
	for i in 8:
		var side:=i>>2
		var model:=mini(1+(i%4),Armor.ROSTERS[side].size())
		check(r.join(101+i,side)==i+1 and pick(r,i+1,model),"choose vehicle %d"%i)
		check(r.ground.driver_state(i+1).type==Armor.ROSTERS[side][model-1],"correct faction %d"%i)
	check(r.players.size()==24 and r.ground.units.size()==568 and r.ground.drivers.size()==8,"driver seats do not consume AI")
	check(r._vacant(0) and r._vacant(1),"no hidden occupied carrier")
	var cmd:=controls(r,3)
	for item in [[0,1],[1,-1],[2,INF],[3,-1.1],[4,NAN],[5,3.2],[6,1.7],[7,2],[8,0.5],[9,"0"],[10,true],[11,3]]:
		var bad:=cmd.duplicate()
		bad[item[0]]=item[1]
		check(not r.control(3,bad),"invalid input %d"%item[0])
	check(not r.control(3,[0,99,cmd[2],-3]) and not r.control(9,cmd),"bad choice and AI takeover rejected")
	check(r.control(3,Wire.read(Wire.small(cmd))),"driver command over wire")
	r.step(DT)
	check(r.ground.driver_state(3).store[2]==3196,"quad consumes four rounds")
	check(r.ground.driver_state(3).get("belt")==796,"quad consumes loaded belt first")
	for i in 30:
		pick(r,3,-1)
		r.step(DT)
	var count:int=r.ground.driver_state(3).shots
	for i in 30:r.step(DT)
	check(r.ground.driver_state(3).shots==count,"stale throttle and fire commands expire")
	var defender=r.ground.drivers[5]
	var impact:Dictionary=defender.armor.strike(Vector3(-0.65,0.5,-1.76),Vector3.BACK,140.0,"pershing","ap")
	r.ground.drivers[1].motor.replay(defender,impact)
	var data:=frame(r)
	check(data.planes[0].car.report.id=="chi_ha","hit replay transmitted")
	var receiver:=Wire.new()
	var decoded:={}
	var fragments:=Wire.fragment(Wire.world(data),r.tick)
	fragments.reverse()
	for part in fragments:decoded=receiver.receive(part,0,-1,"sandbox")
	check(not decoded.is_empty() and decoded.planes[7].car.type=="ta_se","reassemble all seat rows")
	if not decoded.is_empty():optional_vehicle_data(decoded)
	for change in [["type","ta_se"],["crew",999],["dead",true],["parts",[0]],["supply",-1],["store",[100000,0,0]],["shell",7],["report",{"id":"missing"}]]:
		var altered:=data.duplicate(true)
		altered.planes[0].car[change[0]]=change[1]
		check(not Wire.valid_world(altered,r.tick,"sandbox"),"reject bad vehicle "+str(change[0]))
	data.planes[0].car.report.fragments.append([1,"bad",3])
	check(not Wire.valid_world(data,r.tick,"sandbox"),"reject bad local trajectory")
	print("SEAT FRAME ",Wire.world(decoded).size()," compressed bytes  ",fragments.size()," fragments")

func run():
	exchange()
	respawn()
	controls_and_wire()
	print("SANDBOX SEATS ",checks-failed," / ",checks)
	quit(int(failed>0))
