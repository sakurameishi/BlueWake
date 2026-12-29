extends Node
# The war runs in metres in local simulation space. A listener at the pilot and
# the current camera's right axis keep stereo stable across origin shifts.
const RATE := 22050
const SPEED := 343.0
const MAX_PENDING := 96
const VOICES := 12
# Source, pitch, reference radius, amplitude and priority. Ship batteries share
# a recording, but a destroyer is higher and carries less far than a battleship.
const CUES := {
	"heavy":["heavy",1.0,700.0,0.82,4],
	"medium":["heavy",1.23,455.0,0.62,3],
	"light":["heavy",1.53,315.0,0.50,2],
	"flak":["flak",1.0,115.0,0.79,5],
	"splash":["splash",1.0,235.0,0.48,2],
	"launch":["splash",1.28,96.0,0.36,1],
	"boom":["boom",1.0,375.0,0.73,4],
	"aa":["gun",1.28,118.0,0.34,1],
	"whiz":["whiz",1.0,25.0,0.48,4],
}
var muted := true
var engine:AudioStreamPlayer
var sounds := {}
var _bank := {}
var _wind:AudioStreamPlayer
var _flyby:Dictionary
var _plane
var _local:Array[AudioStreamPlayer] = []
var _voices := []
var _buses:Array[StringName] = []
var _pending := []
var _rng := RandomNumberGenerator.new()
var _mix_bus:StringName
var _ear := Vector3.ZERO
var _right := Vector3.RIGHT
var _cockpit := false
var _duck := 0.0
var _paused := false
var _cursor := 0
var _zip_cd := 0.0

func _add_bus(label:String, dest:StringName) -> StringName:
	var name_id:=StringName("Wake%d%s" % [get_instance_id(),label])
	var i:=AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(i,name_id)
	AudioServer.set_bus_send(i,dest)
	_buses.append(name_id)
	return name_id

func _channel(route:StringName) -> AudioStreamPlayer:
	var player:=AudioStreamPlayer.new()
	player.bus=route
	add_child(player)
	return player

func _voice(label:String)->Dictionary:
	var bus:=_add_bus(label,_mix_bus)
	var i:=AudioServer.get_bus_index(bus)
	var pan:=AudioEffectPanner.new()
	var lowpass:=AudioEffectLowPassFilter.new()
	AudioServer.add_bus_effect(i,pan)
	AudioServer.add_bus_effect(i,lowpass)
	return {"player":_channel(bus),"pan":pan,"filter":lowpass,"key":"","power":0.0,
		"origin":Vector3.ZERO,"age":0.0,"priority":0.0}

func _exit_tree():
	# AudioServer is shared by every scene. Only remove this mixer's buses.
	for i in range(_buses.size()-1,-1,-1):
		var index:=AudioServer.get_bus_index(_buses[i])
		if index>0: AudioServer.remove_bus(index)

func _start_mixer():
	_rng.seed=8794807
	_mix_bus=_add_bus("Mix",&"Master")
	var limiter:=AudioEffectHardLimiter.new()
	limiter.ceiling_db=-1.6
	AudioServer.add_bus_effect(AudioServer.get_bus_index(_mix_bus),limiter)
	for i in 8: _local.append(_channel(_mix_bus))
	for i in VOICES: _voices.append(_voice("S%d"%i))
	_flyby=_voice("Air")
	engine=_channel(_mix_bus)
	_wind=_channel(_mix_bus)
	# Local weapons go straight to the pilot. Auxiliary samples and distant
	# reports use a separate bank. All are read from the same offline pack.
	for spec in [["motor",1.0],["boom",1.6],["rocket",0.7],["gun",0.18],["release",0.25],["wire",1.4],["hit",0.28]]:
		sounds[spec[0]]=_sample(spec[0],spec[1])
	for spec in [["whiz",0.28],["alarm",1.65],["wind",1.0],["heavy",2.8],["flak",0.67],["splash",1.5],["pass",1.0]]:
		_bank[spec[0]]=_sample(spec[0],spec[1])
	_bank.merge(sounds)
	engine.stream=sounds.motor
	_wind.stream=_bank.wind
	_flyby.player.stream=_bank["pass"]

func _sample(key:String, seconds:float) -> AudioStreamWAV:
	var path:="res://sfx_"+key+".wav"
	var wav:AudioStreamWAV
	if FileAccess.file_exists(path):
		wav=AudioStreamWAV.load_from_buffer(FileAccess.get_file_as_bytes(path))
	if wav==null:
		wav=_synth(key,seconds)
	if key in ["motor","pass","wind"]:
		wav.loop_mode=AudioStreamWAV.LOOP_FORWARD
		wav.loop_end=roundi(wav.get_length()*wav.mix_rate)
	return wav

func _synth(key:String, seconds:float) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7208
	var bytes := PackedByteArray()
	var count := int(seconds*RATE)
	bytes.resize(count*2)
	var low := 0.0
	var mid := 0.0
	for i in count:
		var t := i/float(RATE)
		var n := rng.randf_range(-1,1)
		low = lerpf(low,n,0.045)
		mid = lerpf(mid,n,0.28)
		var y := 0.0
		match key:
			"motor","pass":
				var tooth := TAU*t*39
				y = 0.26*sin(tooth)+0.19*sin(tooth*2)+0.09*sin(3*tooth)+0.087*sin(t*TAU*259)+low*0.83+mid*0.21
				y *= 0.84 + sin(12*PI*t)*0.12
			"gun":
				y = (0.33*n + 0.68*sin(610*t+1.8*sin(t*290))+0.91*mid)*exp(-28*t)
			"rocket":
				y = (0.36*mid+2.2*low+0.12*n)*exp(-4.5*t)
			"release":
				y = (0.28*n+0.46*sin(1500*t)+0.43*mid)*(exp(-64*t)+0.67*exp(-88*absf(t-0.103)))
			"boom","heavy","flak":
				var u:=t*(1.6/seconds)
				y = (0.52*sin(u*185+11*sin(u*12))*exp(-6.6*u)+2.8*low+0.52*mid*exp(-7*u))*exp(-2.9*u)
			"hit":
				y = (mid+0.18*sin(t*2560)+0.31*n+0.46*sin(t*461))*exp(-14*t)
			"alarm":
				var u:=t/seconds
				var phase:=TAU*(315*t+210*t*t/seconds-110*t*t*t/(seconds*seconds))
				y=(0.46*sin(phase)+0.12*sin(phase*2.0)+0.08*mid)*sin(PI*u)
			"wire":
				y = (mid*0.63+sin(800*t+470*t*t)*0.08+low*0.91)*exp(-2.6*t)
			"wind":
				y = (low*1.36+mid*0.28+0.065*sin(TAU*412*t))*(0.82+0.18*sin(4*PI*t))
			"whiz":
				var u:=t/seconds
				y = (0.22*sin(TAU*(2070*t-2660*t*t))+mid*0.69+n*0.15)*sin(PI*u)*exp(-8.0*absf(u-0.32))
			"splash":
				y = (low*2.15+mid*0.33+n*0.16)*exp(-2.1*t)
		bytes.encode_s16(i*2,int(clampf(y,-1,1)*30000))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = bytes
	return wav

func toggle():
	muted=not muted
	if muted: reset_scene()
	elif sounds.is_empty(): _start_mixer()

func reset_scene():
	_pending.clear()
	_plane=null
	_zip_cd=0
	_duck=0
	_paused=false
	if sounds.is_empty(): return
	for node in get_children():
		node.stream_paused=false
		node.stop()

func play(key:String, gain:=1.0):
	if muted or _paused or not _bank.has(key): return
	var player:=_local[_cursor]
	_cursor=(_cursor+1)%_local.size()
	player.stream=_bank[key]
	player.volume_db=linear_to_db(maxf(0.0001,gain*0.53))
	player.pitch_scale=_rng.randf_range(0.94,1.06)
	player.play()

func alert():
	play("alarm",0.6)

func motor(power:float, active:bool):
	if muted or _paused: return
	if active:
		engine.volume_db=lerpf(-26,-13,power)-_duck*10
		engine.pitch_scale=0.72+0.56*power
		if not engine.playing: engine.play()
	else:
		engine.stop()

func at(key:String, point:Vector3, gain:=1.0):
	if muted or _paused or not CUES.has(key) or gain<=0: return
	# An old, distant salvo cannot displace a nearby burst when the queue fills.
	if _pending.size()>=MAX_PENDING:
		var farthest:=point.distance_squared_to(_ear)
		var drop:=-1
		for i in _pending.size():
			var dist:float=_pending[i].point.distance_squared_to(_ear)
			if dist>farthest:
				drop=i
				farthest=dist
		if drop<0: return
		_pending.remove_at(drop)
	_pending.append({"key":key,"point":point,"gain":gain,"travel":0.0})

func _place(voice:Dictionary, offset:Vector3, strength:float):
	var dist:=offset.length()
	var side:=clampf(offset.dot(_right)/maxf(1,dist),-0.96,0.96)
	voice.pan.pan=side
	# Keep stereo power constant as the mono signal crosses the listener.
	strength/=sqrt(1.0+side*side)
	voice.filter.cutoff_hz=maxf(730, (6800 if _cockpit else 16400)/(1.0+dist*0.00165))
	voice.player.volume_db=linear_to_db(maxf(0.0001,strength))-(3.0 if _cockpit else 0.0)

func _level(key:String, distance:float, gain:float) -> float:
	var cue:Array=CUES[key]
	return gain*cue[3]/(1.0+distance/cue[2])

func _report(key:String, origin:Vector3, gain:float):
	var cue:Array=CUES[key]
	var distance:=origin.distance_to(_ear)
	var level:=_level(key,distance,gain)
	if level<0.012: return
	var priority:float=level*cue[4]
	var choice:Dictionary={}
	var lowest:=priority
	for voice in _voices:
		if not voice.player.playing:
			choice=voice
			continue
		if voice.key==key and voice.age<0.075 and voice.origin.distance_squared_to(origin)<5500:
			return
		if choice.is_empty() or choice.player.playing:
			var score:float=voice.priority/(1.0+voice.age*2)
			if score<lowest:
				lowest=score
				choice=voice
	if choice.is_empty(): return
	var player:AudioStreamPlayer=choice.player
	choice.key=key
	choice.origin=origin
	choice.power=gain
	choice.age=0
	choice.priority=priority
	player.stream=_bank[cue[0]]
	player.pitch_scale=cue[1]*_rng.randf_range(0.93,1.07)
	_place(choice,origin-_ear,level)
	player.play()
	if key in ["flak","boom","heavy","medium"]:
		_duck=maxf(_duck,1.0-smoothstep(25.0,205.0,distance))

func _flypast(g,d:float):
	# Keep the same motor through a crossing unless a clearly closer one takes over.
	var best=null
	var cost:=850.0
	for friendly in [false,true]:
		var squad:Array=g.allies if friendly else g.planes
		for a in squad:
			if a.dead or a.gone or (friendly and a.staged): continue
			var r:float=a.pos.distance_to(_ear)*(0.83 if a==_plane else 1.0)
			if r<cost:
				best=a
				cost=r
	_plane=best
	var player:AudioStreamPlayer=_flyby.player
	if _plane==null:
		player.stop()
		return
	var offset:Vector3=best.pos-_ear
	var axis:=offset.normalized()
	var ratio:=clampf((SPEED+g.f.vel.dot(axis))/maxf(1,SPEED+best.vel.dot(axis)),0.54,1.8)
	var dive:=smoothstep(12.0,53.0,-best.vel.y)
	var pitch:=ratio*(0.8 if best.bomber else 1.0)*(1.0+0.18*dive)
	player.pitch_scale=lerpf(player.pitch_scale,pitch,1.0-exp(-d*15)) if player.playing else pitch
	var r:=offset.length()
	var volume:=(0.54+0.18*dive)*(1.0-smoothstep(415,850,r))/(1.0+r/88.0)
	_place(_flyby,offset,volume*(1.0-0.62*_duck))
	if not player.playing: player.play()

func _zip(g,d:float):
	_zip_cd=maxf(0,_zip_cd-d)
	if _zip_cd>0: return
	for s in g.war.shots:
		if s.team==0 or s.k not in ["enemy","aa","flak","shell","escort"] or s.get("heard",false): continue
		var vel:Vector3=s.v-g.f.vel
		var speed2:=vel.length_squared()
		if speed2<180*180: continue
		var t:float=(_ear-s.pos).dot(vel)/speed2
		if t< -minf(d,0.1) or t>0.016: continue
		var r:Vector3=s.pos+vel*t-_ear
		if r.length_squared()>45*45: continue
		s.heard=true
		_report("whiz",_ear+r,1.0)
		_zip_cd=0.11
		return

func field(g,d:float):
	if muted: return
	var pause:bool=g.mode not in ["flying","crash"]
	if pause!=_paused:
		_paused=pause
		for node in get_children(): node.stream_paused=pause
	if pause: return
	_ear=g.f.p
	_right=g.cam.basis.x
	_cockpit=g.view==1 and not g.rear
	_duck=move_toward(_duck,0,d*1.8)
	# Propagate wavefronts, so a moving listener can outrun or approach a report.
	for i in range(_pending.size()-1,-1,-1):
		var event:Dictionary=_pending[i]
		event.travel+=d*SPEED
		if event.travel>=event.point.distance_to(_ear):
			_pending.remove_at(i)
			_report(event.key,event.point,event.gain)
		elif event.travel>12000.0: _pending.remove_at(i)
	for voice in _voices:
		if not voice.player.playing: continue
		voice.age+=d
		var offset:Vector3=voice.origin-_ear
		var strength:=_level(voice.key,offset.length(),voice.power)
		if voice.priority<0.8: strength*=1.0-_duck*0.67
		_place(voice,offset,strength)
	var flow:=smoothstep(16.0,165.0,g.f.speed)
	var dive:=flow*clampf(-g.f.vel.y/58.0,0,1)
	if flow>0.001 and g.mode=="flying":
		_wind.pitch_scale=0.64+flow*0.51+dive*0.39
		_wind.volume_db=linear_to_db(0.15*flow+0.27*dive)-_duck*9-(3 if _cockpit else 0)
		if not _wind.playing: _wind.play()
	else:
		_wind.stop()
	_flypast(g,d)
	_zip(g,d)
