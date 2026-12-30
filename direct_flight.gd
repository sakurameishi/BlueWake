extends RefCounted
# Direct controls use the same free-flight frame on the client and server.
# With the switch off the normal pointer controller owns the aircraft.
var g
var active:=false
var leveling:=false
var _elapsed:=0.0
var _steady:=0.0
var _pull_held:=0.0

func _init(game):
	g=game

func reset(use_direct:bool):
	active=use_direct
	leveling=false
	_elapsed=0.0
	_steady=0.0
	_pull_held=0.0

func toggle()->bool:
	var f=g.f
	if f.state!="air":
		f.notify("离地后可切换操纵方式",1.5)
		return false
	if active:
		# The pointer cannot represent an inverted or stalled aircraft.
		if not f.set_manual(false):return false
		g.pointer.reset()
		reset(false)
		return true
	if not f.set_manual(true):return false
	g.guidance=false
	g.pointer.reset()
	f.stick=Vector2.ZERO
	reset(true)
	f.notify("直接操纵",1.5)
	return true

func level():
	if not active or g.f.state!="air":return
	_elapsed=0.0
	_steady=0.0
	_pull_held=0.0
	leveling=true

func step(d:float,axes:Vector2,rudder:float)->Vector2:
	var f=g.f
	if f.state!="air" or g.guidance:
		leveling=false
		_pull_held=0.0
		return axes
	if not active:
		# A remote rejection of a pointer transition leaves us in the
		# unrestricted flight model. Keep the pilot in control in that case.
		if not f.manual_flight or g.pointer.active:return axes
		reset(true)
	if not f.manual_flight:
		_pull_held=0.0
		# Defer engagement until actual liftoff. Preserve any departure,
		# combat or runway warning already showing on the instruments.
		var previous:String=f.message
		var remaining:float=f.message_time
		if not f.set_manual(true):return axes
		f.message=previous
		f.message_time=remaining
	f.stick=Vector2.ZERO
	if axes.length_squared()>0.0001 or absf(rudder)>0.01:
		leveling=false
	if not leveling:
		# Send the actual stick position on both the offline and network
		# paths. The server still integrates the same aerodynamic limits.
		if axes.y<0.0:
			var demand:=minf(-axes.y,1.0)
			# A light stick input can build up lift, but cannot prime a
			# sudden over-pull if the pilot then presses the pitch key.
			_pull_held=minf(_pull_held+d,2.0 if demand>0.30 else 0.32)
			axes.y=-f.progressive_pull(demand,_pull_held)
		else:
			_pull_held=0.0
		return axes
	_elapsed+=d
	if _elapsed>14.0:
		leveling=false
		f.notify("改平未完成，已交还操纵",2.0)
		return axes
	if absf(f.bank)<0.012 and absf(f.pitch)<0.008 and absf(f.pitch_rate)<0.012 and absf(f.roll_rate)<0.04 and f.stall<0.06:
		_steady+=d
		if _steady>=0.28:
			leveling=false
			return axes
	else:
		_steady=0.0
	return _recover(f)

func _recover(f)->Vector2:
	# Pick the shorter way round including roll momentum. Close to vertical
	# the horizon angle is ill-defined; use elevator until it is usable again.
	var overrun:=wrapf(f.bank+0.16*f.roll_rate,-PI,PI)
	var horizontal:=cos(f.pitch)
	var reference:=smoothstep(0.07,0.25,horizontal)
	var roll:float=f.recovery_aileron(-2.6*overrun)*reference
	# Project the restoring normal force onto the wing axis. During a roll
	# through knife edge, unload first; pulling then would only change heading.
	var up:=lerpf(1.0,cos(f.bank),reference)
	var want:=up*clampf(horizontal-0.135*f.pitch*f.speed,-2.0,4.1)
	var available:=0.86*pow(f.speed/f._one_g_speed(),2.0)
	want=clampf(want,-0.62*available,available)
	var pull:=clampf((want-1.0)*(0.22 if want>1.0 else 0.29),-0.85,0.85)
	return Vector2(roll,-pull)
