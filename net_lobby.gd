extends Control
# Direct connection screen. Transport and room membership belong to the game.
signal connect_requested(address:String,password:String,kind:String,team:int)
signal back_requested

const INK:=Color("0a1d2a")
const IVORY:=Color("f5f2e6")
const GOLD:=Color("eebe73")
const DIM:=Color("b0c6cc")
const BLUE:=Color("c0d6df")
const ALERT:=Color("ff8c73")
const GRID:=Color("92b9ca55")
const FIELD:=Color("061927eb")
const KINDS:=["fleet","air"]
var _ui
var _game
var custom:=false
var host:=false
var summary:=""
var _team:=0
var _kind:=0
var _waiting:=false
var _mode_buttons:Array[Button]=[]
var _team_buttons:Array[Button]=[]
var _address:LineEdit
var _secret:LineEdit
var _connect:Button
var _back:Button
var _notice:Label

func _box(fill:Color,border:=GRID,width:=1)->StyleBoxFlat:
	var style:=StyleBoxFlat.new()
	style.bg_color=fill
	style.border_color=border
	style.set_border_width_all(width)
	style.content_margin_left=15
	style.content_margin_right=15
	return style

func _button(id:String,title:String,r:Rect2,primary:=false)->Button:
	var b:=Button.new()
	b.name=id
	b.text=title
	b.position=r.position
	b.size=r.size
	b.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font",_ui.bold)
	b.add_theme_font_size_override("font_size",19 if primary else 18)
	b.add_theme_stylebox_override("normal",_box(GOLD if primary else Color("102b3ced"),GOLD if primary else GRID))
	b.add_theme_stylebox_override("hover",_box(Color("ffd585") if primary else Color("224459"),GOLD))
	b.add_theme_stylebox_override("pressed",_box(GOLD,GOLD))
	b.add_theme_stylebox_override("hover_pressed",_box(Color("ffd585"),GOLD))
	b.add_theme_stylebox_override("focus",_box(Color.TRANSPARENT,BLUE,2))
	b.add_theme_stylebox_override("disabled",_box(Color("183242"),GRID))
	for key in ["font_color","font_hover_color","font_focus_color"]:
		b.add_theme_color_override(key,INK if primary else IVORY)
	for key in ["font_pressed_color","font_hover_pressed_color"]:
		b.add_theme_color_override(key,INK)
	b.add_theme_color_override("font_disabled_color",DIM)
	add_child(b)
	return b

func _line(id:String,hint:String,y:float,secret:=false)->LineEdit:
	var edit:=LineEdit.new()
	edit.name=id
	edit.placeholder_text=hint
	edit.secret=secret
	edit.clear_button_enabled=not secret
	edit.position=Vector2(82,y)
	edit.size=Vector2(516,54)
	edit.add_theme_font_override("font",_ui.regular)
	edit.add_theme_font_size_override("font_size",19)
	edit.add_theme_color_override("font_color",IVORY)
	edit.add_theme_color_override("font_placeholder_color",Color("829cab"))
	edit.add_theme_color_override("caret_color",GOLD)
	edit.add_theme_color_override("selection_color",Color("326683"))
	edit.add_theme_stylebox_override("normal",_box(FIELD))
	edit.add_theme_stylebox_override("read_only",_box(FIELD))
	edit.add_theme_stylebox_override("focus",_box(Color.TRANSPARENT,GOLD,2))
	add_child(edit)
	return edit

func setup(game):
	_game=game
	_ui=game.ui
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter=Control.MOUSE_FILTER_STOP
	_address=_line("Address","IP 地址或域名，可附带端口",203)
	_secret=_line("Password","输入服务器密码",304,true)
	for i in 2:
		var b:=_button("Mode"+str(i),["航母决战","机场空战"][i],Rect2(82+i*264,410,252,56))
		b.toggle_mode=true
		b.pressed.connect(_select.bind(i,true))
		_mode_buttons.append(b)
	for i in 2:
		var b:=_button("Team"+str(i),["美军航空队","日军航空队"][i],Rect2(82+i*264,516,252,56))
		b.toggle_mode=true
		b.pressed.connect(_select.bind(i,false))
		_team_buttons.append(b)
	_notice=Label.new()
	_notice.name="Status"
	_notice.position=Vector2(82,584)
	_notice.size=Vector2(516,66)
	_notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	_notice.clip_text=true
	_notice.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	_notice.add_theme_font_override("font",_ui.regular)
	_notice.add_theme_font_size_override("font_size",17)
	add_child(_notice)
	_connect=_button("Connect","加入战斗",Rect2(82,658,516,64),true)
	_connect.pressed.connect(_request)
	_back=_button("Back","返回",Rect2(1164,49,204,52))
	_back.pressed.connect(func(): back_requested.emit())
	hide_panel()

func _select(i:int,mode:bool):
	if _waiting: return
	if mode: _kind=i
	else: _team=i
	for j in 2:
		_mode_buttons[j].set_pressed_no_signal(_kind==j)
		_team_buttons[j].set_pressed_no_signal(_team==j)
	queue_redraw()

func open(sandbox:=false,hosting:=false,side:=0,details:=""):
	custom=sandbox
	host=hosting
	summary=details
	for i in 2:
		_mode_buttons[i].visible=not custom
	show()
	status("",false)
	_select(side if custom else int(_game.japanese),false)
	_clear_password()
	_address.grab_focus()
	_address.select_all()

func _clear_password():
	# Reset the edit buffer as well as the masked text.
	_secret.text=""

func hide_panel():
	hide()
	_clear_password()
	_notice.text=""

func status(message:String,waiting:bool):
	_waiting=waiting
	_notice.text=message
	_notice.add_theme_color_override("font_color",BLUE if waiting else ALERT)
	_address.editable=not waiting
	_secret.editable=not waiting
	for b in _mode_buttons+_team_buttons:
		b.disabled=waiting
	_connect.disabled=waiting
	_connect.text="正在连接…" if waiting else ("开设沙盒" if custom and host else "加入战斗")
	_back.text=("取消连接" if waiting else "返回")+"    "+_game.keys.hint("back")
	if waiting: _clear_password()
	elif not message.is_empty() and is_visible_in_tree(): _secret.grab_focus()

func _request():
	if not is_visible_in_tree() or _waiting: return
	var address:=_address.text.strip_edges()
	if address.is_empty():
		status("请填写服务器 IP 地址或域名。",false)
		_address.grab_focus()
		return
	var password:=_secret.text
	if password.length()<6 or password.length()>80:
		status("请输入 6 至 80 个字符的服务器密码。",false)
		return
	status("正在等待服务器响应…",true)
	connect_requested.emit(address,password,KINDS[_kind],_team)

func route(ev):
	var act:String=_game.keys.action(ev,"connect")
	var editing:bool=_address.has_focus() or _secret.has_focus()
	# While entering a password, printable characters belong to the field.
	if editing and ev is InputEventKey and ev.unicode>=32 and not ev.ctrl_pressed and not ev.alt_pressed:return
	if editing and ev is InputEventMouseButton and (act=="back" or act=="accept"):
		if _secret.get_global_rect().has_point(ev.position) or _address.get_global_rect().has_point(ev.position):return
	match act:
		"back":back_requested.emit()
		"accept":_request()
		"tab":
			if not _waiting:
				if _address.has_focus():_secret.grab_focus()
				else:_address.grab_focus()
		_:
			if not (ev is InputEventKey and ev.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_TAB,KEY_ESCAPE]):return
	get_viewport().set_input_as_handled()

func _label(x:float,y:float,value:String,sz:int,color:Color,font:Font,right:=false):
	if right: x-=font.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x
	draw_string(font,Vector2(x,y),value,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,color)

func _row(y:float,name_:String,note:String):
	_label(82,y,name_,18,IVORY,_ui.bold)
	_label(598,y,note,15,DIM,_ui.regular,true)

func _draw():
	if _ui==null: return
	draw_rect(Rect2(0,0,1440,810),Color("0414214d"))
	draw_texture_rect(_game.hangar.display.shade,Rect2(0,0,1400,810),false)
	draw_rect(Rect2(0,0,677,810),Color("09172084"))
	draw_line(Vector2(677,0),Vector2(677,810),GRID)
	draw_rect(Rect2(82,60,37,3),GOLD)
	_label(134,67,"BLUE WAKE    /    ONLINE",17,GOLD,_ui.digits)
	_label(79,142,"沙盒房间" if custom else "联机对战",49,IVORY,_ui.bold)
	_label(598,136,("每方 4 席    ·    自由选边" if custom else "4 对 4    ·    AI 补位"),19,BLUE,_ui.bold,true)
	_row(190,"服务器地址","默认端口   UDP 27888")
	_row(291,"服务器密码","6–80 个字符    /    不保存密码")
	if custom:
		_row(397,"房间身份","当前服务器共用一个沙盒房间")
		_label(82,445,"房主   /   "+summary if host else "队员   /   使用房主设置的方案",21,GOLD,_ui.bold)
		_row(503,"出击阵营","双方可自由选择，不自动调队")
	else:
		_row(397,"对战模式","与好友选择相同模式")
		_row(503,"阵营偏好","服务器将自动平衡人数")
	_label(82,764,"%s 切换输入框   /   %s 连接   /   %s 返回"%[_game.keys.hint("tab"),_game.keys.hint("accept"),_game.keys.hint("back")],16,DIM,_ui.regular)
	if custom:
		draw_rect(Rect2(754,525,614,202),Color("091720f4"))
		draw_rect(Rect2(754,525,4,202),GOLD)
		_label(790,571,"沙盒出击    /    需要 0.17 服务端",21,GOLD,_ui.bold)
		_label(790,615,"开设后，好友用相同地址和口令选择「加入」。" if host else "请等房主开设沙盒后再加入。",19,IVORY,_ui.bold)
		_label(790,653,"开局后锁定编制。所有人离开后可重新开设。",18,DIM,_ui.regular)
		_label(790,688,"原有航母决战与机场空战房间互不影响。",18,DIM,_ui.regular)
	else:_brief()

func _brief():
	var air:=_kind==1
	draw_rect(Rect2(722,474,646,274),Color("091720f4"))
	draw_rect(Rect2(722,474,4,274),GOLD)
	_label(963,515,"任务简报    /    "+("机场空战" if air else "航母决战"),19,GOLD,_ui.bold)
	_label(963,560,"击落敌机得 1 分，先到 20 分获胜。" if air else "从己方航母起飞，击沉敌方航母。",19,IVORY,_ui.bold)
	var rows:=["10 分钟到时，得分高的一方获胜。","接地后按住 %s 制动，停稳换机。"%_game.keys.hint("brake") if _game.keys.hint("brake")!="未绑定" else "接地后制动，停稳换机。"] if air else ["掩护本舰，拦截来袭的攻击机。","返舰时放下起落架、襟翼和尾钩并挂索。"]
	for i in 2: _label(963,599+i*31,rows[i],17,DIM,_ui.regular)
	draw_line(Vector2(751,666),Vector2(1338,666),GRID)
	_label(753,714,"安全降落停稳",17,DIM,_ui.regular)
	_label(877,714,"1 秒换机",20,BLUE,_ui.bold)
	_label(1081,714,"坠毁后",17,DIM,_ui.regular)
	_label(1154,714,"10 秒重生",20,IVORY,_ui.bold)
	_chart(air)

func _chart(air:bool):
	# Miniature overhead mission diagrams. Allied course in cyan.
	var center:=Vector2(841,569)
	draw_rect(Rect2(753,499,176,145),Color("102e42"))
	for i in range(-3,4):
		var x:=center.x+25*i
		draw_line(Vector2(x,499),Vector2(x,644),Color("749aae30"))
	for j in range(-2,3):
		var y:=center.y+25*j
		draw_line(Vector2(753,y),Vector2(929,y),Color("749aae30"))
	draw_arc(center,56,0,TAU,64,GRID,1,true)
	draw_arc(center,31,0,TAU,48,GRID,1,true)
	for sign_:float in [-1,1]:
		var ink:=BLUE if sign_==1 else ALERT
		var start:=center+Vector2(-56,44)*sign_
		var dest:=center+Vector2(-12,6)*sign_
		draw_dashed_line(start,dest,ink,1.5,5)
		draw_set_transform(start,0.44 if air else 0.62)
		if air:
			draw_rect(Rect2(-5,-19,10,38),ink,false,2)
			draw_dashed_line(Vector2(0,-16),Vector2(0,16),ink,1,5)
		else:
			draw_colored_polygon(PackedVector2Array([Vector2(-6,18),Vector2(-6,-18),Vector2(-4,-24),Vector2(4,-24),Vector2(6,-18),Vector2(6,18)]),ink)
			draw_rect(Rect2(4,-8,6,9),ink)
			draw_line(Vector2(0,-20),Vector2(0,15),INK,1.6)
		draw_set_transform(dest,0.89 if sign_==1 else PI+0.89)
		draw_colored_polygon(PackedVector2Array([Vector2(0,-15),Vector2(2,-5),Vector2(13,0),Vector2(13,3),Vector2(2,1),Vector2(1,9),Vector2(6,11),Vector2(6,13),Vector2(-6,13),Vector2(-6,11),Vector2(-1,9),Vector2(-2,1),Vector2(-13,3),Vector2(-13,0),Vector2(-2,-5)]),ink)
		draw_set_transform(Vector2.ZERO)
