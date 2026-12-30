extends RefCounted
# Device gains are independent of the radial stick response. Only the
# gameplay layer applies gain, flight limits and pitch inversion.
const CONFIG_PATH := "user://controls.cfg"
const SECTION := "flight"
const SETTINGS := ["mouse_gain","key_gain","pad_gain","deadzone","pitch_gain","roll_gain","yaw_gain"]
const DEFAULTS := [0.80,0.80,0.80,0.16,1.0,1.0,1.0]
const MINIMUM := [0.30,0.30,0.30,0.06,0.30,0.30,0.30]
const MAXIMUM := [1.60,1.60,1.60,0.34,1.60,1.60,1.60]
const LABELS := ["鼠标","键盘","手柄","摇杆死区","俯仰","滚转","方向舵"]
const DETAILS := ["指向灵敏度","操纵灵敏度","飞行灵敏度","过滤中心漂移","拉起与压低","左右倾斜与指向","左右蹬舵"]
enum { FLIP=7, EDIT_KEYS, RESET_PAGE, RETURN, FOCUS_COUNT }
const RESET := Rect2(872,674,206,52)
const CLOSE := Rect2(1093,674,226,52)
const INVERT := Rect2(119,554,687,72)
const REBIND := Rect2(872,570,447,56)
const PANE := Color("0d2839")
const ACTIVE := Color("15394c")

var g
var editor
var mouse_gain := 0.80
var key_gain := 0.80
var pad_gain := 0.80
var deadzone := 0.16
var pitch_gain := 1.0
var roll_gain := 1.0
var yaw_gain := 1.0
var invert_y := false
var _focus := 0
var _drag := -1
var _pending := false
var _save_error := false

func _init(game):
	g=game
	editor=preload("res://binding_editor.gd").new(g)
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
	return Rect2(308,_row(i).get_center().y-17,368,34)

func _row(i:int) -> Rect2:
	return Rect2(119,176+i*53+(5 if i>=4 else 0),687,48)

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
	if _focus<SETTINGS.size():
		_change(_focus,get(SETTINGS[_focus])+direction*(0.01 if _focus==3 else 0.05))
	elif _focus==FLIP:
		invert_y=direction>0
		_pending=true
	elif _focus==EDIT_KEYS:
		_focus=RESET_PAGE
	else:
		_focus=RETURN if direction>0 else RESET_PAGE

func _leave() -> void:
	_save()
	_drag=-1
	_focus=0
	g.close_controls()

func _confirm() -> void:
	match _focus:
		FLIP:
			invert_y=not invert_y
			_pending=true
		EDIT_KEYS: editor.open()
		RESET_PAGE: restore_defaults()
		RETURN: _leave()
		_: _focus+=1

func _mouse(ev:InputEventMouseButton) -> bool:
	if ev.button_index!=MOUSE_BUTTON_LEFT:return false
	var p:=ev.position
	if not ev.pressed:
		if _drag>=0: _slide(_drag,p.x)
		_drag=-1
		_save()
		return true
	_drag=-1
	if CLOSE.has_point(p):_focus=RETURN
	elif RESET.has_point(p):_focus=RESET_PAGE
	elif REBIND.has_point(p):_focus=EDIT_KEYS
	elif INVERT.has_point(p):_focus=FLIP
	else:
		for i in SETTINGS.size():
			if not _row(i).has_point(p): continue
			_focus=i
			if slider_rect(i).grow(6).has_point(p):
				_drag=i
				_slide(i,p.x)
				return true
			for side in [-1,1]:
				if _step_button(i,side).has_point(p):
					_nudge(side)
					_save()
			return true
		return false
	_confirm()
	_save()
	return true

func handle(ev) -> void:
	if editor.active:
		editor.handle(ev)
		return
	if ev is InputEventMouseMotion:
		if _drag>=0: _slide(_drag,ev.position.x)
		return
	# Keep the GUI clickable even when every shortcut has been cleared.
	if ev is InputEventMouseButton and _mouse(ev):return
	var action:String=g.keys.action(ev,"settings")
	if action.is_empty():return
	_drag=-1
	match action:
		"back","settings","resume": _leave(); return
		"edit_keys": editor.open()
		"up": _focus=posmod(_focus-1,FOCUS_COUNT)
		"down": _focus=posmod(_focus+1,FOCUS_COUNT)
		"tab": _focus=posmod(_focus+(-1 if ev is InputEventKey and ev.shift_pressed else 1),FOCUS_COUNT)
		"left": _nudge(-1)
		"right": _nudge(1)
		"first": if _focus<SETTINGS.size(): _change(_focus,MINIMUM[_focus])
		"last": if _focus<SETTINGS.size(): _change(_focus,MAXIMUM[_focus])
		"reset": restore_defaults()
		"accept": _confirm()
		"scroll_up","scroll_down":
			if ev is InputEventMouseButton:
				var target:=-1
				for i in SETTINGS.size():
					if _row(i).has_point(ev.position):target=i
				if target<0:return
				_focus=target
			if _focus<SETTINGS.size():_nudge(1 if action=="scroll_up" else -1)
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
	ui.txt(140,y-2,LABELS[i],17,ui.IVORY,ui.bold)
	ui.txt(140,y+17,DETAILS[i],14,ui.DIM)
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
	ui.line(mark,y-15,mark,y+15,ui.GOLD,1.6)
	var knob:=Vector2(x+width*ratio,y)
	if _drag==i or bar.has_point(p): ui.draw_circle(knob,14,Color(tone,0.25))
	ui.draw_circle(knob,9.0,ui.INK)
	ui.ring(knob,7.7,tone,3.2)
	ui.draw_circle(knob,3.4,ui.IVORY)
	ui.txt(788,y+6,_value(i,val),18,tone,ui.bold,2)

func _toggle(ui,p:Vector2) -> void:
	_background(ui,INVERT,FLIP,p)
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

func _bindings(ui,mouse:Vector2) -> void:
	ui.line(872,326,1319,326,ui.GRID)
	ui.txt(873,358,"常用按键",19,ui.IVORY,ui.bold)
	ui.txt(1319,357,editor.profile(),15,ui.BLUE,ui.bold,2)
	var rows:=[
		["拉起 / 压低","pitch_up","pitch_down"],
		["左倾 / 右倾","roll_left","roll_right"],
		["左舵 / 右舵","yaw_left","yaw_right"],
		["上一武器 / 下一武器","prev_weapon","next_weapon"],
		["自动改平 / 切换操纵","level","mode"]]
	for i in rows.size():
		var y:=398+i*35
		ui.txt(873,y,rows[i][0],16,ui.DIM)
		for j in 2:
			var cell:=Rect2(1070+j*128,y-21,121,28)
			ui.draw_rect(cell,PANE)
			editor.fit(ui,cell,g.keys.hint(rows[i][j+1]),16,ui.IVORY)
	_button(ui,mouse,REBIND,EDIT_KEYS,"自定义键位",g.keys.hint("edit_keys"))

func _button(ui,p:Vector2,r:Rect2,i:int,title:String,keys:String):
	var focus:=i==_focus
	var hover:=r.has_point(p)
	var color:Color=ui.INK if hover or focus else ui.IVORY
	ui.draw_rect(r,Color("ffdb8f") if hover else (ui.GOLD if focus else ACTIVE))
	if not hover and not focus: ui.draw_rect(r,ui.GRID,false,1)
	ui.txt(r.position.x+18,r.position.y+33,title,18,color,ui.bold)
	editor.fit(ui,Rect2(r.end.x-92,r.position.y,82,r.size.y),keys,16,color)

func draw(ui) -> void:
	if editor.active:
		editor.draw(ui)
		return
	var mouse:Vector2=ui.get_local_mouse_position()
	ui.box(0,0,1440,810,Color("031525ba"))
	ui.plaque(74,47,1292,717,Color("081d2bfb"))
	ui.box(74,47,1292,4,ui.GOLD)
	ui.txt(119,115,"操纵设置",35,ui.IVORY,ui.bold)
	ui.txt(309,110,"FLIGHT CONTROLS   /   27",16,ui.GOLD,ui.digits)
	ui.txt(1319,111,"写入失败，设置仅在本次有效" if _save_error else "调整后即时生效",15,ui.ALERT if _save_error else ui.DIM,ui.regular,2)
	ui.line(839,144,839,627,ui.GRID)
	ui.txt(120,160,"灵敏度与死区",19,ui.IVORY,ui.bold)
	ui.txt(804,160,"灵敏度 0.30–1.60 倍    ·    金线为默认值",15,ui.DIM,ui.regular,2)
	for i in SETTINGS.size(): _slider(ui,i,mouse)
	_toggle(ui,mouse)
	_pad_monitor(ui)
	_bindings(ui,mouse)
	ui.line(119,651,1319,651,ui.GRID)
	ui.txt(120,689,"设备灵敏度与各轴倍率相乘。拉起太快就调低俯仰，压翼太快就调低滚转。",16,ui.IVORY)
	ui.fit(120,718,705,"%s  确认        %s  重置本页        %s  返回"%[g.keys.hint("accept"),g.keys.hint("reset"),g.keys.hint("back")],15,ui.DIM)
	_button(ui,mouse,RESET,RESET_PAGE,"重置本页",g.keys.hint("reset"))
	_button(ui,mouse,CLOSE,RETURN,"保存并返回",g.keys.hint("back"))
