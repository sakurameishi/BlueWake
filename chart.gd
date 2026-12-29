extends RefCounted
# North-up plot in the HUD's 1440 x 810 coordinate system.
# Both projection and picking see the same set of confirmed contacts.
const MAP := Rect2(40, 158, 938, 431)
const CLOSE := Rect2(1190, 32, 210, 52)
const ORDERS := ["cap","escort","scout","strike","recall"]
const TITLES := ["空中巡逻","护航编队","扇区侦察","舰队打击","召回友军"]
const HINTS := ["在母舰上空拦截来袭敌机","保护我方轰炸机或跟随本机","前往搜索区，确认敌舰位置","派轰炸机攻击指定敌舰","可返航的机组撤离战区"]
const PANE := Color("0d2636")
const SEA := Color("103647")
const MINOR := Color("5999a525")
const MAJOR := Color("69a1b240")
const SEARCH_RADIUS := 1100.0
var g
var scroll:=0
var _allied := []
var _hostiles := []
var _origin := Vector2.ZERO
var _k := 1.0
var _tracks := {}
var _friendly_count := 0
var _enemy_count := 0

func _init(game):
	g = game

func button_rect(i:int) -> Rect2:
	return Rect2(1000,282+73*i,400,66)

func key(code:int) -> void:
	if code>=KEY_1 and code<=KEY_5:
		g.order(ORDERS[code-KEY_1])
	elif code>=KEY_KP_1 and code<=KEY_KP_5:
		g.order(ORDERS[code-KEY_KP_1])

func click(p:Vector2) -> void:
	if CLOSE.has_point(p):
		g.close_chart()
		return
	for i in ORDERS.size():
		if button_rect(i).has_point(p):
			g.order(ORDERS[i])
			return
	var obj = target_at(p)
	if obj!=null:
		g.selected = obj
		g.navigate = false

func _flat(v:Vector3) -> Vector2:
	return Vector2(v.x,v.z)

# Four-second fixes, retained across chart openings for this sortie only.
func sample_tracks():
	for ship in g.ships:
		if ship.gone or ship.sinking: continue
		if not _tracks.has(ship): _tracks[ship]=[]
		var fixes:Array=_tracks[ship]
		fixes.append(ship.pos)
		if fixes.size()>12: fixes.pop_front()

func _fit() -> void:
	_allied.clear()
	_hostiles.clear()
	_friendly_count=0
	_enemy_count=0
	for plane in g.planes:
		if not plane.dead and not plane.gone: _hostiles.append(plane)
	for plane in g.allies:
		if not plane.dead and not plane.gone and not plane.staged: _allied.append(plane)
	for ship in g.ships:
		if not g.ops.visible_target(ship) or ship.gone: continue
		if ship.friendly:
			_friendly_count+=1
			if ship!=g.home: _allied.append(ship)
		else:
			_enemy_count+=1
			_hostiles.append(ship)
	var area := Rect2(_flat(g.home.pos),Vector2.ZERO).expand(_flat(g.f.p))
	for obj in _hostiles+_allied:
		area = area.expand(_flat(obj.pos))
	if not g.ops.contact:
		var q := _flat(g.ops.search_point)
		area = area.expand(q-Vector2.ONE*SEARCH_RADIUS).expand(q+Vector2.ONE*SEARCH_RADIUS)
	# Reserve margins for north arrow, scale bar, labels and velocity vectors.
	_origin = area.get_center()
	_k = minf(0.18,minf((MAP.size.x-188.0)/maxf(1.0,area.size.x),(MAP.size.y-80.0)/maxf(1.0,area.size.y)))

func _xy(v:Vector3) -> Vector2:
	return MAP.get_center()+(_flat(v)-_origin)*_k

func map_point(world:Vector3) -> Vector2:
	_fit()
	return _xy(world)

func _pick(p:Vector2, pool:Array, radius:=16.0):
	if not MAP.has_point(p): return null
	var best
	for o in pool:
		var d:float = p.distance_to(_xy(o.pos))
		if d<radius:
			best=o
			radius=d
	return best

func target_at(p:Vector2):
	_fit()
	var contact=_pick(p,_hostiles+_allied+[g.home])
	return contact if contact in _hostiles else null

func _bearing(vec:Vector3) -> int:
	return posmod(roundi(rad_to_deg(atan2(vec.x,-vec.z))),360)

func _fit_text(ui,x:float,y:float,text:String,width:float,sz:int,color:Color,font:Font):
	var s:=text
	var n:=sz
	while n>14 and font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,n).x>width:
		n-=1
	if font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,n).x>width:
		while s.length() and font.get_string_size(s+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,n).x>width:
			s=s.left(-1)
		s+="…"
	ui.txt(x,y,s,n,color,font)

func _surface_target(ship):
	if ship.surface_id<0 or ship.surface_id>=g.ships.size(): return null
	var target=g.ships[ship.surface_id]
	if target.gone or target.sinking or target.friendly==ship.friendly: return null
	return target

func _heading(ui,mouse:Vector2,focus):
	ui.box(0,0,1440,810,Color("041522f5"))
	ui.box(40,24,5,68,ui.GOLD)
	ui.txt(64,55,"海空作战图",30,ui.IVORY,ui.bold)
	ui.txt(65,82,"第 27 舰载航空队",15,ui.DIM)
	ui.line(254,31,254,85,ui.GRID)
	ui.txt(283,52,g.ops.title,19,ui.GOLD,ui.bold)
	if g.ops.id=="fleet":
		ui.txt(410,52,"我方战舰  %d" % _friendly_count,16,ui.BLUE,ui.bold)
		ui.txt(535,52,"敌方战舰  %d" % _enemy_count,16,ui.ALERT,ui.bold)
		if focus in g.ships:
			var target=_surface_target(focus)
			if target!=null:
				_fit_text(ui,663,52,focus.label+"  →  "+target.label,304,16,ui.IVORY,ui.regular)
	_fit_text(ui,283,82,g.ops.objective(),666,18,ui.GOOD if g.ops.done else ui.IVORY,ui.regular)
	ui.box(997,50,4,16,ui.GOLD)
	ui.box(1005,50,4,16,ui.GOLD)
	ui.txt(1020,64,"已暂停",16,ui.IVORY)
	ui.txt(1162,65,"%02d:%02d" % [int(g.seconds/60),int(g.seconds)%60],20,ui.DIM,ui.digits,2)
	var hover:=CLOSE.has_point(mouse)
	ui.draw_rect(CLOSE,Color("ffdc95") if hover else ui.GOLD)
	ui.txt(1211,65,"返回飞行",19,ui.INK,ui.bold)
	if g.hints.visible:ui.fit(1381,64,88,ui.pair("chart","back"),16,ui.INK,ui.digits,2)

func _arrow(ui,pos:Vector2,angle:float,r:float,c:Color):
	var tip:=Vector2.UP.rotated(angle)*r
	var wing:=tip.orthogonal()*0.69
	var pts:=PackedVector2Array([pos+tip,pos-tip*0.74+wing,pos-tip*0.38,pos-tip*0.74-wing])
	ui.draw_colored_polygon(pts,c)
	pts.append(pts[0])
	ui.draw_polyline(pts,ui.INK,1.4,true)

func _hull(ui,pos:Vector2,angle:float,r:float,c:Color):
	var h:=Vector2.UP.rotated(angle)*r
	var b:=h.orthogonal()*0.48
	var pts:=PackedVector2Array([pos+h,pos+h*0.42+b,pos-h*0.91+b,pos-h*0.91-b,pos+h*0.42-b])
	ui.draw_colored_polygon(pts,c)
	pts.append(pts[0])
	ui.draw_polyline(pts,ui.INK,1.6,true)
	ui.draw_line(pos-h*0.48,pos+h*0.30,ui.INK,1.4,true)

func _legend(ui):
	ui.plaque(40,111,938,47,PANE)
	_arrow(ui,Vector2(68,135),0,11,ui.GOLD)
	ui.txt(86,141,"本机",15,ui.IVORY)
	_hull(ui,Vector2(160,135),0,11,ui.BLUE)
	ui.txt(178,141,"友舰" if g.ops.id=="fleet" else "母舰",15,ui.IVORY)
	_arrow(ui,Vector2(252,135),0,10,ui.BLUE)
	ui.txt(270,141,"友机",15,ui.IVORY)
	if g.ops.id=="fleet":
		_fish(ui,Vector2(347,135),Vector2.RIGHT,ui.IVORY,16)
		ui.txt(362,141,"舰射鱼雷",15,ui.IVORY)
	else:
		ui.gem(Vector2(344,135),7,ui.GOLD,1.6)
		ui.txt(362,141,"护送目标",15,ui.IVORY)
	ui.gem(Vector2(465,135),7,ui.ALERT,2)
	ui.txt(483,141,"敌机",15,ui.IVORY)
	_hull(ui,Vector2(557,135),0,11,ui.ALERT)
	ui.txt(575,141,"敌舰",15,ui.IVORY)
	var hint:="悬停查看交战方向  ·  点击敌方目标锁定" if g.ops.id=="fleet" else "悬停查看情报  ·  点击敌方目标锁定"
	if g.hints.visible:ui.fit(959,141,310,hint,15,ui.DIM,ui.regular,2)

func _paper(ui):
	ui.draw_rect(MAP,SEA)
	var interval:=500
	while interval*_k<48.0:
		interval*=2
	var spacing:=float(interval)*_k
	var grid_base:=_xy(g.home.pos)
	for i in range(-42,43):
		var x:=roundf(grid_base.x+i*spacing*0.5)
		var y:=roundf(grid_base.y+i*spacing*0.5)
		var c:=MAJOR if i%2==0 else MINOR
		if x>=MAP.position.x and x<=MAP.end.x:
			ui.line(x,MAP.position.y,x,MAP.end.y,c)
		if y>=MAP.position.y and y<=MAP.end.y:
			ui.line(MAP.position.x,y,MAP.end.x,y,c)
	var rose:=Vector2(921,231)
	ui.ring(rose,28,Color("9bc5d499"),1)
	ui.line(rose.x-35,rose.y,rose.x+35,rose.y,ui.GRID)
	ui.line(rose.x,rose.y-34,rose.x,rose.y+34,ui.GRID)
	_arrow(ui,rose,0.0,19,ui.IVORY)
	ui.txt(rose.x,191,"北",16,ui.IVORY,ui.bold,1)
	var d:float = interval
	while d*_k<89: d*=2
	var w:=d*_k
	ui.line(63,562,63+w,562,ui.IVORY,1.5)
	for i in 5:
		var x:=63+i*w*0.25
		ui.line(x,562,x,553 if i%2==0 else 558,ui.IVORY,1.5)
	var unit:=("%d 米" % interval) if interval<1000 else ("%d 千米" % (interval/1000))
	ui.txt(63,546,"%.1f 千米" % (d/1000),14,ui.IVORY)
	ui.txt(959,566,"每大格  "+unit,14,ui.DIM,ui.regular,2)
	ui.draw_rect(MAP,ui.GRID,false,1)

func _search(ui):
	var p:=_xy(g.ops.search_point)
	var r:=SEARCH_RADIUS*_k
	ui.draw_circle(p,r,Color("ffbd5512"))
	for i in 32:
		ui.draw_arc(p,r,TAU*i/32,TAU*(i+0.58)/32,5,ui.GOLD,1.7,true)
	ui.gem(p,9,ui.GOLD)
	ui.txt(p.x,p.y-17,"搜索区",17,ui.GOLD,ui.bold,1,true)
	ui.txt(p.x,p.y+32,"尚未定位敌舰",14,ui.IVORY,ui.regular,1,true)


func _fish(ui,p:Vector2,dir:Vector2,c:Color,trail:float):
	for side in [-1,1]:
		ui.draw_line(p,p-dir*trail+dir.orthogonal()*side*3,Color(c,0.64),1.2,true)
	ui.draw_line(p-dir*2,p+dir*5,ui.INK,5,true)
	ui.draw_line(p-dir*2,p+dir*5,c,2.7,true)
	ui.draw_circle(p+dir*5,1.4,ui.IVORY)

func _engagements(ui,focus):
	var bounds:=MAP.grow(-5)
	for ship in g.ships:
		if ship.sinking or ship.gone: continue
		var p:=_xy(ship.pos)
		var c:Color=ui.BLUE if ship.friendly else ui.ALERT
		var fixes:Array=_tracks.get(ship,[])
		for i in fixes.size():
			var start:=_xy(fixes[i])
			var end:=_xy(fixes[i+1]) if i+1<fixes.size() else p
			if not bounds.has_point(start) or not bounds.has_point(end): continue
			ui.draw_line(start,end,Color(c,0.15+0.46*i/fixes.size()),2.0,true)
		# Only highlight fire involving the inspected vessel. Showing every
		# pairing at once obscures nearby aircraft and incoming torpedoes.
		var target=_surface_target(ship)
		if target==null or (ship!=focus and target!=focus): continue
		var dest:=_xy(target.pos)
		if p.distance_to(dest)<44: continue
		var dir:=p.direction_to(dest)
		var offset:=dir.orthogonal()*3
		ui.draw_dashed_line(p+offset+dir*14,dest+offset-dir*16,Color(c,0.77),1.5,5.0)
		_arrow(ui,dest+offset-dir*20,dir.angle()+PI/2,6,c)
	for shot in g.war.shots:
		if shot.k!="torpedo" or not shot.wet or not shot.get("marine",false): continue
		var p:=_xy(shot.pos)
		if not MAP.grow(-8).has_point(p): continue
		var dir:=_flat(shot.v).normalized()
		var trail:=clampf(shot.travel*_k,6,24)
		if not bounds.has_point(p-dir*trail): trail=5
		_fish(ui,p,dir,ui.ALERT if shot.team==2 else ui.BLUE,trail)

func _plot(ui,hover,focus):
	var f:=_xy(g.f.p)
	var base:=_xy(g.home.pos)
	if not g.ops.contact: _search(ui)
	if g.ops.id=="fleet": _engagements(ui,focus)
	if g.selected in _hostiles:
		ui.draw_dashed_line(f,_xy(g.selected.pos),Color("ffebaf9a"),1.3,7.0)
	elif g.navigate:
		ui.draw_dashed_line(f,base,ui.BLUE,1.2,7.0)
	var heading:=Vector2.UP.rotated(g.f.heading)
	ui.draw_line(f,f+heading*32,ui.GOLD,1.8,true)
	ui.ring(base,22,Color("80d9ed75"),1.2)
	if g.ops.id=="fleet":
		ui.draw_line(base,base+_flat(g.home.vel).normalized()*25,ui.BLUE,1.6,true)
	_hull(ui,base,_flat(-g.home.course.z).angle()+PI/2,15,ui.BLUE)
	var together:=f.distance_to(base)<35

	for obj in _hostiles+_allied:
		var p:=_xy(obj.pos)
		var is_ally:bool=obj in _allied
		var c:Color=ui.ALERT
		if is_ally: c=ui.BLUE
		var dir:=_flat(obj.vel).normalized()
		if dir.length_squared()>0:
			ui.draw_line(p,p+dir*21,Color(c,0.64),1.6,true)
		if obj in g.ships:
			_hull(ui,p,_flat(-obj.course.z).angle()+PI/2,13 if obj==g.flagship else 10,c)
		elif is_ally:
			_arrow(ui,p,dir.angle()+PI/2,9,c)
			if obj.vip: ui.gem(p,13,ui.GOLD,1.6)
		else:
			ui.gem(p,7,ui.INK,4)
			ui.gem(p,7,c,2.2)
			if obj.bomber: ui.draw_circle(p,2.6,c)
	if together: ui.ring(f,12,ui.INK,2)
	_arrow(ui,f,g.f.heading,14,ui.GOLD)
	if g.selected in _hostiles:
		var p:=_xy(g.selected.pos)
		for j in 4:
			var a:=j*PI/2+0.36
			ui.draw_arc(p,19,a,a+0.85,9,ui.GOLD,2.6,true)

	if hover!=null:
		var p:=_xy(hover.pos)
		ui.ring(p,15,ui.IVORY,1.45)
	_labels(ui,hover)

func _labels(ui,hover):
	# Keep names out of contact clusters by placing leaders in free chart space.
	var used: Array[Rect2]=[Rect2(875,166,90,108),Rect2(48,517,214,58),Rect2(783,537,182,44)]
	for obj in [g.home]+_hostiles+_allied:
		used.append(Rect2(_xy(obj.pos)-Vector2(21,21),Vector2(42,42)))
	used.append(Rect2(_xy(g.f.p)-Vector2(22,22),Vector2(44,44)))
	if not g.ops.contact:
		used.append(Rect2(_xy(g.ops.search_point)-Vector2(56,39),Vector2(112,78)))
	var tags: Array=[]
	if hover!=null: tags.append(hover)
	if g.selected in _hostiles and g.selected!=hover: tags.append(g.selected)
	if g.home!=hover: tags.append(g.home)
	for a in _allied:
		if a not in g.ships and a.vip and a!=hover: tags.append(a)
	for s in _hostiles+_allied:
		if s in g.ships and s not in tags: tags.append(s)
	for obj in tags:
		var p:=_xy(obj.pos)
		var c:Color=ui.BLUE if obj==g.home or obj in _allied else ui.ALERT
		if obj==g.selected and obj!=g.home: c=ui.GOLD
		if obj==hover: c=ui.IVORY
		var name_:String=g.carrier_name() if obj==g.home else obj.label
		var span:float=ui.bold.get_string_size(name_,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x+14
		var sgn:=1 if p.x>=MAP.get_center().x else -1
		var placed:=false
		for diff in [0,-32,32,-64,64,-96,96]:
			for side in [sgn,-sgn]:
				var x:float=p.x+side*(34+absf(diff)*0.5)
				var y:float=p.y+diff
				var r:=Rect2(x if side>0 else x-span,y-12,span,24)
				if not MAP.grow(-4).encloses(r): continue
				var free:=true
				for occupied in used:
					if r.intersects(occupied):
						free=false
						break
				if not free: continue
				used.append(r.grow(3))
				var start:=p+p.direction_to(Vector2(x,y))*19
				ui.line(start.x,start.y,x,y,Color(c,0.64),1.1)
				ui.draw_rect(r,Color("092432e6"))
				ui.line(x,y-7,x,y+7,c,1.5)
				ui.txt(r.position.x+7,y+5,name_,15,c,ui.bold)
				placed=true
				break
			if placed: break

func _readout(ui,obj):
	var ship:bool=obj in g.ships
	var c:Color=ui.ALERT if obj in _hostiles else ui.BLUE
	var delta:Vector3=obj.pos-g.f.p
	var heading:=_bearing(delta)
	var distance:=_flat(delta).length()
	ui.plaque(40,589,938,56,PANE)
	ui.box(40,589,4,56,c)
	_fit_text(ui,59,624,obj.label,197,18,c,ui.bold)
	ui.txt(262,623,"方位  %03d°" % heading,16,ui.IVORY)
	ui.txt(377,623,"距离  "+ui.distance_text(distance),16,ui.IVORY)
	var speed:float=obj.vel.length()
	if ship:
		ui.txt(545,623,"航速  %.0f 节" % (speed*1.944),16,ui.IVORY)
		var status:="航行中"
		if obj.parts.engine<=0: status="动力丧失"
		elif obj.parts.guns<=0: status="主炮失效"
		elif obj.parts.aa<=0: status="防空失效"
		elif obj.flood>0.12: status="舰体进水"
		elif obj.parts.deck<=0.07: status="甲板损毁"
		elif g.ops.id=="fleet": status="航向  %03d°" % _bearing(-obj.course.z)
		ui.txt(683,623,status,16,c)
	else:
		ui.txt(545,623,"高度  %d 米" % roundi(obj.pos.y),16,ui.IVORY)
		if obj in _allied: _fit_text(ui,683,623,obj.status,147,15,c,ui.bold)
		else: ui.txt(683,623,"%.0f km/h" % (speed*3.6),16,c)
	ui.txt(958,623,"本机航向  %03d°" % posmod(roundi(rad_to_deg(g.f.heading)),360),15,ui.GOLD,ui.regular,2)

func _radio(ui):
	ui.plaque(40,659,938,115,PANE)
	ui.txt(59,690,"无线电",18,ui.BLUE,ui.bold)
	if g.hints.visible:ui.fit(59,761,78,ui.pair("scroll_up","scroll_down"),13,ui.DIM)
	for i in 9:
		var y:float=absf(sin(i*2.1))*11+3
		ui.line(64+i*6,727-y,64+i*6,727+y,ui.BLUE,2)
	ui.line(143,674,143,759,ui.GRID)
	var n:int=g.ops.messages.size()
	if n==0:
		ui.txt(165,723,"频道空闲",16,ui.DIM)
		return
	for i in mini(3,n):
		var message:String=g.ops.messages[n-1-i-scroll]
		_fit_text(ui,165,748-i*30,message,791,16,ui.IVORY if i==0 and scroll==0 else ui.DIM,ui.bold if i==0 else ui.regular)

func _orders(ui,mouse:Vector2):
	ui.plaque(1000,111,400,151,PANE)
	ui.txt(1021,146,"甲板调度",20,ui.IVORY,ui.bold)
	var ready:bool=g.wing.deck_cd<=0
	var status:="甲板就绪" if ready else "整备还需 %d 秒" % ceili(g.wing.deck_cd)
	if not g.home.usable() or g.home.parts.bridge<=0:
		status="暂停放飞"
		ready=false
	elif g.wing.final_plane!=null or g.wing.player_in_pattern():
		status="回收作业中"
		ready=false
	ui.txt(1380,145,status,15,ui.GOOD if ready else ui.GOLD,ui.regular,2)
	ui.line(1020,160,1380,160,ui.GRID)
	for i in 3:
		var x:=1075+i*125
		var count:int=[g.wing.fighters,g.wing.bombers,g.wing.bombs][i]
		ui.txt(x,205,"%02d" % count,31,ui.IVORY if count>0 else ui.ALERT,ui.digits,1)
		ui.txt(x,236,["可用战斗机","可用轰炸机","可用航弹"][i],15,ui.DIM,ui.regular,1)
	for i in 5:
		var r:=button_rect(i)
		var y:=r.position.y
		var active:bool=(i==g.pilot.cursor) if g.pilot.menu_active else r.has_point(mouse)
		var c:Color=ui.INK if active else ui.IVORY
		var d:Color=ui.INK if active else ui.DIM
		ui.draw_rect(r,ui.GOLD if active else PANE)
		ui.draw_rect(r,ui.GOLD if active else ui.GRID,false,1)
		var cap:String=g.hints.key("order"+str(i+1))
		var left:=1020
		if not cap.is_empty():
			var extent:=clampi(ceili(ui.digits.get_string_size(cap,HORIZONTAL_ALIGNMENT_LEFT,-1,15).x)+16,34,93)
			ui.box(1019,y+16,extent,34,ui.INK if active else Color("1e4155"))
			ui.fit(1019+extent*0.5,y+40,extent-5,cap,20,ui.GOLD if active else ui.BLUE,ui.digits,1)
			left=1036+extent
		ui.txt(left,y+27,TITLES[i],18,c,ui.bold)
		var hint:String=HINTS[i]
		if i==2 and g.ops.contact: hint="敌舰位置已确认"
		elif i==3 and not g.ops.contact: hint="需先侦察，确认敌舰位置"
		elif i==4: hint="召回空中友机并取消待飞任务"
		ui.fit(left,y+51,1357-left,hint,14,d)
		ui.line(1369,y+27,1375,y+33,d,1.6)
		ui.line(1375,y+33,1369,y+39,d,1.6)
	var goal:="等待侦察"
	if g.ops.contact:
		goal="尚未指定"
		if g.selected in _hostiles and g.selected in g.ships: goal=g.selected.label
		elif g.flagship in _hostiles: goal=g.flagship.label
	ui.plaque(1000,659,400,115,PANE)
	ui.txt(1020,692,"打击目标",15,ui.DIM)
	ui.txt(1380,692,goal,17,ui.GOLD,ui.bold,2)
	ui.line(1020,706,1380,706,ui.GRID)
	if g.hints.visible:
		ui.fit(1020,733,360,"%s 选令   %s 切目标   %s 下达"%[ui.pair("up","down"),ui.pair("prev_target","next_target"),ui.key("accept")],15,ui.IVORY)
	ui.txt(1020,757 if g.hints.visible else 749,"在空 %d 架    /    回收 %d 架次    /    航弹 %d 枚"%[g.airborne_allies(),g.wing.recoveries,g.wing.bombs] if g.combat else "编队待命，等待本机离舰。",15,ui.DIM)

func draw(ui) -> void:
	_fit()
	var mouse:Vector2=ui.get_local_mouse_position()
	var hover=_pick(mouse,_hostiles+_allied+[g.home])
	var focus=hover
	if focus==null: focus=g.selected if g.selected in _hostiles else g.home
	_heading(ui,mouse,focus)
	_legend(ui)
	_paper(ui)
	_plot(ui,hover,focus)
	_readout(ui,focus)
	_radio(ui)
	_orders(ui,mouse)
