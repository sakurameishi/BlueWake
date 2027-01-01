extends RefCounted
# SI units, positive heading and bank to starboard. Pitch here is the path angle.
const HEIGHT = 17.55
const DECK_Y := 16.0
const GROUND_PITCH := 0.044
# In order: port, starboard, tail. Coordinates are axle centres with
# oleos fully extended. The same coordinates drive the visible sliders.
const AXLES := [Vector3(-1.66,-1.365,-1.22), Vector3(1.66,-1.365,-1.22), Vector3(0,-1.238,4.055)]
const RADII := Vector3(0.351,0.351,0.201)
const STROKE := Vector3(0.25,0.25,0.145)
const WIRES = [99.0, 89.0, 79.0, 69.0, 59.0]
# Remaining seconds. The hook lets go after 0.25 s and the pendants
# reach the deck after 0.50 s, before the next aircraft is spotted.
const SERVICE_TIME := 1.0
const SERVICE_UNHOOK := 0.75
const SERVICE_FLAT := 0.5
const RUNWAY_HALF_WIDTH := 36.0
const RUNWAY_HALF_LENGTH := 630.0
const AIRFIELD_HALF_WIDTH := 220.0
const AIRFIELD_HALF_LENGTH := 730.0
const RUNWAY_AMMO := {"gun":720, "rocket":4, "bomb":0, "torpedo":0}
const PURCHASE_X := 15.26
const WIRE_Y := 16.12
const WIRE_RADIUS := 0.024
const WIRE_PAINT := Color("30383b")
const HOOK_HINGE := Vector3(0,-0.174,4.104)
const HOOK_EYE := Vector3(0,-0.17,2.035)
const HOOK_UP := -0.118
const HOOK_FREE := 0.56
# 0.044 rad ground incidence + hinge offset place the jaw at WIRE_Y.
const HOOK_DOWN := 0.42741684
const HEALTH = {"engine":1.0, "left":1.0, "right":1.0, "tail":1.0, "gear":1.0, "hook":1.0, "fuel":1.0, "guns":1.0}
const FULL = {"gun": 480, "rocket":8, "bomb":2, "torpedo":1}
const VARIANTS := ["舰载战斗机","俯冲轰炸机","鱼雷攻击机"]
# Rows use the same J-key order on the client and the authoritative server.
# Columns are name, gun rounds, rockets, bombs and torpedoes.
const _FIGHTER := [["混合对舰",480,8,2,1],["轻装截击",720,4,0,0],["低空雷击",480,2,0,1]]
const _SUPPORT := [["对地支援",480,8,2,0],["低空扫射",720,8,0,0],["俯冲轰炸",600,2,2,0]]
const _DIVE := [["俯冲轰炸",480,2,4,0],["火箭扫射",600,8,0,0],["混合支援",480,6,2,0]]
const _ATTACK := [["低空雷击",480,2,0,1],["低空扫射",600,6,0,0],["水平轰炸",480,0,3,0]]
const _ROLL := [1.0,0.74,0.58]
const _PULL := [1.0,0.84,0.72]
const _STALL_OFFSET := [0.0,1.8,3.2]
const _DRAG := [0.0002,0.00027,0.000335]
# Operational handling approximations. The eastern attacker slots share
# mission controls, but the armoured Il-2 has a lower speed and roll rate
# than the German fighter-bomber, even after the bombs are gone.
func _roll_factor()->float:
	if not east:return _ROLL[variant]
	if variant==0:return 0.98 if japanese else 1.06
	return 0.90 if japanese else 0.61

func _pull_factor()->float:
	if not east:return _PULL[variant]
	if variant==0:return 1.0 if japanese else 1.05
	return 0.91 if japanese else 0.73

var east:=false
var variant:int=0:
	set(value):variant=clampi(value,0,VARIANTS.size()-1)

static func _store_row(model:int,loadout:int,land:bool,airfield:bool)->Array:
	if airfield:return ["机场空战",720,4,0,0]
	var slot:=clampi(loadout,0,2)
	match model:
		1:return _DIVE[slot]
		2:return ["对地轰炸",480,2,3,0] if land and slot==0 else _ATTACK[slot]
		_:return _SUPPORT[slot] if land else _FIGHTER[slot]

static func stores(model:int,loadout:int,land:=false,airfield:=false)->Dictionary:
	var row:=_store_row(model,loadout,land,airfield)
	return {"gun":row[1],"rocket":row[2],"bomb":row[3],"torpedo":row[4]}

static func store_name(model:int,loadout:int,land:=false,airfield:=false)->String:
	return _store_row(model,loadout,land,airfield)[0]

static func bomb_port(count:int)->Vector3:
	var side:=-1.0 if count%2==0 else 1.0
	return Vector3(side*3.17,-0.805,-0.674) if count>2 else Vector3(side*2.6,-0.87,-0.674)

var p := Vector3.ZERO
var vel := Vector3.ZERO
var body := Basis.IDENTITY
var heading := 0.0
var pitch := 0.0
var bank := 0.0
var roll_rate := 0.0
var pitch_rate := 0.0
# Positive rudder moves the trailing edge right and the nose to starboard.
# heading/pitch describe the flight path. slip describes the nose relative
# to that path about the aircraft's own (banked) vertical axis.
const MAX_RUDDER := 28.0 * PI / 180.0
const RUDDER_RATE := 98.0 * PI / 180.0
const YAW_LIMIT := 0.065
var rudder_angle := 0.0
var slip := 0.0
var yaw_rate := 0.0
var japanese := false
var runway := false
# Solo strips can be offset and rotated. Online airfields and both carriers
# keep their north-facing default geometry and use the same Flight code.
var strip_basis:=Basis.IDENTITY
var strip_heading:=0.0
var strip_length:=RUNWAY_HALF_LENGTH
var strip_width:=RUNWAY_HALF_WIDTH
var mission_failed := false
# Keys and stick fly a continuous turn. While rolling out the pointer rides
# the current track, until the mouse or approach director gives a new course.
var manual_turn := false
var pedal_hold := false
var pedal_bank := 0.0
var target_h := 0.0:
	get: return heading if manual_turn else target_h
	set(value):
		target_h = value
		manual_turn = false
var target_p := 0.0
var speed := 0.0
var power := 0.0
var rpm := 0.0
var gear := 1.0
var hook := 0.0
var flaps := 1.0
var gear_cmd := 1.0
var hook_cmd := 0.0
var flap_cmd := 1.0
var fuel := 1.0
var ammo := FULL.duplicate()
var hp := HEALTH.duplicate()
var state := "deck"
var brakes := true
var stall := 0.0
# Normalized physical travel, independent of display frame rate. A full
# throw from centre takes about 0.15 s on the aileron and 0.18 s on the tail.
const AILERON_TRAVEL := 6.6
const ELEVATOR_TRAVEL := 5.6
var roll_cmd := 0.0
var pitch_cmd := 0.0
var ground_v := 0.0
var wheel_angle := Vector3.ZERO
var wheel_speed := Vector3.ZERO
var strut := Vector3.ZERO
var _deck_origin := Vector3.ZERO
var _arrival := Basis.IDENTITY
var _settle_age := 2.0
var _heave_v := 0.0
var _depart_age := 1.0
var _bow_drop := false
var cable := -1
var touchdown := 0.0
var timer := 0.0
var reason := ""
var aces := 0
var recoveries := 0
var flash := 0.0
var since_launch := 0.0
var launches := 0
var message := ""
var message_time := 0.0

# The velocity frame has no horizon constraint. Its -Z axis follows the
# flight path. Lift follows the rolled wing normal and gravity stays vertical.
var tips
var manual_flight := false
var track := Basis.IDENTITY
var stick := Vector2.ZERO
var load_g := 1.0

func _reset_stick():
	manual_flight=false
	_bow_drop=false
	track=Basis.IDENTITY
	stick=Vector2.ZERO
	load_g=1.0

func set_manual(enabled:bool)->bool:
	if enabled==manual_flight: return true
	if state!="air":
		notify("离地后可以切换操纵方式")
		return false
	if enabled:
		track=Basis(Vector3.UP,-heading)*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,-bank)
		load_g=clampf(cos(pitch)/maxf(0.35,cos(bank)),0.0,2.8)
		notify("手动操纵",3.0)
	else:
		if absf(pitch)>0.84 or absf(bank)>0.85 or stall>0.15 or absf(roll_rate)>0.7 or speed<_one_g_speed()*1.1:
			notify("仍在手飞  /  先卸载、加速并将机翼和机头带回水平",2.2)
			return false
		notify("已恢复鼠标指向飞行",2.0)
		load_g=1.0
	manual_flight=enabled
	stick=Vector2.ZERO
	target_h=heading
	target_p=pitch
	pedal_hold=false
	pedal_bank=0
	return true

func _lift_reference(flap_amount:float)->float:
	# One common mass and flap model for rotation, both controllers and the
	# approach director, including the reduced loading after each release.
	return 45.8+_STALL_OFFSET[variant]-7.4*flap_amount+1.5*ammo.torpedo+0.6*ammo.bomb+0.11*ammo.rocket

func _one_g_speed()->float:
	return _lift_reference(flaps)/sqrt(0.54+0.23*(hp.left+hp.right))

func _free_attitude():
	var nose:Vector3=-track.z
	pitch=asin(clampf(nose.y,-1,1))
	# Euler angles are for instruments, navigation and touchdown checks only.
	if nose.x*nose.x+nose.z*nose.z>0.000001:
		heading=atan2(nose.x,-nose.z)
		bank=atan2(-track.x.y,track.y.y)
	var pressure:=clampf(pow(_one_g_speed()/maxf(speed,20.0),2),0.055,1.6)
	var alpha:=clampf(0.003+0.19*pressure*load_g+0.052*flaps+0.046*stall,-0.16,0.255)
	# Blend out of takeoff incidence as the gear clears the runway.
	if _depart_age<1.0:
		alpha=lerpf(0.018+0.068*flaps,alpha,smoothstep(0.25,1.0,_depart_age))
	body=track*Basis(Vector3.UP,-slip)*Basis(Vector3.RIGHT,alpha)

func _store_load()->float:
	return clampf(ammo.torpedo*0.46+ammo.bomb*0.18+ammo.rocket*0.0225,0.0,1.0)

func _wing_control()->float:
	return 0.4+0.30*(hp.left+hp.right)

func _wing_bias()->float:
	# Positive roll lowers the right wing. Less lift on the left rolls left.
	return hp.left-hp.right

func _damage_roll_rate()->float:
	return 0.21*_wing_bias()

func _free_response()->float:
	return clampf((speed-18.0)/64.0,0.12,1.0)*clampf(1.0-maxf(0.0,speed-112.0)*0.005,0.5,1.0)

func _free_clean()->float:
	return 1.0-0.21*_store_load()-0.24*gear-0.12*flaps

func _roll_authority(wing:float,response:float,clean:float)->float:
	return (1.68 if japanese else 1.51)*wing*response*clean*_roll_factor()

func _pull_authority(response:float,clean:float)->float:
	return 5.35*hp.tail*clean*response*_pull_factor()

func progressive_pull(demand:float,held:float)->float:
	# Start below the lift limit for the actual airframe, including stores
	# and damage. Below one-g speed even a neutral stick cannot hold height.
	var margin:=maxf(0.0,pow(speed/_one_g_speed(),2.0)-1.0)
	var authority:=_pull_authority(_free_response(),_free_clean())
	var reserve:=lerpf(0.55,0.95,smoothstep(0.0,0.32,held))
	var limit:=minf(1.0,reserve*margin/maxf(0.001,authority))
	# Keep small corrections one-to-one and compress the remaining stick
	# range instead of flattening all higher sensitivity settings at a cap.
	var knee:=0.7*limit
	var initial:=demand if demand<=knee else lerpf(knee,limit,(demand-knee)/(1.0-knee))
	# Light corrections stay protected. A deliberate sustained pull can
	# still command more lift than is available and stall the aircraft.
	var overpull:=smoothstep(1.0,2.0,held)*smoothstep(0.30,0.75,demand)
	return lerpf(initial,demand,overpull)

func recovery_aileron(demand:float)->float:
	# Counter the asymmetric lift with real aileron travel during recovery
	# only. At low speed there may not be enough authority to level.
	var gain:=_roll_authority(_wing_control(),_free_response(),_free_clean())
	return clampf(demand-_damage_roll_rate()/gain,-0.92,0.92)

func _free_step(d:float,turn:float,rudder:float,pull:float,thrust:float,drag:float,braking:bool):
	var wing:=_wing_control()
	var tail:float=hp.tail
	var response:=_free_response()
	_move_surfaces(d,turn,pull)
	_travel(d,rudder)
	# The neutral stick trims for +1g, not for holding altitude or bank.
	var clean:=_free_clean()
	var command:float=1.0+pitch_cmd*(_pull_authority(response,clean) if pitch_cmd>0 else 4.0*tail*clean*response*_pull_factor())
	if _bow_drop:
		# Without rotation, the wing at deck incidence cannot carry the
		# whole aircraft. Gravity and actual remaining height set the window.
		command=minf(command,0.35)
	elif _depart_age<0.22 and command>1.0:
		# A preloaded elevator can be fully deflected at rotation. Lift
		# builds as the nose comes up, while the stick settles to flight trim.
		command=lerpf(1.0,command,smoothstep(0.0,0.22,_depart_age))
	var limit:=pow(speed/_one_g_speed(),2.0)*(1.0 if command>=0.0 else 0.62)
	var separation:=smoothstep(0.02,0.49,(absf(command)-limit)/maxf(0.5,absf(command)))
	stall=move_toward(stall,separation,d*(2.35 if separation>stall else 1.45))
	var desired:=clampf(command,-limit,limit)*(1.0-0.56*stall)
	load_g=move_toward(load_g,desired,d*(7.5+6.5*response))
	var roll_input:=roll_cmd*_roll_authority(wing,response,clean)+_damage_roll_rate()
	roll_rate=move_toward(roll_rate,roll_input*(1.0-0.72*stall),d*(2.7+1.5*response)*wing*_roll_factor())
	yaw_rate=lerpf(yaw_rate,rudder_angle/MAX_RUDDER*0.115*response,1.0-exp(-d*6.5))
	slip=lerpf(slip,0.74*yaw_rate,1.0-exp(-d*7.0))
	var rolled:=track*Basis(Vector3.BACK,-roll_rate*d)
	var nose:Vector3=-rolled.z
	var induced:=0.145*maxf(0.0,load_g*load_g-1.0)*clampf(pow(95.0/maxf(speed,22),2.0),0.28,3.4)
	var separated_drag:=13.5*stall*clampf(pow(speed/78.0,2.0),0.02,1.5)
	var friction:=drag+induced+separated_drag+0.85*pow(slip/0.068,2)+(5.6 if braking else 0.0)
	# Resolve acceleration perpendicular to the flight path. Rotate the
	# entire frame by the same shortest arc even at an exact vertical.
	var acceleration:=Vector3.DOWN*9.81+rolled.y*(9.81*load_g)+rolled.x*(yaw_rate*speed)
	var along:=nose.dot(acceleration)
	var normal:=acceleration-nose*along
	pitch_rate=normal.dot(rolled.y)/maxf(12.0,speed)
	var tangent:Vector3=(nose+normal*(d/maxf(speed,12.0))).normalized()
	# atan2 preserves small corrections even when a float dot product
	# rounds to one. The two-vector quaternion can discard that rotation.
	var pivot:=nose.cross(tangent)
	var sine:=pivot.length()
	if sine>1.0e-9:
		rolled=Basis(pivot/sine,atan2(sine,nose.dot(tangent)))*rolled
	track=rolled.orthonormalized()
	speed=clampf(speed+d*(thrust-friction+along),12.0,203.0)
	vel=-track.z*speed
	p+=vel*d
	attitude()
	target_p=pitch
	target_h=heading

func use_strip(field=null):
	runway=field!=null
	strip_basis=field.basis if runway else Basis.IDENTITY
	strip_heading=field.heading if runway else 0.0
	strip_length=field.half_length if runway else RUNWAY_HALF_LENGTH
	strip_width=field.half_width if runway else RUNWAY_HALF_WIDTH

func strip_delta(v:Vector3)->Vector3:
	return strip_basis.transposed()*v if runway else v

func respot(home, practice := false):
	if not runway:use_strip()
	elif home is Object and home.has_method("operational"):use_strip(home)
	_reset_stick()
	p = home.pos + strip_basis*Vector3(0, HEIGHT, strip_length-105 if runway else 107)
	timer = 0.0
	reason = ""
	pitch = 0
	bank = 0
	roll_rate = 0
	pitch_rate = 0
	yaw_rate = 0
	rudder_angle = 0
	slip = 0
	pedal_hold = false
	pedal_bank = 0
	mission_failed = false
	heading = strip_heading
	target_h = heading
	target_p = 0
	power = 0
	gear = 1
	gear_cmd = 1
	flaps = 1
	flap_cmd = 1
	hook = 0
	hook_cmd = 0
	cable = -1
	fuel = 1
	hp = HEALTH.duplicate()
	ammo = stores(variant,0,false,runway)
	brakes = true
	state = "deck"
	vel = home.vel
	speed = vel.length()
	ground_v = 0
	wheel_angle = Vector3.ZERO
	wheel_speed = Vector3.ZERO
	strut = Vector3.ZERO
	_deck_origin = home.pos
	_settle_age = 2.0
	_heave_v = 0.0
	_depart_age = 1.0
	touchdown = 0.0
	roll_cmd = 0
	pitch_cmd = 0
	flash = 0
	stall = 0
	since_launch = 0
	if practice:
		state = "air"
		p = home.pos + strip_basis*Vector3(0, HEIGHT + 89.6, 1230)
		speed = 51
		power = 0.24
		pitch = deg_to_rad(-3.55)
		target_p = pitch
		hook_cmd = 0 if runway else 1
		hook = hook_cmd
		brakes = false
		vel = forward() * speed
		launches = 1
	rpm = power
	attitude()
	if not practice: _seat_gear()

func notify(msg:String, duration := 3.0):
	message = msg
	message_time = duration

func hurt(section: String, amount: float):
	if state == "dead" or state == "service": return
	hp[section] = maxf(0,hp[section] - amount)
	flash = 1.0
	if hp[section] <= 0.0 and section in ["left","right","tail"]:
		die("机翼折断" if section != "tail" else "尾翼断裂，失去操纵")
	elif hp[section] <= 0.0 and section == "engine":
		notify("发动机停车  /  仅能滑翔")

func fail(why:String):
	if mission_failed: return
	mission_failed = true
	if state == "dead":
		reason = why
		return
	die(why)

func die(why:String):
	if state == "dead": return
	state = "dead"
	reason = why

func begin_service(home) -> bool:
	# Only the player controller requests an exchange. AI pilots use the
	# same arrestment physics but have a separate tow and service queue.
	if state != "parked" or recoveries < 1: return false
	if runway:
		var loc:Vector3=strip_delta(p-home.pos)
		if absf(loc.x)>strip_width or absf(loc.z)>strip_length: return false
	elif cable < 0 or cable >= WIRES.size(): return false
	if not brakes or not is_zero_approx(ground_v) or mission_failed or not home.usable(): return false
	timer = SERVICE_TIME
	state = "service"
	return true

func operate(key, _home):
	if state == "deck":
		if key == KEY_B: brakes = !brakes
		if key == KEY_F: flap_cmd = 1 - flap_cmd
		return
	if state != "air": return
	match key:
		KEY_G:
			if hp.gear < 0.12: notify("起落架作动筒损毁")
			elif speed > 100 and gear_cmd < 0.5: notify("放轮限速  360 km/h")
			else: gear_cmd = 1 - gear_cmd
		KEY_H:
			if runway: notify("陆地跑道使用轮刹，无需尾钩")
			elif hp.hook < 0.12: notify("尾钩损毁")
			else: hook_cmd = 1 - hook_cmd
		KEY_F:
			if speed > 101 and flap_cmd < 0.5: notify("襟翼限速  364 km/h")
			else: flap_cmd = 1 - flap_cmd
		KEY_X:
			if manual_flight:
				stick=Vector2.ZERO
				notify("鼠标杆已回中  /  手动保持姿态",1.1)
				return
			target_p = 0
			manual_turn = true
			pedal_bank = 0
			pedal_hold = true

func point(dx:float, dy:float):
	if manual_flight and state=="air":
		stick=(stick+Vector2(dx,-dy)*0.0045).clamp(Vector2(-1,-1),Vector2.ONE)
		return
	if state != "air" and state != "deck": return
	if dx != 0:
		var lead := wrapf(target_h - heading + dx * 0.00168, -PI, PI)
		target_h = heading + clampf(lead, -0.89, 0.89)
	target_p = clampf(target_p - dy * 0.00133, -1.16, 1.16)
	target_p = clampf(target_p, pitch - 0.47, pitch + 0.47)

func hook_angle() -> float:
	# The spring lowers the hook farther in free air. As the shoe reaches
	# the deck it rides up about the hinge, including during strut rebound.
	if hp.hook <= 0.12: return HOOK_UP
	var angle := lerpf(HOOK_UP, HOOK_FREE, hook)
	if hook <= 0.0: return angle
	var hinge := p - _deck_origin + body * HOOK_HINGE
	if hinge.y > WIRE_Y + 2.05: return angle
	var jaw := hinge + body * HOOK_EYE.rotated(Vector3.RIGHT,angle)
	if absf(jaw.x) > 17.0 or absf(jaw.z) > 127.0 or jaw.y >= WIRE_Y: return angle
	# Vertical reach of the rotating jaw in the current body attitude.
	var axis := Vector2(body.y.y,body.z.y)
	var reach := axis.length()*HOOK_EYE.length()
	if reach < 0.001: return angle
	var stop := axis.angle()+atan2(HOOK_EYE.y,HOOK_EYE.z)
	stop -= asin(clampf((WIRE_Y-hinge.y)/reach,-1,1))
	return clampf(stop,HOOK_UP,angle)

func hook_eye() -> Vector3:
	return body * (HOOK_HINGE + HOOK_EYE.rotated(Vector3.RIGHT,hook_angle()))

func _sweep_wire(a:Vector3,b:Vector3) -> void:
	if runway: return
	# Both endpoints are in the moving deck frame. Test the jaw at the
	# crossing instant, even when it travels much farther than a cable
	# diameter within a physics step. A crossing from ahead cannot seat.
	if hook_cmd < 1 or hook < 0.985 or hp.hook <= 0.12 or speed > 65.0: return
	if gear < 0.96 or hp.gear < 0.12 or a.z <= b.z: return
	for i in WIRES.size():
		var line:float = WIRES[i]
		if a.z < line or b.z > line: continue
		var seat := a.lerp(b,(a.z-line)/(a.z-b.z))
		if absf(seat.x) > PURCHASE_X-WIRE_RADIUS or absf(seat.y-WIRE_Y) > 0.015: continue
		cable = i
		state = "wire"
		notify("挂住第 %d 道阻拦索" % (i+1))
		break

func _contact_height(i:int) -> float:
	return DECK_Y + RADII[i] - (body * AXLES[i]).y

func contact_height() -> float:
	# Both touchdown and wreckage use the same moving wheel envelope.
	var height := float(HEIGHT)
	if gear >= 0.96 and hp.gear >= 0.12:
		for i in 3: height = maxf(height, _contact_height(i) - strut[i] * body.y.y)
	return height

func _seat_gear() -> void:
	# The three tyres touch at different instants with bank or pitch.
	# Project each slider along body Y and stop when it runs out of travel.
	var up := maxf(body.y.y,0.01)
	var height := p.y-_deck_origin.y
	for i in 3:
		height = maxf(height,_contact_height(i)-STROKE[i]*up)
	p.y = height+_deck_origin.y
	for i in 3:
		strut[i] = clampf((_contact_height(i)-height)/up,0.0,STROKE[i])

func _roll_wheels(d:float, deck_speed:float) -> void:
	for i in 3:
		var previous := wheel_speed[i]
		if state!="air" and strut[i] > 0.0:
			# Spin up under tyre friction, then roll at deck-relative speed.
			wheel_speed[i] = move_toward(previous,deck_speed/RADII[i],520.0*d/RADII[i])
		else:
			# Freewheel after lift-off. Retraction applies the wheel brake.
			wheel_speed[i] = move_toward(previous,0.0,(270.0 if gear_cmd<1 else 18.0)*d)
		wheel_angle[i] = fposmod(wheel_angle[i]+(previous+wheel_speed[i])*0.5*d,TAU)

func _ride(d:float, deck_speed:float) -> void:
	# A damped heave mode carries the measured sink rate into the oleos,
	# with bounded substeps for a hard but survivable deck landing.
	_settle_age += d
	attitude()
	var datum := HEIGHT+_deck_origin.y
	if _settle_age < 1.2:
		var n := maxi(1,ceili(180.0*d))
		var dt := d/n
		for i in n:
			_heave_v -= (289.0*(p.y-datum) + 13.6*_heave_v)*dt
			p.y += _heave_v*dt
	else:
		p.y = datum
		if state=="deck": p.y += 0.052*smoothstep(14.0,43.0,ground_v)
	var before := p.y
	_seat_gear()
	if p.y > before+0.00001: _heave_v = maxf(0.0,_heave_v)
	_roll_wheels(d,deck_speed)

func attitude():
	if manual_flight:
		_free_attitude()
		if state=="air" and _depart_age<0.32:
			body=_arrival.slerp(body,smoothstep(0.0,0.32,_depart_age))
		return
	var incidence := (0.018 + 0.068 * flaps) * clampf(58.0 / maxf(speed, 35), 0.25, 1.0)
	# Lift acts normal to the wings. Under load the nose leads the flight
	# path into the turn, and the guns and cockpit follow the actual nose.
	if state == "air":
		var extra_load := 1.0 / cos(bank) - 1.0
		incidence += extra_load * clampf(0.045 * pow(85.0 / maxf(35,speed),2),0.015,0.09)
	else:
		incidence = GROUND_PITCH
	var track := Basis(Vector3.UP,-heading) * Basis(Vector3.RIGHT,pitch)
	body = track * Basis(Vector3.BACK,-bank) * Basis(Vector3.UP,-slip) * Basis(Vector3.RIGHT,incidence)
	if state=="air" and _depart_age<0.32:
		body = _arrival.slerp(body,smoothstep(0.0,0.32,_depart_age))
	elif state!="air" and _settle_age<0.22:
		body = _arrival.slerp(body,smoothstep(0.0,0.22,_settle_age))

func forward() -> Vector3:
	return Vector3(sin(heading) * cos(pitch),sin(pitch),-cos(heading) * cos(pitch))

func approach_speed() -> float:
	# Wings-level reference in the landing configuration plus a lift margin.
	var weight:=_lift_reference(1.0)
	var wing_lift:float=0.54+0.23*(hp.left+hp.right)
	return clampf(1.18*weight/sqrt(wing_lift),51.0,61.0)

func stall_speed() -> float:
	if manual_flight: return _one_g_speed()*sqrt(maxf(0.15,absf(load_g)/(0.62 if load_g<0 else 1.0)))
	return _lift_reference(flaps)/sqrt(maxf(0.2,cos(bank)) * (0.54+0.23*(hp.left+hp.right)))

func rotation_speed()->float:
	# Airspeed, including carrier headwind. A deck-edge drop must use the
	# same threshold even if its reduced load has lowered stall_speed().
	var vs:=_one_g_speed()
	return maxf(50.0,vs+8.0) if runway else vs+6.0

func _pulling(dive:float)->bool:
	# Physical elevator input takes priority over a persistent pointer.
	return dive>0.01 or (is_zero_approx(dive) and not manual_flight and target_p>0.06)

func _depart(rotated:bool):
	state="air"
	_depart_age=0.0
	since_launch=0.0
	_arrival=body
	_bow_drop=not rotated
	if rotated:
		launches+=1
		target_p=clampf(maxf(target_p,0.115),0,0.24)
		pitch=0.04
		p.y+=0.01
		if tips!=null and tips.visible:
			notify(("离地" if runway else "离舰")+"  /  "+tips.prefix("gear")+"收轮   "+tips.prefix("flaps")+"收襟翼   "+tips.prefix("level")+"改平",5)
	else:
		# The deck ends here. Preserve the horizontal velocity and wheel
		# height, then let the ordinary flight and water contact code run.
		pitch=0.0
		pitch_rate=0.0
		notify("滑出舰艏  /  全油门拉起",2.5)
	vel=forward()*speed

# Keep the full 30–160% gain range useful even with a digital key held.
# Above the default gain spend the remaining travel on steeper turns.
func lateral_axis(value:float) -> float:
	var strength := minf(absf(value),1.6)
	return signf(value) * (minf(strength,0.8) + maxf(0,strength-0.8)*0.25)

func _move_surfaces(d:float, aileron:float, elevator:float):
	roll_cmd = move_toward(roll_cmd,clampf(aileron,-1.0,1.0),d*AILERON_TRAVEL)
	pitch_cmd = move_toward(pitch_cmd,clampf(elevator,-1.0,1.0),d*ELEVATOR_TRAVEL)

func _travel(d:float, demand:float):
	if hp.tail<=0.0: return
	var request := clampf(demand,-1.0,1.0) * MAX_RUDDER * float(hp.tail)
	rudder_angle = move_toward(rudder_angle,request,RUDDER_RATE*d)

func steer(d:float, turn:float, rudder:float, limit:float, response:float, control:float, auto_trim:bool)->float:
	var pedal := not is_zero_approx(rudder)
	var pedal_only := pedal and is_zero_approx(turn)
	# If the pilot is already banked, let the pedals move the nose
	# without asking the roll controller to level the wings.
	if pedal_only and not pedal_hold:
		pedal_bank = bank if absf(bank)>0.105 else 0.0
	pedal_hold = pedal_only
	if turn != 0 or pedal:
		manual_turn = true
	var turn_rate := 9.81 * tan(bank) / maxf(speed,32.0)
	var stick := lateral_axis(turn)
	var want_bank := pedal_bank if pedal_only else limit * stick
	# Pilot pedals take priority. Assistance fades as the ailerons
	# reach the bank requested by the pilot.
	var want_yaw := lateral_axis(rudder) * YAW_LIMIT
	if manual_turn and not pedal:
		want_yaw = signf(stick)*0.026*maxf(0.0,absf(stick)-absf(bank)/limit)
	elif not manual_turn:
		# Anticipate the arc flown while the wings level. Fine corrections use
		# the rudder. Longer turns progressively transfer to banked lift.
		var error := wrapf(target_h-heading,-PI,PI)
		var remaining := error - turn_rate * (0.38 + absf(bank)*0.26)
		var blend := smoothstep(0.0,0.64,absf(remaining))
		# Fine aim has no roll demand. A continuous blend avoids a
		# sudden wing drop just outside the rudder-only sector.
		var bank_blend := smoothstep(deg_to_rad(5.5),deg_to_rad(12.0),absf(remaining))
		# The landing director tracks a moving deck, including when tail
		# damage leaves too little pedal authority to arrest lateral drift.
		if auto_trim:
			want_bank = atan(remaining * (2.65 + 0.063 * speed * blend))
		else:
			want_bank = atan(remaining * (0.85 + 0.063 * speed * blend)) * bank_blend
		want_yaw = clampf(remaining*1.4,-0.059,0.059) * (1.0 - smoothstep(0.10,0.43,absf(error)))
	if not auto_trim:
		want_bank += _wing_bias()*0.085
	var delta_bank := clampf(want_bank,-limit,limit) - bank
	# Opposite aileron and roll damping work together when unloading.
	var braking := manual_turn and is_zero_approx(turn) and not pedal_only
	var accel := (3.7 if braking else 2.35) * response
	# Brake the roll before the requested bank, preserving angular momentum.
	var rate_limit := minf(1.10 * response,0.93 * sqrt(2.0 * accel * absf(delta_bank)))
	var target_roll := clampf(delta_bank * 3.9,-rate_limit,rate_limit)
	roll_rate = move_toward(roll_rate,target_roll,accel*d)
	bank = clampf(bank+roll_rate*d,-1.27,1.27)
	# Rate-limited pedal travel drives both the visible surface and the
	# aerodynamic response. Airspeed and tail damage act on different terms.
	_travel(d,want_yaw/YAW_LIMIT)
	var deflection := rudder_angle / MAX_RUDDER
	yaw_rate = lerpf(yaw_rate,deflection*YAW_LIMIT*control,1.0-exp(-d/0.11))
	slip = lerpf(slip,yaw_rate*0.78,1.0-exp(-d/0.095))
	# Project the aircraft's lateral axis onto the horizon and vertical.
	# In a right bank, right pedal lowers the nose and left pedal raises it.
	heading = wrapf(heading+(turn_rate+yaw_rate*cos(bank))*d,-PI,PI)
	# Opposite deflection arrests a roll. The wings can still be moving
	# while the ailerons are crossing neutral after stick release.
	return target_roll*1.4

func step(d: float, home, throttle: float, turn: float, rudder: float, dive: float, boost: bool, airbrake: bool, auto_trim := false):
	if state == "dead": return
	flash = maxf(0,flash - 1.7*d)
	message_time -= d
	var old := p
	var was_rolling := state=="rollout"
	var jaw_before := Vector3.ZERO
	if was_rolling and not runway:
		_deck_origin = home.pos-home.vel*d
		jaw_before = old-_deck_origin+hook_eye()
	_deck_origin = home.pos

	gear = move_toward(gear,gear_cmd,0.48*d)
	flaps = move_toward(flaps,flap_cmd,0.65*d)
	hook = move_toward(hook,hook_cmd,0.9*d)
	if runway and was_rolling: brakes = airbrake
	if state in ["air","deck","rollout"]:
		power = 1 if boost else clampf(power + throttle * 0.49*d, 0,1)
	else:
		power = 0
	var avail := (0.23 + 0.77 * float(hp.engine)) if hp.engine > 0.0 and fuel > 0 else 0.0
	rpm = move_toward(rpm, (0.12+0.88*power)*avail,d*1.32)
	fuel = maxf(0,fuel - d*(rpm*0.00061 + (1-hp.fuel)*0.005))
	var thrust:float = (8.6-0.024*speed)*power*avail
	var resistance:float=_DRAG[variant]
	if east:
		if variant==0:resistance=0.000166 if japanese else 0.000173
		else:
			resistance=0.000207 if japanese else 0.000334
			if not japanese:thrust*=0.91
	var drag:float = resistance*speed*speed + 0.40 + (0.47*gear + 0.77*flaps + 0.21*ammo.torpedo + 0.082*ammo.bomb + 0.012*ammo.rocket)*(speed/60.0) + (2-hp.left-hp.right)*1.7
	if state != "air":
		# Allow a control check with wheel brakes on. Deck travel remains
		# aligned with the runway, with no fictitious yaw at a standstill.
		var free_controls := state in ["deck","rollout"]
		var aileron := lateral_axis(turn)
		var elevator := lateral_axis(dive)
		if state=="deck":
			# The pointer sets a departure direction. Keep small heading
			# corrections in the same wings-level sector as flight.
			if is_zero_approx(turn) and not manual_turn:
				aileron = signf(target_h-strip_heading)*smoothstep(deg_to_rad(5.5),0.38,absf(target_h-strip_heading))
			if is_zero_approx(dive): elevator = target_p*4.0
		_move_surfaces(d,aileron if free_controls else 0.0,elevator if free_controls else 0.0)
		_travel(d,lateral_axis(rudder) if free_controls else 0.0)
		if home.sinking:
			fail("机场不可用" if runway else "母舰沉没")
			return
		p += home.vel*d
		var z0:float = p.z - home.pos.z
		if state == "deck" or state == "rollout":
			if not brakes:
				ground_v = maxf(0, ground_v + (thrust-drag-0.20)*d)
			else:
				ground_v = maxf(0, ground_v - 9.0*d)
			speed = ground_v - home.vel.z
			vel = -strip_basis.z*speed
			p -= strip_basis.z*ground_v*d
			var z:float = strip_delta(p-home.pos).z
			_ride(d,ground_v)
			if runway and was_rolling:
				if absf(strip_delta(p-home.pos).x)>strip_width or z>strip_length:
					die("滑出跑道")
					return
				if z>=-strip_length and brakes and ground_v<=0.05:
					ground_v = 0.0
					speed = 0.0
					vel = Vector3.ZERO
					state = "parked"
					recoveries += 1
					notify("跑道着陆，飞机已停稳",2)
					return
			elif state == "rollout":
				_sweep_wire(jaw_before,p-_deck_origin+hook_eye())
			if not runway and state == "rollout" and z < 52 and z0 >= 52: notify("漏索！立即全油门复飞",5.0)
			if state in ["deck","rollout"]:
				# Pilot and assisted go-arounds both apply full power.
				# Allow the hook to pass the last wire before a bolter.
				var rotate:=_pulling(dive)
				if was_rolling:
					rotate=power>=0.85 and (runway or z<47.0)
				if runway and z < -strip_length:
					die("冲出跑道")
				elif not brakes and rotate and speed>=rotation_speed():
					_depart(true)
				elif not runway and z < -127.0:
					_depart(false)
		elif state == "wire":
			ground_v = move_toward(ground_v,0,19.0*d)
			p -= strip_basis.z*ground_v*d
			speed = ground_v - home.vel.z
			vel = -strip_basis.z*speed
			if ground_v <= 0.05:
				ground_v = 0.0
				state = "parked"
				recoveries += 1
				brakes = true
				notify("挂索成功，飞机已停稳",2)
		elif state == "service":
			if not home.usable():
				fail("机场不可用" if runway else "母舰飞行甲板失去作业能力")
				return
			timer = maxf(0.0,timer-d)
			if timer <= SERVICE_UNHOOK:
				cable = -1
				hook_cmd = 0
			if is_zero_approx(timer):
				respot(home)
				notify("新机就位  /  满油满弹")
				return
		if not was_rolling and state in ["wire","parked","service"]:
			_ride(d,ground_v)
		return
	since_launch += d
	_depart_age += d
	strut = strut.move_toward(Vector3.ZERO,d*1.6)
	_roll_wheels(d,0.0)
	if _bow_drop and speed>=rotation_speed() and _pulling(dive):
		# Restore lift without resetting altitude, path angle or velocity.
		_bow_drop=false
		launches+=1
		message_time=0.0
	if manual_flight:
		_free_step(d,turn,rudder,dive,thrust,drag,airbrake)
	else:
		if dive!=0:
			target_p=clampf(clampf(target_p+dive*0.35*d,pitch-0.25,pitch+0.25),-1.16,1.16)
		var load_fraction:=_store_load()
		var wing:=_wing_control()
		var control:float=clampf((speed-28)/49,0.34,1.0)*clampf(1.0-(speed-108)*0.0046,0.55,1.0)
		var response:float=control*wing*(1.0-0.19*load_fraction-0.05*fuel)*(1.08 if japanese else 1.0)*_roll_factor()
		var lim := lerpf(0.46,1.22-0.06*load_fraction,clampf((speed-42)/41,0,1))
		# Reserve some lift for the wing loading at this bank angle.
		var vs_level := stall_speed()*sqrt(maxf(0.2,cos(bank)))
		lim = minf(lim,acos(clampf(pow(1.07*vs_level/maxf(speed,20.0),2),0.0,0.97)))
		var roll_demand := steer(d,turn,rudder,lim,response,control,auto_trim)
		stall = clampf((stall_speed()-speed)/11.0,0,1)
		_move_surfaces(d,roll_demand,(target_p-pitch)*4.0)
		# Elevator authority and acceleration remain bounded, even with high input gain.
		var max_pitch:float=clampf(29.5/maxf(45,speed),0.14,0.37)*(1.0-0.13*load_fraction)*_pull_factor()
		var command:float=clampf((target_p-pitch)*2.15,-0.86*max_pitch,max_pitch)*hp.tail
		if _bow_drop: command=minf(command,-0.65*9.81/maxf(speed,12.0))
		pitch_rate=move_toward(pitch_rate,command*(1.0-0.85*stall)-stall*0.51-(1-hp.tail)*0.043,d*(0.42+0.43*control))
		pitch=clampf(pitch+(pitch_rate-yaw_rate*sin(bank))*d,-1.28,1.25)
		# Induced drag rises with the square of the load factor (n² - 1 = tan² bank).
		var induced:=pow(tan(bank),2)*(0.32+0.13*load_fraction+stall*0.72)*clampf(pow(90/maxf(speed,32.0),2),0.5,1.6)
		var slip_drag := 0.42*pow(slip/0.05,2)*clampf(pow(speed/100.0,2),0.25,2.0)
		speed=clampf(speed+d*(thrust-drag-9.81*sin(pitch)-induced-slip_drag-(5.6 if airbrake else 0.0)),12,203)
		vel = forward()*speed
		vel.y -= stall * 8
		p += vel*d
		attitude()
	var loc:Vector3 = strip_delta(p-home.pos)
	var over_surface:bool=absf(loc.x)<18.4 and absf(loc.z)<=127 and not home.sinking
	if runway: over_surface=absf(loc.x)<=AIRFIELD_HALF_WIDTH and absf(loc.z)<=strip_length+AIRFIELD_HALF_LENGTH-RUNWAY_HALF_LENGTH
	if over_surface:
		if not runway and loc.x > 10.0 and loc.z > -24 and loc.z < 9 and p.y<37:
			die("撞击舰岛")
			return
		var contact := contact_height()
		if loc.y <= contact:
			touchdown = -vel.y
			if runway and (absf(loc.x)>strip_width or absf(loc.z)>strip_length or old.y-home.pos.y<HEIGHT-0.05 or not home.usable()):
				die("撞击机场地面或损毁的跑道")
			elif not runway and (old.y < HEIGHT-0.05 or not home.usable() or absf(loc.x)>13.3):
				die("撞击舰体或破损甲板")
			elif gear<0.96 or hp.gear < 0.12: die("起落架未锁定或已损毁")
			elif touchdown > 5.7 or absf(bank)>0.22: die("重着陆  /  下沉过快或坡度过大" if runway else "重着舰  /  下沉过快或坡度过大")
			elif absf(wrapf(heading-strip_heading,-PI,PI))>0.17 or speed>68: die("跑道偏航或超速" if runway else "偏航或超速冲出甲板")
			else:
				state = "rollout"
				_reset_stick()
				_arrival = body
				_settle_age = 0.0
				_heave_v = -maxf(touchdown,0)
				var elapsed := clampf((contact-loc.y)/maxf(0.01,touchdown),0,d)
				p.y = home.pos.y+contact
				bank = 0
				roll_rate = 0
				pitch_rate = 0
				yaw_rate = 0
				slip = 0
				pedal_hold = false
				pedal_bank = 0
				heading = strip_heading
				pitch = 0
				target_h = heading
				target_p = 0
				ground_v = maxf(0, strip_basis.z.dot(home.vel-vel))
				brakes = runway and airbrake
				_ride(elapsed,ground_v)
				if runway: notify("接地  /  自动刹车，停稳换机" if auto_trim else "接地后按住轮刹，停稳换机",5.0)
				elif hook < 0.985 or hp.hook<=0.12 or loc.z<54: notify("漏索！立即全油门复飞",5.0)
			return
	if p.y <= 1.35: die("撞入海面")
