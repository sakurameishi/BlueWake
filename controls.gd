extends RefCounted
# Device gains are independent of the radial stick response. Only the
# gameplay layer applies gain, flight limits and pitch inversion.
const CONFIG_PATH := "user://controls.cfg"
const SECTION := "flight"
const SETTINGS := ["mouse_gain","key_gain","pad_gain","deadzone"]
const DEFAULTS := [0.80,0.80,0.80,0.16]
const MINIMUM := [0.30,0.30,0.30,0.06]
const MAXIMUM := [1.60,1.60,1.60,0.34]
const LABELS := ["鼠标","键盘","手柄","摇杆死区"]
const DETAILS := ["指向灵敏度","转向灵敏度","飞行灵敏度","过滤中心漂移"]
const RESET := Rect2(872,674,206,52)
const CLOSE := Rect2(1093,674,226,52)
const INVERT := Rect2(119,554,687,72)
const PANE := Color("0d2839")
const ACTIVE := Color("15394c")

var g
var mouse_gain := 0.80
var key_gain := 0.80
var pad_gain := 0.80
var deadzone := 0.16
var invert_y := false
var _focus := 0
var _drag := -1
var _pending := false
var _save_error := false

func _init(game):
	g=game
	if g.headless: return
	var cfg:=ConfigFile.new()
	if cfg.load(CONFIG_PATH)!=OK: return
	for i in SETTINGS.size():
		var val=cfg.get_value(SECTION,SETTINGS[i],DEFAULTS[i])
		if (val is float or val is int) and is_finite(float(val)):
			set(SETTINGS[i],clampf(snappedf(float(val),0.01),MINIMUM[i],MAXIMUM[i]))
	var flip=cfg.get_value(SECTION,"invert_y",false)
	if flip is bool: invert_y=flip

func _save() -> void:
	if not _pending or g.headless: return
	var cfg:=ConfigFile.new()
	for field in SETTINGS: cfg.set_value(SECTION,field,get(field))
	cfg.set_value(SECTION,"invert_y",invert_y)
	_save_error=cfg.save(CONFIG_PATH)!=OK
	_pending=_save_error

func restore_defaults() -> void:
	_drag=-1
	for i in SETTINGS.size(): set(SETTINGS[i],DEFAULTS[i])
	invert_y=false
	_pending=true
	_save()

func stick(raw:Vector2) -> Vector2:
	if not raw.is_finite(): return Vector2.ZERO
	var radius:=raw.length()
	if radius<=deadzone: return Vector2.ZERO
	var travel:=clampf((radius-deadzone)/(1.0-deadzone),0.0,1.0)
	# Preserve direction even on diagonals. A linear floor allows fine
	# corrections near neutral, with the full range at the outer edge.
	return (raw/radius)*(travel*(0.4+0.6*travel))

func joy_id() -> int:
	var pads:=Input.get_connected_joypads()
	return -1 if pads.is_empty() else pads[0]

func _raw_pad(id:int) -> Vector2:
	if id<0: return Vector2.ZERO
	return Vector2(Input.get_joy_axis(id,JOY_AXIS_LEFT_X),Input.get_joy_axis(id,JOY_AXIS_LEFT_Y))

func read_pad() -> Vector2:
	return stick(_raw_pad(joy_id()))

func slider_rect(i:int) -> Rect2:
	return Rect2(308,201+i*92,368,40)

func _row(i:int) -> Rect2:
	return Rect2(119,181+i*92,687,80)

func _step_button(i:int,side:int) -> Rect2:
	return Rect2(261 if side<0 else 689,slider_rect(i).get_center().y-17,34,34)

func _change(i:int,value:float) -> void:
	var adjusted:=clampf(snappedf(value,0.01 if i==3 else 0.05),MINIMUM[i],MAXIMUM[i])
	if not is_equal_approx(get(SETTINGS[i]),adjusted):
		set(SETTINGS[i],adjusted)
		_pending=true

func _slide(i:int,x:float) -> void:
	var r:=slider_rect(i)
	var fraction:=clampf((x-r.position.x)/r.size.x,0,1)
	_change(i,lerpf(MINIMUM[i],MAXIMUM[i],fraction))

func _nudge(direction:int) -> void:
	if _focus<4:
		_change(_focus,get(SETTINGS[_focus])+direction*(0.01 if _focus==3 else 0.05))
	elif _focus==4:
		invert_y=direction>0
		_pending=true
	else:
		_focus=6 if direction>0 else 5

func _leave() -> void:
	_save()
	_drag=-1
	_focus=0
	g.close_controls()

func _confirm() -> void:
	match _focus:
		4:
			invert_y=not invert_y
			_pending=true
		5: restore_defaults()
		6: _leave()
		_: _focus+=1

func _mouse(ev:InputEventMouseButton) -> void:
	var p:=ev.position
	if ev.button_index==MOUSE_BUTTON_LEFT:
		if not ev.pressed:
			if _drag>=0: _slide(_drag,p.x)
			_drag=-1
			_save()
			return
		_drag=-1
		if CLOSE.has_point(p):
			_leave()
			return
		if RESET.has_point(p):
			_focus=5
			restore_defaults()
			return
		if INVERT.has_point(p):
			_focus=4
			_confirm()
			_save()
			return
		for i in 4:
			if not _row(i).has_point(p): continue
			_focus=i
			if slider_rect(i).grow(6).has_point(p):
				_drag=i
				_slide(i,p.x)
				return
			for side in [-1,1]:
				if _step_button(i,side).has_point(p):
					_nudge(side)
					_save()
			return
	elif ev.pressed and ev.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
		for i in 4:
			if not _row(i).has_point(p): continue
			_focus=i
			_nudge(1 if ev.button_index==MOUSE_BUTTON_WHEEL_UP else -1)
			_save()
			return

func handle(ev) -> void:
	if ev is InputEventMouseMotion:
		if _drag>=0: _slide(_drag,ev.position.x)
		return
	if ev is InputEventMouseButton:
		_mouse(ev)
		return
	if ev is InputEventKey:
		if not ev.pressed:
			if _drag<0: _save()
			return
		var code:Key=ev.keycode if ev.keycode!=KEY_NONE else ev.physical_keycode
		if ev.echo and code not in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT]: return
		_drag=-1
		match code:
			KEY_ESCAPE,KEY_F2: _leave(); return
			KEY_UP: _focus=posmod(_focus-1,7)
			KEY_DOWN: _focus=posmod(_focus+1,7)
			KEY_TAB: _focus=posmod(_focus+(-1 if ev.shift_pressed else 1),7)
			KEY_LEFT: _nudge(-1)
			KEY_RIGHT: _nudge(1)
			KEY_HOME: if _focus<4: _change(_focus,MINIMUM[_focus])
			KEY_END: if _focus<4: _change(_focus,MAXIMUM[_focus])
			KEY_R: restore_defaults()
			KEY_SPACE,KEY_ENTER,KEY_KP_ENTER: _confirm()
		if not ev.echo: _save()
	elif ev is InputEventJoypadButton and ev.pressed:
		_drag=-1
		match ev.button_index:
			JOY_BUTTON_B,JOY_BUTTON_START: _leave(); return
			JOY_BUTTON_DPAD_UP: _focus=posmod(_focus-1,7)
			JOY_BUTTON_DPAD_DOWN: _focus=posmod(_focus+1,7)
			JOY_BUTTON_DPAD_LEFT: _nudge(-1)
			JOY_BUTTON_DPAD_RIGHT: _nudge(1)
			JOY_BUTTON_A: _confirm()
			JOY_BUTTON_Y: restore_defaults()
		_save()

func _value(i:int,v:float) -> String:
	return "%d%%" % roundi(v*100) if i==3 else "%.2f×" % v

func _background(ui,r:Rect2,i:int,p:Vector2) -> void:
	var hot:=_focus==i
	ui.draw_rect(r,ACTIVE if hot else (Color("113043") if r.has_point(p) else PANE))
	if hot: ui.box(r.position.x,r.position.y,4,r.size.y,ui.GOLD)

func _slider(ui,i:int,p:Vector2) -> void:
	var r:=_row(i)
	var bar:=slider_rect(i)
	var y:=bar.get_center().y
	var x:=bar.position.x
	var width:=bar.size.x
	var val:float=get(SETTINGS[i])
	var ratio:=inverse_lerp(MINIMUM[i],MAXIMUM[i],val)
	var normal:=inverse_lerp(MINIMUM[i],MAXIMUM[i],DEFAULTS[i])
	var active:=i==_focus
	var tone:Color=ui.GOLD if active else ui.BLUE
	_background(ui,r,i,p)
	ui.txt(140,y-1,LABELS[i],19,ui.IVORY,ui.bold)
	ui.txt(140,y+21,DETAILS[i],14,ui.DIM)
	for side in [-1,1]:
		var step:=_step_button(i,side)
		var mid:=step.get_center()
		var c:Color=ui.GOLD if step.has_point(p) else ui.DIM
		ui.draw_rect(step,ui.INK)
		ui.draw_rect(step,c if step.has_point(p) else ui.GRID,false,1)
		ui.line(mid.x-6,y,mid.x+6,y,c,2)
		if side>0: ui.line(mid.x,y-6,mid.x,y+6,c,2)
	ui.box(x,y-2,width,4,Color("406176"))
	ui.box(x,y-2,width*ratio,4,tone)
	var count:=28 if i==3 else 26
	for j in range(0,count+1,2):
		var xx:=x+width*float(j)/count
		ui.line(xx,y-11,xx,y-6,ui.GRID)
	var mark:=x+width*normal
	ui.line(mark,y-15,mark,y+7,ui.GOLD,1.6)
	ui.txt(x,y+28,_value(i,MINIMUM[i]),14,ui.DIM)
	ui.txt(mark,y+28,"默认",13,ui.DIM,ui.regular,1)
	ui.txt(x+width,y+28,_value(i,MAXIMUM[i]),14,ui.DIM,ui.regular,2)
	var knob:=Vector2(x+width*ratio,y)
	if _drag==i or bar.has_point(p): ui.draw_circle(knob,14,Color(tone,0.25))
	ui.draw_circle(knob,9.0,ui.INK)
	ui.ring(knob,7.7,tone,3.2)
	ui.draw_circle(knob,3.4,ui.IVORY)
	ui.txt(788,y+6,_value(i,val),18,tone,ui.bold,2)

func _toggle(ui,p:Vector2) -> void:
	_background(ui,INVERT,4,p)
	ui.txt(140,583,"反转俯仰",18,ui.IVORY,ui.bold)
	ui.txt(140,607,"反向" if invert_y else "正常",14,ui.DIM)
	ui.txt(308,597,"鼠标和左摇杆的垂直方向",16,ui.DIM)
	var tone:Color=ui.GOOD if invert_y else ui.DIM
	ui.txt(715,596,"开启" if invert_y else "关闭",16,tone,ui.bold,2)
	ui.line(738,590,775,590,ui.INK,24)
	ui.draw_circle(Vector2(738,590),12,ui.INK)
	ui.draw_circle(Vector2(775,590),12,ui.INK)
	ui.draw_circle(Vector2(775 if invert_y else 738,590),9,tone)

func _pad_monitor(ui) -> void:
	var id:=joy_id()
	var online:=id>=0
	var raw:=_raw_pad(id).limit_length()
	var filtered:=stick(raw)
	var center:=Vector2(952,247)
	var radius:=58.0
	ui.txt(873,160,"手柄校准",19,ui.IVORY,ui.bold)
	ui.draw_circle(Vector2(1238,154),4,ui.GOOD if online else ui.DIM)
	ui.txt(1318,160,"已连接" if online else "未连接",16,ui.GOOD if online else ui.DIM,ui.regular,2)
	ui.draw_circle(center,radius,Color("0d2e41"))
	ui.ring(center,radius,ui.DIM,1.2)
	ui.ring(center,radius*0.5,ui.GRID,1.2)
	ui.line(center.x-radius,center.y,center.x+radius,center.y,ui.GRID)
	ui.line(center.x,center.y-radius,center.x,center.y+radius,ui.GRID)
	ui.draw_circle(center,radius*deadzone,Color(ui.GOLD,0.20))
	ui.ring(center,radius*deadzone,ui.GOLD,1.3)
	ui.ring(center+raw*radius,6.3,ui.IVORY,1.8)
	ui.draw_line(center,center+filtered*radius,ui.BLUE,2.0,true)
	ui.draw_circle(center+filtered*radius,4.1,ui.BLUE)
	ui.txt(1046,211,"左摇杆输入",17,ui.IVORY,ui.bold)
	ui.ring(Vector2(1051,234),4,ui.IVORY,1.4)
	ui.txt(1064,240,"原始输入",15,ui.DIM)
	ui.txt(1314,240,"%d%%" % roundi(raw.length()*100.0),17,ui.IVORY,ui.digits,2)
	ui.draw_circle(Vector2(1051,261),4,ui.BLUE)
	ui.txt(1064,267,"死区与曲线处理后",15,ui.DIM)
	ui.txt(1314,267,"%d%%" % roundi(filtered.length()*100.0),17,ui.BLUE,ui.digits,2)
	ui.txt(1046,297,"松开摇杆后，白圈应落在金色死区内。",14,ui.DIM)

func _bindings(ui) -> void:
	ui.line(872,326,1319,326,ui.GRID)
	ui.txt(873,358,"飞行按键",19,ui.IVORY,ui.bold)
	var rows:=[
		["左摇杆","操纵 / 空中按下切换手飞"],
		["右摇杆  横 / 纵","方向舵 / 油门"],
		["RT / LT","机炮 / 投放挂载"],
		["LB / RB","切换挂载"],
		["A","轮刹、减速 / 跑道落地后按住"],
		["B / X / Y","改平或回杆 / 轮 / 钩"],
		["十字键  ↑ / ↓","襟翼 / 下一目标"],
		["十字键  ← / →","返航导航 / 进场辅助"],
		["Start / Back","暂停 / 战术图"]]
	for i in rows.size():
		var y:=389+i*29
		ui.txt(873,y,rows[i][0],16,ui.BLUE,ui.bold)
		ui.txt(1054,y,rows[i][1],16,ui.IVORY)

func _button(ui,p:Vector2,r:Rect2,i:int,title:String,keys:String):
	var focus:=i==_focus
	var hover:=r.has_point(p)
	var color:Color=ui.INK if hover or focus else ui.IVORY
	ui.draw_rect(r,Color("ffdb8f") if hover else (ui.GOLD if focus else ACTIVE))
	if not hover and not focus: ui.draw_rect(r,ui.GRID,false,1)
	ui.txt(r.position.x+18,r.position.y+33,title,18,color,ui.bold)
	ui.txt(r.end.x-18,r.position.y+32,keys,16,color,ui.digits,2)

func draw(ui) -> void:
	var mouse:Vector2=ui.get_local_mouse_position()
	ui.box(0,0,1440,810,Color("031525ba"))
	ui.plaque(74,47,1292,717,Color("081d2bfb"))
	ui.box(74,47,1292,4,ui.GOLD)
	ui.txt(119,115,"操纵设置",35,ui.IVORY,ui.bold)
	ui.txt(309,110,"FLIGHT CONTROLS   /   27",16,ui.GOLD,ui.digits)
	ui.txt(1319,111,"写入失败，设置仅在本次有效" if _save_error else "调整后即时生效",15,ui.ALERT if _save_error else ui.DIM,ui.regular,2)
	ui.line(839,144,839,627,ui.GRID)
	ui.txt(120,160,"灵敏度与死区",19,ui.IVORY,ui.bold)
	ui.txt(804,160,"轻微推杆时转向更细腻，推到底可快速转弯。",15,ui.DIM,ui.regular,2)
	for i in 4: _slider(ui,i,mouse)
	_toggle(ui,mouse)
	_pad_monitor(ui)
	_bindings(ui)
	ui.line(119,651,1319,651,ui.GRID)
	ui.txt(120,689,"拖动滑块或滚动滚轮调节。键盘与手柄十字键上下选择，左右调节。",16,ui.IVORY)
	ui.txt(120,718,"Enter / A  确认        R / Y  恢复默认        Esc / B  返回",15,ui.DIM)
	_button(ui,mouse,RESET,5,"恢复默认","R / Y")
	_button(ui,mouse,CLOSE,6,"保存并返回","F2 / B")
