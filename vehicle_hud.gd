extends RefCounted
const Armor=preload("res://armor.gd")
const INK=Color("071725e0")
const TEXT=Color("fbf4dd")
const SUB=Color("bdcbd1")
const LINE=Color("b4cccf55")
const AMBER=Color("ffc464")
const RED=Color("ff8565")
const BLUE=Color("85daec")
const GREEN=Color("b2e6bc")
const CENTER=Vector2(720,405)
const AMMO={"ap":"穿甲弹","he":"榴弹","mg":"机枪"}
const GUNS={"coax":"同轴","bow":"车体","roof":"车顶","rear":"炮塔后"}
const SECTORS=preload("res://island_ops.gd").SECTORS
const Theatre=preload("res://theatre.gd")
const MAP:=Rect2(1186,561,212,212)
const MAP_SCALE:=0.212
const ROLE:={"driver":"驾驶","gunner":"炮手","commander":"车长","loader":"装填","assistant":"副装","radio":"机枪"}
var _relief:ImageTexture
var _tile_origin:=Vector2.ZERO
var _marks:=[]
var _next_scan:=0
var v:
	get:return g.armor
var g
var ui
var projected:=[]
var replay_id:=-1
var rx:Vector2
var rz:Vector2
var ry:Vector2

func _init(driver):
	g=driver.g

func manual(panel):
	ui=panel
	var keys=g.keys
	ui.box(0,0,1440,810,Color("051320ad"))
	ui.plaque(94,70,1252,670,Color("0a1d29f6"))
	ui.txt(152,146,"战场暂停",36,TEXT,ui.bold)
	ui.txt(152,181,"装甲驾驶    /    "+v.u.label,19,AMBER,ui.bold)
	ui.settings_link()
	var list=[
		["前进 / 倒车","drive_forward","drive_reverse"],["左转 / 右转","drive_left","drive_right"],
		["开火 / 瞄准","trigger","scope"],["切换倍率 / 制动","armor_zoom","brake_track"],
		["抢修 / 作战图","fix","chart"]]
	if v.store.has("ap"):list.append(["穿甲弹 / 榴弹","ap","he"])
	if _has_stations():list.append(["机枪射击 / 切换枪位","coax","mg_station"])
	for i in list.size():
		var row:Array=list[i]
		ui.txt(152,241+i*37,row[0],17,SUB)
		ui.fit(590,241+i*37,239,keys.hint(row[1])+("  /  "+keys.hint(row[2]) if row[2]!="" else ""),17,AMBER,ui.bold,2)
	ui.txt(632,239,"炮手须知",23,TEXT,ui.bold)
	var lines=["鼠标或右摇杆转动炮塔，小圆环跟随实际炮口。","炮镜中央为炮轴。水平短线表示弹道下坠，数字为百米。","转弯、坡地和炮塔损伤都会影响射界。","穿甲弹对付装甲，榴弹压制步兵和工事。","机枪可打低空飞机与暴露目标，掩体会阻挡射线。","停车按住维修键。灭火需 3 秒，抢修需 6 秒。","野外不能补员。弹药架殉爆或乘员不足将失去车辆。","跟随绿扳手，安全停稳停火 7 秒，补弹、维修、补员。"]
	if v.u.vehicle=="m16":
		lines[3]="每枪 200 发，四枪合计 800 发。打空后自动换箱。"
		lines[4]="装填手伤亡会延长换箱时间，带内射速不变。"
	if _has_stations():
		lines[0]="联射时，主武器键开炮，机枪键同时操纵射界内的机枪。"
		lines[1]="切到单个枪位后，两键均发射所选机枪。再循环可返回联射。"
		lines[2]="车体枪跟随车头，炮塔后枪向后射击。" if not v.u.us else "同轴枪跟随主炮，车体枪朝前，车顶重机枪能独立对空。"
		lines.insert(3,"各枪位独立装弹。枪手阵亡后，对应机枪停用。")
	if g.land.east:
		lines[2]="固定战斗室射界有限，先转动车身对准目标。" if v.u.vehicle in ["isu152","stug3"] else "同轴枪跟随火炮，独立枪位仅在自身射界内开火。"
		lines[4]="作战图中选定据点，再下达掩护、夺点、侧击或炮击命令。"
	for i in lines.size():ui.fit(632,286+i*40,635,lines[i],18,SUB)
	ui.fit(632,669,620,g.land.rule_text(),17,AMBER,ui.bold)
	ui.button(0,"继续战斗",keys.hint("back"))
	ui.button(1,"重新开始本关",keys.hint("restart"))
	ui.button(2,"返回机库",keys.hint("hangar"))

func _sandbox()->bool:
	return g.online!=null and g.online.active and g.online.sandbox

func _life_text()->String:
	var cap:int=g.sortie_limit
	var count:int=g.reserves+int(not v.u.dead)
	if _sandbox():
		var n=g.online
		cap=n.plan.teams[n.team].lives
		count=maxi(0,cap-int(n.local.d))
	return "出击不限" if cap==0 else "剩余 %d 次出击"%count

func draw(panel):
	ui=panel
	if v.u.dead:
		if _sandbox():return # Online overlay owns the respawn countdown.
		ui.box(0,696,1440,114,INK)
		ui.txt(720,746,"车辆损失     /     "+v.u.label,25,RED,ui.bold,1)
		ui.txt(720,784,_life_text(),17,TEXT,ui.regular,1)
		return
	if v.scope:_optic()
	else:_reticle()
	_objective()
	_damage()
	_ammo()
	_map()
	_feedback()
	if v.replay_age<3.35 and not v.replay.is_empty():_replay()

func _gun_heading()->float:
	var axis:Vector3=v.sight_axis()
	return atan2(axis.x,-axis.z)

func _view_heading()->float:
	return _gun_heading() if v.scope else v.yaw

func _target_index()->int:
	var l=v.l
	if not _sandbox():return mini(8,l.phase)
	var n=g.online
	var route:int=n.plan.teams[n.team].route
	if n.plan.mode!="fields" or route in [2,4]:return route
	# A route can start inland. In an airfield battle prefer an unclaimed
	# strip, otherwise indicate which friendly strip is closer.
	var nearest:=INF
	for i in [2,4]:
		var distance:float=v.u.pos.distance_to(l.zones[i])
		if l.owners[i]==n.team:distance+=10000.0
		if distance<nearest:
			nearest=distance
			route=i
	return route

func _own(i:int)->bool:
	return v.l.owners[i]==g.online.team if _sandbox() else v.l.owners[i]==v.u.us

func _control(i:int)->float:
	var fraction:float=v.l.control[i]
	if _sandbox():fraction*=0.01
	return fraction if v.u.us else 1.0-fraction

func _objective():
	var l=v.l
	var n=g.online
	var room:=_sandbox()
	var i:=_target_index()
	var marked:bool=not room and l.pending
	var p:Vector3=l.locked if marked else l.zones[i]
	var distance:=roundi(p.distance_to(v.u.pos))
	var angle:=wrapf(atan2(p.x-v.u.pos.x,v.u.pos.z-p.z)-_view_heading(),-PI,PI)
	var name_:String="地图标定点" if marked else ("%02d   "%[i+1]+(SECTORS[l.code][i] if room else l.sector_names()[i]))
	var status:String=n._display._objective() if room else l.status_line()
	var elapsed:int=int(n.state.time/1000.0) if room else int(l.clock)
	var limit:int=n.plan.minutes*60 if room else int(l.LIMIT)
	var seconds:=elapsed if limit==0 else maxi(0,limit-elapsed)
	ui.plaque(448,17,544,67,INK)
	ui.fit(467,45,284,name_,19,TEXT,ui.bold)
	ui.txt(972,44,"%d m   %s"%[distance,"向后" if absf(angle)>PI*0.66 else ""],17,AMBER,ui.digits,2)
	ui.fit(468,70,309,status,15,BLUE,ui.regular)
	ui.fit(973,70,189,"%02d:%02d   /   %s"%[seconds/60,seconds%60,_life_text()],15,TEXT,ui.regular,2)
	ui.box(448,83,544,3,RED)
	ui.box(448,83,544*_control(i),3,BLUE)
	ui.line(720,81,720,90,TEXT,1)
	ui.gem(Vector2(720+clampf(angle*219,-250,250),85),6,AMBER,2)
	if not v.scope:
		var az:=posmod(roundi(rad_to_deg(_view_heading())),360)
		ui.txt(720,113,"%03d°"%az,17,TEXT,ui.digits,1,true)
		if g.hints.visible:
			var k=g.keys
			var guns:=_has_stations()
			ui.plaque(30,22,375,79 if guns else 57,INK)
			ui.fit(44,46,347,"%s / %s 行驶     %s / %s 转向     %s %s"%[k.hint("drive_forward"),k.hint("drive_reverse"),k.hint("drive_left"),k.hint("drive_right"),k.hint("chart"),"战况" if room else "作战图"],15,TEXT)
			ui.fit(44,68,347,"%s 开火    %s 瞄准    %s 维修    %s %s"%[k.hint("trigger"),k.hint("scope"),k.hint("fix"),k.hint("pause"),"菜单" if room else "操作表"],15,SUB)
			if guns:
				ui.fit(44,90,347,"%s 机枪%s     %s 切换枪位"%[k.hint("coax"),"联射" if v.gun_mode==0 else "射击",k.hint("mg_station")],15,AMBER)

func _condition(value:float)->Color:
	return RED if value<=0 else (AMBER if value<0.999 else BLUE)

# The schematic stays bow-up. The crew and modules are projected from the
# live collision layout; in particular the TK and half-track engines sit
# forward, and turret stations move independently of the hull.
func _schematic(center:Vector2):
	var u=v.u
	var size:Vector3=u.spec.size
	var factor:=114.0/size.z
	var width:=size.x*factor
	var a=u.armor
	var yaw:float=u.mount.rotation.y
	var parts:Array=a.layout(yaw)
	var pivot:=center
	var hull:=Rect2(center-Vector2(width*0.5,57),Vector2(width,114))
	ui.draw_rect(hull,Color("203640"))
	ui.draw_rect(hull,LINE,false,1.3)
	ui.ring(center,67,Color("aec7ca34"),1)
	ui.draw_colored_polygon(PackedVector2Array([center+Vector2(-5,-62),center+Vector2(5,-62),center+Vector2(0,-68)]),TEXT)
	for part in parts:
		if not a.parts.has(part.key):continue
		var loc:=center+Vector2(part.center.x,part.center.z)*factor
		var half:=Vector2(part.size.x,part.size.z)*factor*0.5
		var tone:=_condition(a.parts[part.key])
		if part.key=="turret":
			pivot=loc
			ui.draw_circle(loc,half.x,Color(tone,0.16))
			ui.ring(loc,half.x,tone,1.8)
			continue
		ui.draw_set_transform(loc,-part.yaw)
		ui.draw_rect(Rect2(-half,half*2),Color(tone,0.28 if tone==BLUE else 0.81))
		ui.draw_rect(Rect2(-half,half*2),tone,false,1.1)
		if part.key in ["left","right","engine"]:
			for y in range(3,int(half.y*2),6):
				ui.line(-half.x+1,y-half.y,half.x-1,y-half.y,Color(tone,0.75))
		ui.draw_set_transform(Vector2.ZERO)
	var forward:=Vector2.UP.rotated(-yaw)
	var tip:=pivot+forward*clampf(67-pivot.distance_to(center),31,53)
	ui.draw_line(pivot,tip,Color("11232e"),6,true)
	ui.draw_line(pivot,tip,TEXT if a.parts.breech>0 else RED,2.7,true)
	ui.draw_circle(tip,2.3,TEXT)
	if v.gun_mode>0:
		var direction:=Vector2.UP.rotated(_gun_heading()-u.heading)
		ui.draw_line(center+direction*53,center+direction*66,AMBER,2.5,true)
		ui.gem(center+direction*66,4,AMBER,2)
	for part in parts:
		if not a.crew.has(part.key):continue
		var loc:=center+Vector2(part.center.x,part.center.z)*factor
		ui.draw_circle(loc,4.2,Color("11232e"))
		if a.crew[part.key]:ui.draw_circle(loc,2.7,GREEN)
		else:_cross(loc,3,RED)

func _cross(p:Vector2,r:float,color:Color):
	ui.draw_line(p-Vector2(r,r),p+Vector2(r,r),color,1.8,true)
	ui.draw_line(p-Vector2(r,-r),p+Vector2(r,-r),color,1.8,true)

func _hit_direction():
	var strength:=clampf(v._touch*1.9,0,1)
	if strength<=0.0:return
	var color:=Color(RED,strength)
	ui.draw_rect(Rect2(4,4,1432,802),Color(RED,strength*0.28),false,7)
	if not is_finite(v.hit_bearing):return
	var angle:=wrapf(v.hit_bearing-_view_heading(),-PI,PI)-PI*0.5
	ui.draw_arc(CENTER,122,angle-0.32,angle+0.32,18,color,4,true)
	var at:=CENTER+Vector2.RIGHT.rotated(angle)*126
	var wedge:=PackedVector2Array([at+Vector2.RIGHT.rotated(angle)*9,at+Vector2.UP.rotated(angle)*9,at-Vector2.UP.rotated(angle)*9])
	ui.draw_colored_polygon(wedge,color)

func _damage():
	var u=v.u
	var a=u.armor
	ui.plaque(27,555,367,228,INK)
	ui.fit(43,582,213,u.label,19,TEXT,ui.bold)
	var speed:=roundi(v.speed*3.6)
	ui.txt(379,582,("倒车   " if speed<0 else "")+"%d km/h"%absi(speed),17,AMBER,ui.digits,2)
	ui.line(43,595,378,595,LINE)
	_schematic(Vector2(108,670))
	ui.line(188,607,188,728,LINE)
	var relative:=roundi(-rad_to_deg(u.mount.rotation.y))
	ui.txt(201,620,"炮塔  %s%03d°"%[("左" if relative<0 else "右") if relative!=0 else "",absi(relative)],15,TEXT,ui.bold)
	ui.txt(380,620,"俯仰 %+.0f°"%rad_to_deg(u.gun.rotation.x),14,SUB,ui.regular,2)
	for i in 6:
		var key:String=["left","right","engine","ammo","turret","breech"][i]
		var condition:float=a.parts[key]
		var c:=_condition(condition)
		var x:=202+93*(i%2)
		var y:=650+32*(i/2)
		ui.txt(x,y,Armor.NAMES[key],14,c if condition<1.0 else TEXT,ui.regular)
		ui.box(x,y+6,75,3,LINE)
		ui.box(x,y+6,75*condition,3,c)
		if condition<=0:_cross(Vector2(x+71,y-5),3,RED)
	ui.line(43,740,378,740,LINE)
	ui.txt(43,766,"乘员 %d/%d"%[a.alive_crew(),u.spec.crew],14,TEXT,ui.bold)
	var step:float=265.0/u.spec.crew
	var i:=0
	for k in a.crew:
		var x:=117+i*step
		var color:=GREEN if a.crew[k] else RED
		if a.crew[k]:ui.draw_circle(Vector2(x+3,761),3,color)
		else:_cross(Vector2(x+3,761),3,color)
		ui.fit(x+10,766,step-12,ROLE[k],14,color)
		i+=1
	_hit_direction()

func _round_icon(at:Vector2,kind:String,c:Color):
	# Distinct silhouettes: a long solid shot, a banded HE shell and a belt.
	ui.draw_set_transform(at)
	if kind=="mg":
		for x in [-9,0,9]:
			ui.box(x-3,-6,6,17,c)
			ui.box(x-2,-12,4,6,c)
			ui.box(x-3,13,6,2,c)
		ui.box(-14,1,28,4,Color("55727c"))
	else:
		var nose:=PackedVector2Array([Vector2(-6,-5),Vector2(-5,-12),Vector2(0,-21),Vector2(5,-12),Vector2(6,-5)])
		if kind=="he":
			nose=PackedVector2Array([Vector2(-6,-5),Vector2(-6,-12),Vector2(-3,-17),Vector2(3,-17),Vector2(6,-12),Vector2(6,-5)])
			ui.box(-3,-20,6,2,c)
		ui.draw_colored_polygon(nose,c)
		ui.box(-7,-3,14,18,c)
		ui.box(-8,17,16,3,c)
		if kind=="he":
			ui.box(-7,0,14,3,Color("8d4b2d"))
			ui.box(-7,6,14,2,Color("8d4b2d"))
	ui.draw_set_transform(Vector2.ZERO)

func _reload_ratio()->float:
	return clampf(1.0-v.u.reload/maxf(0.001,v.cooldown),0,1)

func _has_stations()->bool:
	return v.store.has("ap") and v.store.has("mg") and not v.guns.stations.is_empty()

func _station_color(station:Dictionary)->Color:
	if not station.ready or station.ammo==0:return RED
	if v.bore_blocked and station==v.selected_station():return RED
	if station.reload>0:return AMBER
	if not station.on:return SUB
	return GREEN

func _within_arc(station:Dictionary)->bool:
	if station.key=="coax":return true
	var frame:Basis=v.u.model.basis
	if station.key!="bow":frame=frame*v.u.mount.basis
	var target:=-(Basis(Vector3.UP,-v.yaw)*Basis(Vector3.RIGHT,v.pitch)).z
	var local:=frame.transposed()*target
	var offset:=wrapf(atan2(-local.x,-local.z)-station.zero,-PI,PI)
	var elevation:=asin(clampf(local.y,-1.0,1.0))
	var arc:Vector3=station.arc
	return absf(offset)<=arc.x+0.00001 and elevation>=arc.y-0.00001 and elevation<=arc.z+0.00001

func _station_state(station:Dictionary)->String:
	if not station.ready:return "枪手阵亡" if not v.u.armor.crew.get(station.operator,0) else "枪位停用"
	if station.ammo==0:return "弹药耗尽"
	if station.reload>0:
		return ("换弹匣" if station.size==20 else "换弹带")+" %.1f s"%station.reload
	if v.bore_blocked and station==v.selected_station():return "枪口受阻"
	if not station.on:
		if not _within_arc(station):return "射界外"
		var target:=-(Basis(Vector3.UP,-v.yaw)*Basis(Vector3.RIGHT,v.pitch)).z
		if station.key=="coax" or station.dir.dot(target)>0.99955:return "射界受阻"
		return "跟瞄中"
	return "射击中" if station.wait>0 else "就绪"

func _stations(x:int):
	var stations:Array=v.guns.stations
	var width:=stations.size()*121-4
	var selected:Dictionary=v.selected_station()
	var title:String="机枪联射" if selected.is_empty() else "单控   /   "+selected.label
	ui.box(x,668,width,29,INK)
	ui.txt(x+10,688,title,15,AMBER,ui.bold)
	ui.txt(x+width-10,688,("弹带" if v.u.us else "弹匣")+" / 备弹",13,SUB,ui.regular,2)
	for i in stations.size():
		var s:Dictionary=stations[i]
		var active:bool=v.gun_mode==i+1
		var col:=_station_color(s)
		var lit:bool=active or v.gun_mode==0
		var tone:=AMBER if active else (TEXT if lit else SUB)
		var at:=x+i*121
		ui.box(at,699,117,84,INK)
		ui.box(at,699,117,3,AMBER if active else LINE)
		ui.txt(at+10,721,GUNS[s.key],15,tone,ui.bold)
		ui.txt(at+107,721,str(s.caliber),14,SUB,ui.digits,2)
		ui.txt(at+10,747,"%d"%s.belt,21,tone if s.belt>0 else col,ui.digits)
		ui.txt(at+107,747,"/ %d"%(s.ammo-s.belt),16,SUB,ui.digits,2)
		var amount:float=1.0-s.reload/s.cycle if s.reload>0 else float(s.belt)/s.size
		ui.box(at+10,753,97,2,LINE)
		ui.box(at+10,753,97*clampf(amount,0,1),2,col)
		ui.fit(at+10,775,97,_station_state(s),14,col)

func _quad_ammo(left:int):
	var changing:bool=left==0 and v.store.mg>0 and v.u.reload>0
	var tone:Color=RED if v.store.mg==0 else AMBER
	ui.box(565,708,310,75,INK)
	ui.box(565,708,310,3,tone)
	_round_icon(Vector2(589,746),"mg",tone)
	ui.txt(615,733,"四联装  ·  带内",15,tone,ui.bold)
	ui.txt(752,733,"总余弹",15,SUB,ui.bold)
	ui.txt(615,761,"%d / %d"%[left,Armor.QUAD_CAPACITY],20,TEXT if left else tone,ui.digits)
	ui.txt(752,761,"%d / %d"%[v.store.mg,Armor.TYPES.m16.ammo],18,TEXT if v.store.mg else RED,ui.digits)
	ui.box(615,770,246,4,LINE)
	ui.box(615,770,246*(_reload_ratio() if changing else float(left)/Armor.QUAD_CAPACITY),4,tone)
	if changing:
		ui.txt(720,692,"更换弹箱   %.1f s"%v.u.reload,18,AMBER,ui.bold,1,true)
	elif v.store.mg==0:
		ui.txt(720,692,"弹药用尽",18,RED,ui.bold,1,true)
	if v.u.armor.parts.breech<=0:
		ui.txt(720,658,"炮闩损坏",17,RED,ui.bold,1,true)

func _ammo():
	var u=v.u
	if u.vehicle=="m16" and v.belt_left()>=0:
		_quad_ammo(v.belt_left())
		return
	var stations:=_has_stations()
	var slots:Array=["ap","he"] if stations else v.store.keys()
	var first:int=720-(slots.size()*124+v.guns.stations.size()*121+8)/2 if stations else 720-slots.size()*70
	var stride:=124 if stations else 140
	var full:=Armor.loadout(u.vehicle)
	var k=g.keys
	for i in slots.size():
		var slot:String=slots[i]
		var active:bool=v.shell==slot and v.gun_mode==0
		var x:int=first+i*stride
		var c:Color=RED if v.store[slot]<=0 else (AMBER if active else SUB)
		ui.box(x,708,stride-6,75,INK)
		ui.box(x,708,stride-6,3,c if active else LINE)
		_round_icon(Vector2(x+22,746),slot,c)
		ui.txt(x+43,735,AMMO[slot],15,c,ui.bold)
		if slots.size()>1 and g.hints.visible:
			var hint:String=k.hint(slot).trim_prefix("手柄 十字 ")
			ui.fit(x+stride-14,735,stride-104,hint,13,c,ui.regular,2)
		ui.fit(x+43,765,stride-56,"%d/%d"%[v.store[slot],full[slot]],20,TEXT if v.store[slot]>0 else RED,ui.digits)
	if stations:_stations(first+256)
	var center:int=first+121 if stations else 720
	if u.reload>0 and v.cooldown>0.32:
		ui.box(center-109,688,218,5,INK)
		ui.box(center-109,688,218*_reload_ratio(),5,AMBER)
		ui.txt(center,677,"主炮装填   %.1f s"%u.reload,17,TEXT,ui.bold,1,true)
	if u.vehicle in ["isu152","stug3"] and v.gun_mode==0:
		var stop:=Armor.traverse(u.vehicle)
		var at_stop:=absf(wrapf(v.yaw-u.heading,-PI,PI))>stop-0.005
		ui.txt(720,616,"横向到限   /   转动车体" if at_stop else "固定战斗室   ±%d°"%roundi(rad_to_deg(stop)),16,AMBER if at_stop else SUB,ui.bold,1,true)
	if u.armor.parts.breech<=0:
		ui.txt(center,647,"炮闩损坏",17,RED,ui.bold,1,true)

func _xz(p:Vector3)->Vector2:
	return Vector2(p.x,p.z)

# Sample the same heights as the tracks and gun rays. A 140 m margin lets
# the image scroll smoothly without hitting the terrain grid every frame.
func _relief_image():
	var l=v.l
	var img:=Image.create(128,128,false,Image.FORMAT_RGB8)
	img.fill(Color("103145"))
	var low:=Color("3a5147") if l.code=="okinawa" else Color("554e43")
	var pos:Vector3=v.u.pos
	_tile_origin=_xz(pos)-Vector2(640,640)
	var north:=PackedFloat32Array()
	north.resize(128)
	for y in 128:
		var west:=0.0
		for x in 128:
			var h:float=l.terrain.height_at(Vector3(_tile_origin.x+x*10+5,0,_tile_origin.y+y*10+5))
			var up:=north[x]
			north[x]=h
			if h>0:
				var shade:=low.lightened(minf(0.24,h*0.0014)) if h>3.4 else Color("8b7956")
				var slope:=clampf((2*h-west-up)*0.036,-0.33,0.26)
				shade=shade.lightened(slope) if slope>0 else shade.darkened(-slope)
				if int(h/15)!=int(up/15) or int(h/15)!=int(west/15):shade=shade.darkened(0.24)
				img.set_pixel(x,y,shade)
			west=h
	var origin:=_xz(l.center)-_tile_origin
	var east:bool=not _sandbox() and l.east
	if east:preload("res://east_ink.gd").draw(img,l,origin*0.1,0.1)
	for line in (preload("res://east_layout.gd").roads(l.code) if east else Theatre.lines(l.code)):
		for j in range(1,line.size()):
			_map_line(img,origin+line[j-1],origin+line[j],Color("a39575"),0)
	for runway in ([] if east else Theatre.fields(l.code)):
		var mid:=origin+_xz(runway.center)
		var half:Vector2=Vector2.UP.rotated(runway.heading)*runway.half_length
		_map_line(img,mid-half,mid+half,Color("242f30"),3)
		_map_line(img,mid-half,mid+half,Color("978c70"),0)
	_relief=ImageTexture.create_from_image(img)

func _map_line(img:Image,from:Vector2,to:Vector2,c:Color,width:int):
	var area:=Rect2i(0,0,128,128)
	var steps:=ceili(from.distance_to(to)*0.14)
	for j in steps:
		var at:=Vector2i((from.lerp(to,float(j)/steps)/10.0).floor())
		if not area.has_point(at):continue
		if width==0:img.set_pixelv(at,c)
		else:img.fill_rect(Rect2i(at-Vector2i.ONE*width,Vector2i.ONE*(width*2+1)).intersection(area),c)

func _map_offset(p:Vector3)->Vector2:
	return _xz(p-v.u.pos)*MAP_SCALE

func _edge(offset:Vector2,limit:float)->Vector2:
	return offset*(limit/maxf(limit,maxf(absf(offset.x),absf(offset.y))))

func _visible_enemy(other)->bool:
	var delta:Vector3=other.pos-v.u.pos
	if delta.length_squared()>260*260 or absf(wrapf(atan2(delta.x,-delta.z)-_view_heading(),-PI,PI))>0.78:return false
	var start:Vector3=v.u.aim_point()
	var finish:Vector3=other.aim_point()
	return v.l.terrain.trace(start,finish).is_empty() and v.l.forts.trace(start,finish).is_empty()

# Limit terrain occlusion checks to nearby hostiles, and refresh the contacts
# independently of the render rate. A player-controlled vehicle is not AI.
func _contacts():
	_marks.clear()
	var units:Array=v.l.units if _sandbox() else v.l._near(v.u.pos,500)
	if _sandbox():units=units+v.l.drivers.values()
	for other in units:
		if other==null or other==v.u or other.dead:continue
		var pos:Vector2=_map_offset(other.pos)
		if maxf(absf(pos.x),absf(pos.y))>104:continue
		if not other.friendly and not _visible_enemy(other):continue
		var kind:String=other.kind
		if other.armor!=null and other.spec.aa:kind="aa"
		_marks.append([other.pos,kind,other.friendly])

func _depot_route(mid:Vector2):
	var stations=v.depots
	if not is_instance_valid(stations):return
	var id:int=stations.nearest
	var tint:Color=stations.ACTIVE if id>=0 else AMBER
	ui.plaque(1175,472,235,58,INK)
	ui.fit(1188,494,176,"补给维修站",16,tint,ui.bold)
	ui.fit(1188,518,210,stations.description(v),15,TEXT,ui.regular)
	if id>=0:
		var offset:=_map_offset(stations.points[id].center)
		var target:=mid+_edge(offset,93.)
		if offset.length()>stations.points[id].radius*MAP_SCALE:
			ui.draw_dashed_line(mid,target,Color(tint,.78),1.7,5)
			var nose:=offset.normalized().rotated(-_view_heading())
			var pin:=Vector2(1387,490)
			ui.draw_colored_polygon(PackedVector2Array([pin+nose*10,pin-nose*6+nose.orthogonal()*6,pin-nose*3,pin-nose*6-nose.orthogonal()*6]),tint)
		else:stations.symbol(ui,Vector2(1387,490),id,9)
	for site in stations.points:
		if not site.base and not _own(site.id):continue
		var raw:=_map_offset(site.center)
		if site.id!=id and maxf(absf(raw.x),absf(raw.y))>94:continue
		var at:=mid+_edge(raw,94.)
		if raw.length()<76:
			var color:Color=stations.ACTIVE if site.status==1 else (AMBER if site.status==2 else SUB)
			ui.ring(at,site.radius*MAP_SCALE,Color(color,.75),1.4)
		if raw.length()<17 or (not site.base and raw.length()<102):
			at+=Vector2(-14 if raw.x>0 else 14,-14 if raw.y>0 else 14)
		stations.symbol(ui,at,site.id,9 if site.id==id else 7)

func _map():
	var mid:=MAP.get_center()
	var u=v.u
	var l=v.l
	var focus:=_target_index()
	var goal:Vector3=l.zones[focus]
	if not _sandbox() and l.pending:goal=l.locked
	ui.plaque(1175,535,235,248,INK)
	var scroll:=_xz(u.pos)-_tile_origin-Vector2(640,640)
	if _relief==null or maxf(absf(scroll.x),absf(scroll.y))>130:
		_relief_image()
		scroll=Vector2.ZERO
	var src:=Rect2(Vector2(14,14)+scroll*0.1,Vector2(100,100))
	ui.draw_texture_rect_region(_relief,MAP,src)
	for i in range(1,5):
		var d:=i*MAP.size.x/5
		ui.draw_line(MAP.position+Vector2(d,0),MAP.end-Vector2(MAP.size.x-d,0),Color("a0cfde34"))
		ui.draw_line(MAP.position+Vector2(0,d),MAP.end-Vector2(0,MAP.size.y-d),Color("a0cfde34"))
	ui.draw_rect(MAP,LINE,false,1)
	var aim:=Vector2.UP.rotated(_view_heading())
	var arc:=0.12 if v.scope else 0.53
	ui.draw_colored_polygon(PackedVector2Array([mid,mid+aim.rotated(-arc)*88,mid+aim.rotated(arc)*88]),Color("faf6cc20"))
	for i in l.zones.size():
		var offset:=_map_offset(l.zones[i])
		if maxf(absf(offset.x),absf(offset.y))>92:continue
		var loc:=mid+offset
		var col:=SUB if not _sandbox() and l.neutral(i) else (BLUE if _own(i) else RED)
		ui.draw_circle(loc,12,INK)
		ui.ring(loc,12,col,1.7)
		ui.txt(loc.x,loc.y+5,str(i+1),14,col,ui.digits,1)
	var target:=mid+_edge(_map_offset(goal),94.0)
	if target.distance_squared_to(mid)>180:
		ui.draw_dashed_line(mid,target,Color(AMBER,0.74),1.3,5)
		ui.gem(target,11,AMBER,2)
	var now:=Time.get_ticks_msec()
	if now>=_next_scan:
		_next_scan=now+160
		_contacts()
	for mark in _marks:
		var p:=mid+_map_offset(mark[0])
		if not MAP.grow(-5).has_point(p):continue
		var tint:=BLUE if mark[2] else RED
		match mark[1]:
			"tank":
				ui.box(p.x-4,p.y-3,8,6,INK)
				ui.draw_rect(Rect2(p-Vector2(3.5,2.5),Vector2(7,5)),tint,false,1.6)
			"aa":
				ui.draw_colored_polygon(PackedVector2Array([p+Vector2(-4,3),p+Vector2(0,-5),p+Vector2(4,3)]),tint)
			_:ui.draw_circle(p,1.8,tint)
	for a in g.allies:
		if a.dead or a.gone or a.staged or a.state in ["ground","select","queued","deck","rollout","wire","secure","tow"]:continue
		var p:=mid+_map_offset(a.pos)
		if not MAP.grow(-10).has_point(p):continue
		var front:=_xz(a.vel).normalized()
		var right:=front.orthogonal()
		ui.draw_line(p-front*6,p+front*6,BLUE,2.5,true)
		ui.draw_line(p+front-right*7,p+front+right*7,BLUE,2.2,true)
		ui.draw_line(p-front*4-right*3,p-front*4+right*3,BLUE,1.8,true)
	_depot_route(mid)
	var hull:=Vector2.UP.rotated(u.heading)
	var gun:=Vector2.UP.rotated(_gun_heading())
	ui.draw_circle(mid,10,INK)
	ui.draw_line(mid,mid+gun*39,AMBER,2.3,true)
	ui.draw_line(mid-hull*6,mid+hull*6,TEXT,7)
	ui.draw_circle(mid+hull*8,3,AMBER)
	ui.txt(1188,554,"N",14,TEXT,ui.digits)
	ui.line(1293,550,1346,550,TEXT,2)
	for x in [1293,1346]:ui.line(x,546,x,552,TEXT,1.5)
	ui.txt(1397,554,"250 m",14,SUB,ui.digits,2)

func _reticle():
	var color:=TEXT if v.u.reload<=0 else AMBER
	var gun:Dictionary=v.selected_station()
	if not gun.is_empty():color=_station_color(gun)
	for side in [-1,1]:
		ui.line(720+side*7,405,720+side*19,405,Color.BLACK,3)
		ui.line(720+side*7,405,720+side*19,405,TEXT)
	ui.draw_circle(CENTER,2,TEXT)
	var aim:Vector3=g.to_global(v.impact)
	if not g.cam.is_position_behind(aim):
		var pixel:Vector2=g.cam.unproject_position(aim)
		ui.ring(pixel,10,Color("08100c"),3)
		ui.ring(pixel,10,color,1.4)
		if pixel.distance_to(CENTER)>46:ui.draw_dashed_line(CENTER,pixel,LINE,1,6)
	ui.txt(720,465,"> 1800 m" if v.range_m>=1800 else "%d m"%roundi(v.range_m),16,TEXT,ui.digits,1,true)

func _optic():
	var dark:=Color("060e0fdf")
	var ink:=Color("161812db")
	var gun:Dictionary=v.selected_station()
	var speed:float=v.u.spec.velocity if gun.is_empty() else gun.velocity
	ui.draw_arc(CENTER,685,0,TAU,192,dark,678,true)
	ui.ring(CENTER,346,Color("080804"),6)
	ui.ring(CENTER,337,Color("9889679d"))
	for side in [-1,1]:
		ui.line(720+side*5,405,720+side*275,405,ink,1.75)
		ui.line(720+side*185,405,720+side*296,405,ink,5)
		for i in range(1,12):
			var x:int=720+side*i*15
			ui.line(x,405,x,405-(14 if i%4==0 else 6),ink,1.7)
	ui.line(720,405,712,418,ink,2.3)
	ui.line(720,405,728,418,ink,2.3)
	ui.line(720,420,720,671,ink,1.3)
	ui.draw_circle(CENTER,1.8,Color("ff9943"))
	var focal:=405.0/tan(deg_to_rad(g.cam.fov)*0.5)
	var last:=-80.0
	for r in range(200,1801,200):
		var drop:float=0.5*9.81*r/pow(speed,2)*focal
		if drop<5 or drop>220:continue
		ui.line(707,405+drop,733,405+drop,ink,1.7)
		if drop>last+15:
			ui.txt(747,410+drop,str(r/100),14,ink,ui.digits)
			last=drop
	if gun.is_empty():
		ui.txt(720,195,"炮镜   /   %d°      %s"%[int(g.cam.fov),AMMO[v.shell]],18,TEXT,ui.bold,1,true)
	else:
		ui.txt(720,195,"%s    /    %s mm      %d°"%[gun.label,str(gun.caliber),int(g.cam.fov)],18,TEXT,ui.bold,1,true)
		ui.txt(720,220,_station_state(gun),15,_station_color(gun),ui.bold,1,true)
		ui.ring(CENTER,45,ink,1.5)
		if gun.key=="roof":ui.ring(CENTER,95,ink,1.5)
	ui.txt(849,586,"> 1800 m" if v.range_m>=1800 else "%d m"%roundi(v.range_m),20,TEXT,ui.digits,1,true)
	if v.u.spec.aa:
		for radius in [59,122]:ui.ring(CENTER,radius,Color("211d18ad"),1.5)

func _feedback():
	var a=v.u.armor
	var info:=""
	var c:=TEXT
	if a.fire>0:
		info="车内起火  %.1f 秒    ·    停车按住 %s 灭火"%[a.fire,g.keys.hint("fix")]
		c=RED
	elif v.u.repairing:
		info="抢修中  %d%%"%roundi(a.repair*100)
	elif v.release_needed:
		info="扳机已锁定  /  松开后重新按下射击"
		c=AMBER
	elif v.bore_blocked:
		info="枪口受阻  /  抬高枪口或后退" if v.gun_mode>0 else "炮口受阻  /  抬高炮口或后退"
		c=RED
	elif v.in_service==2:
		info="敌军接近   /   整备中断"
		c=AMBER
	elif _sandbox() and v.exchange_ready:
		info="整备完成   /   "+g.keys.hint("swap_vehicle")+" 安全换乘"
		c=GREEN
	elif v.supply>0:
		info=("补弹 · 维修 · 补员" if is_instance_valid(v.depots) else "补充弹药")+"     %.1f / 7 秒"%v.supply
		c=GREEN
	elif v.alert_time>0:info=v.alert
	elif v.in_service==1:
		if v._touch>0:info="车辆受击   /   整备中断"
		elif absf(v.speed)>.1 or absf(v.turn)>.025:info="整备区   /   停稳 7 秒自动整备"
		else:info="整备区   /   等待武器就绪"
	elif a.needs_repair():
		info="部件受损   /   停车按住 %s 抢修"%g.keys.hint("fix")
		c=AMBER
	elif v.in_service==4 and is_instance_valid(v.depots) and v.depots.here>=0 and v.depots.here<Armor.BASE_ID and _own(v.depots.here):
		info="补给线中断   /   该站停用"
		c=AMBER
	elif g.f.message_time>0:info=g.f.message
	if info!="":
		ui.box(503,132,434,39,INK)
		ui.fit(720,158,413,info,17,c,ui.bold,1)
		if v.u.repairing:ui.box(503,169,434*a.repair,3,AMBER)
		elif v.supply>0 and not v.exchange_ready:ui.box(503,169,434*v.supply/Armor.SERVICE_TIME,3,GREEN)
	if g.war.hit_time>0 and v.replay_age>1.65:ui.fit(720,521,590,g.war.last_hit,18,AMBER,ui.bold,1,true)
	if g.ops.radio_left>0 and not g.ops.messages.is_empty() and not v.scope:
		ui.fit(720,567,644,g.ops.messages.back(),16,TEXT,ui.regular,1,true)

# Orthographic cutaway of the actual hit volume and module transforms.
func _xy(p:Vector3)->Vector2:
	return Vector2(1226,216)+rx*p.x+ry*p.y+rz*p.z

func _wire(center:Vector3,size:Vector3,yaw:float)->Array:
	var pts:=PackedVector2Array()
	for i in 8:
		var side:=Vector3(1 if i&1 else -1,1 if i&2 else -1,1 if i&4 else -1)
		pts.append(_xy(center+Basis(Vector3.UP,yaw)*(size*side*0.5)))
	return [Geometry2D.convex_hull(pts),pts]

func _replay():
	var row:Dictionary=v.replay
	var t:float=v.replay_age
	if row.serial!=replay_id:
		replay_id=row.serial
		var target=Armor.new(row.id)
		var size:Vector3=Armor.TYPES[row.id].size
		var factor:=minf(37,219.0/size.z)
		rx=Vector2(0.62,0.42)*factor
		rz=Vector2(0.79,-0.31)*factor
		ry=Vector2(0,-0.84)*factor
		projected=[[_wire(Vector3(0,size.y*0.33,0),size*Vector3(1,0.66,1),0),""]]
		for part in target.layout(row.yaw):
			projected.append([_wire(part.center,part.size,part.yaw),part.label])
	ui.box(1044,23,366,325,Color("081a25f0"))
	ui.fit(1061,54,202,row.label,17,TEXT,ui.bold)
	ui.txt(1390,54,"击穿回放" if row.penetrated else "命中分析",16,AMBER,ui.bold,2)
	ui.line(1061,69,1390,69,LINE)
	var progress:=clampf(t*1.7,0,1)
	for part in projected:
		var struck:bool=part[1] in row.hit_parts and t>0.15
		var line:Color=RED if struck else Color("aec5c978")
		var shape:PackedVector2Array=part[0][0]
		if shape.size()<4:continue
		var contour:=shape.slice(0,shape.size()-1)
		ui.draw_colored_polygon(contour,Color(line,0.52 if struck else 0.066))
		ui.draw_polyline(shape,line,1.6 if struck else 1.0,true)
	var a:=_xy(row.entry)
	var b:=_xy(row.exit)
	var dir:Vector2=a.direction_to(b)
	if dir==Vector2.ZERO:dir=(_xy(row.entry+row.get("direction",Vector3.ZERO))-a).normalized()
	if dir!=Vector2.ZERO:ui.draw_line(a-25*dir,a.lerp(b,progress),AMBER,2.8,true)
	ui.draw_circle(a,4,RED)
	ui.draw_circle(a.lerp(b,progress),3.1,TEXT)
	for frag in row.fragments:
		var start:=_xy(row.get("spall_origin",row.entry))
		ui.draw_line(start,start.lerp(_xy(frag),clampf((t-0.12)*2.5,0,1)),Color("f9a363b5"),1.25,true)
	ui.fit(1062,273,328,"%s    等效 %.0f mm   /   穿深 %.0f mm"%[row.face,row.thickness,row.penetration],15,SUB,ui.digits)
	var message:String=row.note
	if message.length()>19:
		ui.txt(1062,301,message.left(19),16,AMBER,ui.bold)
		ui.fit(1062,327,331,message.substr(19),16,AMBER,ui.bold)
	else:ui.fit(1062,312,330,message,16,AMBER,ui.bold)
