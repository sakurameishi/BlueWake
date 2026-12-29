extends Node
# Short, synthesised non-musical engine and impact sounds. No device is
# opened for playback by the game until the player explicitly unmutes.
var muted := true
var engine:AudioStreamPlayer
var sounds := {}
var pool := []
var cursor := 0
const RATE = 22050

func _ready():
	engine = AudioStreamPlayer.new()
	add_child(engine)
	for i in 8:
		var channel=AudioStreamPlayer.new()
		pool.append(channel)
		add_child(channel)

func make(k:String, seconds:float):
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
		match k:
			"motor":
				var tooth := TAU*t*39
				y = 0.26*sin(tooth)+0.19*sin(tooth*2)+0.09*sin(3*tooth)+0.087*sin(t*TAU*259)+low*0.83+mid*0.21
				y *= 0.84 + sin(12*PI*t)*0.12
			"gun":
				y = (0.33*n + 0.68*sin(610*t+1.8*sin(t*290))+0.91*mid)*exp(-28*t)
			"rocket":
				y = (0.36*mid+2.2*low+0.12*n)*exp(-4.5*t)
			"release":
				y = (0.28*n+0.46*sin(1500*t)+0.43*mid)*(exp(-64*t)+0.67*exp(-88*absf(t-0.103)))
			"boom":
				y = (0.52*sin(t*185+11*sin(t*12))*exp(-6.6*t)+2.8*low+0.52*mid*exp(-7*t))*exp(-2.9*t)
			"hit":
				y = (mid+0.18*sin(t*2560)+0.31*n+0.46*sin(t*461))*exp(-14*t)
			"alarm":
				# Ramp the siren up and down once, with a short noise transient.
				var u:=t/seconds
				var phase:=TAU*(315*t+210*t*t/seconds-110*t*t*t/(seconds*seconds))
				y=(0.46*sin(phase)+0.12*sin(phase*2.0)+0.08*mid)*sin(PI*u)
			"wire":
				y = (mid*0.63+sin(800*t+470*t*t)*0.08+low*0.91)*exp(-2.6*t)
		bytes.encode_s16(i*2,int(clampf(y,-1,1)*30000))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.data = bytes
	if k=="motor":
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = count
	sounds[k] = wav

func toggle():
	muted = not muted
	if not muted and sounds.is_empty():
		for def in [["motor",1.0],["boom",1.6],["rocket",0.7],["gun",0.18],["release",0.25],["wire",1.4],["hit",0.28]]: make(def[0],def[1])
		engine.stream = sounds.motor
	if muted:
		engine.stop()
		for p in pool: p.stop()

func play(k:String, gain:=1.0):
	if muted: return
	var player = pool[cursor]
	cursor = (cursor+1)%pool.size()
	player.stream = sounds[k]
	player.volume_db = linear_to_db(gain*0.53)
	player.pitch_scale = randf_range(0.91,1.06)
	player.play()

func motor(power:float, active:bool):
	if muted: return
	if active:
		if not engine.playing: engine.play()
		engine.volume_db = lerpf(-27,-13,power)
		engine.pitch_scale = 0.72+0.91*power
	else:
		engine.stop()

func alert():
	if muted: return
	if not sounds.has("alarm"): make("alarm",1.65)
	play("alarm",0.6)
