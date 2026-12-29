extends RefCounted
# SI units, positive heading and bank to starboard. Pitch here is the path angle.
const HEIGHT = 17.55
const WIRES = [99.0, 89.0, 79.0, 69.0, 59.0]
const HEALTH = {"engine":1.0, "left":1.0, "right":1.0, "tail":1.0, "gear":1.0, "hook":1.0, "fuel":1.0, "guns":1.0}
const FULL = {"gun": 480, "rocket":8, "bomb":2, "torpedo":1}
var p := Vector3.ZERO
var vel := Vector3.ZERO
var body := Basis.IDENTITY
var heading := 0.0
var pitch := 0.0
var bank := 0.0
var target_h := 0.0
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
			target_h = heading

func point(dx:float, dy:float):
	if state != "air" and state != "deck": return
	target_h = wrapf(target_h + dx * 0.0021, -PI, PI)
	target_p = clampf(target_p - dy * 0.00165, -1.16, 1.16)
	target_h = heading + clampf(wrapf(target_h - heading, -PI, PI), -1.30, 1.30)
	target_p = clampf(target_p, pitch - 0.59, pitch + 0.59)

func attitude():
	var incidence := (0.018 + 0.068 * flaps) * clampf(58.0 / maxf(speed, 35), 0.25, 1.0)
	if state != "air": incidence = 0.044
	body = Basis(Vector3.UP,-heading) * Basis(Vector3.RIGHT,pitch + incidence) * Basis(Vector3.BACK,-bank)

func forward() -> Vector3:
	return Vector3(sin(heading) * cos(pitch),sin(pitch),-cos(heading) * cos(pitch))

func stall_speed() -> float:
	return (45.8 - 7.4*flaps + 1.5*ammo.torpedo + 0.6*ammo.bomb + 0.11*ammo.rocket) / sqrt(maxf(0.2,cos(bank)) * (0.54+0.23*(hp.left+hp.right)))

func step(d: float, home, throttle: float, turn: float, rudder: float, dive: float, boost: bool, airbrake: bool):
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
		if home.sinking:
			die("母舰沉没")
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
				for i in WIRES.size():
					if z0+5.85 >= WIRES[i] and z+5.85 <= WIRES[i]:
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
	target_h = wrapf(target_h + turn * 0.73*d + rudder*0.24*d,-PI,PI)
	target_p = clampf(target_p+dive*0.46*d,-1.16,1.16)
	var error := wrapf(target_h-heading,-PI,PI)
	var lim := lerpf(0.48,1.31,clampf((speed-42)/41,0,1))
	roll_cmd = clampf(error * 3.0, -1, 1)
	# Unload the turn as airspeed falls. The pilot can still stall by climbing or cutting power.
	var vs_level := stall_speed()*sqrt(maxf(0.2,cos(bank)))
	lim = minf(lim,acos(clampf(pow(1.07*vs_level/maxf(speed,20.0),2),0.0,0.97)))
	var want_bank:float = clampf(atan(error * speed * 0.17)+(hp.right-hp.left)*0.17,-lim,lim)
	bank = move_toward(bank, want_bank, d * minf(1.94, absf(want_bank-bank)*4.8 + 0.015) * (0.48 + 0.26*(hp.left+hp.right)))
	heading = wrapf(heading + (9.81*tan(bank)/maxf(speed,32.0) + rudder*0.092)*d,-PI,PI)
	stall = clampf((stall_speed()-speed)/11.0,0,1)
	pitch_cmd = clampf((target_p-pitch)*4,-1,1)
	var command:float = clampf((target_p-pitch)*2.9, -0.54,0.53)*hp.tail
	pitch = clampf(pitch + (command*(1.0-0.85*stall) - stall*0.51 - (1-hp.tail)*0.043)*d,-1.28,1.25)
	speed = clampf(speed + d * (thrust - drag - 9.81*sin(pitch) - (0.7+2.4*stall)*absf(tan(bank))*0.43 - (5.6 if airbrake else 0.0)),12,203)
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
				heading = 0
				pitch = 0
				target_h = 0
				target_p = 0
				ground_v = maxf(0, home.vel.z-vel.z)
				brakes = false
				if hook < 0.92 or hp.hook<0.12 or loc.z<54: notify("漏索！按住 Shift 立即复飞",5.0)
			return
	if p.y <= 1.35: die("撞入海面")
