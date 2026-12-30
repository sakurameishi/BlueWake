extends RefCounted
# Pointer flight normally requests a heading. Sustained full lateral
# control instead commands roll rate, using the same physical stick and
# unrestricted attitude sent to the server by manual flight.
const HOLD:=1.05
const SWEEP_TIME:=0.24
const SWEEP_PIXELS:=485.0
const COAST:=0.16
var g
var active:=false
var _held:=0.0
var _last_side:=0.0
var _motion:=0.0
var _sweep_gain:=1.0
var _travel:=0.0
var _pace:=0.0
var _sweep:=0.0
var _idle:=0.0
var _mouse_roll:=false
var _center:=false
var _pitch:=0.0
var _heading_offset:=0.0

func _init(game):
	g=game

func reset():
	active=false
	_held=0.0
	_last_side=0.0
	_motion=0.0
	_travel=0.0
	_pace=0.0
	_sweep=0.0
	_idle=0.0
	_mouse_roll=false
	_center=false
	_heading_offset=0.0

func level():
	_center=true
	_pitch=0.0
	_heading_offset=0.0
	_mouse_roll=false
	_motion=0.0
	_sweep=0.0
	_travel=0.0
	_pace=0.0

func point(dx:float,dy:float,horizontal_gain:=0.80):
	var f=g.f
	if f.state!="air" or not active:
		f.point(dx,dy)
		if f.state!="air" or f.manual_flight:return
	elif not _center:
		_pitch=clampf(_pitch-dy*0.00133,-1.16,1.16)
		_pitch=clampf(_pitch,f.pitch-0.47,f.pitch+0.47)
		# Fine corrections still adjust the heading after rollout.
		if not _mouse_roll or absf(dx)<2.0:
			_heading_offset=clampf(_heading_offset+dx*0.00168,-0.42,0.42)
	# Detect a sustained sweep in default-gain pixels. Sensitivity changes
	# the aim and roll rate, without changing how far the mouse must move.
	_sweep_gain=maxf(0.01,horizontal_gain/0.80)
	_motion+=dx/_sweep_gain

func _mouse(d:float):
	var amount:=_motion
	_motion=0.0
	# Slow tracking of a moving target must never build up a roll.
	_pace=lerpf(_pace,amount/maxf(d,0.0001),1.0-exp(-d*7.0))
	if absf(amount)<0.40:
		_idle+=d
		if _idle>=COAST:
			_sweep=0.0
			_travel=0.0
			_pace=0.0
			_mouse_roll=false
		return
	if amount*_travel<0.0:
		_sweep=0.0
		_travel=0.0
		_mouse_roll=false
	if absf(_travel)<0.001:_sweep=0.0
	else:_sweep+=d+_idle
	_idle=0.0
	_travel+=amount
	if _sweep>=SWEEP_TIME and absf(_travel)>=SWEEP_PIXELS and signf(_travel)*_pace>=300.0:
		_mouse_roll=true
		_heading_offset=0.0

func _begin(f):
	var aim:float=f.target_p
	if not f.set_manual(true):return
	active=true
	_pitch=aim
	f.notify("指向横滚"+("  /  松杆收平，"+f.tips.prefix("mode")+"切换直操" if f.tips!=null and f.tips.visible else ""),2.2)

func _lift(f,rolling:bool)->float:
	# Project the requested climb onto the current wing normal. As the
	# aeroplane turns upside down the required elevator reverses. No direct
	# angle/velocity changes: a slow or damaged aircraft can still lose height.
	var rate:float=clampf(absf(f.roll_rate),0.0,1.0) if rolling else 0.0
	var climb:=clampf((_pitch-f.pitch)*f.speed*0.14,-2.6,2.6)
	var want:float=f.track.y.y*(1.0+0.92*rate+climb)
	var available:=pow(f.speed/f._one_g_speed(),2.0)*0.88
	want=clampf(want,-available*0.62,available)
	var correction:float=clampf((want-f.load_g)*0.115,-0.20,0.20)
	return clampf((want-1.0)*(0.21 if want>1 else 0.29)+correction,-0.95,0.85)

func step(d:float,axes:Vector2,rudder:float)->Vector2:
	var f=g.f
	if f.state!="air" or g.guidance or (f.manual_flight and not active):
		reset()
		return axes
	if active and not f.manual_flight:
		reset()
		return axes
	if _center and not active:
		if absf(axes.x)<0.04:_center=false
		return Vector2.ZERO
	_mouse(d)
	var side:=signf(axes.x)
	var roll_gain:float=g.controls.roll_gain if "roll_gain" in g.controls else 1.0
	var threshold:=minf(0.64,minf(g.controls.key_gain,g.controls.pad_gain)*roll_gain*0.88)
	if absf(axes.x)<threshold or _center:
		_held=0.0
	else:
		_held=d if side!=_last_side else _held+d
		_last_side=side
	if not active and (_held>=HOLD or _mouse_roll):
		_begin(f)
	if not active:return axes
	f.stick=Vector2.ZERO
	if _center and absf(axes.x)<0.04:_center=false
	var demand:=axes.x
	if absf(demand)>0.05:
		_mouse_roll=false
	elif _mouse_roll:
		demand=signf(_travel)*minf(1.0,0.85*_sweep_gain)
	if _center:demand=0.0
	var rolling:=absf(demand)>0.05
	if not _center:
		_pitch=clampf(_pitch-axes.y*d*0.35,-1.16,1.16)
	if not rolling:
		# Brake towards the closest upright attitude, anticipating inertia
		# at the +/-180 degree seam instead of reversing twice there.
		var forecast:=wrapf(f.bank+f.roll_rate*0.19,-PI,PI)
		demand=f.recovery_aileron(-forecast*2.6)
		_pitch=move_toward(_pitch,clampf(_pitch,-0.64,0.64),d*0.65)
		if absf(f.bank)<0.08 and absf(f.roll_rate)<0.20 and absf(f.pitch)<0.78 and f.stall<0.1 and f.speed>f._one_g_speed()*1.14:
			if f.set_manual(false):
				f.target_h=wrapf(f.heading+_heading_offset,-PI,PI)
				f.target_p=_pitch
				var neutral:=_center
				reset()
				_center=neutral
				return Vector2.ZERO if neutral else axes
	if not is_zero_approx(rudder):_heading_offset=0.0
	return Vector2(demand,-_lift(f,rolling))
