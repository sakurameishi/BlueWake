extends RefCounted
# These codes address the simulator's internal command handlers. Physical
# inputs are resolved only by bindings.gd, including all held controls.
const COMMAND={
	"brake":KEY_B,"gear":KEY_G,"flaps":KEY_F,"hook":KEY_H,"mode":KEY_R,
	"level":KEY_X,"gunsight":KEY_0,"rocket":KEY_1,"bomb":KEY_2,"torpedo":KEY_3,
	"view":KEY_V,"zoom":KEY_C,"nav":KEY_N,"ils":KEY_L,"assist":KEY_Y,
	"sight_minus":KEY_BRACKETLEFT,"sight_plus":KEY_BRACKETRIGHT,"target":KEY_TAB,
	"airframe":KEY_P,"loadout":KEY_J,"deck_loadout":KEY_J,"info":KEY_I,"chart":KEY_O,"pause":KEY_F1,"leave_flight":KEY_ESCAPE,
	"lesson_exit":KEY_ESCAPE,"lesson_pause":KEY_F1,"lesson1":KEY_1,"lesson2":KEY_2,"lesson3":KEY_3,"demo":KEY_P,"demo_pause":KEY_SPACE,"retry":KEY_T
}
const WEAPONS:=preload("res://optical_sight.gd").MODES
var g
var cursor:=0
var menu_active:=false
var aiming:=false
var _saved_view:=0
var _saved_zoom:=false

func _init(game):
	g=game

func toggle_aim():
	if aiming:
		close_aim()
		return
	_saved_view=g.view
	_saved_zoom=g.zoom
	aiming=true
	g.view=1
	g.zoom=true

func close_aim():
	if not aiming:return
	aiming=false
	g.view=_saved_view
	g.zoom=_saved_zoom

func press(code:int):
	var ev:=InputEventJoypadButton.new()
	ev.button_index=code
	ev.pressed=true
	if g.mode=="controls":g.controls.handle(ev)
	elif g.mode=="bay":g.bay.event(ev)
	elif g.mode=="flying" and g.armor!=null:g.armor.event(ev)
	else:event(ev)

func context()->String:
	if g.mode=="chart":return "inspect" if g.land!=null and g.chart.inspect_site else "chart"
	if g.mode=="flying":
		if g.online!=null and g.online.active:return "leaving" if g.online.leaving else "online"
		if g.school.active:return "demo" if g.school.demo.playing else "lesson"
		return "flying"
	if g.mode=="victory":return "result"
	if g.mode in ["hangar","crash","pause"]:return g.mode
	return "menu"

func event(ev):
	var ctx:=context()
	var net=g.online
	if ev is InputEventMouseMotion or (ev is InputEventMouseButton and ev.pressed):menu_active=false
	elif ev is InputEventJoypadButton:menu_active=true
	if ev is InputEventMouseMotion:
		if ctx=="hangar":
			g.hangar.pointer(ev.position)
		elif ctx=="inspect":
			if g.keys.down("chart_select",g.controls.joy_id()):
				var drag=ev.duplicate()
				drag.button_mask=MOUSE_BUTTON_MASK_LEFT
				g.chart.orbit_event(drag)
		elif ctx in ["flying","online"] and g.guidance and not g.rear:
			g.approach.mouse_takeover(ev.relative)
		elif ctx in ["flying","online","lesson"] and not g.drive.active and not g.guidance and not g.rear:
			var motion:Vector2=ev.relative*(0.42 if g.zoom else 1.0)
			var horizontal:float=g.controls.mouse_gain*g.controls.roll_gain
			var vertical:float=g.controls.mouse_gain*g.controls.pitch_gain*(-1 if g.controls.invert_y else 1)
			g.pointer.point(motion.x*horizontal,motion.y*vertical,horizontal)
		return
	if ev is InputEventMouseButton and ev.pressed and ev.button_index==MOUSE_BUTTON_LEFT and ctx in ["hangar","pause","menu","result"]:
		var button:int=g.ui.button_at(ev.position)
		if button>=0:
			if ctx=="hangar":g.hangar.activate(button)
			else:g.choose(button)
			return
	var route:String=("online_deck" if ctx=="online" else "deck") if ctx in ["flying","online"] and g.f.state=="deck" else ctx
	var act:String=g.keys.action(ev,route)
	if act.is_empty():return
	if act!="ils" and ctx in ["flying","online"]:g.approach.clear_confirmation()
	if ctx=="hangar" and g.hangar.page==6:
		g.hangar.action(act)
		return
	if ctx=="leaving":
		if act=="back":net.leaving=false
		elif act=="accept":net.leave()
		return
	if ctx=="online":
		if act in ["leave_flight","pause"]:
			close_aim()
			net.leaving=true
			net.roster=false
			return
		if act=="chart":
			net.roster=not net.roster
			return
		if act=="flight_settings":
			g.f.notify("联机对局持续进行，请回机库调整操纵设置")
			return
		if g.f.state in ["dead","queued"] or net.state.winner>=0:return
	if ctx=="crash":
		if act in ["back","accept"]:g.crash.skip()
		return
	if g.mode=="flying" and g.f.state=="service":return
	match act:
		"settings","flight_settings":
			g.open_controls()
			return
		"sound":
			toggle_sound()
			return
		"quality":
			toggle_quality()
			return
	if g.mode=="chart":
		_chart(act,ev,ctx=="inspect")
		return
	if g.mode!="flying":
		_menu(act)
		return
	match act:
		"aim": toggle_aim()
		"wheel_up","wheel_down":
			if g.guidance and g.approach.carrier_active():return
			g.f.power=clampf(g.f.power+(0.05 if act=="wheel_up" else -0.05),0,1)
		"next_weapon","prev_weapon":cycle_weapon(1 if act=="next_weapon" else -1)
		"next_lesson","prev_lesson":g.school.switch_lesson(posmod(g.school.number+(-2 if act=="prev_lesson" else 0),3)+1)
		_:
			if act in COMMAND:g.flight_key(COMMAND[act],g.keys.capture(ev))

func toggle_sound():
	g.sound.toggle()
	g.ambience.reset()
	if g.mode=="hangar" and g.hangar.page!=g.hangar.SETTINGS:g.hangar.notify("声音已关闭" if g.sound.muted else "声音已开启")

func toggle_quality():
	g.low_spec=not g.low_spec
	g.get_viewport().msaa_3d=Viewport.MSAA_DISABLED if g.low_spec else Viewport.MSAA_2X
	for child in g.sky.get_children():
		if child is DirectionalLight3D:child.shadow_enabled=not g.low_spec
	var label:="轻量画质" if g.low_spec else "标准画质"
	if g.mode!="hangar":g.f.notify(label)
	elif g.hangar.page!=g.hangar.SETTINGS:g.hangar.notify(label)

func _menu(act:String):
	if g.mode=="hangar":
		g.hangar.action(act)
		return
	var slots:Array=[0,1,2] if g.mode=="pause" else [0,1]
	match act:
		"up","down":
			menu_active=true
			cursor=slots[posmod(slots.find(cursor)+(-1 if act=="up" else 1),slots.size())]
		"accept": g.choose(cursor if cursor in slots else 0)
		"restart":g.choose(1)
		"hangar":g.restart(false,true)
		"resume","back":
			if g.mode=="pause":g.resume_game()
			elif g.mode=="victory":g.choose(0)
			elif g.mode!="hangar":g.restart(false,true)

func _chart(act:String,ev,inspecting:bool):
	if act in ["back","exit_inspect"] and inspecting:
		g.chart.reset_view()
	elif act in ["chart","back","resume"]:g.close_chart()
	elif act=="inspect":g.chart.key(KEY_V)
	elif act in ["scroll_up","scroll_down"]:
		var up:=act=="scroll_up"
		if inspecting:
			var wheel:=InputEventMouseButton.new()
			wheel.pressed=true
			wheel.button_index=MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
			g.chart.orbit_event(wheel)
		elif g.land!=null:g.chart.map_zoom(up)
		else:g.chart.scroll=clampi(g.chart.scroll+(1 if up else -1),0,maxi(0,g.ops.messages.size()-3))
	elif not inspecting:
		if act.begins_with("order"):g.chart.key(KEY_1+int(act.right(1))-1)
		elif act=="chart_select":g.chart.click(ev.position if ev is InputEventMouseButton else g.ui.get_local_mouse_position())
		elif act=="reset_target":g.chart.key(KEY_R)
		elif act in ["up","down"]:
			menu_active=true
			cursor=posmod(cursor+(-1 if act=="up" else 1),g.chart.button_count() if g.land!=null else 5)
		elif act=="accept":g.chart.key(KEY_1+cursor)
		elif act in ["prev_target","next_target"]:
			var direction:=-1 if act=="prev_target" else 1
			if g.land!=null:g.chart.cycle(direction)
			else:g.pick(direction)

func cycle_weapon(step:int):
	var i:int=g.cockpit.sight.selected(g)
	for n in range(1,WEAPONS.size()+1):
		var w:String=WEAPONS[posmod(i+step*n,WEAPONS.size())]
		if (g.f.runway and g.land==null and w not in ["gun","rocket"]) or (g.land!=null and w=="torpedo"):continue
		if g.f.ammo[w]>0:
			g.cockpit.sight.gun=w=="gun"
			if w!="gun":g.war.weapon=w
			return
	g.f.notify("弹药已用尽",1.2)

# Preserve the radial response for both physical sticks after rebinding.
func right_axes(raw:Vector2)->Vector2:
	return Vector2(g.controls.stick(Vector2(raw.x,0)).x,g.controls.stick(Vector2(0,raw.y)).y)

func pedal_axis(left:bool,right:bool,stick:float)->float:
	var pedal:float=(float(right)-float(left))*g.controls.key_gain+stick*g.controls.pad_gain
	return clampf(pedal*g.controls.yaw_gain,-1.6,1.6)

func tick(d:float):
	if g.school.active and g.school.demo.playing:
		g.school.demo.advance(g,d)
		return
	var k=g.keys
	var id:int=g.controls.joy_id()
	var right:=Vector2.ZERO
	var stick:=Vector2.ZERO
	if id>=0:
		right=right_axes(Vector2(k.pad("yaw_right",id)-k.pad("yaw_left",id),k.pad("throttle_down",id)-k.pad("throttle_up",id)))
		stick=g.controls.stick(Vector2(k.pad("roll_right",id)-k.pad("roll_left",id),k.pad("pitch_down",id)-k.pad("pitch_up",id)))
	var brake:bool=k.down("brake",id)
	var trigger:bool=not g.school.active and k.down("shoot",id)
	var shoot:bool=trigger and g.cockpit.sight.gun
	var drop:bool=(trigger and not shoot) or (not g.school.active and k.down("drop",id))
	var boost:bool=k.down("boost",id)
	var throttle:=clampf(float(k.held("throttle_up"))-float(k.held("throttle_down"))-right.y,-1,1)
	var axes:Vector2=g.steering(Vector2(float(k.held("roll_right"))-float(k.held("roll_left")),float(k.held("pitch_down"))-float(k.held("pitch_up"))),stick)
	var rudder:=pedal_axis(k.held("yaw_left"),k.held("yaw_right"),right.x)
	g.rear=k.down("rear",id)
	if g.guidance and not g.approach.carrier_active():
		if axes.length()>0.035 or absf(rudder)>0.035 or throttle< -0.15:
			g.approach.cancel()
		elif boost or throttle>0.5:
			g.wave_off()
	if not g.school.active:
		# At rotation a digital pull would ask for several times the lift
		# available. Ease the first few seconds of elevator travel according
		# to airspeed, with full travel restored as the aircraft departs.
		var f=g.f
		if g.drive.active and f.state=="air" and f.since_launch<12.0 and f.p.y<170.0 and axes.y<0.0:
			var margin:=pow(f.speed/f._one_g_speed(),2)-1.0
			var authority:=clampf(margin*0.26,0.035,1.0)
			axes.y*=lerpf(authority,1.0,maxf(smoothstep(8.0,12.0,f.since_launch),smoothstep(95.0,170.0,f.p.y)))
		axes=g.drive.step(d,axes,rudder)
		if not g.drive.active:axes=g.pointer.step(d,axes,rudder)
	if g.f.manual_flight and not g.pointer.active and not g.drive.active:
		if absf(axes.x)>0.01:g.f.stick.x=0
		if absf(axes.y)>0.01:g.f.stick.y=0
		axes=Vector2(axes.x+g.f.stick.x,axes.y-g.f.stick.y).clamp(Vector2(-1,-1),Vector2.ONE)
	if g.guidance:
		axes=Vector2.ZERO
		rudder=0
		throttle=0
	if g.online!=null and g.online.active:
		g.online.tick(d,throttle,axes.x,rudder,-axes.y,boost,brake,shoot,drop)
		return
	if g.guns_safe:g.guns_safe=shoot or drop
	else:
		if shoot:g.war.shoot()
		if drop:g.war.drop()
	g.simulate(d,throttle,axes.x,rudder,-axes.y,boost,brake)
