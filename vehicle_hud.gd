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
	if v.store.has("ap") and v.store.has("mg"):list.append(["辅助机枪","coax",""])
	for i in list.size():
		var row:Array=list[i]
		ui.txt(152,241+i*37,row[0],17,SUB)
		ui.fit(516,241+i*37,178,keys.hint(row[1])+("  /  "+keys.hint(row[2]) if row[2]!="" else ""),17,AMBER,ui.bold,2)
	ui.txt(632,239,"炮手须知",23,TEXT,ui.bold)
	var lines=["鼠标或右摇杆转动炮塔，小圆环跟随实际炮口。","炮镜中央为炮轴。水平短线表示弹道下坠，数字为百米。","转弯、坡地和炮塔损伤都会影响射界。","穿甲弹对付装甲，榴弹压制步兵和工事。","机枪可打低空飞机与暴露目标，掩体会阻挡射线。","停车按住维修键。灭火需 3 秒，抢修需 6 秒。","乘员无法复活。弹药架殉爆或乘员不足将失去车辆。","回到集结区或己方有补给的据点，停火停稳 7 秒补弹。"]
	for i in lines.size():ui.fit(632,286+i*42,635,lines[i],18,SUB)
	ui.fit(632,669,620,g.land.rule_text(),17,AMBER,ui.bold)
	ui.button(0,"继续战斗",keys.hint("back"))
	ui.button(1,"重新开始本关",keys.hint("restart"))
	ui.button(2,"返回机库",keys.hint("hangar"))

func draw(panel):
	ui=panel
	if v.u.dead:
		ui.box(0,696,1440,114,INK)
		ui.txt(720,746,"车辆损失     /     "+v.u.label,25,RED,ui.bold,1)
		ui.txt(720,784,"剩余 %d 次出击"%g.reserves,17,TEXT,ui.regular,1)
		return
	if v.scope:_optic()
	else:_reticle()
	_objective()
	_damage()
	_ammo()
	_map()
	_feedback()
	if v.replay_age<3.35 and not v.replay.is_empty():_replay()

func _objective():
	var l=g.land
	var i:int=mini(8,l.phase)
	var p:Vector3=l.locked if l.pending else l.zones[i]
	var distance:=roundi(p.distance_to(v.u.pos))
	var bearing:=atan2(p.x-v.u.pos.x,v.u.pos.z-p.z)
	var angle:=wrapf(bearing-v.yaw,-PI,PI)
	var mark:=clampf(angle*219,-250,250)
	ui.box(448,17,544,67,INK)
	ui.txt(467,45,("%02d    "%[i+1]+l.SECTORS[l.code][i]) if not l.pending else "地图标定点",19,TEXT,ui.bold)
	ui.txt(968,44,"%d m   %s"%[distance,"向后" if absf(angle)>PI*0.66 else ""],17,AMBER,ui.digits,2)
	ui.fit(468,70,323,l.status_line(),15,BLUE,ui.regular)
	var time_left:int=maxi(0,ceili(l.LIMIT-l.clock))
	ui.txt(971,70,"%02d:%02d   /   %d 次出击"%[time_left/60,time_left%60,g.reserves+1],15,TEXT,ui.regular,2)
	ui.line(452,85,988,85,LINE,2)
	ui.line(720,81,720,90,TEXT,1)
	ui.gem(Vector2(720+mark,86),6,AMBER,2)
	if not v.scope:
		var az:=roundi(fposmod(rad_to_deg(v.yaw),360))
		ui.txt(720,113,"%03d°"%az,17,TEXT,ui.digits,1,true)
		if g.hints.visible:
			var k=g.keys
			ui.box(30,22,360,57,INK)
			ui.fit(44,46,333,"%s / %s 行驶     %s / %s 转向     %s 作战图"%[k.hint("drive_forward"),k.hint("drive_reverse"),k.hint("drive_left"),k.hint("drive_right"),k.hint("chart")],15,TEXT)
			ui.fit(44,68,333,"%s 开火    %s 瞄准    %s 维修    %s 操作表"%[k.hint("trigger"),k.hint("scope"),k.hint("fix"),k.hint("pause")],15,SUB)

func _damage():
	var u=v.u
	var a=u.armor
	ui.box(30,624,296,158,INK)
	ui.fit(46,654,187,u.label,19,TEXT,ui.bold)
	ui.txt(310,654,"%d km/h"%roundi(v.speed*3.6),18,AMBER,ui.digits,2)
	ui.line(46,667,310,667,LINE)
	for i in 6:
		var k:String=["left","right","engine","turret","breech","ammo"][i]
		var condition:float=a.parts[k]
		var c:Color=RED if condition<=0.0 else (AMBER if condition<0.99 else SUB)
		var x:=46+88*(i%3)
		var y:=690+27*(i/3)
		ui.box(x,y-11,4,11,c)
		ui.txt(x+10,y,Armor.NAMES[k],15,c)
	ui.txt(46,759,"乘员  %d / %d"%[a.alive_crew(),u.spec.crew],16,TEXT,ui.bold)
	var i:=0
	for k in a.crew:
		var c:Color=GREEN if a.crew[k] else RED
		ui.draw_circle(Vector2(166+i*31,746),3.7,c)
		ui.box(160+i*31,752,12,6,c)
		i+=1
	if v._touch>0:
		ui.draw_rect(Rect2(4,4,1432,802),Color(RED,v._touch*0.75),false,8)

func _ammo():
	var u=v.u
	var first:int=720-v.store.size()*56
	var k=g.keys
	for i in v.store.size():
		var slot:String=v.store.keys()[i]
		var active:bool=v.shell==slot
		var x:int=first+i*112
		var c:Color=AMBER if active else SUB
		ui.box(x,700,106,82,INK)
		ui.box(x,700,106,3,c if active else LINE)
		ui.txt(x+11,730,AMMO[slot],15,c,ui.bold)
		if v.store.size()>1:ui.fit(x+94,730,44,k.hint("coax" if slot=="mg" else slot),13,c,ui.regular,2)
		ui.txt(x+11,768,str(v.store[slot]),26,TEXT,ui.digits)
	if u.reload>0 and v.cooldown>0.32:
		ui.box(611,672,218,5,INK)
		ui.box(611,672,218*clampf(1-u.reload/v.cooldown,0,1),5,AMBER)
		ui.txt(720,659,"装填   %.1f s"%u.reload,17,TEXT,ui.bold,1,true)

func _map():
	var mid:=Vector2(1294,672)
	var u=v.u
	var r:=102.0
	ui.draw_circle(mid,r,INK)
	for scale in [0.5,1.0]:ui.ring(mid,r*scale,LINE)
	for i in 12:
		var dir:=Vector2.UP.rotated(i*PI/6)
		ui.draw_line(mid+dir*94,mid+dir*100,SUB)
	ui.txt(mid.x,563,"N",15,TEXT,ui.digits,1,true)
	var l=g.land
	for i in l.zones.size():
		var diff:Vector3=l.zones[i]-u.pos
		var loc:=Vector2(diff.x,diff.z)*0.19
		if loc.length()>90 and i!=l.phase:continue
		loc=mid+loc.limit_length(90)
		var col:=BLUE if l.owners[i]==u.us else RED
		ui.ring(loc,14,col)
		ui.txt(loc.x,loc.y+5,str(i+1),14,col,ui.digits,1,true)
	for other in l._near(u.pos,520):
		if other==u or other.dead:continue
		var rel:Vector3=other.pos-u.pos
		var pos:=Vector2(rel.x,rel.z)*0.19
		if pos.length()>96:continue
		if not other.friendly and (pos.length()>49 or absf(wrapf(atan2(rel.x,-rel.z)-v.yaw,-PI,PI))>0.78):continue
		if not other.friendly and not l.trace(u.aim_point(),other.aim_point(),0.0,false).is_empty():continue
		var tint:=BLUE if other.friendly else RED
		if other.kind=="tank":ui.draw_rect(Rect2(mid+pos-Vector2(3,3),Vector2(6,6)),tint)
		else:ui.draw_circle(mid+pos,1.6,tint)
	var dir:=Vector2.UP.rotated(u.heading)
	var barrel:=Vector2.UP.rotated(atan2(u.gun_axis().x,-u.gun_axis().z))
	ui.draw_line(mid,mid+barrel*39,AMBER,2)
	ui.draw_line(mid-dir*7,mid+dir*7,TEXT,7)
	ui.draw_circle(mid+dir*8,3,AMBER)

func _reticle():
	var color:=TEXT if v.u.reload<=0 else AMBER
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
		var drop:float=0.5*9.81*r/pow(v.u.spec.velocity,2)*focal
		if drop<5 or drop>220:continue
		ui.line(707,405+drop,733,405+drop,ink,1.7)
		if drop>last+15:
			ui.txt(747,410+drop,str(r/100),14,ink,ui.digits)
			last=drop
	ui.txt(720,195,"炮镜   /   %d°      %s"%[int(g.cam.fov),AMMO[v.shell]],18,TEXT,ui.bold,1,true)
	ui.txt(720,589,"> 1800 m" if v.range_m>=1800 else "%d m"%roundi(v.range_m),20,TEXT,ui.digits,1,true)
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
	elif a.needs_repair():
		info="部件受损   /   停车按住 %s 抢修"%g.keys.hint("fix")
		c=AMBER
	elif v.alert_time>0:info=v.alert
	elif v.supply>0.1:info="补充弹药   %.1f s"%(7.0-v.supply)
	elif g.f.message_time>0:info=g.f.message
	if info!="":
		ui.box(503,132,434,39,INK)
		ui.fit(720,158,413,info,17,c,ui.bold,1)
		if v.u.repairing:ui.box(503,169,434*a.repair,3,AMBER)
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
