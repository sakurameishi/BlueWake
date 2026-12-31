extends RefCounted
# Drawn on the same fixed canvas as the flight panel. The left mouse button
# always has a way out, even after clearing every menu shortcut.
const ROWS:=8
const LABELS:=["键鼠主键","键鼠备用","手柄"]
const PANE:=Color("0d2839")
const CELL:=Color("133448")
const FOCUS:=Color("1a465c")
const DEFAULT:=Rect2(879,77,210,50)
const CLASSIC:=Rect2(1101,77,218,50)
const PREV:=Rect2(378,672,94,48)
const NEXT:=Rect2(563,672,94,48)
const RETURN:=Rect2(1093,671,226,52)
const CANCEL:=Rect2(462,498,241,51)
const OKAY:=Rect2(737,498,241,51)
const ABORT:=Rect2(575,498,290,51)
var g
var active:=false
var group:=0
var row:=0
var column:=0
var page:=0
var area:="grid"
var modal:=""
var prompt:=""
var token:=0
var displaced:=[]
var approving:=false
var classic:=false
var status:=""
var _title_button:=0
var _clear:=false
var _rows:Array=[]
var _held_axes:={}

func _init(game):
	g=game

func open():
	active=true
	_held_axes.clear()
	modal=""
	area="grid"
	column=0
	_group(0)
	_clear=false

func _group(which:int):
	group=posmod(which,g.keys.groups.size())
	_rows=g.keys.rows(group)
	row=0
	page=0
	_clear=false
	status=""

func profile()->String:
	return ("经典指向" if g.keys.classic else "键盘直操")+("  ·  已自定义" if g.keys.custom else "  ·  预设")

func group_rect(i:int)->Rect2:
	return Rect2(119,192+i*49,214,44)

func cell_rect(i:int,col:int)->Rect2:
	return Rect2(622+col*236,201+i*54,182,42)

func clear_rect(i:int,col:int)->Rect2:
	return Rect2(808+col*236,201+i*54,39,42)

func _pages()->int:
	return ceili(float(_rows.size())/ROWS)

func _count()->int:
	return mini(_rows.size()-page*ROWS,ROWS)

func _page(delta:int):
	page=clampi(page+delta,0,_pages()-1)
	row=page*ROWS
	area="grid"
	_clear=false

func _select(i:int):
	row=clampi(i,0,_rows.size()-1)
	page=floori(float(row)/ROWS)

func _id()->String:
	return _rows[row]

func _pick():
	status=""
	prompt=""
	if _clear:
		if g.keys.slot(_id(),column)!=0:_assign(0)
	else:
		modal="capture"

func _assign(value:int):
	var key:String=_id()
	modal=""
	if g.keys.slot(key,column)==value:return
	var ok:bool=g.keys.bind(key,column,value)
	if not ok:
		status="保存失败" if g.keys.error else "不支持该输入"
		return
	status=g.keys.title(key)+(" 已清空" if value==0 else " 已更新")

func _preset(use_classic:bool):
	classic=use_classic
	modal="preset"
	approving=false

func _record(ev):
	if ev is InputEventMouseButton and ev.pressed and ev.button_index==MOUSE_BUTTON_LEFT and ABORT.has_point(ev.position):
		modal=""
		return
	var key:int=g.keys.capture(ev)
	if key==0:return
	if g.keys.is_pad(key)!=(column==2):
		prompt="请选择手柄按键或摇杆方向" if column==2 else "请使用键盘或鼠标"
		return
	if not g.keys.allowed(_id(),key):
		prompt="此动作需要按住，请换一个按键"
		return
	token=key
	displaced=g.keys.conflicts(_id(),column,token)
	if displaced.is_empty():
		_assign(token)
		return
	approving=false
	modal="conflict"

func _resolve(confirm:bool):
	if confirm:
		if modal=="conflict":_assign(token)
		else:
			g.keys.preset(classic)
			status="已切换为经典指向" if classic else "已恢复直操默认键位"
	modal=""

func _dialog_input(ev):
	if ev is InputEventMouseButton and ev.pressed and ev.button_index==MOUSE_BUTTON_LEFT:
		if CANCEL.has_point(ev.position):
			_resolve(false)
			return
		if OKAY.has_point(ev.position):
			_resolve(true)
			return
	match g.keys.action(ev,"settings"):
		"back","settings","resume":_resolve(false)
		"left":approving=false
		"right":approving=true
		"tab":approving=not approving
		"accept":_resolve(approving)

func _click(p:Vector2)->bool:
	if RETURN.has_point(p):
		active=false
		return true
	if DEFAULT.has_point(p) or CLASSIC.has_point(p):
		_preset(CLASSIC.has_point(p))
		return true
	if PREV.has_point(p) or NEXT.has_point(p):
		_page(-1 if PREV.has_point(p) else 1)
		return true
	for i in g.keys.groups.size():
		if group_rect(i).has_point(p):
			_group(i)
			area="grid"
			column=0
			_clear=false
			return true
	for i in _count():
		for j in 3:
			var clear:=clear_rect(i,j).has_point(p)
			if not clear and not cell_rect(i,j).has_point(p):continue
			area="grid"
			_select(page*ROWS+i)
			column=j
			_clear=clear
			_pick()
			_clear=false
			return true
	return false

func _horizontal(direction:int):
	if area=="groups":
		if direction>0:
			area="grid"
			column=0
			_clear=false
		return
	if area=="presets":
		_title_button=posmod(_title_button+direction,2)
		return
	# Include the adjacent clear buttons in keyboard and pad navigation.
	var i:=column*2+int(_clear)+direction
	if i<0:
		area="groups"
		return
	if i<6:
		column=i>>1
		_clear=i%2==1

func _vertical(direction:int):
	if area=="groups":
		_group(group+direction)
	elif area=="presets":
		area="grid"
		_select(0 if direction>0 else _rows.size()-1)
	elif row+direction<0 or row+direction>=_rows.size():
		area="presets"
	else:
		_select(row+direction)

func handle(ev):
	if ev is InputEventMouseMotion or ev is InputEventKey and ev.echo:return
	# Do not record a stick twice as it reaches its end stop or springs back.
	if ev is InputEventJoypadMotion:
		var axis:=Vector2i(ev.device,ev.axis)
		if absf(ev.axis_value)<0.36:_held_axes.erase(axis)
		elif absf(ev.axis_value)>0.68:
			if _held_axes.has(axis):return
			_held_axes[axis]=true
	if modal=="capture":
		_record(ev)
		return
	if not modal.is_empty():
		_dialog_input(ev)
		return
	if ev is InputEventMouseButton and ev.pressed and ev.button_index==MOUSE_BUTTON_LEFT and _click(ev.position):return
	match g.keys.action(ev,"settings"):
		"back","settings","edit_keys","resume":active=false
		"tab":area="grid" if area=="groups" else "groups"
		"reset":_preset(false)
		"first":_select(0)
		"last":_select(_rows.size()-1)
		"left":_horizontal(-1)
		"right":_horizontal(1)
		"up":_vertical(-1)
		"down":_vertical(1)
		"scroll_up":if page>0:_page(-1)
		"scroll_down":if page<_pages()-1:_page(1)
		"accept":
			match area:
				"groups":area="grid"
				"grid":_pick()
				"presets":_preset(_title_button==1)

func fit(ui,r:Rect2,s:String,size:int,color:Color):
	var center:=r.get_center()
	ui.fit(center.x,center.y+size*0.34,r.size.x-12,s,size,color,ui.bold,1)

func _button(ui,r:Rect2,mouse:Vector2,s:String,focus:bool=false,enabled:bool=true):
	var hot:=enabled and r.has_point(mouse)
	ui.draw_rect(r,ui.GOLD if hot else (FOCUS if focus else CELL) if enabled else PANE)
	if enabled:ui.draw_rect(r,ui.GOLD if focus else ui.GRID,false,1.5)
	fit(ui,r,s,17,ui.INK if hot else (ui.IVORY if enabled else ui.DIM))

func _rail(ui,p:Vector2):
	ui.txt(119,175,"操作分类",17,ui.DIM,ui.bold)
	for i in g.keys.groups.size():
		var r:=group_rect(i)
		var selected:bool=group==i
		ui.draw_rect(r,FOCUS if selected else (CELL if r.has_point(p) else PANE))
		if selected:
			ui.box(r.position.x,r.position.y,4,r.size.y,ui.GOLD)
			if area=="groups":ui.draw_rect(r,ui.GOLD,false,1)
		ui.txt(137,r.position.y+31,"%02d"%(i+1),16,ui.GOLD if selected else ui.DIM,ui.digits)
		ui.txt(177,r.position.y+31,g.keys.groups[i],18,ui.IVORY if selected else ui.DIM,ui.bold)
		ui.txt(314,r.position.y+31,str(g.keys.rows(i).size()),16,ui.BLUE if selected else ui.DIM,ui.digits,2)
	ui.line(352,155,352,624,ui.GRID)

func _draw_cell(ui,i:int,j:int,p:Vector2):
	var code:int=g.keys.slot(_rows[i+page*ROWS],j)
	var selected:bool=area=="grid" and row==i+page*ROWS and column==j
	var r:=cell_rect(i,j)
	var key_focus:=selected and not _clear
	var hover:=r.has_point(p)
	ui.draw_rect(r,FOCUS if key_focus or hover else CELL)
	ui.draw_rect(r,ui.GOLD if key_focus else (ui.BLUE if hover else ui.GRID),false,1.5 if key_focus else 1.0)
	var caption:String=g.keys.text(code) if code!=0 else "未绑定"
	fit(ui,r,caption,17 if code!=0 else 15,ui.GOLD if key_focus else (ui.IVORY if code!=0 else ui.DIM))
	var c:=clear_rect(i,j)
	var focused:=selected and _clear
	var hot:=focused or c.has_point(p) and code!=0
	ui.draw_rect(c,Color("523134") if hot else PANE)
	if focused:ui.draw_rect(c,ui.GOLD,false,1)
	var color:Color=ui.ALERT if hot else (ui.DIM if code!=0 else ui.GRID)
	var x:=c.get_center().x
	var y:=c.get_center().y
	ui.line(x-4,y-4,x+4,y+4,color,2)
	ui.line(x-4,y+4,x+4,y-4,color,2)

func _table(ui,p:Vector2):
	ui.txt(379,175,"动作",17,ui.DIM,ui.bold)
	for j in 3:ui.txt(cell_rect(0,j).get_center().x,175,LABELS[j],17,ui.BLUE,ui.bold,1)
	for i in _count():
		var key:String=_rows[page*ROWS+i]
		var y:=201+i*54
		ui.box(370,y-4,957,50,PANE if i%2==0 else Color("0a2131"))
		var focus:=area=="grid" and row==page*ROWS+i
		if focus:ui.box(370,y-4,3,50,ui.GOLD)
		ui.txt(387,y+28,g.keys.title(key),17,ui.IVORY if not focus else ui.GOLD,ui.bold)
		for j in 3:_draw_cell(ui,i,j,p)

func _modal(ui,p:Vector2):
	ui.box(0,0,1440,810,Color("00101bcc"))
	ui.plaque(368,242,704,344,Color("0b2535"))
	ui.box(368,242,704,4,ui.GOLD)
	var name_:String=g.keys.title(_id())
	var category:String=LABELS[column]
	if modal=="capture":
		ui.txt(720,292,"正在设置   /   "+category,16,ui.BLUE,ui.bold,1)
		ui.txt(720,348,name_,29,ui.IVORY,ui.bold,1)
		var instruction:="按下手柄按键或推动摇杆" if column==2 else "请按下键盘或鼠标上的新按键"
		ui.txt(720,403,instruction if prompt.is_empty() else prompt,21,ui.GOLD if prompt.is_empty() else ui.ALERT,ui.bold,1)
		ui.txt(720,449,"可绑定 Esc 或 Delete。要放弃本次设置，请点击下方按钮。" if column!=2 else "请将摇杆推过中点。要放弃本次设置，请点击下方按钮。",16,ui.DIM,ui.regular,1)
		_button(ui,ABORT,p,"取消设置")
		return
	var moving:=modal=="conflict"
	ui.txt(720,298,"按键已被占用" if moving else ("切换到经典布局？" if classic else "恢复默认键位？"),26,ui.IVORY,ui.bold,1)
	if moving:
		var names:=PackedStringArray()
		for key in displaced:
			var action:String=g.keys.title(key)
			if not names.has(action):names.append(action)
		fit(ui,Rect2(398,328,644,48),g.keys.text(token)+"    →    "+name_+"  /  "+category,21,ui.GOLD)
		fit(ui,Rect2(392,390,656,40),"当前绑定于   "+"、".join(names),18,ui.IVORY)
		ui.txt(720,454,"转移后，这个按键将从以上动作中移除。",16,ui.DIM,ui.regular,1)
	else:
		ui.txt(720,362,"鼠标指向飞行   /   经典键位" if classic else "键盘直接操纵   /   默认键位",21,ui.GOLD,ui.bold,1)
		ui.txt(720,408,"全部分组的自定义键位将被替换，灵敏度和死区保持不变。",17,ui.IVORY,ui.regular,1)
		ui.txt(720,454,"之后仍可逐项改键或取消绑定。",16,ui.DIM,ui.regular,1)
	_button(ui,CANCEL,p,"取消",not approving)
	_button(ui,OKAY,p,"转移按键" if moving else "确认切换",approving)

func draw(ui):
	var p:Vector2=ui.get_local_mouse_position()
	ui.box(0,0,1440,810,Color("031525ba"))
	ui.plaque(74,47,1292,717,Color("081d2bfb"))
	ui.box(74,47,1292,4,ui.GOLD)
	ui.txt(119,114,"自定义键位",34,ui.IVORY,ui.bold)
	ui.txt(335,110,"KEY BINDINGS",16,ui.GOLD,ui.digits)
	ui.txt(845,108,profile(),16,ui.BLUE,ui.bold,2)
	var mouse:=p if modal.is_empty() else Vector2(-1,-1)
	_button(ui,DEFAULT,mouse,"恢复默认键位",area=="presets" and _title_button==0)
	_button(ui,CLASSIC,mouse,"使用经典布局",area=="presets" and _title_button==1)
	_rail(ui,mouse)
	_table(ui,mouse)
	ui.line(119,650,1319,650,ui.GRID)
	if g.keys.error:ui.txt(119,621,"写入失败，仅本次有效",16,ui.ALERT)
	elif not status.is_empty():fit(ui,Rect2(109,595,235,40),status,16,ui.GOOD)
	else:ui.txt(119,621,"修改后自动保存",16,ui.DIM)
	ui.txt(119,689,"点按键更改",16,ui.IVORY,ui.bold)
	ui.txt(119,717,"点右侧 × 取消绑定",15,ui.DIM)
	_button(ui,PREV,mouse,"上一页",false,page>0)
	_button(ui,NEXT,mouse,"下一页",false,page<_pages()-1)
	ui.txt(517,702,"%d / %d"%[page+1,_pages()],17,ui.DIM,ui.digits,1)
	fit(ui,Rect2(666,671,417,52),"%s  切换分组与按键      %s  确认"%[g.keys.hint("tab"),g.keys.hint("accept")],15,ui.DIM)
	_button(ui,RETURN,mouse,"返回操纵设置")
	if not modal.is_empty():_modal(ui,p)
