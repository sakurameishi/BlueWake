extends SceneTree
# Two ordinary network connections. Fly with the same Input path as a player,
# and compare snapshots with the other seat only at equal server ticks.
const Game=preload("res://game.gd")
const Link=preload("res://net_link.gd")
const Wire=preload("res://net_protocol.gd")
var g
var address:=OS.get_environment("BLUEWAKE_TEST_ADDRESS")
var password:=OS.get_environment("BLUEWAKE_PASSWORD")

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy" or password.is_empty():
		quit(2)
		return
	if address.is_empty():address="127.0.0.1:"+OS.get_environment("BLUEWAKE_PORT")
	Engine.max_fps=60
	call_deferred("run")

func key(k:int,on:bool):
	if Input.is_key_pressed(k)==on:return
	var e:=InputEventKey.new()
	e.keycode=k
	e.pressed=on
	Input.parse_input_event(e)
	Input.flush_buffered_events()

func mouse(button:int,on:bool):
	var ev:=InputEventMouseButton.new()
	ev.pressed=on
	ev.button_index=button
	Input.parse_input_event(ev)
	Input.flush_buffered_events()
	g.pilot.event(ev)

func click(button:int):
	mouse(button,true)
	mouse(button,false)

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	var count:=0
	for j in 2:
		var kind:="fleet" if j==0 else "air"
		var watch=Link.new()
		var net=g.online
		g.choose(11)
		net.lobby._select(j,true)
		net.lobby._select(0,false)
		net.lobby.get_node("Address").text=address
		net.lobby.get_node("Password").text=password
		net.lobby._request()
		watch.open(address,password,kind,1)
		var begin:=Time.get_ticks_msec()
		var active:=false
		var down:=false
		var level:=false
		var verified:=false
		var cache:=[{},{}]
		var samples:=0
		var weapons:=0
		var mismatch:=0
		var held:=false
		var recover:=false
		var bank:=0.0
		var last:=-1
		while Time.get_ticks_msec()-begin<48500:
			await physics_frame
			net.poll()
			watch.poll()
			if not watch.reason.is_empty() or net.link.peer==null:break
			if not net.active or watch.slot<=0:continue
			var f=g.f
			if g.frames%720==0:print(kind," ",g.frames," ",f.state," height=",roundi(f.p.y)," kmh=",roundi(f.speed*3.6)," pit=",roundi(rad_to_deg(f.pitch))," fuel=",f.power," bank=",roundi(rad_to_deg(f.bank))," stall=",snappedf(f.stall,0.1))
			var other:=false
			for plane in net.state.planes:
				if not plane.bot and not int(plane.id) in [watch.slot,net.link.slot]:other=true
			if other:
				print("External pilot joined. Ending test.")
				break
			if f.state=="deck" and f.brakes:g.flight_key(KEY_B)
			key(KEY_SHIFT,true)
			if f.state=="deck":key(KEY_W,f.speed>=f.rotation_speed())
			# Confirm server ammunition through actual trigger/selector events.
			# Fire over open water before starting the roll, in an empty room.
			if f.state=="air" and f.p.y>45 and weapons<3:
				if weapons==0 and g.cockpit.sight.gun:
					click(MOUSE_BUTTON_RIGHT)
					mouse(MOUSE_BUTTON_LEFT,true)
					weapons=1
				elif weapons==1 and f.ammo.gun<g.ammo_max.gun and f.ammo.rocket==g.ammo_max.rocket:
					mouse(MOUSE_BUTTON_LEFT,false)
					click(MOUSE_BUTTON_WHEEL_DOWN)
					g.look(0)
					if not g.cockpit.visible or g.cockpit.sight.mode!=1:break
					click(MOUSE_BUTTON_RIGHT)
					if g.view!=0 or g.zoom:break
					mouse(MOUSE_BUTTON_LEFT,true)
					weapons=2
				elif weapons==2 and f.ammo.rocket<g.ammo_max.rocket:
					mouse(MOUSE_BUTTON_LEFT,false)
					weapons=3
			if f.state=="air" and not active:
				if f.gear_cmd>0:g.flight_key(KEY_G)
				if f.flap_cmd>0:g.flight_key(KEY_F)
				key(KEY_W,f.p.y<242 and f.speed>74 and f.pitch<0.18)
				held=f.p.y>240 and f.speed>79
				if held:
					active=true
					key(KEY_W,false)
			if active and down and absf(f.bank)<1.25 and not recover:
				held=false
				recover=true
				var ev:=InputEventKey.new()
				ev.keycode=KEY_X
				ev.pressed=true
				g.pilot.event(ev)
			key(KEY_E if j==0 else KEY_Q,held)
			g.pilot.tick(1.0/60)
			var views:Array=[]
			if net.state.tick!=last:
				views.append([0,net.state])
				last=net.state.tick
			for view in watch.frames:
				var peer=view.planes[watch.slot-1]
				watch.send([0,0,peer.gen,0,0,0,0,0,0,0,0,1,1,0,1,0,0,0,peer.load,0,0,0])
				views.append([1,view])
			watch.frames.clear()
			for r in views:
				var k:int=r[0]
				var t:int=r[1].tick
				var plane=r[1].planes[net.link.slot-1]
				if not plane.manual:continue
				var state=[plane.q,plane.p,plane.v,plane.a,plane.cmd,plane.rates,plane.ng]
				cache[k][t]=state
				if not cache[1-k].has(t):continue
				if cache[1-k][t]!=state:mismatch+=1
				else:samples+=1
				var attitude:Basis=Wire.track_basis(plane.q)
				bank=maxf(bank,absf(plane.b*0.0001))
				if attitude.y.y< -0.90:down=true
				if down and attitude.y.y>0.95:level=true
			if recover and level and not g.drive.leveling and f.manual_flight and net.local.manual and net.mode_seq<0 and absf(f.bank)<0.06 and absf(f.pitch)<0.05:
				verified=down and level and samples>20 and mismatch==0 and weapons==3
				break
		mouse(MOUSE_BUTTON_LEFT,false)
		key(KEY_SHIFT,false)
		key(KEY_W,false)
		key(KEY_E,false)
		key(KEY_Q,false)
		print(kind," samples=",samples," mismatch=",mismatch," inverted=",down," level=",level," fire_controls=",weapons==3," peak=",roundi(rad_to_deg(bank))," confirmed=",verified," ms=",Time.get_ticks_msec()-begin)
		count+=int(verified)
		watch.close()
		net.leave()
		await process_frame
	g.free()
	print("NET CONTROLS ",count," / 2")
	quit(int(count!=2))
