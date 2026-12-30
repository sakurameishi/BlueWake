extends RefCounted
# North-up local map. Clicks pick the same simulation coordinates used for
# cover, ground movement and naval gunfire. No terrain data is copied back.
const BUTTONS:=["步兵机动","坦克机动","呼叫舰炮","派遣护航","召回友机","呼叫空袭"]
const NOTES:=["前线步兵向集结点推进","前线坦克向集结点机动","三发覆盖 · 注意误伤","双机跟随本机","返航 · 暂停轮换 65 秒","双机搜索争夺区内的敌军"]
const AREA:=Rect2(43,114,836,593)
const CLOSE:=Rect2(1201,35,194,52)
const SCALE:=0.207
const OUTCOMES:={"held":"守住","lost":"失守","taken":"已占领"}
var g
var scroll:=0
var cursor:=0
var inspect_site:=false
var yaw:=0.59
var tilt:=0.42
var orbit:=59.0
var _terrain:ImageTexture
var _origin:=Vector2(461,438)

func _init(game):
	g=game

func map_point(p:Vector3)->Vector2:
	return _origin+Vector2(p.x-g.land.center.x,p.z-g.land.center.z)*SCALE

func _ground(p:Vector2)->Vector3:
	var d:=(p-_origin)/SCALE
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
	cursor=posmod(cursor+dir,4)
	if cursor==0: _reset()
	else: _mark(g.land.zones[cursor-1])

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
		var at:=_ground(p)
		var dist:=11.5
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
	ui.txt(879,85,"北 ↑     /     指挥暂停",15,ui.DIM,ui.regular,2)
	ui.draw_rect(CLOSE,ui.GOLD if CLOSE.has_point(mouse) else ui.GRID)
	ui.fit(1298,69,167,g.hints.prefix("chart")+"返回飞行",18,ui.INK if CLOSE.has_point(mouse) else ui.IVORY,ui.bold,1)
	ui.draw_rect(AREA,Color("13364a"))
	ui.draw_texture_rect(_terrain,AREA,false)
	for i in range(-7,8):
		var x:=_origin.x+i*500*SCALE
		var y:=_origin.y+i*500*SCALE
		if x>AREA.position.x and x<AREA.end.x: ui.line(x,AREA.position.y,x,AREA.end.y,Color("a7bcbc2a"))
		if y>AREA.position.y and y<AREA.end.y: ui.line(AREA.position.x,y,AREA.end.x,y,Color("a7bcbc2a"))
	if land.code=="iwo":
		ui.txt(345,569,"折钵山",15,ui.IVORY,ui.bold,1,true)
		ui.line(490,366,490,463,Color("c9c4a0aa"),8)
	else:
		ui.txt(315,338,"首里防线",15,ui.IVORY,ui.bold,1,true)
	for strike in land.marks:
		ui.draw_circle(map_point(strike[0]),maxf(1.0,strike[1]*SCALE),Color("2d251fbf"))
	for o in land.forts.sites:
		if o.kind in ["tree","obstacle","sandbags","stores"]: continue
		var p:=map_point(o.pos)
		var w:=3.2 if o.kind=="hangar" else 2.0
		ui.box(p.x-w,p.y-w,2*w,2*w,Color("312c28") if o.dead else Color("e1d3b3"))
	for j in 3:
		var p:=map_point(land.zones[j])
		# A withdrawal advances the front just like a successful defence.
		# Draw the actual outcome independently of the active sector.
		var result:String=land.results[j] if j<land.results.size() else ""
		var col:Color=ui.GOLD if j==land.phase else ui.DIM
		var state:="交战中" if j==land.phase else "待命"
		if not result.is_empty():
			state=OUTCOMES[result]
			col=ui.ALERT if result=="lost" else (ui.GOOD if result=="held" else ui.BLUE)
		elif j==land.phase and not g.combat:
			state="当前目标"
		ui.ring(p,land.RADIUS*SCALE,col,2)
		ui.line(p.x+land.RADIUS*SCALE,p.y,p.x+97,p.y,col,1)
		ui.box(p.x+97,p.y-16,211,32,ui.PLATE)
		ui.box(p.x+97,p.y-16,3,32,col)
		ui.fit(p.x+109,p.y+6,112,"%02d   %s"%[j+1,land.SECTORS[land.code][j]],16,ui.IVORY,ui.bold)
		ui.fit(p.x+297,p.y+6,68,state,15,col,ui.bold,2)
	for unit in land.units:
		if unit.dead: continue
		var p:=map_point(unit.pos)
		if not AREA.has_point(p): continue
		var col:Color=ui.BLUE if unit.friendly else ui.ALERT
		if unit.mg_ready():
			ui.line(p.x-3,p.y-5,p.x,p.y-8,col,1.3)
			ui.line(p.x,p.y-8,p.x+3,p.y-5,col,1.3)
		if unit.kind=="rifle": ui.draw_circle(p,1.9,col)
		elif unit.kind=="aa":
			ui.ring(p,5.1,col,2)
			ui.line(p.x-7,p.y,p.x+7,p.y,col)
		else:
			ui.gem(p,5.8,col,2.4)
			var end:=p+Vector2(sin(unit.heading),-cos(unit.heading))*10
			ui.draw_line(p,end,col,1.7)
	for key_ in land.destinations:
		var dest:=map_point(land.destinations[key_])
		ui.ring(dest,12,ui.BLUE,1.7)
		ui.txt(dest.x,dest.y+29,"步兵" if key_=="rifle" else "坦克",14,ui.BLUE,ui.bold,1,true)
	var plane:=map_point(g.f.p).clamp(AREA.position+Vector2(17,17),AREA.end-Vector2(17,17))
	var dir:=Vector2.UP.rotated(g.f.heading)
	ui.draw_colored_polygon(PackedVector2Array([plane+dir*11,plane-dir.rotated(-0.74)*9,plane-dir.rotated(0.74)*9]),ui.IVORY)
	if not g.ops.done:
		var p:=map_point(land.locked)
		ui.ring(p,14,ui.IVORY,2.0)
		for a in 4:
			var v:=Vector2.RIGHT.rotated(a*PI/2)
			ui.draw_line(p+v*9,p+v*19,ui.IVORY,2.0)
	ui.line(68,675,68+500*SCALE,675,ui.IVORY,3)
	ui.txt(68,664,"500 m",14,ui.IVORY)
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
	ui.txt(44,741,"蓝色  我军     /     红色  敌军     /     菱形  装甲与登陆艇     /     空心圆  高炮     /     圆点  步兵     /     尖角  近防机枪",15,ui.DIM)
	if not g.ops.messages.is_empty(): ui.fit(44,784,826,g.ops.messages[-1],17,ui.IVORY,ui.bold)
