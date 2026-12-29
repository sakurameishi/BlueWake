extends SceneTree
# Offline mixer test. The Godot Dummy driver supplies real PCM without playback.
const Sound=preload("res://sound.gd")
const Flight=preload("res://flight.gd")
var failures:=0
var total:=0
var mix
var f=Flight.new()
var g={"cam":{"basis":Basis.IDENTITY},"view":0,"rear":false,"mode":"flying",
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

func advance(n:int):
	for i in n:
		mix.field(g,1.0/60)
		mix.motor(f.rpm,g.mode=="flying" and f.state!="service" and f.hp.engine>0 and f.fuel>0)

func active_motors()->int:
	var count:=0
	for player in [mix._idle,mix.engine,mix._full]:
		if player.playing: count+=1
	return count

func shift_checks():
	# Hold several RPMs, including values that used to stack two independent
	# exhaust notes indefinitely. Also sweep rapidly across both shift points.
	var single:=true
	var bounded:=true
	var aligned:=true
	var distinct:=true
	var joins:=0
	for target in [0.12,0.31,0.54,0.67,0.86,1.0,0.76,0.55,0.38,0.12]:
		f.rpm=target
		for i in 12:
			advance(1)
			var n:=active_motors()
			bounded=bounded and n>0 and n<=2
			var hz:=0.0
			var power:=0.0
			for j in 3:
				var player:AudioStreamPlayer=[mix._idle,mix.engine,mix._full][j]
				if not player.playing: continue
				var pulse:float=player.pitch_scale*Sound.RADIAL_HZ[j]
				if hz>0: aligned=aligned and absf(pulse-hz)<0.02
				hz=pulse
				power+=pow(db_to_linear(player.volume_db),2)
			if n==2: joins+=1
			var expected:float=(0.31+0.12*f.rpm*f.rpm)*0.8
			bounded=bounded and absf(sqrt(power)-expected)<0.001
		single=single and active_motors()==1
		distinct=distinct and (not mix._prop.playing or db_to_linear(mix._prop.volume_db)<0.07)
	check(single,"one combustion loop at every steady throttle")
	check(joins>0 and bounded,"equal power through short changes without stacking or dropping out")
	check(aligned,"matching firing rate during each join")
	check(distinct,"powered prop sits below engine note")
	for i in 40:
		f.rpm=0.36 if i%2==0 else 0.41
		advance(1)
		single=single and active_motors()==1 and mix._idle.playing
	check(single,"small RPM oscillation does not retrigger the governor")
	f.rpm=1
	advance(1)
	check(active_motors()==2,"transition underway")
	mix.reset_scene()
	check(active_motors()==0 and not mix._prop.playing and not mix._cough.playing,"respawn flushes outgoing and incoming engines")
	f.rpm=0.12
	advance(60)
	check(active_motors()==1 and mix._idle.playing,"new plane starts alone")

func listen(tap:AudioEffectCapture)->float:
	# Let one-shot starter or shutdown knocks finish before measuring loops.
	if mix._cough.playing:
		await create_timer(mix._cough.stream.get_length()/mix._cough.pitch_scale).timeout
	await create_timer(0.08).timeout
	tap.clear_buffer()
	await create_timer(0.2).timeout
	var audio:=tap.get_buffer(tap.get_frames_available())
	var energy:=0.0
	var peak:=0.0
	for frame in audio:
		energy+=frame.length_squared()
		peak=maxf(peak,maxf(absf(frame.x),absf(frame.y)))
	check(peak>0.0001 and peak<1.0,"nonempty and unclipped radial bus")
	return sqrt(energy/maxi(1,2*audio.size()))

func run():
	g.f=f
	mix=Sound.new()
	root.add_child(mix)
	advance(2)
	check(mix.muted and mix.engine==null,"no engine voice at silent boot")
	mix.toggle()
	for key in ["idle","power","prop","cough"]:
		var path:String="res://sfx_"+key+".wav"
		var clip:AudioStreamWAV=mix._bank[key]
		var ok:=FileAccess.file_exists(path) and clip.mix_rate==24000 and not clip.stereo and clip.format==AudioStreamWAV.FORMAT_16_BITS
		if ok:
			ok=clip.data==FileAccess.get_file_as_bytes(path).slice(44) and (clip.loop_mode!=AudioStreamWAV.LOOP_DISABLED)==(key!="cough")
		check(ok,"PCM and loop mode "+key)
	var tap:=AudioEffectCapture.new()
	tap.buffer_length=0.4
	var bus:=AudioServer.get_bus_index(mix.engine.bus)
	AudioServer.add_bus_effect(bus,tap)
	f.rpm=0.12
	advance(3)
	check(mix._spool<0.2 and mix._cough.playing,"starter catches")
	advance(60)
	check(mix._idle.playing and active_motors()==1,"deck idle")
	shift_checks()
	f.rpm=0.55
	f.power=0.5
	f.state="air"
	f.gear=0
	f.flaps=0
	f.speed=94
	advance(45)
	check(mix.engine.playing and not mix._idle.playing and not mix._full.playing,"cruise")
	var mid_db:float=mix.engine.volume_db
	var mid_pitch:float=mix.engine.pitch_scale
	f.power=1.0
	advance(1)
	check(mix.engine.volume_db>mid_db,"torque before governor catches up")
	f.rpm=1.0
	advance(45)
	check(mix._full.playing and mix._prop.playing and active_motors()==1 and mix._full.pitch_scale*Sound.RADIAL_HZ[2]>mid_pitch*Sound.RADIAL_HZ[1],"full power")
	var us:float=mix._full.pitch_scale
	f.japanese=true
	advance(1)
	check(mix._full.pitch_scale>us,"alternate radial")
	var open:float=mix._canopy.cutoff_hz
	var blade:float=mix._prop.volume_db
	g.view=1
	advance(2)
	check(mix._canopy.cutoff_hz<open and mix._prop.volume_db<blade,"inside canopy")
	var clean:float=mix._wind.volume_db
	f.gear=1
	f.flaps=1
	advance(1)
	check(mix._wind.volume_db>clean,"wind over lowered gear and flaps")
	var full:=await listen(tap)
	check(full>0.001 and full<0.65,"actual engine PCM")
	f.hp.engine=0.24
	advance(1)
	check(mix._miss>0.25 and mix._cough.playing,"intermittent ignition")
	f.hp.engine=0
	advance(60)
	check(not mix.engine.playing and not mix._full.playing and mix._prop.playing and mix._wind.playing,"engine out and windmilling")
	var glide:float=mix._prop.pitch_scale
	f.speed=162
	f.vel.y=-81
	advance(60)
	check(mix._prop.pitch_scale>glide,"dive speeds windmill")
	var silent_engine:=await listen(tap)
	check(silent_engine>0.0001 and silent_engine<0.65,"actual glide PCM")
	print("Radial bus RMS full ",full," / windmill ",silent_engine)
	f.hp.engine=1
	f.fuel=0
	advance(40)
	check(not mix.engine.playing and mix._prop.playing,"empty tank")
	f.speed=11
	f.state="service"
	advance(100)
	check(not mix.engine.playing and not mix._prop.playing,"stopped for service")
	f.fuel=1
	f.state="deck"
	f.power=0
	f.rpm=0.12
	advance(60)
	check(mix._idle.playing,"restarted after service")
	g.mode="pause"
	advance(1)
	check(mix._idle.stream_paused and mix._prop.stream_paused,"pause layers")
	g.mode="flying"
	advance(1)
	check(not mix._idle.stream_paused and mix._idle.playing,"resume layers")
	g.mode="crash"
	f.state="dead"
	f.vel=Vector3(32,-101,4)
	g.crash={"impact_time":-1.0}
	advance(40)
	check(mix._wind.playing and mix._prop.playing and not mix.engine.playing,"wind persists during uncontrolled descent")
	g.crash.impact_time=0.1
	advance(1)
	check(not mix._wind.playing and not mix._prop.playing,"impact cuts slipstream")
	f.state="deck"
	g.mode="flying"
	advance(1)
	mix.toggle()
	check(not mix._idle.playing and not mix._prop.playing and not mix._cough.playing,"mute engines")
	AudioServer.remove_bus_effect(bus,1)
	await create_timer(0.18).timeout
	mix.queue_free()
	await process_frame
	await process_frame
	print("ENGINE ",total-failures," / ",total)
	quit(int(failures>0))
