extends RefCounted
# SI units, positive heading and bank to starboard. Pitch here is the path angle.
const HEIGHT = 17.55
const WIRES = [99.0, 89.0, 79.0, 69.0, 59.0]
const PURCHASE_X := 15.26
const WIRE_Y := 16.12
const WIRE_RADIUS := 0.024
const WIRE_PAINT := Color("30383b")
const HOOK_HINGE := Vector3(0,-0.174,4.104)
const HOOK_EYE := Vector3(0,-0.17,2.035)
# 0.044 rad ground incidence + hinge offset place the jaw at WIRE_Y.
const HOOK_DOWN := 0.42741684
const HEALTH = {"engine":1.0, "left":1.0, "right":1.0, "tail":1.0, "gear":1.0, "hook":1.0, "fuel":1.0, "guns":1.0}
const FULL = {"gun": 480, "rocket":8, "bomb":2, "torpedo":1}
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

func respot(home, practice := false):
	p = home.pos + Vector3(0, HEIGHT, 107)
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
	heading = 0
	target_h = 0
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
	ammo = FULL.duplicate()
	brakes = true
	state = "deck"
	vel = home.vel
	speed = vel.length()
	ground_v = 0
	roll_cmd = 0
	pitch_cmd = 0
	flash = 0
	stall = 0
	since_launch = 0
	if practice:
		state = "air"
		p = home.pos + Vector3(0, HEIGHT + 89.6, 1230)
		speed = 51
		power = 0.24
		pitch = deg_to_rad(-3.55)
		target_p = pitch
		hook_cmd = 1
		hook = 1
		brakes = false
		vel = Vector3(0, sin(pitch), -cos(pitch)) * speed
		launches = 1
	rpm = power
	attitude()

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
	if state == "dead": return
	mission_failed = true
	die(why)

func die(why:String):
	if state == "dead": return
	state = "dead"
	reason = why

func operate(key, home):
	if key == KEY_R and state == "parked":
		if not home.usable():
			notify("飞行甲板损毁，无法整备")
			return
		timer = 10.0
		state = "service"
		return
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
			if hp.hook < 0.12: notify("尾钩损毁")
			else: hook_cmd = 1 - hook_cmd
		KEY_F:
			if speed > 101 and flap_cmd < 0.5: notify("襟翼限速  364 km/h")
			else: flap_cmd = 1 - flap_cmd
		KEY_X:
			target_p = 0
			manual_turn = true
			pedal_bank = 0
			pedal_hold = true

func point(dx:float, dy:float):
	if state != "air" and state != "deck": return
	if dx != 0:
		var lead := wrapf(target_h - heading + dx * 0.00168, -PI, PI)
		target_h = heading + clampf(lead, -0.89, 0.89)
	target_p = clampf(target_p - dy * 0.00133, -1.16, 1.16)
	target_p = clampf(target_p, pitch - 0.47, pitch + 0.47)

func hook_eye() -> Vector3:
	# Both the visible cable and the sweep test use the animated hook jaw.
	var angle := lerpf(-0.175, HOOK_DOWN, hook)
	return body * (HOOK_HINGE + HOOK_EYE.rotated(Vector3.RIGHT,angle))

func attitude():
	var incidence := (0.018 + 0.068 * flaps) * clampf(58.0 / maxf(speed, 35), 0.25, 1.0)
	# Lift acts normal to the wings. Under load the nose leads the flight
	# path into the turn, and the guns and cockpit follow the actual nose.
	if state == "air":
		var extra_load := 1.0 / cos(bank) - 1.0
		incidence += extra_load * clampf(0.045 * pow(85.0 / maxf(35,speed),2),0.015,0.09)
	else:
		incidence = 0.044
	var track := Basis(Vector3.UP,-heading) * Basis(Vector3.RIGHT,pitch)
	body = track * Basis(Vector3.BACK,-bank) * Basis(Vector3.UP,-slip) * Basis(Vector3.RIGHT,incidence)

func forward() -> Vector3:
	return Vector3(sin(heading) * cos(pitch),sin(pitch),-cos(heading) * cos(pitch))

func approach_speed() -> float:
	# Wings-level reference in the landing configuration plus a lift margin.
	var weight:float=38.4+1.5*ammo.torpedo+0.6*ammo.bomb+0.11*ammo.rocket
	var wing_lift:float=0.54+0.23*(hp.left+hp.right)
	return clampf(1.18*weight/sqrt(wing_lift),51.0,61.0)

func stall_speed() -> float:
	return (45.8 - 7.4*flaps + 1.5*ammo.torpedo + 0.6*ammo.bomb + 0.11*ammo.rocket) / sqrt(maxf(0.2,cos(bank)) * (0.54+0.23*(hp.left+hp.right)))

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
		want_bank += (hp.right-hp.left)*0.17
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

	gear = move_toward(gear,gear_cmd,0.48*d)
	flaps = move_toward(flaps,flap_cmd,0.65*d)
	hook = move_toward(hook,hook_cmd,0.9*d)
	if state in ["air","deck","rollout"]:
		power = 1 if boost else clampf(power + throttle * 0.49*d, 0,1)
	else:
		power = 0
	var avail := (0.23 + 0.77 * float(hp.engine)) if hp.engine > 0.0 and fuel > 0 else 0.0
	rpm = move_toward(rpm, (0.12+0.88*power)*avail,d*1.32)
	fuel = maxf(0,fuel - d*(rpm*0.00061 + (1-hp.fuel)*0.005))
	var thrust:float = (8.6-0.024*speed)*power*avail
	var drag:float = 0.0002*speed*speed + 0.40 + (0.47*gear + 0.77*flaps + 0.21*ammo.torpedo + 0.082*ammo.bomb + 0.012*ammo.rocket)*(speed/60.0) + (2-hp.left-hp.right)*1.7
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
				aileron = signf(target_h)*smoothstep(deg_to_rad(5.5),0.38,absf(target_h))
			if is_zero_approx(dive): elevator = target_p*4.0
		_move_surfaces(d,aileron if free_controls else 0.0,elevator if free_controls else 0.0)
		_travel(d,lateral_axis(rudder) if free_controls else 0.0)
		if home.sinking:
			fail("母舰沉没")
			return
		p += home.vel*d
		var z0:float = p.z - home.pos.z
		if state == "deck" or state == "rollout":
			if not brakes:
				ground_v = maxf(0, ground_v + (thrust-drag-0.20)*d)
			else:
				ground_v = maxf(0, ground_v - 9.0*d)
			speed = ground_v - home.vel.z
			vel = Vector3(0,0,-speed)
			p.z -= ground_v*d
			var z:float = p.z - home.pos.z
			if state == "rollout" and hook>0.92 and hp.hook>0.12 and speed<=65.0:
				var jaw_z := hook_eye().z
				for i in WIRES.size():
					if z0+jaw_z >= WIRES[i] and z+jaw_z <= WIRES[i]:
						cable = i
						state = "wire"
						notify("挂住第 %d 道阻拦索" % (i+1))
						break
			if state == "rollout" and z < 52 and z0 >= 52: notify("漏索！按住 Shift 全油门复飞",5.0)
			if state in ["deck","rollout"]:
				if z < -126 or (speed > stall_speed()+6 and (z < -82 or target_p > 0.06) and (state=="deck" or z < 47)):
					if speed < stall_speed()+1:
						die("离舰空速不足，坠入海面")
						return
					state = "air"
					launches += 1
					target_p = clampf(maxf(target_p,0.115),0,0.24)
					pitch = 0.04
					p.y += 0.12
					vel = forward()*speed
					since_launch = 0
					notify("离舰  /  G 收轮   F 收襟翼   X 改平",5)
		elif state == "wire":
			ground_v = move_toward(ground_v,0,19.0*d)
			p.z -= ground_v*d
			speed = ground_v - home.vel.z
			vel = Vector3(0,0,-speed)
			if ground_v <= 0.05:
				state = "parked"
				recoveries += 1
				brakes = true
				notify("阻拦完成   /   R  关车整备",6)
		elif state == "service":
			timer -= d
			p.x = move_toward(p.x,home.pos.x,d*1.8)
			if timer < 5.0: p.z = move_toward(p.z,home.pos.z+107,d*25)
			if timer <= 0:
				respot(home)
				notify("整备完毕  /  可再次起飞")
		attitude()
		return
	since_launch += d
	if dive!=0:
		target_p=clampf(clampf(target_p+dive*0.35*d,pitch-0.25,pitch+0.25),-1.16,1.16)
	var load_fraction:float=clampf(ammo.torpedo*0.46+ammo.bomb*0.18+ammo.rocket*0.0225,0,1)
	var wing:float=0.40+0.30*(hp.left+hp.right)
	var control:float=clampf((speed-28)/49,0.34,1.0)*clampf(1.0-(speed-108)*0.0046,0.55,1.0)
	var response:float=control*wing*(1.0-0.19*load_fraction-0.05*fuel)*(1.08 if japanese else 1.0)
	var lim := lerpf(0.46,1.22-0.06*load_fraction,clampf((speed-42)/41,0,1))
	# Reserve some lift for the wing loading at this bank angle.
	var vs_level := stall_speed()*sqrt(maxf(0.2,cos(bank)))
	lim = minf(lim,acos(clampf(pow(1.07*vs_level/maxf(speed,20.0),2),0.0,0.97)))
	var roll_demand := steer(d,turn,rudder,lim,response,control,auto_trim)
	stall = clampf((stall_speed()-speed)/11.0,0,1)
	_move_surfaces(d,roll_demand,(target_p-pitch)*4.0)
	# Elevator authority and acceleration remain bounded, even with high input gain.
	var max_pitch:=clampf(29.5/maxf(45,speed),0.14,0.37)*(1.0-0.13*load_fraction)
	var command:float=clampf((target_p-pitch)*2.15,-0.86*max_pitch,max_pitch)*hp.tail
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
	var loc:Vector3 = p-home.pos
	if absf(loc.x) < 18.4 and absf(loc.z) <= 127 and not home.sinking:
		if loc.x > 10.0 and loc.z > -24 and loc.z < 9 and p.y<37:
			die("撞击舰岛")
			return
		if p.y <= HEIGHT:
			touchdown = -vel.y
			if old.y < HEIGHT-0.05 or not home.usable() or absf(loc.x)>13.3:
				die("撞击舰体或破损甲板")
			elif gear<0.96 or hp.gear < 0.12: die("起落架未锁定或已损毁")
			elif touchdown > 5.7 or absf(bank)>0.22: die("重着舰  /  下沉过快或坡度过大")
			elif absf(heading)>0.17 or speed>68: die("偏航或超速冲出甲板")
			else:
				state = "rollout"
				p.y = HEIGHT
				bank = 0
				roll_rate = 0
				pitch_rate = 0
				yaw_rate = 0
				slip = 0
				pedal_hold = false
				pedal_bank = 0
				heading = 0
				pitch = 0
				target_h = 0
				target_p = 0
				ground_v = maxf(0, home.vel.z-vel.z)
				brakes = false
				if hook < 0.92 or hp.hook<0.12 or loc.z<54: notify("漏索！按住 Shift 立即复飞",5.0)
			return
	if p.y <= 1.35: die("撞入海面")
