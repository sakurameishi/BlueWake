extends SceneTree
# Confirm scene wiring in a live game model without touching system audio.
const Game=preload("res://game.gd")
const DT=1.0/60
var g
var mix
var deck
var total:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	total+=1
	if not ok:
		print("FAIL ",label)
		failures+=1

func listen():
	mix.field(g,DT)
	deck.step(g,DT)
	mix.motor(g.f.rpm,g.mode=="flying" and g.f.state!="service" and g.f.hp.engine>0 and g.f.fuel>0)

func frames(n:int,depart:=false):
	for i in n:
		var pull:=0.8 if depart and g.f.state=="deck" and g.f.p.z-g.home.pos.z-g.f.ground_v*DT < -82.0 else 0.0
		g.simulate(DT,0,0,0,pull)
		listen()

func recent(name:String)->bool:
	return mix._local[mix._cursor-1].stream==mix._bank[name]

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.restart(false)
	mix=g.sound
	deck=g.ambience
	frames(3)
	check(deck.beds.is_empty(),"no sound allocation at silent start")
	mix.toggle()
	frames(45)
	for key in ["ocean","fire","deck","hull","hydraulic","touch"]:
		var sample:AudioStreamWAV=mix._bank[key]
		var raw:=FileAccess.get_file_as_bytes("res://sfx_"+key+".wav")
		check(sample.mix_rate==24000 and raw.slice(44)==sample.data,key+" actual WAV")
	for key in ["radio","ack","select","dry","stall","latch","brake","service"]:
		var data:PackedByteArray=mix._bank[key].data
		var peak:=0
		for i in range(0,data.size(),2):
			peak=maxi(peak,absi(data.decode_s16(i)))
		check(peak>2000 and peak<32767,key+" short sound")
	check(deck.beds.hull.playing and deck.beds.ocean.playing and mix._idle.playing,"idling aboard moving deck")
	g.flight_key(KEY_B)
	listen()
	check(recent("brake"),"wheel brake")
	g.f.power=1
	frames(150)
	check(deck.beds.deck.playing and mix._full.playing,"rolling on deck")
	frames(540,true)
	check(g.f.state=="air" and not deck.beds.deck.playing,"wheel noise stops on launch")
	g.flight_key(KEY_G)
	g.flight_key(KEY_F)
	g.flight_key(KEY_H)
	frames(3)
	check(deck.actuators.all(func(m):return m.playing),"gear, flap and hook actuators")
	frames(145)
	check(deck.actuators.all(func(m):return not m.playing),"end stops")
	g.flight_key(KEY_2)
	listen()
	check(recent("select"),"weapon selector")
	g.f.ammo.gun=0
	g.war.shoot()
	var dry:int=mix._cursor
	g.war.shoot()
	check(recent("dry") and mix._cursor==dry,"dry fire debounce")
	g.ops.radio("Test")
	check(recent("radio"),"radio squelch")
	g.f.speed=g.f.stall_speed()
	listen()
	check(recent("stall"),"buffeting")
	g.open_chart()
	listen()
	check(mix._wind.stream_paused,"chart freezes sound")
	g.close_chart()
	g.restart(false)
	g.f.respot(g.home,true)
	frames(2)
	g.home.fire=1
	g.f.p=g.home.pos+Vector3(0,17.57,112)
	g.f.pitch=-0.058
	g.f.target_p=g.f.pitch
	g.f.hook=1
	g.f.hook_cmd=1
	frames(1)
	check(recent("touch") and g.f.state=="rollout","tire touchdown")
	frames(39)
	check(deck.beds.fire.playing and g.f.state=="wire","arresting and nearby fire")
	for i in 180:
		frames(1)
		if g.f.state=="service": break
	check(g.f.state=="service" and recent("service"),"automatic service tools after arrest")
	mix.toggle()
	check(not deck.beds.hull.playing and not deck.beds.ocean.playing,"mute clears beds")
	await create_timer(0.16).timeout
	g.queue_free()
	await process_frame
	await process_frame
	print("AMBIENCE ",total-failures," / ",total)
	quit(int(failures>0))
