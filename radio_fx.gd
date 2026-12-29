extends RefCounted
# One-shot cockpit and deck Foley. Render once when the sound bank is built.
const RATE := 24000
const LENGTHS := {
	"radio":0.255, "ack":0.135, "select":0.195, "dry":0.161,
	"stall":0.54, "latch":0.345, "brake":0.43, "service":0.89
}
var _rng := RandomNumberGenerator.new()
var _pcm := PackedFloat32Array()

func samples() -> Dictionary:
	var bank := {}
	for key in LENGTHS:
		_rng.seed = 91472 + String(key).hash()
		_pcm.resize(roundi(LENGTHS[key]*RATE))
		_pcm.fill(0.0)
		match key:
			"radio":
				# Receiver relay opens, briefly catches static, then squelches.
				_tap(0.003,414,0.42,0.008)
				_noise(0.006,0.088,0.76,410,2660,0.006)
				_noise(0.042,0.13,0.14,470,1830,0.017)
				_noise(0.154,0.068,0.49,520,3180,0.004)
				_tap(0.217,278,0.35,0.006)
			"ack":
				# Spring-loaded telegraph key pressing down and lifting off.
				_tap(0.002,943,0.54,0.008)
				_tap(0.006,306,0.39,0.012)
				_tap(0.074,1288,0.36,0.007)
				_tap(0.079,604,0.14,0.006)
			"select":
				_noise(0.002,0.058,0.44,450,4600,0.008)
				_tap(0.003,533,0.27,0.012)
				_tap(0.048,246,0.69,0.021)
				_tap(0.055,1147,0.35,0.013)
				_tap(0.088,526,0.13,0.009)
			"dry":
				# Firing mechanism hitting an empty stop, with a loose spring.
				_tap(0.002,1870,0.43,0.006)
				_tap(0.016,621,0.9,0.009)
				_tap(0.018,1540,0.35,0.021)
				_tap(0.044,831,0.20,0.012)
			"stall":
				# Uneven buffeting and panel rattle under a broad air rush.
				_noise(0,0.53,0.51,115,1370,0.079)
				var onset := 0.015
				while onset<0.44:
					_noise(onset,0.090,_rng.randf_range(3.2,6.1),29,218,0.039)
					_tap(onset+0.028,_rng.randf_range(72,113),0.19,0.019)
					onset+=_rng.randf_range(0.041,0.083)
			"latch":
				_noise(0.0,0.161,0.63,185,2480,0.028)
				_tap(0.081,534,0.22,0.022)
				_tap(0.137,133,0.82,0.034)
				_tap(0.141,739,0.37,0.027)
				_tap(0.176,223,0.28,0.018)
			"brake":
				_tap(0.003,229,0.34,0.016)
				_noise(0.011,0.185,0.45,830,4580,0.019)
				_noise(0.027,0.375,1.53,64,607,0.078)
				# A friction squeak whose pitch slips as the wheel slows.
				var phase := 0.0
				for i in roundi(0.29*RATE):
					var u := i/(0.29*RATE)
					phase+=TAU*(902-537*u+_rng.randf_range(-108,108))/RATE
					_pcm[1200+i]+=sin(phase)*sin(PI*u)*0.109
			"service":
				_tap(0.003,274,0.43,0.042)
				_tap(0.012,1570,0.55,0.055)
				for stroke in [0.09,0.455]:
					_noise(stroke,0.206,0.23,760,3520,0.034)
					var tooth:float=stroke
					for i in 8:
						_tap(tooth,_rng.randf_range(1210,1560),_rng.randf_range(0.26,0.46),0.009)
						_tap(tooth+0.003,391,0.23,0.012)
						tooth+=_rng.randf_range(0.016,0.023)+0.002*i
					_tap(tooth+0.017,308,0.52,0.029)
		bank[key]=_encode()
	_pcm.clear()
	return bank

# Short contact impulse followed by inharmonic resonances of the metalwork.
func _tap(at:float,hz:float,level:float,decay:float):
	var start:=roundi(at*RATE)
	var drop:=exp(-1.0/(decay*RATE))
	var amplitude:=level
	var click:=level
	var angle:=0.0
	var step:=TAU*hz/RATE
	for i in mini(_pcm.size()-start,roundi(6*decay*RATE)):
		var body:=sin(angle)+0.42*sin(angle*2.39)+0.25*sin(angle*4.53)
		_pcm[start+i]+=body*amplitude+click*_rng.randf_range(-1,1)
		amplitude*=drop
		click*=0.978
		angle+=step

func _noise(at:float,duration:float,level:float,lo:float,hi:float,edge:float):
	var start:=roundi(at*RATE)
	var count:=mini(_pcm.size()-start,roundi(duration*RATE))
	var attack:=1.0/(edge*RATE)
	var low:=0.0
	var high:=0.0
	var slow:=1.0-exp(-TAU*lo/RATE)
	var fast:=1.0-exp(-TAU*hi/RATE)
	for i in count:
		var n:=_rng.randf_range(-1,1)
		low=lerpf(low,n,slow)
		high=lerpf(high,n,fast)
		_pcm[start+i]+=(high-low)*level*minf(1.0,mini(i,count-1-i)*attack)

func _encode() -> AudioStreamWAV:
	var count:=_pcm.size()
	var peak:=0.0001
	for i in count:
		_pcm[i]*=minf(1.0,mini(i,count-1-i)/72.0)
		peak=maxf(peak,absf(_pcm[i]))
	var data:=PackedByteArray()
	data.resize(count*2)
	var scale:=24700.0/peak
	for i in count:
		data.encode_s16(i*2,roundi(_pcm[i]*scale))
	var sample:=AudioStreamWAV.new()
	sample.format=AudioStreamWAV.FORMAT_16_BITS
	sample.mix_rate=RATE
	sample.stereo=false
	sample.loop_mode=AudioStreamWAV.LOOP_DISABLED
	sample.data=data
	return sample
