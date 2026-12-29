extends RefCounted
# Paused menus use edge-triggered button events. Analogue axes are sampled
# once per physics step, so key repeat and frame rate cannot change response.
const BUTTONS = {
	JOY_BUTTON_START:KEY_ESCAPE, JOY_BUTTON_BACK:KEY_O,
	JOY_BUTTON_B:KEY_X, JOY_BUTTON_X:KEY_G, JOY_BUTTON_Y:KEY_H,
	JOY_BUTTON_DPAD_UP:KEY_F, JOY_BUTTON_DPAD_DOWN:KEY_TAB,
	JOY_BUTTON_DPAD_LEFT:KEY_N, JOY_BUTTON_DPAD_RIGHT:KEY_L,
	JOY_BUTTON_LEFT_STICK:KEY_J, JOY_BUTTON_RIGHT_STICK:KEY_V
}
const WEAPONS = ["rocket","bomb","torpedo"]
var g
var cursor:=0
var menu_active:=false

func _init(game):
	g=game

func press(code:int):
	var up:=code==JOY_BUTTON_DPAD_UP
	var down:=code==JOY_BUTTON_DPAD_DOWN
	var confirm:=code==JOY_BUTTON_A
	menu_active=true
	if g.mode=="chart":
		if g.land!=null:
			if code==JOY_BUTTON_RIGHT_STICK:
				g.chart.key(KEY_V)
				return
			if g.chart.inspect_site:
				g.chart.reset_view()
				return
		if code in [JOY_BUTTON_BACK,JOY_BUTTON_START,JOY_BUTTON_B]:
			g.close_chart()
		elif up or down: cursor=posmod(cursor+(-1 if up else 1),6 if g.land!=null else 5)
		elif confirm: g.chart.key(KEY_1+cursor)
		elif code in [JOY_BUTTON_DPAD_LEFT,JOY_BUTTON_DPAD_RIGHT]:
			if g.land!=null: g.chart.cycle(-1 if code==JOY_BUTTON_DPAD_LEFT else 1)
			else: g.pick(-1 if code==JOY_BUTTON_DPAD_LEFT else 1)
		elif code in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
			g.chart.scroll=clampi(g.chart.scroll+(1 if code==JOY_BUTTON_LEFT_SHOULDER else -1),0,maxi(0,g.ops.messages.size()-3))
		return
	if g.mode=="crash":
		if confirm or code==JOY_BUTTON_START: g.crash.skip()
		return
	if g.mode!="flying":
		var slots:Array=[0,1,2,3,4,9,10,11,12,5,6] if g.mode=="hangar" else ([0,1,2] if g.mode=="pause" else [0,1])
		if up or down: cursor=slots[posmod(slots.find(cursor)+(-1 if up else 1),slots.size())]
		elif code==JOY_BUTTON_Y: g.open_controls()
		elif g.mode=="hangar" and code in [JOY_BUTTON_X,JOY_BUTTON_DPAD_LEFT,JOY_BUTTON_DPAD_RIGHT]: g.flip_side()
		elif confirm: g.choose(cursor)
		elif code in [JOY_BUTTON_B,JOY_BUTTON_START]:
			if g.mode=="pause": g.resume_game()
			elif g.mode=="victory": g.choose(0)
			elif g.mode in ["lost","clear","reserve"]: g.restart(false,true)
		return
	if g.school!=null and g.school.active:
		match code:
			JOY_BUTTON_START: g.flight_key(KEY_ESCAPE)
			JOY_BUTTON_BACK: g.school.retry()
			JOY_BUTTON_Y: g.school.watch()
			JOY_BUTTON_A: g.school.pause_demo()
			JOY_BUTTON_LEFT_SHOULDER: g.school.switch_lesson(posmod(g.school.number-2,3)+1)
			JOY_BUTTON_RIGHT_SHOULDER: g.school.switch_lesson(g.school.number%3+1)
			JOY_BUTTON_B: g.f.operate(KEY_X,g.home)
			JOY_BUTTON_RIGHT_STICK: g.flight_key(KEY_V)
		return
	if code==JOY_BUTTON_B and (g.pointer.active or g.maneuver.running):
		g.flight_key(KEY_X)
		return
	if code==JOY_BUTTON_LEFT_STICK and g.f.state=="air":
		g.flight_key(KEY_R)
		return
	if confirm:
		g.f.operate(KEY_B,g.home)
	elif code in [JOY_BUTTON_LEFT_SHOULDER,JOY_BUTTON_RIGHT_SHOULDER]:
		if g.f.runway: return
		g.cockpit.sight.gun=false
		var i:=WEAPONS.find(g.war.weapon)
		g.war.weapon=WEAPONS[posmod(i+(1 if code==JOY_BUTTON_RIGHT_SHOULDER else -1),3)]
	elif code in BUTTONS: g.flight_key(BUTTONS[code])

# Throttle and pedals share the right stick. A tiny horizontal drift
# while at full throttle should not displace a mouse heading command.
func right_axes(raw:Vector2)->Vector2:
	return Vector2(g.controls.stick(Vector2(raw.x,0)).x,g.controls.stick(Vector2(0,raw.y)).y)

func pedal_axis(left:bool,right:bool,stick:float)->float:
	return clampf((float(right)-float(left))*g.controls.key_gain+stick*g.controls.pad_gain,-1.6,1.6)

func tick(d:float):
	if g.school!=null and g.school.active and g.school.demo.playing:
		g.school.demo.advance(g,d)
		return
	var id:int=g.controls.joy_id()
	var right:=Vector2.ZERO
	var brake:=Input.is_key_pressed(KEY_B)
	var shoot:=Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	var drop:=Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT) or Input.is_key_pressed(KEY_SPACE)
	if id>=0:
		right=right_axes(Vector2(Input.get_joy_axis(id,JOY_AXIS_RIGHT_X),Input.get_joy_axis(id,JOY_AXIS_RIGHT_Y)))
		shoot=shoot or Input.get_joy_axis(id,JOY_AXIS_TRIGGER_RIGHT)>0.38
		drop=drop or Input.get_joy_axis(id,JOY_AXIS_TRIGGER_LEFT)>0.38
		brake=brake or Input.is_joy_button_pressed(id,JOY_BUTTON_A)
	var boost:=Input.is_key_pressed(KEY_SHIFT) or right.y< -0.95
	if g.guidance and boost: g.wave_off()
	var throttle:=clampf(float(Input.is_key_pressed(KEY_W))-float(Input.is_key_pressed(KEY_S))-right.y,-1,1)
	var keys:=Vector2(float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A)),float(Input.is_key_pressed(KEY_DOWN))-float(Input.is_key_pressed(KEY_UP)))
	var axes:Vector2=g.steering(keys,g.controls.read_pad())
	var rudder:=pedal_axis(Input.is_key_pressed(KEY_Q),Input.is_key_pressed(KEY_E),right.x)
	g.rear=Input.is_key_pressed(KEY_Z)
	if g.school!=null and g.school.active:
		shoot=false
		drop=false
	if g.school==null or not g.school.active:
		var special:=0
		if Input.is_key_pressed(KEY_4):special=1
		elif Input.is_key_pressed(KEY_5):special=2
		elif Input.is_key_pressed(KEY_6):special=3
		var disabled:bool=g.online!=null and g.online.active and (g.online.leaving or g.online.state.winner>=0 or (not g.headless and not g.get_window().has_focus()))
		if disabled:
			special=0
			if g.maneuver.running:g.maneuver.cancel()
		if g.maneuver.update(d,special,axes.x):
			axes=g.maneuver.axes
			boost=g.maneuver.boost
			brake=false
			rudder=0
			throttle=0
			shoot=false
			drop=false
		elif g.maneuver.charge>0:
			axes=Vector2.ZERO
			rudder=0
		else:
			axes=g.pointer.step(d,axes,rudder)
	if g.f.manual_flight and not g.maneuver.running and not g.pointer.active:
		# Moving an axis on a physical control takes that axis back from the mouse.
		if absf(axes.x)>0.01: g.f.stick.x=0
		if absf(axes.y)>0.01: g.f.stick.y=0
		axes=Vector2(axes.x+g.f.stick.x,axes.y-g.f.stick.y).clamp(Vector2(-1,-1),Vector2.ONE)
	if g.guidance:
		axes=Vector2.ZERO
		rudder=0
		throttle=0
	if g.online!=null and g.online.active:
		g.online.tick(d,throttle,axes.x,rudder,-axes.y,boost,brake,shoot,drop)
		return
	if g.guns_safe:
		g.guns_safe=shoot or drop
	else:
		if shoot: g.war.shoot()
		if drop: g.war.drop()
	g.simulate(d,throttle,axes.x,rudder,-axes.y,boost,brake)
