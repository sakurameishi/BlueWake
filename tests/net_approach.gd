extends SceneTree
# Exercise the actual pilot, client prediction and server match. Substitute
# an in-memory transport only. No ENet peer or credentials are required.
const Game=preload("res://game.gd")
const Room=preload("res://net_match.gd")
const Wire=preload("res://net_protocol.gd")
const DT:=1.0/60.0

class LocalLink extends "res://net_link.gd":
	var packet:=PackedByteArray()
	func send(inputs:Array):
		last_input+=1
		inputs[1]=last_input
		packet=Wire.small(inputs)

var g
var room
var link:LocalLink
var seat:Dictionary
var checks:=0
var failed:=0
var malformed:=0
var rejects:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",link.kind," ",label)

func key(code:int):
	var event:=InputEventKey.new()
	event.keycode=code
	event.pressed=true
	g.pilot.event(event)

func snapshot():
	var frame:Dictionary={}
	for part in Wire.fragment(Wire.snapshot(room),room.tick):
		frame=link.receiver.receive(part,roundi(room.tick*DT*1000),link.last_tick,link.kind)
	if frame.is_empty():
		malformed+=1
		return
	link.last_tick=room.tick
	if not g.online.active:g.online.start(frame)
	else:g.online._receive(frame)

func advance(ticks:int):
	for i in ticks:
		g.pilot.tick(DT)
		if not link.packet.is_empty():
			var command:=Wire.read(link.packet)
			link.packet.clear()
			# A respawn can occur between two snapshots. Rejecting commands
			# from the old plane is then the expected generation check.
			if not room.control(link.slot,command) and g.online.generation==seat.generation:
				rejects+=1
		room.step(DT)
		if room.tick%3==0:snapshot()

func arrival(kind:String):
	room=Room.new(kind)
	var runway:=kind=="air"
	link=LocalLink.new()
	link.kind=kind
	link.slot=room.join(123,1 if runway else 0)
	g.online.link=link
	malformed=0
	rejects=0
	seat=room.players[link.slot]
	# Keep combatants away from the test circuit. Use a moving, live
	# carrier in fleet mode and an actual stationary airfield in air mode.
	for other in room.players.values():
		if other.bot:other.f.state="queued"
	var home=room.combat.ships[seat.team]
	var f=seat.f
	var generation:int=seat.generation
	f.state="air"
	f.launches=1
	f.since_launch=90
	f.p=home.pos+Vector3(-24 if runway else 24,169,(425 if runway else 98)+1930)
	f.speed=69.0
	f.pitch=-0.058
	f.power=0.25
	f.gear=0
	f.flaps=0
	f.gear_cmd=0
	f.flap_cmd=0
	f.brakes=false
	f.fuel=0.43
	f.ammo.gun=12
	f.hp.guns=0.42
	f.vel=f.forward()*f.speed
	f.set_manual(true)
	f.attitude()
	snapshot()
	check(g.online.active and g.f.runway==runway and g.f.manual_flight,"airborne direct-flight snapshot")
	if not g.online.active:return
	# Match the local actuator switches to the airborne fixture. All further
	# changes must come from pilot input, physics or authoritative messages.
	if g.f.gear_cmd>0:key(KEY_G)
	if g.f.flap_cmd>0:key(KEY_F)
	key(KEY_L)
	check(g.approach.armed and not g.guidance and g.navigate,"armed outside gate")
	advance(12)
	check(f.manual_flight and f.gear_cmd==0 and f.flap_cmd==0 and seat.input[20]==0,"no early capture")
	key(KEY_L)
	if not runway:
		check(g.approach.armed and not g.guidance,"single tap retains standby")
		key(KEY_L)
	check(not g.approach.armed and not g.guidance,"cancel pending approach")
	key(KEY_L)
	for i in 480:
		advance(1)
		if g.guidance:break
	advance(12)
	check(g.guidance and not g.approach.armed and not f.manual_flight and not g.online.local.manual,"capture acknowledged")
	check(seat.input[20]==1 and seat.input[21]==0 and f.gear_cmd==1 and f.flap_cmd==1 and f.hook_cmd==int(not runway),"server receives configuration and trim")
	key(KEY_L)
	if not runway:
		advance(3)
		check(g.guidance and not f.manual_flight and seat.input[20]==1,"single tap retains carrier capture at both ends")
		key(KEY_L)
	advance(12)
	check(not g.guidance and g.drive.active and g.f.manual_flight and f.manual_flight and g.online.local.manual and seat.input[20]==0,"cancel restores manual control at both ends")
	key(KEY_L)
	advance(12)
	check(g.guidance and not f.manual_flight and g.online.mode_seq<0,"re-engage after cancel")

	var contact:=false
	var caught:=-1
	var braking:=false
	var service:=0
	var blackout:=0
	var wire_seen:=false
	var stopped:=false
	var wave_off:=false
	var refilled_early:=false
	var fresh:=false
	for i in 60*65:
		advance(1)
		wave_off=wave_off or g.approach.going_around
		if f.state=="dead" or wave_off:break
		if f.state=="rollout":
			if not contact:
				contact=f.gear>=0.96 and f.flaps>=0.95 and f.ground_v>0 and f.touchdown>0 and f.touchdown<=5.7
			if f.brakes and seat.input[10]==1 and f.ground_v>0:braking=true
		if f.state=="wire":caught=f.cable
		if g.online.local.s=="wire" and g.online.local.c==caught:wire_seen=true
		if f.state=="service":
			service+=1
			stopped=stopped or (f.brakes and is_zero_approx(f.ground_v) and f.recoveries==1)
			refilled_early=refilled_early or f.ammo.gun!=12 or f.hp.guns>0.43
		# Inspect the first server tick after respot. Before the next
		# snapshot the idling engine may already consume a little fuel.
		if f.state=="deck" and seat.generation==generation+1 and not fresh:
			fresh=f.fuel==1 and f.ammo==g.ammo_max and f.hp==f.HEALTH
		if room.tick%3==0 and g.online.local.s=="service":blackout+=1
		if g.online.generation!=generation:break
	print(kind," tick=",room.tick," state=",f.state," reason=",f.reason," wire=",caught,
		" brake=",braking," service ticks=",service," snapshots=",blackout)
	check(malformed==0 and rejects==0 and link.peer==null and link.last_input>400,"30 Hz inputs and valid 20 Hz worlds")
	check(contact and not wave_off and seat.deaths==0,"controlled touchdown and roll")
	if runway:check(braking and caught==-1 and not wire_seen,"automatic braking without hook")
	else:check(caught in range(5) and wire_seen and not braking,"moving carrier hook and replicated wire")
	check(stopped and service==60 and blackout==Wire.SNAP and not refilled_early,"full stop and one second of service before refill")
	check(fresh,"server starts replacement at full fuel, stores and health")
	check(seat.generation==generation+1 and g.online.generation==seat.generation and f.state=="deck" and g.f.state=="deck" and g.f.brakes,"both ends see the same replacement")
	check(f.recoveries==1 and g.f.recoveries==1 and g.f.fuel==1 and g.f.ammo==f.ammo and g.f.hp.guns==1,"fresh aircraft and retained recovery")
	check(not g.guidance and not g.approach.armed and not g.approach.going_around and g.drive.active,"no pending guidance on replacement")
	g.online.leave()

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for kind in ["fleet","air"]:
		arrival(kind)
		await process_frame
	g.free()
	print("NET APPROACH ",checks-failed," / ",checks)
	quit(int(failed>0))
