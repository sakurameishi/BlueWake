extends SceneTree
# Exercise the gameplay scene through its lobby signals and the live wire.
const Game=preload("res://game.gd")
var g
var failures:=0
var checks:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy" or OS.get_environment("BLUEWAKE_PASSWORD").is_empty():
		quit(2)
		return
	Engine.max_fps=60
	call_deferred("run")

func check(ok:bool,what:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",what)

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.hangar.activate(20)
	for j in 2:
		var net=g.online
		var r:Rect2=g.ui.button_rect(11)
		check(g.mode=="hangar" and r.has_area() and g.ui.button_at(r.get_center())==11,"lobby entry on sortie menu")
		g.hangar.activate(11)
		var lobby=net.lobby
		check(g.mode=="connect" and lobby.visible,"menu")
		lobby._select(j,true)
		lobby._select(j,false)
		lobby.get_node("Address").text="127.0.0.1:"+OS.get_environment("BLUEWAKE_PORT")
		lobby.get_node("Password").text=OS.get_environment("BLUEWAKE_PASSWORD")
		lobby._request()
		var start:=Time.get_ticks_msec()
		var flew:=false
		var fired:=false
		var stage:=0
		var exit_seq:=-1
		while Time.get_ticks_msec()-start<21000:
			await process_frame
			net.poll()
			if not net.active:
				if net.link.peer==null:
					print("Connect error: ",net.link.reason)
					break
				continue
			if g.f.state=="deck" and g.f.brakes: g.flight_key(KEY_B)
			g.f.target_p=0.15 if g.f.state=="air" else 0.0
			var pull:=0.8 if g.f.state=="deck" and g.f.speed>=g.f.rotation_speed() else 0.0
			if g.f.state=="air":
				flew=true
				if g.f.ammo.gun<(480 if j==0 else 720): fired=true
			net.tick(1.0/60,1,0,0,pull,true,false,flew,false)
			g.look(1.0/60)
			g.ui.queue_redraw()
			g.sound.field(g,1.0/60)
			g.ambience.step(g,1.0/60)
			if not fired or g.f.state!="air" or net.local.s!="air" or g.f.p.y<30: continue
			if stage==0:
				g.drive.reset(false) # Start the explicit transition test in pointer mode.
				g.flight_key(KEY_R)
				net._player(net.local)
				check(g.f.manual_flight and net.mode_seq>net.link.last_input,"pre-send snapshot preserves entry")
				stage=1
			elif stage==1 and net.local.manual and net.mode_seq<0:
				check(g.f.manual_flight and g.f.track.y.y>0.9,"manual entry acknowledged")
				g.flight_key(KEY_R)
				net._player(net.local)
				check(not g.f.manual_flight and net.mode_seq>net.link.last_input,"pre-send snapshot preserves exit")
				exit_seq=net.mode_seq
				stage=2
			elif stage==2 and net.link.last_input>=exit_seq:
				# Re-enter before the previous exit reply gets back. Deliver
				# that reply now, then require a real newer server snapshot.
				g.flight_key(KEY_R)
				var delayed:Dictionary=net.local.duplicate(true)
				delayed.manual=false
				delayed.erase("q")
				delayed.n=exit_seq
				net._player(delayed)
				check(g.f.manual_flight and net.mode_seq>exit_seq,"rapid re-entry survives delayed exit acknowledgment")
				stage=3
			elif stage==3 and net.local.manual and net.mode_seq<0:
				g.flight_key(KEY_R)
				stage=4
			elif stage==4 and not net.local.manual and net.mode_seq<0:
				stage=5
				g.flight_key(KEY_O)
				g.ui.queue_redraw()
				await process_frame
				break
		check(net.active and g.mode=="flying" and not lobby.visible,"authenticate and load")
		check(g.f.runway==(j==1) and net.team==j,"mode and side")
		check(g.planes.size()==4 and g.allies.size()==3 and net.remote.size()==7,"models")
		check(g.ships.size()==(8 if j==0 else 2) and net.fields.size()==j*2,"bases")
		check(flew and fired,"takeoff and fire")
		check(stage==5 and not g.f.manual_flight,"authority confirms exit after re-entry")
		check(net.roster and g.mode=="flying","scoreboard")
		print("PLAY ",j," slot ",net.link.slot," state ",g.f.state," gun ",g.f.ammo.gun," tick ",net.link.last_tick)
		net.leave()
		check(g.mode=="hangar" and not g.japanese and not net.active and not g.f.runway,"clear and return")
		check(g.hangar.slots()==[23,24,32,11,31,27],"return to sortie menu")
		await process_frame
	g.free()
	print("NET PLAY ",checks-failures," / ",checks)
	quit(int(failures>0))
