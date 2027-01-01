extends SceneTree
const Plan=preload("res://sandbox_plan.gd")
const Room=preload("res://sandbox_match.gd")
const Game=preload("res://game.gd")
const Wire=preload("res://net_protocol.gd")
const DT:=1.0/60.0
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("main")

func check(value:bool,label:String):
	checks+=1
	if value:return
	failed+=1
	print("FAIL ",label)

func limits():
	var p:=Plan.defaults()
	var old:=Plan.defaults()
	old.teams[0].rifle=72
	old.teams[1].rifle=58
	check(Plan.decode(JSON.stringify(old))==old and Plan.unpack(Plan.pack(old))==old,"old saved strengths preserved")
	old.teams[1].rifle=257
	check(Plan.unpack(Plan.pack(old)).is_empty(),"reject invalid large roster")
	for t in p.teams:
		for k in Plan.CAPS:t[k]=Plan.CAPS[k]
		t.bomber=4
		t.fighter=4
		t.garrison.fill(3)
	check(Plan.unpack(Plan.pack(p))==p and Plan.decode(JSON.stringify(p))==p,"roundtrip full plan")
	check(Wire.small(["join","sandbox",1,"a".repeat(64),Plan.pack(p)]).size()<512,"bounded request")
	var data:=Plan.pack(p)
	for i in data.size():
		var malformed:=data.duplicate()
		malformed[i]=-1
		check(Plan.unpack(malformed).is_empty(),"negative parameter %d"%i)
	var room:=Room.new(p)
	for side in 2:
		for i in 4:check(room.join(10+side*4+i,side)==side*4+i+1,"team slot")
		check(room.join(99,side)==0,"no silent side switching")
	check(room.players.size()==24 and room.combat.ships.size()==32 and room.ground.units.size()==568,"maximum forces")
	for i in 75:room.step(DT)
	var packet:=Wire.snapshot(room)
	var frame:=Wire.decode(packet)
	check(Wire.valid_world(frame,room.tick,"sandbox"),"max world survives wire")
	check(packet[0]==Wire.ARMY_WORLD and packet.decode_u16(5)==568 and packet.decode_u32(1)<Wire.MAX_BYTES,"independent binary army block")
	check(frame.ground[1]==room.ground.snapshot()[1],"whole military roster survives losslessly")
	for value in [0,569,65535]:
		var bad:=packet.duplicate()
		bad.encode_u16(5,value)
		check(Wire.decode(bad).is_empty(),"invalid unit count rejected")
	for value in [0,65535]:
		var bad:=packet.duplicate()
		bad.encode_u16(7,value)
		check(Wire.decode(bad).is_empty(),"invalid roster length rejected")
	var fresh:=Wire.new()
	var parts:=Wire.fragment(packet,room.tick)
	parts.reverse()
	var assembled:={}
	for part in parts:assembled=fresh.receive(part,1,-1,"sandbox")
	check(not assembled.is_empty() and assembled.ground==frame.ground,"late join reconstructs all units out of order")
	var again:=Wire.decode(Wire.snapshot(room))
	check(again.ground[1]==frame.ground[1],"reusing the roster is lossless")
	room.ground.step(0.2,{},null)
	var advanced:=Wire.decode(Wire.snapshot(room))
	check(advanced.ground[1]!=frame.ground[1] and advanced.ground[1]==room.ground.snapshot()[1],"moving boats invalidate the unit cache")
	check(not Wire.valid_world(frame,room.tick,"fleet"),"distinct standard room")
	var scout=room.ground.units[0]
	scout.aboard=false
	scout.pos=room.ground.zones[3]
	scout.encounter.observe(room.ground.elapsed,room.ground.zones[7],false)
	var us:=Wire.frame_data(room,0)
	var jp:=Wire.frame_data(room,1)
	check(us.contacts==1<<6 and jp.contacts==0,"report from friendly position only")
	scout.encounter.incoming(room.ground.elapsed,1.2)
	check(Wire.contact_mask(room.ground,0)==2<<6,"support call overrides contact")
	check(Wire.valid_world(Wire.decode(Wire.world(us)),room.tick,"sandbox"),"report roundtrip")
	for invalid in [3,1<<18,-1,0.5,"contact"]:
		us.contacts=invalid
		check(not Wire.valid_world(us,room.tick,"sandbox"),"invalid contact report")
	frame.planes[0].base=-1
	check(not Wire.valid_world(frame,room.tick,"sandbox"),"no bogus player base")
	frame.planes[0].base=0
	frame.ground[1].pop_back()
	check(not Wire.valid_world(frame,room.tick,"sandbox"),"reject missing units")
	p.teams[0].bomber=5
	check(Plan.clean(p).is_empty(),"reject combined cap overflow")

func rules():
	for code in Plan.MODES:
		var p:=Plan.defaults()
		Plan.change_mode(p,code)
		if code=="fields":p.map="okinawa"
		if code=="free":p.map="sea"
		var r:=Room.new(p)
		check(r.players.values().all(func(a):return a.f.state=="queued"),code+" empty skies")
		check(r.join(1,0)==1,code+" first seat")
		if p.map!="sea":
			check(r.players[1].role=="select" and r.players[1].f.state=="queued",code+" waiting for choice")
			check(r.control(1,[0,1,r.players[1].generation,0]),code+" aircraft selected")
		check(r.players[1].f.state=="deck",code+" pilot first")
		r.step(DT)
		var data:=Wire.decode(Wire.snapshot(r))
		check(Wire.valid_world(data,r.tick,"sandbox"),code+" valid initial world")
		match code:
			"landing","fields":
				r.ground.owners.fill(0)
				r._objectives(44.9)
				check(r.winner==-1,"capture requires holding")
				r.ground.owners.fill(1)
				r._objectives(DT)
				check(r.held==0.0,"counterattack interrupted hold")
				r.ground.owners.fill(0)
				r._objectives(45.1)
				check(r.winner==0,"held objective")
				r.winner=-1
				r.ground.owners.fill(1)
				r.elapsed=p.minutes*60
				r._objectives(1)
				check(r.winner==1,"defenders held out")
			"fleet":
				r.combat.ships[1].sinking=true
				r._objectives(DT)
				check(r.winner==0,"fleet win")
			"air":
				r.score[1]=p.goal
				r.step(DT)
				check(r.winner==1,"kill goal")
			"free":
				r.score[1]=100
				r._objectives(DT)
				check(r.winner==-1,"unscored free play")
				r.elapsed=p.minutes*60
				r._objectives(DT)
				check(r.winner==2,"free play timer")
		r.restart_in=0.01
		r.step(DT)
		check(r.winner==-1 and r.players[1].peer==1 and r.round_id==2 and r.plan==p,"next round retains side and plan")

func scramble():
	var p:=Plan.defaults()
	p.teams[1].wave=0
	var r:=Room.new(p)
	var roll:={}
	var climb:={}
	var ok:=true
	var max_air:=0
	for i in 1280:
		r.step(DT)
		var live:=[0,0]
		for a in r.players.values():
			if a.f.state=="deck" and a.f.ground_v>6:roll[a.id]=a.base
			if a.f.state=="air":
				if not roll.has(a.id):ok=false
				if a.f.gear<0.1:climb[a.id]=true
				live[a.team]+=1
		if i<60*18:max_air=maxi(max_air,maxi(live[0],live[1]))
		if i%120==0:check(Wire.valid_world(Wire.decode(Wire.snapshot(r)),r.tick,"sandbox"),"launch packet")
	check(ok and max_air<=2,"no air spawning or massive initial group")
	check(roll.values().has(-1) and roll.values().has(-2) and roll.values().has(0),"both runways and fleet")
	check(climb.size()>=3,"rolling aircraft climb with retracting gear")
	r.ground.owners[2]=0
	r.ground.owners[4]=0
	r.lanes.clear()
	for a in r.players.values():a.f.state="queued"
	check(r._lane(r.players[9])<0 and r._lane(r.players[14])==1,"airbases change hands")
	r.ground.repairs=[30.0,30.0]
	check(r._lane(r.players[9])==-99,"damaged runway stops launches")
	r._retire(r.players[14],true)
	check(r.players[14].spent,"no optional replacement")
	r._retire(r.players[9],true)
	check(not r.players[9].spent and r.players[9].due>=r.elapsed+44,"configured air replenishment")
	var solo:=Room.new(Plan.defaults())
	solo.local_only=true
	solo.join(1,0)
	check(solo.control(1,[0,1,solo.players[1].generation,0]),"solo aircraft selected")
	solo.players[1].deaths=2
	solo.players[1].f.die("test")
	solo.step(DT)
	check(solo.winner==1 and solo.players[1].deaths==3,"last plane in solo")

func main():
	limits()
	rules()
	scramble()
	var g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.hangar.activate(20)
	g.hangar.activate(31)
	var p:Dictionary=g.editor.plan.duplicate(true)
	g.editor._activate("solo")
	check(g.online.active and g.online.link.peer==null and g.online.solo_room!=null and g.mode=="bay","offline vehicle bay from editor")
	g.bay.select(0)
	g.bay.launch()
	for i in 9:
		if g.mode=="flying" and g.f.state=="deck":break
		g.online.tick(DT,0,0,0,0,false,false,false,false)
	check(g.mode=="flying" and g.f.state=="deck","offline flight from bay")
	g.f.brakes=false
	for i in 670:
		g.f.target_p=0.16 if g.f.state=="air" else 0.0
		var pull:=0.8 if g.f.state=="deck" and g.f.speed>=g.f.rotation_speed() else 0.0
		g.online.tick(DT,1,0,0,pull,true,false,g.f.state=="air",false)
		if i%120==0:
			g.look(DT)
			g.ui.queue_redraw()
			await process_frame
	check(g.f.state=="air" and g.f.ammo.gun<480 and g.online.ground.units.size()==531,"pilot control and deployed army")
	g.online.roster=true
	g.ui.queue_redraw()
	await process_frame
	await process_frame
	g.online.leave()
	check(g.mode=="sandbox" and g.editor.plan==p and not g.online.active,"editor restored")
	g.queue_free()
	await process_frame
	await process_frame
	print("SANDBOX MATCH ",checks-failed," / ",checks)
	quit(int(failed>0))
