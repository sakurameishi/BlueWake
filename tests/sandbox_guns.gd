extends SceneTree
const Wire=preload("res://net_protocol.gd")
const Room=preload("res://sandbox_match.gd")
const Ground=preload("res://sandbox_ground.gd")
const Plan=preload("res://sandbox_plan.gd")
const DT:=1.0/60.0
var checks:=0
var failed:=0
var room
var sim
var combat

func check(ok:bool,label:String):
	checks+=1
	if ok:return
	failed+=1
	print("FAIL ",label)

func drive(a:Dictionary,yaw:float,pitch:float,primary:bool,aux:bool,mode:int)->bool:
	var packet:=[0,a.seq+1,a.generation,0,0,yaw,pitch,1,0,int(primary),int(aux),0,mode]
	return room.control(a.id,Wire.read(Wire.small(packet)))

func run_driver(id:int):
	var us:=id==1
	var a:Dictionary=room.players[id]
	var u=sim.drivers[id]
	var m=u.motor
	u.pos=sim.fields[0].center
	u.heading=0
	m.base=u.pos
	var guns:Array=m.guns.stations
	check(not drive(a,0,0,false,true,guns.size()+1),"unavailable station rejected")
	check(drive(a,0,0,true,true,0),"linked input")
	m.tick(sim,u,DT,combat)
	check(m.shots==1 and combat._live.size()==(4 if us else 2),"separate main and auxiliary mounts")
	check(m.store.mg==899 and guns[0].shots==1,"first station ammunition")
	check(guns[-1].shots==int(us),"rear weapon cannot fire forward")
	var remaining:float=m.reload
	var selected:=guns.size()
	var goal:=0.74 if us else PI
	check(drive(a,goal,0.19,true,false,selected),"station intent accepted")
	combat._live.clear()
	for k in 48:m.tick(sim,u,DT,combat)
	check(absf(m.turret)<0.001 and m.shots==1 and m.reload<remaining and m.reload>0,"independent pintle or rear sight")
	check(not combat._live.is_empty(),"gun fired during cannon cycle")
	if not combat._live.is_empty():
		var shot:Dictionary=combat._live[-1]
		var gun:Dictionary=guns[-1]
		check(shot.caliber==gun.caliber and shot.owner==id and shot.ammo_type=="mg","station ballistics")
		check(shot.origin.distance_to(gun.muzzle)<0.002 and shot.v.normalized().dot(gun.dir)>0.9998,"actual muzzle path")
		check(shot.v.z<0 if us else shot.v.z>0,"turret rear orientation")
	var state:Dictionary=m.state(u)
	check(state.station==selected and state.guns[-1][7]==guns[-1].shots,"station counters reflected")
	check(Wire._valid_seat({"role":"vehicle","s":"queued","car":state},a.team),"authoritative seat")
	for pair in [[0,31417],[1,NAN],[2,9999],[3,666],[4,99999],[5,-1],[6,4],[7,-1]]:
		var bad:=state.duplicate(true)
		bad.guns[0][pair[0]]=pair[1]
		check(not Wire._valid_seat({"role":"vehicle","s":"queued","car":bad},a.team),"invalid gun field "+str(pair[0]))
	var total:int=guns[-1].shots
	a.quiet=0.52
	for k in 40:m.tick(sim,u,DT,combat)
	check(guns[-1].shots==total,"lost input expires")
	var who:String=guns[-1].operator
	u.armor.crew[who]=0
	drive(a,goal,0.19,false,true,selected)
	for k in 60:m.tick(sim,u,DT,combat)
	check(guns[-1].shots==total and not guns[-1].ready,"crew loss stops fire")
	u.armor.crew[who]=1
	drive(a,goal,0.19,false,false,selected)
	for k in 760:m.tick(sim,u,DT,combat)
	check(m.ready and guns[-1].ammo==guns[-1].capacity and guns[-1].belt==guns[-1].size,"safe resupply")
	combat._live.clear()
	sim.remove_driver(id)
	room.leave(a.peer)

func ai():
	var u:=Ground.Unit.new()
	u.kind=1
	u.index=0
	u.team=0
	u.pos=sim.fields[0].center
	u.motor=Ground.Motor.new(u,"sherman")
	u.motor.reload=6.0
	var foe:=Ground.Unit.new()
	foe.kind=0
	foe.index=1
	foe.team=1
	foe.pos=u.pos+Vector3(0,0,-81)
	sim.units.append(u)
	sim.units.append(foe)
	sim._index()
	var plane:={"team":1,"f":{"state":"air","p":u.pos+Vector3(75,65,-88),"vel":Vector3.ZERO}}
	for j in 9:
		sim.elapsed=j*Ground.STEP
		sim._armor_ai(u,{6:plane},combat)
	var low:=false
	var high:=false
	for shot in combat._live:
		low=low or (shot.caliber<8 and shot.v.y<20)
		high=high or (shot.caliber>12 and shot.v.y>200)
	check(low and high and u.motor.shots==0,"AI suppresses infantry and tracks aircraft during reload")
	var data:Array=sim.snapshot().duplicate(true)
	check(Ground.valid(data) and data[8].size()==1,"AI mount stream")
	data[8][0][0]=1
	check(not Ground.valid(data),"rifle cannot own a turret pose")
	data[8][0][0]=0
	data[8][0][1]=1<<23
	check(not Ground.valid(data),"reject malformed AI pose")

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	for code in ["iwo","okinawa"]:
		var plan:=Plan.defaults()
		Plan.change_mode(plan,"free")
		plan.map=code
		for t in plan.teams:
			for field in ["fighter","bomber","rifle","tank","aa"]:t[field]=0
		room=Room.new(plan)
		sim=room.ground
		combat=room.combat
		sim.forts=Ground.Works.new()
		for team in 2:
			var id:int=room.join(100+team,team)
			var a:Dictionary=room.players[id]
			check(room.control(id,[0,1,a.generation,1]),"deploy armor")
			run_driver(id)
		ai()
	print("SANDBOX GUNS ",checks-failed," / ",checks)
	quit(int(failed>0))
