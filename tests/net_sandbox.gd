extends SceneTree
# Two independent ENet clients, separate server process bound to loopback.
const Link=preload("res://net_link.gd")
const Plan=preload("res://sandbox_plan.gd")
const Game=preload("res://game.gd")
const Wire=preload("res://net_protocol.gd")
const WINDOW_MS:=24500
var failures:=0
var checks:=0
var addr:="127.0.0.1:"+OS.get_environment("BLUEWAKE_PORT")
var secret:=OS.get_environment("BLUEWAKE_PASSWORD")
var g

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy" or OS.get_environment("BLUEWAKE_BIND")!="127.0.0.1" or secret.is_empty():
		quit(2)
		return
	Engine.max_fps=60
	call_deferred("run")

func check(ok:bool,msg:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",msg)

func matches_scene(ground,rows:Array,plan:Dictionary)->bool:
	# The client creates one logical soldier per roster slot even when a
	# group is drawn as one batch. Player vehicles are outside this array.
	if ground==null or ground.units.size()!=rows.size():return false
	var index:=0
	for team in 2:
		var kinds:=["rifle","tank","aa"]
		for kind in kinds.size():
			for n in int(plan.teams[team][kinds[kind]]):
				if index>=rows.size() or ((int(rows[index])>>32)&7)!=(team|(kind<<1)):return false
				var u=ground.units[index]
				if u.serial!=index or u.us!=(team==0) or u.kind!=kinds[kind]:return false
				if kind==1 and u.vehicle!=Plan.vehicle(plan,team,n):return false
				index+=1
	return index==rows.size()

func valid_poses(frame:Dictionary)->bool:
	var poses=frame.get("poses")
	if not poses is String or poses.length()!=frame.ground[1].size():return false
	for i in poses.length():
		var code:int=poses.unicode_at(i)
		if code<48 or code>50:return false
	return true

func run():
	var plan:=Plan.defaults()
	plan.teams[0].fighter=1
	plan.teams[1].station=0
	plan.teams[0].carrier=2
	plan.teams[1].tank=4
	plan.goal=3
	plan.teams[0].route=6
	plan.teams[1].garrison[3]=0
	var proposal:=Plan.pack(plan)
	var host=Link.new()
	var duplicate=Link.new()
	var missing=Link.new()
	missing.open(addr,secret,"sandbox",1)
	var until:=Time.get_ticks_msec()+3800
	while missing.reason.is_empty() and Time.get_ticks_msec()<until:
		missing.poll()
		await process_frame
	check(missing.reason.contains("尚未"),"guest cannot create a room")
	missing.close()
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.hangar.activate(20)
	g.hangar.activate(31)
	g.editor.plan=plan.duplicate(true)
	g.editor.team=0
	g.editor._activate("host")
	var client=g.online
	var lobby=client.lobby
	check(lobby.custom and lobby.host and not lobby.get_node("Mode0").visible,"host lobby")
	lobby.get_node("Address").text=addr
	lobby.get_node("Password").text=secret
	lobby._request()
	var invited:=false
	var saw_deck:=false
	var saw_runway:=false
	var climbed:=false
	var synchronized:=false
	var matched_tick:=-1
	var opened_bay:=false
	var observed_driver:=false
	var observed_fire:=false
	var flew:=false
	var fired:=false
	var released:=false
	var bomber_seen:=false
	var points:=[]
	var last:={}
	# Bound room setup separately. Building the island on a cold client
	# must not consume the flight and live-fire observation interval.
	var requested:=Time.get_ticks_msec()
	var ready_at:=-1
	var pose_tick:=-1
	var matching_poses:=true
	until=requested+WINDOW_MS
	while Time.get_ticks_msec()<until:
		await process_frame
		client.poll()
		if not client.active:
			if client.link.peer==null:
				print("Host connection ",client.link.reason)
				break
			continue
		if not invited:
			invited=true
			host.open(addr,secret,"sandbox",1)
			duplicate.open(addr,secret,"sandbox",0,proposal)
		if g.mode=="bay":
			opened_bay=true
			g.bay.select(0)
			g.bay.select_plane(1)
			g.bay.launch()
		duplicate.poll()
		host.poll()
		if not host.frames.is_empty():
			last=host.frames.pop_back()
			host.events.clear()
			if ready_at<0 and client.link.slot>0 and host.slot>0 and client.ground!=null:
				ready_at=Time.get_ticks_msec()
				if ready_at>=until:break
				until=ready_at+WINDOW_MS
			var pilot=last.planes[host.slot-1]
			if pilot.role=="select":
				host.send([0,0,pilot.gen,4])
			elif pilot.role=="vehicle" and not pilot.car.dead:
				host.send([0,0,pilot.gen,0.5,0.2,0.15,0.35,0,0,1,0,0])
			else:host.send([0,0,pilot.gen,-1])
			var remote=client.state.planes[host.slot-1]
			if remote.get("role","")=="vehicle" and remote.car.type=="ta_se":
				observed_driver=true
				if remote.car.shots>0 and remote.car.store[0]<288:observed_fire=true
			if client.link.slot>0:
				var other=last.planes[client.link.slot-1]
				if other.s=="air" and other.a[0]<480:fired=true
				if other.s=="deck" and other.variant==1 and other.a[2]==4:bomber_seen=true
				if other.s=="air" and other.variant==1 and other.a[2]<4:released=true
			for i in range(8,last.planes.size()):
				var row=last.planes[i]
				if row.base>=0 or row.team!=1:continue
				if row.s=="deck":
					saw_runway=true
					if row.z>1400 and i not in points:points.append(i)
				if row.s=="air" and i in points and row.g<20:climbed=true
		if not last.is_empty() and last.tick==client.state.tick and int(last.tick)!=pose_tick:
			pose_tick=int(last.tick)
			if not valid_poses(last) or not valid_poses(client.state) or last.poses!=client.state.poses:
				matching_poses=false
		if not synchronized and not last.is_empty() and last.tick==client.state.tick:
			matched_tick=int(last.tick)
			synchronized=last.plan==client.state.plan and last.ground==client.state.ground
			check(synchronized,"host and guest see the same ground snapshot at tick %d"%matched_tick)
			check(matches_scene(client.ground,last.ground[1],plan),"all 528 slots including high IDs have the correct team, class and vehicle in the client scene")
			var legacy:=last.duplicate()
			legacy.erase("poses")
			check(Wire.valid_world(legacy,matched_tick,"sandbox"),"legacy protocol 6 snapshots without stances are still accepted")
		if g.f.state=="deck":
			saw_deck=true
			g.f.brakes=false
		if g.f.state=="air":
			flew=true
			g.war.weapon="bomb"
		g.f.target_p=0.15 if g.f.state=="air" else 0.0
		client.tick(1.0/60,1,0,0,0.85 if g.f.state=="deck" and g.f.speed>=g.f.rotation_speed() else 0.0,true,false,flew,flew and not released)
		g.look(1.0/60)
		g.ui.queue_redraw()
		client.roster=climbed
		if climbed and fired and released and synchronized and observed_fire and last.time>13500:break
	check(ready_at>=requested and ready_at-requested<WINDOW_MS,"both players synchronized within setup deadline")
	check(client.active and client.link.slot==1 and host.slot==5,"requested sides respected")
	check(duplicate.reason.contains("已开设"),"room locked while occupied")
	check(opened_bay and saw_deck and flew and fired,"host selects aircraft, takes off and guest sees firing")
	check(bomber_seen and released and g.f.variant==1,"guest sees dive bomber with four bombs, then live release")
	check(observed_driver and observed_fire,"host sees invited driver, AA ammunition and shots")
	check(saw_runway and climbed,"guest sees wheels on runway then climb")
	check(synchronized and client.plan==plan,"guest shares host plan and ground battle")
	check(pose_tick>=0 and matching_poses,"matching ticks carry identical 0/1/2 stances for every roster slot")
	if not last.is_empty():
		check(last.ships.size()==11 and last.planes.size()==16,"custom force counts")
		check(last.ground[1].size()==528,"500 riflemen plus 14 vehicles and 14 fixed guns synchronized")
		check(Plan.unpack(last.plan)==plan,"map and assignments preserved")
		print("SANDBOX ROOM tick=",last.tick," frame=",JSON.stringify(last).length()," deployment=",points,
			" matched=",matched_tick," units=",last.ground[1].size()," poses=",last.get("poses","").length(),
			" setup_ms=",ready_at-requested," play_ms=",Time.get_ticks_msec()-ready_at)
	else:check(false,"no room frame")
	host.close()
	duplicate.close()
	client.leave()
	check(g.mode=="sandbox" and g.editor.plan==plan,"back to intact editor")
	g.queue_free()
	await process_frame
	await process_frame
	print("NET SANDBOX ",checks-failures," / ",checks)
	quit(int(failures>0))
