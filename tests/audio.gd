extends SceneTree
# Run only with --headless --audio-driver Dummy. No physical output is used.
const Sound=preload("res://sound.gd")
var failures:=0
var total:=0
var mix
var g={"f":{"p":Vector3.ZERO,"vel":Vector3.ZERO,"speed":0.0},
	"cam":{"basis":Basis.IDENTITY},"view":0,"rear":false,"mode":"flying",
	"war":{"shots":[]},"planes":[],"allies":[]}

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

func voice(key:String):
	for v in mix._voices:
		if v.key==key and v.player.playing: return v
	return null

func run():
	var initial_buses:=AudioServer.bus_count
	mix=Sound.new()
	root.add_child(mix)
	mix.at("heavy",Vector3.ZERO)
	mix.play("gun")
	mix.motor(1,true)
	check(mix.muted and mix._pending.is_empty() and mix.sounds.is_empty(),"silent boot")
	seed(2878)
	var first:=randf()
	seed(2878)
	mix.toggle()
	mix.play("gun")
	mix.alert()
	check(first==randf(),"audio uses a private RNG")
	check(mix._bank.size()>=14 and mix._voices.size()==Sound.VOICES,"sample bank and capped voices")
	for key in ["motor","wind","pass","gun","boom","flak","heavy","splash"]:
		var path:String="res://sfx_"+key+".wav"
		var source:AudioStreamWAV=mix._bank[key]
		var loaded:=FileAccess.file_exists(path) and source.mix_rate==24000 and not source.stereo and source.format==AudioStreamWAV.FORMAT_16_BITS
		# All eight assets are 44-byte RIFF headers followed by mono PCM16.
		# Verify the actual decoded data, not merely that a fallback is playable.
		if loaded:
			var data:=FileAccess.get_file_as_bytes(path)
			loaded=source.data.size()>0 and source.data==data.slice(44)
		check(loaded,key+" 24kHz mono PCM from pack")
	for key in ["motor","wind","pass"]:
		var stream:AudioStreamWAV=mix._bank[key]
		check(stream.loop_mode==AudioStreamWAV.LOOP_FORWARD and stream.loop_end>0,key+" loop")
	mix.reset_scene()
	mix.at("heavy",Vector3(343,0,0))
	mix.field(g,0.8)
	check(voice("heavy")==null and mix._pending.size()==1,"speed of sound delay")
	g.f.p.x=100
	mix.field(g,0.01)
	var cannon=voice("heavy")
	check(cannon!=null and mix._pending.is_empty(),"listener meets propagating wave")
	if cannon!=null:
		check(cannon.pan.pan>0.8,"sound from right")
		var near_db:float=cannon.player.volume_db
		var near_cutoff:float=cannon.filter.cutoff_hz
		g.cam.basis=Basis(Vector3.UP,PI)
		g.f.p.x=-2000
		mix.field(g,0.02)
		check(cannon.pan.pan< -0.8 and cannon.player.volume_db<near_db-6 and cannon.filter.cutoff_hz<near_cutoff,"camera pan and distance filtering")
		g.cam.basis=Basis.IDENTITY
		g.f.p.x=0
	mix.reset_scene()
	g.f.speed=140
	g.f.vel=Vector3(0,0,-140)
	mix.field(g,0.05)
	var level:float=mix._wind.volume_db
	var tone:float=mix._wind.pitch_scale
	g.f.vel=Vector3(0,-89,-108)
	mix.field(g,0.05)
	check(mix._wind.volume_db>level+4 and mix._wind.pitch_scale>tone,"dive increases wind and pitch")
	mix.motor(0.87,true)
	var motor_db:float=mix.engine.volume_db
	mix.at("flak",Vector3(2,3,5))
	mix.field(g,0.05)
	mix.motor(0.87,true)
	check(voice("flak")!=null and mix.engine.volume_db<motor_db-6,"near blast ducks engine")
	mix.field(g,0.8)
	mix.motor(0.87,true)
	check(is_equal_approx(mix.engine.volume_db,motor_db),"engine recovers")
	g.f.vel=Vector3.ZERO
	var fighter={"vel":Vector3(0,0,95),"pos":Vector3(10,0,-90),"dead":false,"gone":false,"bomber":false}
	g.planes=[fighter]
	mix.field(g,0.1)
	var lead:float=mix._flyby.player.pitch_scale
	fighter.pos.z=90
	mix.field(g,0.2)
	check(lead>1.18 and mix._flyby.player.pitch_scale<0.90,"passing aircraft Doppler")
	fighter.gone=true
	mix.field(g,0.1)
	check(not mix._flyby.player.playing,"despawned aircraft stop")
	var escort={"vel":Vector3(0,0,-94),"pos":Vector3(-95,44,68),"dead":false,"gone":false,"bomber":false,"staged":false}
	g.allies=[escort]
	g.f.vel=Vector3(0,0,-95)
	mix.field(g,0.1)
	check(not mix._flyby.player.playing and mix._plane==null,"formation flight does not loop a flyby")
	fighter.gone=false
	fighter.pos=Vector3(160,0,0)
	mix.field(g,0.1)
	check(mix._flyby.player.playing and mix._plane==fighter,"real crossing remains audible beyond co-moving escort")
	fighter.gone=true
	escort.vel.z=18
	mix.field(g,0.1)
	check(mix._flyby.player.playing and mix._plane==escort,"genuine friendly pass")
	g.allies=[]
	g.f.vel=Vector3.ZERO
	var cursor_before:int=mix._cursor
	mix.play("motor")
	mix.play("power")
	mix.play("pass")
	check(mix._cursor==cursor_before,"loop recordings cannot leak into one-shot voices")
	g.war.shots=[{"team":2,"k":"enemy","pos":Vector3(-14,0,-33),"v":Vector3.BACK*810}]
	mix.field(g,0.02)
	check(voice("whiz")==null,"incoming bullet has yet to cross")
	g.war.shots[0].pos.z=-12
	mix.field(g,0.02)
	check(voice("whiz")!=null and g.war.shots[0].get("heard",false),"round crosses listener once")
	mix.at("boom",Vector3(10,0,5))
	mix.play("gun")
	var fired:AudioStreamPlayer=mix._local[mix._cursor-1]
	var next:int=mix._cursor
	check(fired.playing and mix.engine.playing,"unmuted motor and cannon")
	g.mode="pause"
	mix.field(g,1.0)
	check(mix._pending.size()==1 and mix._wind.stream_paused,"pause freezes scene and wavefronts")
	mix.motor(1,true)
	mix.play("gun")
	mix.at("flak",Vector3.ZERO)
	check(mix.engine.stream_paused and fired.stream_paused and mix._cursor==next and mix._pending.size()==1,"pause freezes engine and cannon without new fire")
	g.mode="flying"
	mix.field(g,0.10)
	check(mix._pending.is_empty() and not mix._wind.stream_paused,"resumes wavefronts")
	check(not mix.engine.stream_paused and not fired.stream_paused,"resume engine and cannon")
	for i in 300: mix.at("aa",Vector3(3000+i,0,0))
	check(mix._pending.size()==Sound.MAX_PENDING,"bounded queue")
	mix.at("flak",Vector3(0,0,-1))
	mix.field(g,0.03)
	check(mix._pending.size()==Sound.MAX_PENDING-1,"near sound outranks distant backlog")
	mix.toggle()
	check(mix.muted and mix._pending.is_empty() and not mix.engine.playing and voice("flak")==null,"mute flush")
	mix.play("gun")
	mix.motor(1,true)
	check(not mix.engine.playing and not fired.playing and mix._cursor==next,"mute silences active and future local audio")
	# Verify routing in the actual stereo mix, not only logical event state.
	mix.toggle()
	g.f.speed=0
	g.war.shots.clear()
	var tap:=AudioEffectCapture.new()
	tap.buffer_length=0.35
	var bus:=AudioServer.get_bus_index(mix._mix_bus)
	AudioServer.add_bus_effect(bus,tap)
	await create_timer(0.12).timeout
	tap.clear_buffer()
	mix.at("heavy",Vector3(15,0,0))
	mix.field(g,0.1)
	# The dummy mix runs on its own thread. During parallel packaging a busy
	# CPU can advance the scene timer before the first buffer is delivered.
	var deadline:=Time.get_ticks_msec()+3000
	while tap.get_frames_available()<6144 and Time.get_ticks_msec()<deadline:
		await process_frame
	var pcm:=tap.get_buffer(tap.get_frames_available())
	var energy:=Vector2.ZERO
	var loudest:=0.0
	for frame in pcm:
		energy+=frame*frame
		loudest=maxf(loudest,maxf(absf(frame.x),absf(frame.y)))
	print("Stereo samples ",pcm.size()," energy ",energy," peak ",loudest)
	check(energy.y>0.0001 and energy.y>energy.x*2.0 and loudest<1.0,"right-panned, bounded PCM on dummy driver")
	AudioServer.remove_bus_effect(bus,1)
	mix.toggle()
	await create_timer(0.16).timeout
	mix.queue_free()
	await process_frame
	await process_frame
	check(AudioServer.bus_count==initial_buses,"bus teardown")
	print("AUDIO ",total-failures," / ",total)
	quit(int(failures>0))
