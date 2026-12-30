extends RefCounted
# North-up local map. Clicks pick the same simulation coordinates used for
# cover, ground movement and naval gunfire. No terrain data is copied back.
const BUTTONS:=["步兵机动","坦克机动","呼叫舰炮","派遣护航","召回友机","呼叫空袭"]
const NOTES:=["前线步兵向集结点推进","前线坦克向集结点机动","三发覆盖 · 注意误伤","双机跟随本机","返航 · 暂停轮换 65 秒","双机搜索争夺区内的敌军"]
const AREA:=Rect2(43,114,836,593)
const CLOSE:=Rect2(1201,35,194,52)
const OVERVIEW:=0.068
var scale:=OVERVIEW
const OUTCOMES:={"held":"守住","lost":"失守","taken":"已占领"}
var g
var scroll:=0
var cursor:=0
var inspect_site:=false
var yaw:=0.59
var tilt:=0.42
var orbit:=59.0
var _terrain:ImageTexture
var _origin:=Vector2(461,457)
var _cards:Array[Rect2]=[]

func map_zoom(closer:bool):
	var next:=clampf(scale*(2.0 if closer else 0.5),OVERVIEW,OVERVIEW*8)
	if next==scale:return
	scale=next
	_recenter()

func _recenter():
	_terrain=null
	if scale==OVERVIEW:
		_origin=Vector2(461,457)
	else:
		var rel:Vector3=g.land.locked-g.land.center
		_origin=AREA.get_center()-Vector2(rel.x,rel.z)*scale
	_cards.clear()

func _label(ui,i:int,p:Vector2):
	var land=g.land
	var home:bool=land.owners[i]!=g.japanese
	var tone:Color=ui.BLUE if home else ui.ALERT
	var active:bool=land.phase==i and not g.ops.done
	var chosen:bool=land.pending and land.locked.distance_to(land.zones[i])<land.RADIUS
	var sa:int=land.strength_jp[i] if g.japanese else land.strength_us[i]
	var sb:int=land.strength_us[i] if g.japanese else land.strength_jp[i]
	var frame:Color=ui.GOLD if active or chosen else tone
	var size:=Vector2(157,51)
	var pos:=p+Vector2(31,-37)
	if scale==OVERVIEW:
		var row:=int(i/3)
		match i%3:
			0:pos=Vector2(57,[551,398,242][row])
			1:pos=Vector2(p.x-78,[639,358,177][row])
			2:pos=Vector2(707,[546,379,244][row])
	elif pos.x+size.x>AREA.end.x-8:pos.x=p.x-size.x-34
	pos=pos.clamp(AREA.position+Vector2(5,5),AREA.end-size-Vector2(5,5))
	var box:=Rect2(pos,size)
	_cards[i]=box
	var joint:=p.clamp(pos,pos+size)
	if joint.distance_to(p)>16:ui.draw_line(p.direction_to(joint)*minf(land.RADIUS*scale,joint.distance_to(p))+p,joint,Color(frame,0.8),1.2)
	ui.draw_rect(box,Color("081c2aea"))
	ui.draw_rect(box,Color(frame,0.67),false,1.3)
	ui.box(pos.x,pos.y,4,size.y,tone)
	ui.fit(pos.x+10,pos.y+19,140,"%02d   %s"%[i+1,land.SECTORS[land.code][i]],15,frame,ui.bold)
	var own:float=land.control[i] if not g.japanese else 1.0-land.control[i]
	ui.box(pos.x+10,pos.y+26,137,3,ui.ALERT)
	ui.box(pos.x+10,pos.y+26,137*clampf(own,0,1),3,ui.BLUE)
	var state:="交火" if sa>0 and sb>0 else ("我方" if home else "敌方")
	if active:state="求援"
	ui.txt(pos.x+10,pos.y+45,state,13,frame,ui.bold)
	ui.txt(pos.x+99,pos.y+45,"我 %d"%sa,13,ui.BLUE,ui.bold,2)
	ui.txt(pos.x+147,pos.y+45,"敌 %d"%sb,13,ui.ALERT,ui.bold,2)


func _init(game):
	g=game

func map_point(p:Vector3)->Vector2:
	return _origin+Vector2(p.x-g.land.center.x,p.z-g.land.center.z)*scale

func _ground(p:Vector2)->Vector3:
	var d:=(p-_origin)/scale
	return g.land.point(d.x,d.y)

func button_rect(i:int)->Rect2:
	return Rect2(924,202+65*i,465,60)

func _mark(p:Vector3):
	g.land.pending=true
	g.land.locked=p
	if not g.ops.done:
		g.selected=g.land
		g.navigate=false

func cycle(dir:int):
	cursor=posmod(cursor+dir,g.land.zones.size()+1)
	if cursor==0: _reset()
	else: _mark(g.land.zones[cursor-1])
	if scale>OVERVIEW:_recenter()

func _reset():
	if g.ops.done: return
	g.land.pending=false
	g.land.locked=g.land.goal()
	g.selected=g.land
	g.navigate=false
	cursor=0

func _camera():
	var aim:Vector3=g.land.locked
	aim.y=maxf(0.0,g.land.terrain.height_at(aim))+1.9
	g.cockpit.hide()
	g.cam.fov=44.0
	g.cam.near=0.15
	var p:=aim+Vector3(sin(yaw)*cos(tilt),sin(tilt),cos(yaw)*cos(tilt))*orbit
	p.y=maxf(p.y,g.land.terrain.height_at(p)+2.5)
	g.cam.position=p
	g.cam.look_at(g.to_global(aim),Vector3.UP)
	g.sky.tick(g.t,g.cam.position)

func reset_view():
	if not inspect_site: return
	inspect_site=false
	g.look(0)
	g.sky.tick(g.t,g.cam.position)

func orbit_event(ev)->bool:
	if not inspect_site: return false
	if ev is InputEventMouseMotion and ev.button_mask&MOUSE_BUTTON_MASK_LEFT:
		yaw-=ev.relative.x*0.008
		tilt=clampf(tilt+ev.relative.y*0.006,0.07,1.42)
		_camera()
	if ev is InputEventMouseButton and ev.pressed:
		if ev.button_index==MOUSE_BUTTON_RIGHT:
			reset_view()
		elif ev.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			orbit=clampf(orbit*(0.8 if ev.button_index==MOUSE_BUTTON_WHEEL_UP else 1.25),9,420)
			_camera()
	return ev is InputEventMouseButton or ev is InputEventMouseMotion

func key(code:int):
	if code==KEY_V:
		if inspect_site: reset_view()
		else:
			inspect_site=true
			_camera()
		return
	if inspect_site:
		if code==KEY_ESCAPE: reset_view()
		return
	if code==KEY_R:
		_reset()
		return
	if code>=KEY_KP_1 and code<=KEY_KP_6: code=KEY_1+code-KEY_KP_1
	if code<KEY_1 or code>KEY_6: return
	if code<=KEY_3:
		g.land.command(["infantry","armor","fire"][code-KEY_1],g.land.locked)
	else: g.order(["escort","recall","ground"][code-KEY_4])

func click(p:Vector2):
	if Rect2(1155,598,235,42).has_point(p):
		key(KEY_V)
		return
	if CLOSE.has_point(p):
		g.close_chart()
		return
	for i in BUTTONS.size():
		if button_rect(i).has_point(p):
			key(KEY_1+i)
			return
	if Rect2(924,598,465,42).has_point(p):
		_reset()
		return
	if AREA.has_point(p):
		for i in _cards.size():
			if _cards[i].has_point(p):
				cursor=i+1
				_mark(g.land.zones[i])
				if scale>OVERVIEW:_recenter()
				return
		var at:=_ground(p)
		var dist:=clampf(85*scale,5.5,13.0)
		for u in g.land.units:
			if u.dead or u.kind=="rifle": continue
			var sep:=map_point(u.pos).distance_to(p)
			if sep<dist:
				dist=sep
				at=u.aim_point()
		for o in g.land.objectives:
			if o.dead: continue
			var sep:=map_point(o.pos).distance_to(p)
			if sep<dist:
				dist=sep
				at=o.pos
		_mark(at)

func _topography():
	# Sample once per sortie. Mark current targets, damage and troops live.
	var img:=Image.create(418,297,false,Image.FORMAT_RGBA8)
	var land_color:=Color("566b58") if g.land.code=="okinawa" else Color("726852")
	for y in 297:
		var prev:=0.0
		for x in 418:
			var h:=_ground(AREA.position+Vector2(x*2,y*2)).y
			if h<=0: continue
			var color:=land_color.lightened(minf(h/330,0.38))
			if h<5: color=Color("ad976a")
			if int(h/12)!=int(prev/12): color=color.darkened(0.23)
			img.set_pixel(x,y,color)
			prev=h
	_terrain=ImageTexture.create_from_image(img)

func draw(ui):
	var land=g.land
	if inspect_site:
		ui.plaque(39,34,371,68)
		ui.txt(60,62,"战场观察  /  "+g.ops.title+"    ·    暂停",18,ui.GOLD,ui.bold)
		ui.txt(60,89,"已破坏 %d 处构件     弹坑 %d 处"%[land.broken,land.scars],15,ui.IVORY)
		if g.hints.visible:
			ui.plaque(231,727,978,51)
			ui.fit(720,760,938,"%s 拖动环视      %s 远近      %s 返回地图      %s 继续飞行"%[ui.key("chart_select"),ui.pair("scroll_up","scroll_down"),ui.pair("inspect","exit_inspect"),ui.key("chart")],17,ui.IVORY,ui.bold,1)
		return
	if _terrain==null: _topography()
	var mouse:Vector2=ui.get_local_mouse_position()
	ui.box(0,0,1440,810,Color("071724f9"))
	ui.txt(44,55,"岛屿作战   /   "+g.ops.title,30,ui.IVORY,ui.bold)
	ui.fit(45,88,656,("阵地防御" if g.japanese else "登陆支援")+"     ·     "+g.ops.objective(),17,ui.GOLD,ui.bold)
	ui.txt(879,85,("滚轮缩放    /    " if g.hints.visible else "")+"北 ↑   指挥暂停",15,ui.DIM,ui.regular,2)
	ui.draw_rect(CLOSE,ui.GOLD if CLOSE.has_point(mouse) else ui.GRID)
	ui.fit(1298,69,167,g.hints.prefix("chart")+"返回飞行",18,ui.INK if CLOSE.has_point(mouse) else ui.IVORY,ui.bold,1)
	ui.draw_rect(AREA,Color("13364a"))
	ui.draw_texture_rect(_terrain,AREA,false)
	for i in range(-14,15):
		var x:=_origin.x+i*500*scale
		var y:=_origin.y+i*500*scale
		if x>AREA.position.x and x<AREA.end.x: ui.line(x,AREA.position.y,x,AREA.end.y,Color("a7bcbc2a"))
		if y>AREA.position.y and y<AREA.end.y: ui.line(AREA.position.x,y,AREA.end.x,y,Color("a7bcbc2a"))
	var strip:=map_point(land.center+Vector3(320,0,0))
	var north:=strip-Vector2(0,630*scale)
	var south:=strip+Vector2(0,630*scale)
	if strip.x>AREA.position.x+4 and strip.x<AREA.end.x-4 and north.y<AREA.end.y and south.y>AREA.position.y:
		north.y=maxf(north.y,AREA.position.y)
		south.y=minf(south.y,AREA.end.y)
		ui.draw_line(north,south,Color("171f26"),maxf(3,72*scale))
		ui.draw_line(north,south,ui.GOOD if g.field!=null and g.field.usable() else ui.GOLD,1.2)
	for strike in land.marks:
		if AREA.grow(-8).has_point(map_point(strike[0])):ui.draw_circle(map_point(strike[0]),maxf(1.0,strike[1]*scale),Color("2d251fbf"))
	for o in land.forts.sites:
		if o.kind in ["tree","obstacle","sandbags","stores"]: continue
		var p:=map_point(o.pos)
		if not AREA.grow(-4).has_point(p):continue
		var w:=3.2 if o.kind=="hangar" else 2.0
		ui.box(p.x-w,p.y-w,2*w,2*w,Color("312c28") if o.dead else Color("e1d3b3"))
	_cards.clear()
	_cards.resize(land.zones.size())
	for j in land.zones.size():
		var p:=map_point(land.zones[j])
		if not AREA.grow(-land.RADIUS*scale).has_point(p):continue
		var tone:Color=ui.BLUE if land.owners[j]!=g.japanese else ui.ALERT
		ui.draw_circle(p,land.RADIUS*scale,Color(tone,0.18))
		ui.ring(p,land.RADIUS*scale,tone,1.6)
	for unit in land.units:
		if unit.dead: continue
		var p:=map_point(unit.pos)
		if not AREA.grow(-12).has_point(p): continue
		var col:Color=ui.BLUE if unit.friendly else ui.ALERT
		if scale>OVERVIEW and unit.mg_ready():
			ui.line(p.x-3,p.y-5,p.x,p.y-8,col,1.3)
			ui.line(p.x,p.y-8,p.x+3,p.y-5,col,1.3)
		if unit.kind=="rifle": ui.draw_circle(p,1.55 if scale==OVERVIEW else 2.65,col)
		elif unit.kind=="aa":
			ui.ring(p,5.1,col,2)
			ui.line(p.x-7,p.y,p.x+7,p.y,col)
		else:
			ui.gem(p,5.8,col,2.4)
			var end:=p+Vector2(sin(unit.heading),-cos(unit.heading))*10
			ui.draw_line(p,end,col,1.7)
	for key_ in land.destinations:
		var dest:=map_point(land.destinations[key_])
		if not AREA.grow(-29).has_point(dest):continue
		ui.ring(dest,12,ui.BLUE,1.7)
		ui.txt(dest.x,dest.y+29,"步兵" if key_=="rifle" else "坦克",14,ui.BLUE,ui.bold,1,true)
	for j in land.zones.size():
		var pos:=map_point(land.zones[j])
		if AREA.has_point(pos):_label(ui,j,pos)
	var plane:=map_point(g.f.p).clamp(AREA.position+Vector2(17,17),AREA.end-Vector2(17,17))
	var dir:=Vector2.UP.rotated(g.f.heading)
	ui.draw_colored_polygon(PackedVector2Array([plane+dir*11,plane-dir.rotated(-0.74)*9,plane-dir.rotated(0.74)*9]),ui.IVORY)
	if not g.ops.done:
		var p:=map_point(land.locked).clamp(AREA.position+Vector2.ONE*20,AREA.end-Vector2.ONE*20)
		ui.ring(p,14,ui.IVORY,2.0)
		for a in 4:
			var v:=Vector2.RIGHT.rotated(a*PI/2)
			ui.draw_line(p+v*9,p+v*19,ui.IVORY,2.0)
	var meters:=1000 if scale==OVERVIEW else (500 if scale<0.25 else 200)
	ui.line(68,675,68+meters*scale,675,ui.IVORY,3)
	ui.txt(68,664,"%d m"%meters,14,ui.IVORY)
	if g.field!=null:ui.fit(857,680,246,g.field.label+"   "+g.field.status(),15,ui.GOOD if g.field.usable() else ui.GOLD,ui.bold,2,true)
	ui.txt(923,138,"火力与机动",22,ui.IVORY,ui.bold)
	var at:Vector3=land.locked-land.center
	ui.txt(924,177,"%s  /  东 %+d    北 %+d    海拔 %d m"%["标定点" if land.pending else "当前目标",roundi(at.x),roundi(-at.z),roundi(at.y)],16,ui.GOLD)
	for i in BUTTONS.size():
		var rect:=button_rect(i)
		var hover:bool=g.pilot.cursor==i if g.pilot.menu_active else rect.has_point(mouse)
		ui.draw_rect(rect,Color("345061") if hover else Color("163144"))
		ui.box(rect.position.x,rect.position.y,4,rect.size.y,ui.GOLD if hover else ui.GRID)
		var cap:String=g.hints.key("order"+str(i+1))
		var left:=944
		if not cap.is_empty():
			var extent:=clampi(ceili(ui.digits.get_string_size(cap,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x),24,88)
			ui.fit(left,rect.position.y+37,extent,cap,19,ui.GOLD,ui.digits)
			left+=extent+16
		ui.txt(left,rect.position.y+37,BUTTONS[i],18,ui.IVORY,ui.bold)
		var text:String=NOTES[i]
		if i==2 and land.fire_cd>0: text="装填中  %d s"%ceili(land.fire_cd)
		ui.fit(1368,rect.position.y+37,1368-left-138,text,15,ui.DIM,ui.regular,2)
	if g.hints.visible:ui.fit(924,623,221,g.hints.prefix("reset_target")+"重选当前目标",16,ui.GOLD,ui.bold)
	ui.draw_rect(Rect2(1155,598,235,42),Color("263f4c"))
	ui.fit(1272,625,203,g.hints.prefix("inspect")+"近看标定点",16,ui.GOLD,ui.bold,1)
	ui.fit(924,665,464,land.status_line(),16,ui.IVORY,ui.bold)
	ui.fit(924,692,464,land.action_text(),15,ui.GOLD)
	ui.fit(924,719,464,land.rule_text(),15,ui.DIM)
	ui.fit(924,746,464,"圈内兵力    步兵 1  ·  坦克 3  ·  断履带 1  ·  主炮损毁 0",15,ui.DIM)
	var status:="在空 %d 架 · 回收 %d 架次"%[g.airborne_allies(),g.wing.recoveries]
	if g.hints.visible:status+="    /    %s 选令，%s 确认"%[ui.pair("up","down"),ui.key("accept")]
	ui.fit(924,784,464,status,15,ui.DIM)
	ui.txt(44,741,"蓝  我方    /    红  敌方    /    菱形  车辆与艇    /    圆环  高炮    /    圆点  步兵    /    数字  圈内兵力",15,ui.DIM)
	if not g.ops.messages.is_empty(): ui.fit(44,784,826,g.ops.messages[-1],17,ui.IVORY,ui.bold)
