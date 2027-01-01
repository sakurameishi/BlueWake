extends SceneTree
# Real ENet loopback. One interactive client drives through the in-game
# bay and key bindings. The second sends its own commands and reads snapshots.
const Game=preload("res://game.gd")
const Link=preload("res://net_link.gd")
const Plan=preload("res://sandbox_plan.gd")
const Wire=preload("res://net_protocol.gd")
const DT:=1.0/60
var g
var checks:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy" or OS.get_environment("BLUEWAKE_PASSWORD").is_empty() or OS.get_environment("BLUEWAKE_BIND")!="127.0.0.1":
		quit(2)
		return
	Engine.max_fps=60
	call_deferred("run")

func check(ok:bool,msg:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",msg)

func key(code:Key,down:bool):
	var e:=InputEventKey.new()
	e.keycode=code
	e.pressed=down
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func moving(on:bool):
	for code in [KEY_W,KEY_RIGHT,KEY_F9]:key(code,on)
	key(KEY_B,not on)

func run():
	var p:=Plan.defaults()
	Plan.change_mode(p,"free")
	p.map="okinawa"
	p.teams[0].route=5
	p.teams[1].station=0
	p.teams[1].lives=7
	# Isolate vehicle motion and the safety checks at a supplied base.
	for t in p.teams:
		for k in ["fighter","bomber","battleship","cruiser","destroyer","rifle","tank","aa"]:t[k]=0
	var addr:="127.0.0.1:"+OS.get_environment("BLUEWAKE_PORT")
	var password:=OS.get_environment("BLUEWAKE_PASSWORD")
	var guest:=Link.new()
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.hangar.activate(20)
	g.hangar.activate(31)
	g.editor.plan=p.duplicate(true)
	g.editor.team=0
	check(g.keys.bind("trigger",1,KEY_F9),"alternate fire binding")
	g.editor._activate("host")
	var host=g.online
	var expected:=p.duplicate(true)
	if OS.get_environment("BLUEWAKE_TEST_OVERRIDES")=="1":
		expected.teams[1].lives=12
		expected.teams[1].wave=60
	var lobby=host.lobby
	lobby.get_node("Address").text=addr
	lobby.get_node("Password").text=password
	lobby._request()
	var until:=Time.get_ticks_msec()+44000
	var opened:=false
	var joined:=-1
	var long_select:=false
	var switched:=false
	var restored:=false
	var drive_time:=-1
	var us_at:=Vector3.ZERO
	var jp_at:=Vector3.ZERO
	var jp_spawn:=false
	var jp_aim:=0.0
	var seen:=[false,false]
	var travel:=[0.0,0.0]
	var rotation:=[0,0]
	var fired:=[false,false]
	var held:=false
	var last:={}
	var frames:=0
	var plan_ok:=false
	var guest_left:=false
	var releases:=0
	var first_gen:=-1
	var selected:=false
	var linked:=false
	var roof:=false
	var rear:=false
	var replica:=false
	var local_station:=false
	var depot_sync:=false
	var progress:=false
	while Time.get_ticks_msec()<until:
		await process_frame
		host.poll()
		if not host.active:
			if opened or host.link.peer==null:break
			continue
		if not opened:
			opened=true
			guest.open(addr,password,"sandbox",1)
		guest.poll()
		if not guest.reason.is_empty():break
		if not guest.frames.is_empty():
			last=guest.frames.pop_back()
			guest.events.clear()
			frames+=1
			var remote:Dictionary=last.planes[0]
			var own:Dictionary=last.planes[4]
			if joined<0:
				joined=int(last.time)
				plan_ok=Plan.unpack(last.plan)==expected and host.plan==expected and host.link.slot==1 and guest.slot==5
			if own.role=="select":
				if last.time-joined>10100 and remote.role=="select" and g.mode=="bay":long_select=true
				guest.send([0,0,own.gen,1 if long_select else -1])
			elif own.role=="vehicle":
				if not jp_spawn:
					jp_spawn=true
					jp_at=Wire.vec(own.car.p)
					jp_aim=wrapf(own.car.h*0.0001+0.85,-PI,PI)
				var go:bool=drive_time>0 and last.time-drive_time<1200
				var rear_fire:bool=drive_time>0 and last.time-drive_time>=1400 and last.time-drive_time<2600
				if rear_fire:
					var back:=wrapf((own.car.h-own.car.t)*0.0001+PI,-PI,PI)
					guest.send([0,0,own.gen,0,0,back,0.08,1,0,1,0,0,2])
				else:
					guest.send([0,0,own.gen,0.8 if go else 0,0.0,jp_aim,0.26,int(not go),0,int(go),0,0])
			else:guest.send([0,0,own.gen,-1])
			if remote.role=="vehicle" and remote.car.type=="sherman":
				if not seen[0]:
					us_at=Wire.vec(remote.car.p)
					first_gen=int(remote.gen)
				seen[0]=true
				travel[0]=maxf(travel[0],us_at.distance_to(Wire.vec(remote.car.p)))
				rotation[0]=maxi(rotation[0],absi(remote.car.t))
				fired[0]=fired[0] or (remote.car.shots>0 and remote.car.store[0]<54)
				if remote.car.guns.size()==3:
					var rows:Array=remote.car.guns
					linked=linked or (rows[0][7]>0 and rows[1][7]>0 and rows[2][7]>0 and remote.car.reload>0)
					roof=roof or (remote.car.station==3 and rows[2][7]>0 and rows[2][1]>2300 and remote.car.shots==1)
			if remote.role=="air" and remote.s=="deck" and remote.d==0 and remote.gen>first_gen and remote.variant==2 and remote.a[3]==1:
				restored=true
		if not last.is_empty():
			var opponent:Dictionary=host.state.planes[4]
			if jp_spawn and opponent.get("role")=="vehicle" and opponent.car.type=="chi_ha":
				seen[1]=true
				travel[1]=maxf(travel[1],jp_at.distance_to(Wire.vec(opponent.car.p)))
				rotation[1]=maxi(rotation[1],absi(opponent.car.t))
				fired[1]=fired[1] or (opponent.car.shots>0 and opponent.car.store[0]<63)
				if opponent.car.station==2 and opponent.car.guns[1][7]>0 and opponent.car.guns[0][7]==0:
					rear=true
					var remote_guns=host.ground.driver_guns[5]
					var detail:Dictionary=remote_guns.stations[1]
					replica=replica or (detail.ammo==opponent.car.guns[1][2] and detail.shots==opponent.car.guns[1][7] and detail.dir.dot(host.ground.drivers[5].gun_axis())< -0.88)
			if long_select and g.mode=="bay":
				g.bay.select(0 if switched else 1)
				if switched:g.bay.select_plane(2)
				g.bay.launch()
			if seen[0] and seen[1] and g.armor!=null:
				if is_instance_valid(g.armor.depots) and g.armor.depots.points.size()==10:
					depot_sync=depot_sync or (g.armor.depots.nearest>=0 and g.armor.in_service==1)
					progress=progress or (g.armor.supply>0.2 and g.armor.supply<6.99)
				if drive_time<0:drive_time=int(host.state.time)
				var age:int=int(host.state.time)-drive_time
				var drive:bool=age>=150 and age<1200
				if drive!=held:
					moving(drive)
					held=drive
				key(KEY_SPACE,age>=150 and age<980)
				if age>1450 and not selected:
					selected=true
					var station_key:=InputEventKey.new()
					station_key.pressed=true
					station_key.keycode=KEY_G
					for i in 3:g.armor.event(station_key)
					g.armor.pitch=0.54
				if selected:
					key(KEY_F9,age>1650 and age<2450)
					local_station=local_station or (g.armor.gun_mode==3 and g.armor.guns.stations[2].shots>0 and g.armor.guns.stations[2].pitch>0.28)
				if age>7000 and g.armor.exchange_ready:
					var ev:=InputEventKey.new()
					ev.keycode=KEY_J
					ev.pressed=true
					g.armor.event(ev)
					switched=true
			if restored and g.mode=="flying" and g.armor==null and g.f.state=="deck" and g.f.variant==2 and g.f.ammo.torpedo==1:
				if not guest_left:
					guest_left=true
					guest.close()
				if opponent.bot and not opponent.has("car"):
					releases+=1
					break
		host.tick(DT,0,0,0,0,false,false,false,false)
		if frames%7==0:
			g.look(DT)
			g.ui.queue_redraw()
	moving(false)
	key(KEY_SPACE,false)
	key(KEY_B,false)
	if not opened or not host.active:print("Vehicle host connection ",host.link.reason)
	if not guest.reason.is_empty():print("Vehicle guest connection ",guest.reason)
	check(opened and plan_ok,"guest received host configuration and opposing slot")
	check(long_select,"both clients survive more than nine seconds in selection")
	check(seen[0] and seen[1],"remote drivers identified on both sides")
	for i in 2:
		check(travel[i]>0.12,"driver %d movement replicated"%i)
		check(rotation[i]>2100,"driver %d turret replicated"%i)
		check(fired[i],"driver %d ammunition replicated"%i)
	check(linked,"coax, bow and roof guns during main gun reload")
	check(roof and local_station,"G selects elevated roof gun and sends the pose and shots to the guest")
	check(rear and replica,"remote Japanese rear gun fires from its own pivot and updates the host")
	check(depot_sync and progress,"station guidance and server-authoritative progress")
	check(switched and restored,"safe resupply and J exchange to torpedo aircraft without loss")
	check(releases>0,"guest departure releases driver")
	print("ENET VEHICLES frames=",frames," travel=",travel," turret=",rotation," fired=",fired," exchange=",restored)
	guest.close()
	host.leave()
	check(g.mode=="sandbox" and not host.active and g.armor==null,"host returns to editor")
	g.queue_free()
	await process_frame
	await process_frame
	print("NET VEHICLES ",checks-failures," / ",checks)
	quit(int(failures>0))
