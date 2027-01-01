extends RefCounted
# North-up local map. Clicks pick the same simulation coordinates used for
# cover, ground movement and naval gunfire. No terrain data is copied back.
const BUTTONS:=["步兵机动","坦克机动","呼叫舰炮","派遣护航","召回友机","呼叫空袭"]
const NOTES:=["前线步兵向集结点推进","前线坦克向集结点机动","三发覆盖 · 注意误伤","双机跟随本机","返航 · 暂停轮换 65 秒","双机搜索争夺区内的敌军"]
const East=preload("res://east_layout.gd")
const MapInk=preload("res://east_ink.gd")
const ORDERS:=["cover","capture","flank","fire"]
const COMMANDS:=["步兵掩护","步坦夺点","侧翼迂回","炮兵支援"]
const TASKS:=["就近占据掩体，压制敌军","配合装甲向指定据点推进","绕向侧面，牵制守军","四发覆盖 · 注意误伤"]
const Theater=preload("res://theatre.gd")
const Survey=preload("res://iwo_survey.gd")
const AREA:=Rect2(43,114,836,593)
const CLOSE:=Rect2(1201,35,194,52)
var OVERVIEW:=0.068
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
var _origin:=Vector2(461,410)
var _overview_origin:=Vector2(461,410)
var _cards:Array[Rect2]=[]
var _labels:Dictionary={}
var _known:={}
var _observed:=-INF
var _reported_strength:=[0,0,0,0,0,0,0,0,0]

# Opening the chart pauses the battle. Validate the current line of sight
# once per simulation time, including damage to cover since the AI scan.
func _observe():
	var l=g.land
	if _observed==l.clock:return
	_observed=l.clock
	_known.clear()
	_reported_strength.fill(0)
	var at:Vector3=g.f.p
	var reach:=0.0
	if l.driver!=null and not l.driver.dead:
		at=l.driver.aim_point()
		reach=300.0
	elif g.f.state=="air":reach=1500.0
	for u in l.units:
		if u.dead:continue
		if not u.friendly:
			if at.distance_squared_to(u.pos)<reach*reach:_confirm(at,u)
			continue
		if u==l.driver or u.kind not in ["rifle","tank","at"]:continue
		if u.target!=null and not u.target.dead:_confirm(u.aim_point(),u.target)
		# A soldier may have sighted an armoured threat that he cannot
		# engage. Confirm it again rather than projecting its new location.
		var c=u.encounter
		if c.vehicle and l.clock-c.seen<=1.1:
			for v in l._near(c.point,15):
				if v.friendly or v.dead or v.kind!="tank" or v.pos.distance_squared_to(c.point)>225:continue
				_confirm(u.aim_point(),v)

func _confirm(eye:Vector3,u):
	if _known.has(u.serial) or u.friendly:return
	if not g.land.trace(eye,u.aim_point(),0.0,false).is_empty():return
	_known[u.serial]=u.aim_point()
	if u.kind not in ["tank","rifle"] or u.turret<=0:return
	var i:int=g.land._nearest(u.pos)
	if u.pos.distance_squared_to(g.land.zones[i])<=g.land.radius()*g.land.radius():
		_reported_strength[i]+=3 if u.kind=="tank" and u.tracks>0 else 1

func _cursor_point()->Vector3:
	var l=g.land
	if l.pending or l.phase>=l.zones.size():return l.locked
	_observe()
	# The campaign autopilot may have chosen a distant unit. Keep the
	# default map reticle on the sector until a spotter confirms it.
	for p:Vector3 in _known.values():
		if p.distance_squared_to(l.locked)<1.0:return l.locked
	return l.zones[l.phase]

# Sort the leaders by latitude on both banks. The objectives determine
# the label positions, regardless of the order in the mission file.
func _arrange_labels():
	_labels.clear()
	var banks:=[[],[]]
	for i in g.land.zones.size():
		var p:=map_point(g.land.zones[i])
		if not AREA.has_point(p):continue
		var side:=int(p.x>AREA.get_center().x)
		banks[side].append(Vector2(p.y,i))
	for side in 2:
		while banks[side].size()>6:
			var edge:int=0
			var nearest:=INF
			for j in banks[side].size():
				var p:=map_point(g.land.zones[int(banks[side][j].y)])
				var dx:=absf(p.x-AREA.get_center().x)
				if dx<nearest:
					nearest=dx
					edge=j
			banks[1-side].append(banks[side].pop_at(edge))
	for side in 2:
		var entries:Array=banks[side]
		entries.sort()
		var count:=entries.size()
		var last:=AREA.position.y+14.0
		for n in count:
			var at:Vector2=entries[n]
			var pos:=clampf(at.x-25.5,last,AREA.end.y-68.0-(count-n)*60.0)
			_labels[int(at.y)]=Vector2(708 if side else 57,pos)
			last=pos+60.0

func map_zoom(closer:bool):
	var next:=clampf(scale*(2.0 if closer else 0.5),OVERVIEW,OVERVIEW*8)
	if next==scale:return
	scale=next
	_recenter()

func _recenter():
	_terrain=null
	if scale==OVERVIEW:
		_origin=_overview_origin
	else:
		var rel:Vector3=_cursor_point()-g.land.center
		_origin=AREA.get_center()-Vector2(rel.x,rel.z)*scale
	_cards.clear()

func _label(ui,i:int,p:Vector2):
	var land=g.land
	var home:bool=land.owners[i]!=g.japanese
	var tone:Color=ui.DIM if land.neutral(i) else (ui.BLUE if home else ui.ALERT)
	var active:bool=land.phase==i and not g.ops.done
	var chosen:bool=land.pending and land.locked.distance_to(land.zones[i])<land.radius()
	var sa:int=land.strength_jp[i] if g.japanese else land.strength_us[i]
	var sb:int=_reported_strength[i]
	var frame:Color=ui.GOLD if active or chosen else tone
	var size:=Vector2(157,51)
	var pos:=p+Vector2(31,-37)
	if scale==OVERVIEW:
		pos=_labels.get(i,pos)
	else:
		if pos.x+size.x>AREA.end.x-8:pos.x=p.x-size.x-34
		for box_ in _cards:
			if box_.has_area() and box_.grow(5).intersects(Rect2(pos,size)):
				pos.x=p.x-size.x-34 if pos.x>p.x else p.x+34
	pos=pos.clamp(AREA.position+Vector2(5,5),AREA.end-size-Vector2(5,5))
	var box:=Rect2(pos,size)
	_cards[i]=box
	var joint:=p.clamp(pos,pos+size)
	if joint.distance_to(p)>16:ui.draw_line(p.direction_to(joint)*minf(land.radius()*scale,joint.distance_to(p))+p,joint,Color(frame,0.8),1.2)
	ui.draw_rect(box,Color("081c2aea"))
	ui.draw_rect(box,Color(frame,0.67),false,1.3)
	ui.box(pos.x,pos.y,4,size.y,tone)
	ui.fit(pos.x+10,pos.y+19,140,"%02d   %s"%[i+1,land.sector_names()[i]],15,frame,ui.bold)
	var own:float=land.control[i] if not g.japanese else 1.0-land.control[i]
	ui.box(pos.x+10,pos.y+26,137,3,ui.ALERT)
	ui.box(pos.x+10,pos.y+26,137*clampf(own,0,1),3,ui.BLUE)
	var state:String=land.order_name(i) if land.east else ""
	if state.is_empty():state=land.reports.label(i)
	var status_tint:=frame
	if not state.is_empty():
		status_tint=ui.GOLD if land.reports.level(i)==2 else ui.IVORY
		ui.box(pos.x+8,pos.y+31,38,18,Color(status_tint,0.17))
	elif land.neutral(i):state="争夺"
	elif active:state="目标"
	else:state="我方" if home else "敌方"
	ui.txt(pos.x+13,pos.y+45,state,13,status_tint,ui.bold)
	ui.txt(pos.x+99,pos.y+45,"我 %d"%sa,13,ui.BLUE,ui.bold,2)
	ui.txt(pos.x+147,pos.y+45,"敌 %d"%sb if sb>0 else "敌 —",13,ui.ALERT,ui.bold,2)


func _init(game):
	g=game
	if g.ops.id=="okinawa":
		OVERVIEW=0.060
		scale=OVERVIEW
	_overview_origin=Vector2(461,421 if g.ops.id=="okinawa" else 410)
	if g.ops.id in g.ops.EAST:
		var limits:=East.bounds(g.ops.id)
		OVERVIEW=minf(490.0/limits.size.x,533.0/limits.size.y)
		scale=OVERVIEW
		_overview_origin=AREA.get_center()-limits.get_center()*scale
	_origin=_overview_origin

func button_count()->int:
	return ORDERS.size() if g.land.east else BUTTONS.size()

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
	var aim:Vector3=_cursor_point()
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
	if g.land.east:
		if code-KEY_1<button_count():g.land.command(ORDERS[code-KEY_1],_cursor_point())
		return
	if code<=KEY_3:
		g.land.command(["infantry","armor","fire"][code-KEY_1],_cursor_point())
	else: g.order(["escort","recall","ground"][code-KEY_4])

func click(p:Vector2):
	if Rect2(1155,598,235,42).has_point(p):
		key(KEY_V)
		return
	if CLOSE.has_point(p):
		g.close_chart()
		return
	for i in button_count():
		if button_rect(i).has_point(p):
			key(KEY_1+i)
			return
	if Rect2(924,598,465,42).has_point(p):
		_reset()
		return
	if AREA.has_point(p):
		for i in _cards.size():
			if _cards[i].has_area() and _cards[i].has_point(p):
				cursor=i+1
				_mark(g.land.zones[i])
				if scale>OVERVIEW:_recenter()
				return
		for j in g.land.zones.size():
			if map_point(g.land.zones[j]).distance_to(p)<maxf(6.0,scale*20.0):
				cursor=j+1
				_mark(g.land.zones[j])
				return
		var at:=_ground(p)
		_observe()
		var dist:=clampf(85*scale,5.5,13.0)
		for u in g.land.units:
			if u.dead or u.kind=="rifle" or (not u.friendly and not _known.has(u.serial)): continue
			var sep:=map_point(u.pos).distance_to(p)
			if sep<dist:
				dist=sep
				at=u.aim_point()
		for o in g.land.objectives:
			if o.is_empty() or o.dead: continue
			var sep:=map_point(o.pos).distance_to(p)
			if sep<dist:
				dist=sep
				at=o.pos
		_mark(at)

func _topography():
	# Sample once per sortie. Mark current targets, damage and troops live.
	var img:=Image.create(418,297,false,Image.FORMAT_RGBA8)
	var land_color:=Color("566b58") if g.land.code=="okinawa" else Color("726852")
	var north:=PackedFloat32Array()
	north.resize(418)
	for y in 297:
		var west:=0.0
		for x in 418:
			var h:=_ground(AREA.position+Vector2(x*2,y*2)).y
			var up:=north[x]
			north[x]=h
			if h<=0:
				west=0.0
				continue
			# Shaded relief lit from the north-west, with 15 m contours.
			var slope:=clampf((2.0*h-west-up)*scale,-0.54,0.54)
			var color:=land_color.lightened(minf(h/410,0.36))
			if h<4:color=Color("bdab81")
			color=color.lightened(slope*0.34) if slope>0.0 else color.darkened(-slope*0.72)
			if int(h/15)!=int(west/15) or int(h/15)!=int(up/15):color=color.darkened(0.20)
			img.set_pixel(x,y,color)
			west=h
	if g.land.east:
		MapInk.draw(img,g.land,(_origin-AREA.position)*0.5,scale*0.5)
	_terrain=ImageTexture.create_from_image(img)

# Clip navigation aids and roads to the chart, including when the player
# has zoomed in on a runway threshold or a remote beach.
func _segment(ui,a:Vector2,b:Vector2,color:Color,width:float):
	var d:=b-a
	var first:=0.0
	var last:=1.0
	var r:=AREA.grow(-width*0.5)
	for axis in 2:
		if absf(d[axis])<0.0001:
			if a[axis]<r.position[axis] or a[axis]>r.end[axis]:return
			continue
		var p:float=(r.position[axis]-a[axis])/d[axis]
		var q:float=(r.end[axis]-a[axis])/d[axis]
		first=maxf(first,minf(p,q))
		last=minf(last,maxf(p,q))
	if first<last:ui.draw_line(a+d*first,a+d*last,color,width,true)

func _infrastructure(ui):
	var code:String=g.land.code
	for road in (East.roads(code) if g.land.east else Theater.lines(code)):
		for k in range(1,road.size()):
			_segment(ui,_origin+road[k-1]*scale,_origin+road[k]*scale,Color("edcf9eaa"),maxf(1.1,scale*6.5))
	if code=="iwo":
		for key in Survey.AIRSTRIPS:
			if key.ends_with("_main"):continue
			var line:=Survey.path(Survey.AIRSTRIPS[key],1)
			var a:=_origin+line[0]*scale
			var b:=_origin+line[1]*scale
			if key.begins_with("AF3"):
				for j in range(0,12,2):
					_segment(ui,a.lerp(b,j/12.0),a.lerp(b,(j+1)/12.0),Color("e5ccb0"),maxf(2.0,scale*34))
			else:_segment(ui,a,b,Color("323a39"),maxf(2.5,scale*53))
	for field in g.fields:
		var a:=map_point(field.world(Vector3.FORWARD*field.half_length))
		var b:=map_point(field.world(Vector3.BACK*field.half_length))
		_segment(ui,a,b,Color("111c23"),maxf(4,2*field.half_width*scale))
		_segment(ui,a,b,ui.GOLD if not field.operational() else (ui.GOOD if field.usable() else ui.ALERT),1.65)
	if g.land.east:return
	for beach in Theater.beaches(code):
		var end:Vector2=_origin+beach[0]*scale
		var dir:Vector2=beach[1]
		var tone:=Color("f6b17e") if g.japanese else Color("85dfec")
		if not AREA.grow(-7).has_point(end):continue
		_segment(ui,end-dir*maxf(23,scale*345),end,tone,1.65)
		for s in [-0.57,0.57]:ui.draw_line(end-dir.rotated(s)*7,end,tone,1.7,true)

func draw(ui):
	var land=g.land
	if inspect_site:
		ui.plaque(39,34,371,68)
		ui.txt(60,62,"战场观察  /  "+g.ops.title+"    ·    暂停",18,ui.GOLD,ui.bold)
		ui.txt(60,89,"已破坏 %d 处构件     弹坑 %d 处"%[land.broken,land.scars],15,ui.IVORY)
		if g.hints.visible:
			ui.plaque(231,727,978,51)
			ui.fit(720,760,938,"%s 拖动环视      %s 远近      %s 返回地图      %s 继续作战"%[ui.key("chart_select"),ui.pair("scroll_up","scroll_down"),ui.pair("inspect","exit_inspect"),ui.key("chart")],17,ui.IVORY,ui.bold,1)
		return
	if _terrain==null: _topography()
	_observe()
	var mouse:Vector2=ui.get_local_mouse_position()
	ui.box(0,0,1440,810,Color("071724f9"))
	ui.txt(44,55,("东线陆战   /   " if land.east else "岛屿作战   /   ")+g.ops.title,30,ui.IVORY,ui.bold)
	ui.fit(45,88,656,(("德军防御" if g.japanese else "苏军进攻") if land.east else ("阵地防御" if g.japanese else "登陆支援"))+"     ·     "+g.ops.objective(),17,ui.GOLD,ui.bold)
	ui.txt(879,85,("滚轮缩放    /    " if g.hints.visible else "")+"北 ↑   指挥暂停",15,ui.DIM,ui.regular,2)
	ui.draw_rect(CLOSE,ui.GOLD if CLOSE.has_point(mouse) else ui.GRID)
	ui.fit(1298,69,167,g.hints.prefix("chart")+("返回战车" if g.armor!=null else "返回飞行"),18,ui.INK if CLOSE.has_point(mouse) else ui.IVORY,ui.bold,1)
	ui.draw_rect(AREA,Color("13364a"))
	ui.draw_texture_rect(_terrain,AREA,false)
	_infrastructure(ui)
	for strike in land.marks:
		if AREA.grow(-8).has_point(map_point(strike[0])):ui.draw_circle(map_point(strike[0]),maxf(1.0,strike[1]*scale),Color("2d251fbf"))
	for o in land.forts.sites:
		if o.kind in ["tree","obstacle","sandbags","stores","tenement","ruin","landmark","poplar","farm"]: continue
		var p:=map_point(o.pos)
		if not AREA.grow(-4).has_point(p):continue
		var w:=3.2 if o.kind=="hangar" else 2.0
		ui.box(p.x-w,p.y-w,2*w,2*w,Color("312c28") if o.dead else Color("e1d3b3"))
	_cards.clear()
	_cards.resize(land.zones.size())
	if scale==OVERVIEW:_arrange_labels()
	for j in land.zones.size():
		var p:=map_point(land.zones[j])
		if not AREA.grow(-land.radius()*scale).has_point(p):continue
		var tone:Color=ui.DIM if land.neutral(j) else (ui.BLUE if land.owners[j]!=g.japanese else ui.ALERT)
		ui.draw_circle(p,land.radius()*scale,Color(tone,0.18))
		ui.ring(p,land.radius()*scale,tone,1.6)
		var urgency:int=land.reports.level(j)
		if urgency>0:
			var radius:float=land.radius()*scale+6
			var accent:Color=ui.GOLD if urgency==2 else ui.IVORY
			if AREA.grow(-radius-2).has_point(p):
				for k in 4:
					var angle:=k*PI*0.5+0.23
					ui.draw_arc(p,radius,angle,angle+1.1,12,accent,3.0 if urgency==2 else 1.5,true)
	for unit in land.units:
		if unit.dead or (not unit.friendly and not _known.has(unit.serial)): continue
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
		elif unit.kind=="at":
			var axis:=Vector2.UP.rotated(unit.heading)
			var side:=axis.orthogonal()
			ui.draw_line(p+side*5,p-side*5,col,2.1)
			ui.draw_line(p,p+axis*10,col,2.2)
			for flank:float in [-1.0,1.0]:
				ui.draw_line(p,p-axis*5+side*flank*4,col,1.6)
			if scale>OVERVIEW:
				var phi:=axis.angle()
				ui.draw_arc(p,13,phi-unit.spec.arc,phi+unit.spec.arc,9,col,1.5,true)
		else:
			ui.gem(p,5.8,col,2.4)
			var end:=p+Vector2(sin(unit.heading),-cos(unit.heading))*10
			ui.draw_line(p,end,col,1.7)
	for key_ in land.destinations:
		if land.east:break
		var dest:=map_point(land.destinations[key_])
		if not AREA.grow(-29).has_point(dest):continue
		ui.ring(dest,12,ui.BLUE,1.7)
		ui.txt(dest.x,dest.y+29,"步兵" if key_=="rifle" else "坦克",14,ui.BLUE,ui.bold,1,true)
	for j in land.zones.size():
		var pos:=map_point(land.zones[j])
		if AREA.has_point(pos):_label(ui,j,pos)
	if g.armor!=null and is_instance_valid(g.armor.depots):
		var stations=g.armor.depots
		ui.fit(921,57,264,"整备   /   "+stations.description(g.armor),16,stations.ACTIVE,ui.bold)
		ui.fit(921,84,264,"绿  可用     橙  敌情     灰  断供",15,ui.DIM)
		for site in stations.points:
			if not site.base and (land.neutral(site.id) or land.owners[site.id]!=land.driver.us):continue
			var pos:=map_point(site.center)
			var goal:bool=site.id==stations.nearest
			if not goal and not AREA.has_point(pos):continue
			pos=pos.clamp(AREA.position+Vector2.ONE*26,AREA.end-Vector2.ONE*26)
			if goal:
				var src:=map_point(land.driver.pos).clamp(AREA.position+Vector2.ONE*15,AREA.end-Vector2.ONE*15)
				if src.distance_to(pos)>25:ui.draw_dashed_line(src,pos,stations.ACTIVE,1.8,6.)
				if AREA.grow(-site.radius*scale).has_point(pos):ui.ring(pos,site.radius*scale,Color(stations.ACTIVE,.7),1.6)
			var pin:=pos+Vector2(-15,-15) if site.base else pos+Vector2(15,15)
			stations.symbol(ui,pin,site.id,10. if goal else 8.)
			if site.base:ui.txt(pin.x-12,pin.y+5,"基地",14,ui.IVORY,ui.bold,2,true)
	var plane:=map_point(g.f.p).clamp(AREA.position+Vector2(17,17),AREA.end-Vector2(17,17))
	var dir:=Vector2.UP.rotated(g.f.heading)
	ui.draw_colored_polygon(PackedVector2Array([plane+dir*11,plane-dir.rotated(-0.74)*9,plane-dir.rotated(0.74)*9]),ui.IVORY)
	if not g.ops.done:
		var p:=map_point(_cursor_point()).clamp(AREA.position+Vector2.ONE*20,AREA.end-Vector2.ONE*20)
		ui.ring(p,14,ui.IVORY,2.0)
		for a in 4:
			var v:=Vector2.RIGHT.rotated(a*PI/2)
			ui.draw_line(p+v*9,p+v*19,ui.IVORY,2.0)
	var meters:=100 if scale>1.0 else (200 if scale>0.4 else (500 if scale>0.1 else 1000))
	ui.line(68,675,68+meters*scale,675,ui.IVORY,3)
	ui.txt(68,664,"%d m"%meters,14,ui.IVORY)
	if land.east and g.armor==null and g.home!=null:
		var rel:Vector3=g.home.center-g.f.p
		var bearing:=posmod(roundi(rad_to_deg(atan2(rel.x,-rel.z))),360)
		ui.box(520,646,343,54,Color("081c2aeb"))
		ui.fit(533,667,316,g.home.label+"    /    战区外 · 压缩航程",15,ui.IVORY,ui.bold)
		ui.fit(533,688,316,"方位 %03d°   ·   %.1f km   ·   跑道 %03d°"%[bearing,Vector2(rel.x,rel.z).length()/1000.0,posmod(roundi(rad_to_deg(g.home.heading)),360)],14,ui.GOLD,ui.bold)
	for i in (0 if land.east else g.fields.size()):
		var field=g.fields[i]
		var x:int=393+i*238
		var name:String="%s  %03d°"%[field.label,posmod(roundi(rad_to_deg(field.heading)),360)]
		ui.box(x,646,232,54,Color("081c2aeb"))
		ui.fit(x+12,667,210,name,15,ui.IVORY,ui.bold)
		ui.fit(x+12,688,210,field.status(),14,ui.GOOD if field.usable() else (ui.ALERT if field.operational() else ui.GOLD),ui.bold)
	ui.txt(923,138,"火力与机动",22,ui.IVORY,ui.bold)
	ui.fit(1388,137,280,land.reports.summary(),16,ui.GOLD if land.reports.mask else ui.DIM,ui.bold,2)
	var at:Vector3=_cursor_point()-land.center
	ui.txt(924,177,"%s  /  东 %+d    北 %+d    海拔 %d m"%["标定点" if land.pending else "当前目标",roundi(at.x),roundi(-at.z),roundi(at.y)],16,ui.GOLD)
	for i in button_count():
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
		ui.txt(left,rect.position.y+37,COMMANDS[i] if land.east else BUTTONS[i],18,ui.IVORY,ui.bold)
		var text:String=TASKS[i] if land.east else NOTES[i]
		if i==(3 if land.east else 2) and land.fire_cd>0: text="装填中  %d s"%ceili(land.fire_cd)
		ui.fit(1368,rect.position.y+37,1368-left-138,text,15,ui.DIM,ui.regular,2)
	if land.east:
		ui.line(924,485,1388,485,ui.GRID)
		ui.txt(927,514,"关键据点    /    "+("国会大厦必须在苏军手中" if land.code=="berlin" else "控制至少三处"),16,ui.GOLD,ui.bold)
		for k in land.key_posts():
			var color:Color=ui.DIM if land.neutral(k) else (ui.BLUE if land.owners[k]!=g.japanese else ui.ALERT)
			var x:int=928+77*(k-2)
			ui.box(x,531,66,41,Color(color,0.15))
			ui.box(x,568,66,4,color)
			ui.txt(x+33,558,"%02d"%(k+1),19,color,ui.bold,1)
	if g.hints.visible:ui.fit(924,623,221,g.hints.prefix("reset_target")+"重选当前目标",16,ui.GOLD,ui.bold)
	ui.draw_rect(Rect2(1155,598,235,42),Color("263f4c"))
	ui.fit(1272,625,203,g.hints.prefix("inspect")+"近看标定点",16,ui.GOLD,ui.bold,1)
	var index:int=mini(land.phase,land.zones.size()-1)
	var own:float=land.control[index] if not g.japanese else 1.0-land.control[index]
	var status_sector:String="我方控制 %d%%    /    %s"%[roundi(100.0*own),land.sector_names()[index]]
	ui.fit(924,665,464,status_sector if not g.ops.done else land.objective(),16,ui.IVORY,ui.bold)
	ui.fit(924,692,464,land.action_text(),15,ui.GOLD)
	ui.fit(924,719,464,land.rule_text(),15,ui.DIM)
	ui.fit(924,746,464,"圈内兵力    步兵 1  ·  坦克 3  ·  断履带 1  ·  主炮损毁 0",15,ui.DIM)
	var status:="在空 %d 架 · 回收 %d 架次"%[g.airborne_allies(),g.wing.recoveries]
	if land.east:status="我方控制 %d / %d 个要点"%[land.controlled(not g.japanese),land.key_posts().size()]
	if g.hints.visible:status+="    /    %s 选令，%s 确认"%[ui.pair("up","down"),ui.key("accept")]
	ui.fit(924,784,464,status,15,ui.DIM)
	var gun_key:="    /    炮形  反坦克炮" if land.code=="berlin" else ""
	ui.fit(44,741,826,"蓝  我方    /    红  目视敌军    /    灰  争夺中    /    菱形  车辆    /    圆点  步兵"+gun_key+"    /    琥珀色虚环  求援",15,ui.DIM)
	if not g.ops.messages.is_empty(): ui.fit(44,784,826,g.ops.messages[-1],17,ui.IVORY,ui.bold)
