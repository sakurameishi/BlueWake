extends Control
# All drawing coordinates use a 1440 × 810 canvas.
const INK = Color("0a1d2a")
const PLATE = Color("071a28d6")
const IVORY = Color("fff7de")
const BLUE = Color("80d9ed")
const GOLD = Color("ffbd55")
const GOOD = Color("9ff3c7")
const ALERT = Color("ff8164")
const DIM = Color("b0c6cc")
const GRID = Color("92b9ca55")
var g
var regular := SystemFont.new()
var bold := SystemFont.new()
var digits := SystemFont.new()
var gradient := GradientTexture2D.new()
var hovered := -1
var draws := 0

func _ready():
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	regular.font_names = PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC","SimHei"])
	bold.font_names=regular.font_names
	bold.font_weight=800
	digits.font_names=PackedStringArray(["Consolas","Cascadia Mono","Microsoft YaHei UI"])
	digits.font_weight=600
	gradient.gradient=Gradient.new()
	gradient.gradient.offsets=PackedFloat32Array([0.0,0.35,0.74,1.0])
	gradient.gradient.colors=PackedColorArray([Color("061522fc"),Color("081d2ed9"),Color("0a203327"),Color("0d223400")])
	gradient.width=512
	gradient.height=16
	gradient.fill_from=Vector2.ZERO
	gradient.fill_to=Vector2.RIGHT

func box(x:float,y:float,w:float,h:float,c:Color):
	draw_rect(Rect2(x,y,w,h),c)
func line(x:float,y:float,x1:float,y1:float,c:Color,w:=1.0):
	draw_line(Vector2(x,y),Vector2(x1,y1),c,w,true)
func txt(x:float,y:float,s:String,sz:int=16,c:Color=IVORY,font:Font=regular,align:=0,edge:=false):
	var xy:=Vector2(x,y)
	if align: xy.x-=roundf(font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x*(0.5 if align==1 else 1.0))
	if edge: draw_string_outline(font,xy,s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,5,Color("031220a0"))
	draw_string(font,xy,s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz,c)
func ring(o:Vector2,r:float,c:Color,w:=1.5):
	draw_arc(o,r,0,TAU,64,c,w,true)
func gem(o:Vector2,r:float,c:Color,w:=1.6):
	draw_polyline(PackedVector2Array([o+Vector2(0,-r),o+Vector2(r,0),o+Vector2(0,r),o+Vector2(-r,0),o+Vector2(0,-r)]),c,w,true)
func plaque(x:float,y:float,w:float,h:float,c:Color=PLATE):
	box(x,y,w,h,c)
	line(x,y,x+w,y,GRID)
func badge(x:float,y:float):
	var o:=Vector2(x,y)
	ring(o,19,IVORY,2.2)
	ring(o,14,IVORY,1)
	var star:=PackedVector2Array()
	for i in 10: star.append(o+Vector2.UP.rotated(i*PI/5.0)*(11.9 if i%2==0 else 5.2))
	draw_colored_polygon(star,GOLD)
	for side in [-1,1]:
		for j in 3:
			var u:=o+Vector2(side*23,-7+7*j)
			draw_line(u,u+Vector2(side*(30-j*7),-3),IVORY,3,true)
func button_rect(i:int) -> Rect2:
	if g.mode=="hangar": return Rect2(82,451+i*68,398,54)
	if g.mode=="pause": return Rect2(152,513+i*61,342,48)
	return Rect2(497,510+i*64,446,52)
func button_at(p:Vector2) -> int:
	for i in (2 if g.mode in ["clear","lost"] else 3):
		if button_rect(i).has_point(p): return i
	return -1
func button(i:int,title:String,key:String):
	var r:=button_rect(i)
	var hover:=i==hovered
	var c := INK if i==0 or hover else IVORY
	draw_rect(r,Color("ffda88") if hover else (GOLD if i==0 else Color("112b3ad9")))
	if i>0 and not hover: draw_rect(r,GRID,false,1)
	var y:=r.position.y+r.size.y*0.5
	var x:=r.position.x
	txt(x+22,y+7,title,19,c,bold)
	txt(r.end.x-43,y+6,key,16,c,digits,2)
	line(r.end.x-28,y-5,r.end.x-22,y,c,2)
	line(r.end.x-22,y,r.end.x-28,y+5,c,2)

func _draw():
	draws+=1
	if g==null or not g.f: return
	hovered=button_at(get_local_mouse_position())
	match g.mode:
		"hangar": hangar()
		"pause": manual()
		"clear","lost": result()
		"flying": instruments()

func hangar():
	draw_texture_rect(gradient,Rect2(0,0,1070,810),false)
	badge(137,102)
	txt(219,107,"CARRIER AIR GROUP   /   27",16,IVORY,digits)
	txt(79,238,"碧 海 归 航",70,IVORY,bold)
	txt(85,284,"B L U E    W A K E",31,GOLD,digits)
	line(85,318,482,318,GRID)
	txt(85,359,"1945   /   西太平洋   ·   破晓行动",20,IVORY,bold)
	txt(85,397,"拦截来袭机群，击沉敌方航母，返回曙光号。",17,DIM)
	button(0,"舰队出击","ENTER")
	button(1,"着舰训练","T")
	button(2,"结束游戏","")
	txt(85,744,"M    "+("开启声音" if g.sound.muted else "关闭声音")+"        /        F1    飞行中查看按键",16,DIM)
	txt(1378,746,"27     /     NAVAL STRIKE",16,IVORY,digits,2,true)
	line(1144,717,1378,717,IVORY,1.4)

func manual():
	box(0,0,1440,810,Color("02122096"))
	plaque(94,70,1252,670,Color("091d2bf8"))
	box(94,70,1252,4,GOLD)
	txt(152,146,"飞行暂停",36,IVORY,bold)
	txt(153,181,"FLIGHT MANUAL    /    27",16,GOLD,digits)
	txt(153,246,"返 航 程 序",19,BLUE,bold)
	var notes = ["01   N 标出母舰及舰尾进场点","02   从舰尾向北对正，航向 000°","03   减速至约 184 km/h，放轮、襟翼、钩","04   瞄准舰艉白线内侧，下沉率约 3 m/s","05   漏索立刻全油门，挂索停稳按 R"]
	for i in notes.size(): txt(153,289+38*i,notes[i],16,IVORY)
	button(0,"继续飞行","ESC")
	button(1,"重新出动","R")
	button(2,"返回主界面","BACKSPACE")
	line(553,120,553,688,GRID)
	txt(610,146,"操纵与火控",27,IVORY,bold)
	txt(1283,146,"F3   画质 · "+("轻量" if g.low_spec else "标准"),15,DIM,regular,2)
	var keys = [
		["鼠标移动","指向飞行","W / S · 滚轮","增减油门"],
		["A / D","转向","Q / E","微调航向"],
		["Shift","全油门","B","轮刹开关 / 空中减速"],
		["X","改平","G / F / H","起落架 / 襟翼 / 尾钩"],
		["左键","机炮","右键 · 空格","投放已选挂载"],
		["1 / 2 / 3","火箭 / 航弹 / 鱼雷","Tab","切换目标"],
		["C / V","放大 / 切换视角","Z 按住","后视"],
		["L","进场辅助开关","N","返航导航"],
		["I","精简仪表","M","声音开关"]]
	for i in keys.size():
		var y:=204+i*44
		for j in 2:
			var x:=612+344*j
			txt(x,y,keys[i][j*2],16,GOLD,bold)
			txt(x+126,y,keys[i][j*2+1],16,IVORY)
		line(610,y+14,1283,y+14,GRID)
	txt(611,630,"鱼雷在 7–65 米高度平投，速度低于 414 km/h。入水后航行 170 米解保。",16,DIM)
	txt(611,665,"轰炸时用黄色落点圈瞄准。攻击轮机可令军舰停航，击穿多个舱段可造成沉没。",16,DIM)

func result():
	var win:bool=g.mode=="clear"
	box(0,0,1440,810,Color("06152597"))
	plaque(368,116,704,570,Color("081d2bf5"))
	box(368,116,704,4,GOLD if win else ALERT)
	badge(720,191)
	txt(720,264,("着舰合格" if g.practice else "任务完成") if win else "出击失败",41,IVORY,bold,1)
	txt(720,309,("挂索、停稳与整备均已完成" if g.practice else "敌航母已沉没，战机安全归舰") if win else g.f.reason,19,GOOD if win else ALERT,regular,1)
	line(447,346,993,346,GRID)
	for i in 4:
		var val=[g.f.aces,g.war.sinks,g.f.recoveries,int(g.seconds)][i]
		txt(513+i*138,406,str(val),32,IVORY,digits,1)
		txt(513+i*138,439,["击落","击沉","着舰","用时 / 秒"][i],16,DIM,regular,1)
	button(0,"再次出动","ENTER")
	button(1,"返回主界面","ESC")

func distance_text(v:float)->String:
	return ("%.1f km" % (v/1000.0)) if v>=1000 else ("%d m" % roundi(v))

func radar():
	var f=g.f
	var mid:=Vector2(1302,653)
	draw_circle(mid,97,Color("071d29d9"))
	for i in [32,64,96]: ring(mid,i,GRID if i!=96 else DIM,1.2)
	for i in 12:
		var vec:=Vector2.UP.rotated(i*PI/6.0)
		draw_line(mid+vec*87,mid+vec*96,DIM,1.0,true)
		if i%3==0: draw_line(mid,mid+vec*86,GRID,1.0,true)
	var n:=mid+Vector2.UP.rotated(-f.heading)*109
	txt(n.x,n.y+5,"N",15,IVORY,digits,1,true)
	var op_range:=2600 if g.navigate or g.practice else 6300
	for obj in g.ships+g.planes:
		var is_ship:bool=obj in g.ships
		if (obj.sinking if is_ship else obj.dead): continue
		var world:Vector3=obj.pos-f.p
		var loc:=Vector2(world.x,world.z).rotated(-f.heading)*90/op_range
		var friend:bool=obj==g.home
		var point:=mid+loc.limit_length(90)
		if loc.length()>90 and obj!=g.selected and not friend: continue
		var color:=BLUE if friend else ALERT
		if is_ship:
			box(point.x-3,point.y-4,6,9,color)
		else:
			gem(point,4.6,ALERT,2)
		if obj==g.selected: ring(point,9.5,GOLD,1)
	if g.navigate:
		var dest:Vector3=g.home.pos-f.p+Vector3(0,137,1600)
		var dp:=mid+(Vector2(dest.x,dest.z).rotated(-f.heading)*90/op_range).limit_length(90)
		gem(dp,6,GOOD)
	var nose=PackedVector2Array([mid+Vector2(0,-8),mid+Vector2(-6,6),mid+Vector2(0,3),mid+Vector2(6,6)])
	draw_colored_polygon(nose,IVORY)
	txt(1302,788,"%.1f km" % (op_range/1000.0),15,IVORY,digits,1,true)

func compass():
	var f=g.f
	var angle:=fposmod(rad_to_deg(f.heading),360)
	for i in range(-6,7):
		var value:=roundi(angle/5)*5+i*5
		var x:=720+(value-angle)*7.2
		if absf(x-720)>207: continue
		line(x,39,x,31 if value%10 else 26,IVORY,1.6)
		if not value%10: txt(x,63,"%03d" % posmod(value,360),14,IVORY,digits,1,true)
	plaque(684,20,72,36)
	txt(720,46,"%03d°" % posmod(roundi(angle),360),22,GOLD,digits,1)
	line(720,56,720,68,GOLD,2.5)

func parts_panel():
	var f=g.f
	plaque(32,576,301,195)
	txt(49,606,"空速",15,DIM)
	txt(193,606,"高度",15,DIM)
	txt(49,645,"%03d" % roundi(f.speed*3.6),36,ALERT if f.stall>0 else IVORY,digits)
	txt(119,642,"km/h",15,DIM,digits)
	txt(193,645,"%d" % roundi(f.p.y),34,IVORY,digits)
	txt(307,642,"m",16,DIM,digits,2)
	txt(49,675,"油门  %3d%%" % roundi(100*f.power),16,IVORY)
	txt(193,675,"升降  %+.1f" % f.vel.y,16,IVORY)
	box(50,689,264,4,GRID)
	box(50,689,264*f.power,4,GOLD)
	for i in 3:
		var n:float = [f.gear,f.flaps,f.hook][i]
		var c:=GOOD if n>0.96 else (DIM if n<0.03 else GOLD)
		txt(49+91*i,725,["G 轮","F 襟翼","H 钩"][i]+(" ↓" if n>0.96 else (" ↑" if n<0.03 else " ·")),15,c,bold)
	txt(49,755,"燃油   %d%%" % roundi(f.fuel*100),15,DIM)
	txt(314,755,"失速线 %d km/h" % roundi(f.stall_speed()*3.6),14,DIM,regular,2)
	var row:=0
	for part in f.hp:
		if f.hp[part]>0.999: continue
		var y:=552-28*row
		box(32,y-21,164,26,PLATE)
		txt(44,y-1,g.war.DAMAGE[part],15,IVORY)
		txt(185,y-1,"%d%%" % roundi(f.hp[part]*100),15,ALERT if f.hp[part]<0.5 else GOLD,digits,2)
		row+=1

func stores():
	var f=g.f
	var w=g.war
	plaque(436,696,568,75)
	for i in 4:
		var k=["gun","rocket","bomb","torpedo"][i]
		var x:=452+i*139
		var sel:bool=w.weapon==k
		var c:=GOLD if sel else IVORY
		if f.ammo[k]<=0: c=ALERT
		if i>0: line(x-12,706,x-12,760,GRID)
		if sel: box(x-11,696,137,3,GOLD)
		txt(x,722,["左键   机炮","1   火箭","2   航弹","3   鱼雷"][i],15,c,bold)
		txt(x,755,str(f.ammo[k]),25,c,digits)
		if i==0:
			box(x+57,744,51,4,GRID)
			box(x+57,744,51*w.heat,4,ALERT if w.overheated else GOLD)
		else:
			txt(x+37,753,["","127 mm","250 kg","直航"][i],14,DIM)

func status_panel():
	var f=g.f
	var w=g.war
	var o=g.selected
	plaque(32,28,337,95)
	box(32,28,4,95,GOLD)
	txt(53,56,"着舰训练" if g.practice else "破晓行动      /      27",17,GOLD,bold)
	txt(350,56,"%02d:%02d" % [int(g.seconds/60),int(g.seconds)%60],17,DIM,digits,2)
	var task:="完成阻拦着舰并整备"
	if not g.practice: task="击沉敌方航空母舰" if not g.flagship.sinking else "返回曙光号，完成阻拦着舰"
	txt(53,85,task,18,IVORY,bold)
	txt(53,110,"击落 %02d    击沉 %02d    /    F1 操纵指南" % [f.aces,w.sinks],14,DIM)
	if o==null: return
	var ship:bool=o in g.ships
	var clr:=BLUE if o==g.home else ALERT
	plaque(1110,28,298,185 if ship else 125)
	box(1404,28,4,45,clr)
	txt(1127,56,o.label,18,clr,bold)
	txt(1389,56,distance_text(o.pos.distance_to(f.p)),17,IVORY,digits,2)
	line(1127,69,1388,69,GRID)
	if ship:
		var sections:=["bow","engine","magazine","stern","guns","aa","deck","bridge"]
		for i in 8:
			var part=sections[i]
			var value:float=o.parts[part]
			var x:=1128+(i%4)*67
			var y:=94+(i/4)*31
			var c:=ALERT if value<=0 else (GOLD if value<0.999 else GOOD)
			box(x,y-11,4,13,c)
			txt(x+9,y,o.CNAME[part],14,c)
			if value<=0: line(x+8,y-5,x+52,y-5,ALERT,2)
		txt(1127,155,"舱段进水",14,DIM)
		for i in 5:
			box(1201+i*37,143,32,13,GRID)
			var h:float=o.compartments[i]*13
			if h>0.2: box(1201+i*37,156-h,32,h,ALERT if h>10 else BLUE)
		txt(1127,192,"航速  %02d 节" % roundi(o.vel.length()*1.944),15,IVORY)
		txt(1389,192,"Tab   切换",14,DIM,regular,2)
	else:
		txt(1127,101,"高度  %d m       航速  %d km/h" % [roundi(o.pos.y),roundi(o.vel.length()*3.6)],16,IVORY)
		txt(1127,132,"提前量圆圈    /    Tab  切换目标",14,DIM)


func projection(point:Vector3) -> Vector2:
	if g.cam.is_position_behind(point): return Vector2(-2000,-2000)
	return g.cam.unproject_position(point)
func inside(point:Vector2) -> bool:
	return Rect2(40,76,1360,579).has_point(point)

func track(point:Vector3,color:Color,title:String,range_m:float,mode:int):
	var p:=projection(point)
	if not inside(p):
		if mode==0: return
		var dir:Vector3 = g.cam.basis.transposed()*(point-g.cam.position)
		var xy:=Vector2(dir.x,-dir.y)
		if dir.z>0: xy.y+=dir.z*0.62
		if xy.length_squared()<0.001: xy=Vector2.DOWN
		xy=xy.normalized()
		p=Vector2(720,392)+xy*minf(620/maxf(absf(xy.x),0.01),238/maxf(absf(xy.y),0.01))
		draw_colored_polygon(PackedVector2Array([p+xy*12,p-xy*9+xy.orthogonal()*7,p-xy*9-xy.orthogonal()*7]),color)
		if mode==2: txt(p.x,p.y+29,title+" "+distance_text(range_m),14,color,bold,1,true)
		return
	if mode==0:
		gem(p,5,INK,3.6)
		gem(p,5,color,1.8)
	elif mode==1:
		gem(p,9,color,1.7)
	else:
		for side in [-1,1]:
			for vside in [-1,1]:
				var x:float=p.x+side*16
				var y:float=p.y+vside*16
				line(x,y,x-side*8,y,color,2.4)
				line(x,y,x,y-vside*8,color,2.4)
		txt(p.x,p.y-28,title+"   "+distance_text(range_m),16,color,bold,1,true)

func markers():
	var f=g.f
	for o in g.ships+g.planes:
		var ship:bool=o in g.ships
		if (o.sinking if ship else o.dead): continue
		var distance:float = f.p.distance_to(o.pos)
		if o==g.home and distance<200: continue
		if o!=g.selected and distance>5500: continue
		var c:=BLUE if o==g.home else ALERT
		var focus:bool=o==g.selected
		var q:Vector3 = o.pos+Vector3.UP*(o.height+5 if ship else 0)
		track(q,c,o.label,distance,2 if focus else 0)
		if not ship and distance<1350 and focus:
			var dt:float=distance/810
			var lead:Vector3 = o.pos+(o.vel-f.vel)*dt+Vector3.UP*(4.905*dt*dt)
			var p:=projection(lead)
			if inside(p):
				if inside(projection(o.pos)): draw_line(projection(o.pos),p,Color("fff7de77"),1.0,true)
				ring(p,8,IVORY)
		if ship and focus and distance<3400 and o!=g.home and g.war.weapon=="torpedo":
			var time:=distance/26.0
			for i in 3:
				time=(o.pos+o.vel*time-f.p).length()/26.0
			var water:Vector3 = o.pos+o.vel*time+Vector3.UP*2
			var pred:=projection(water)
			if inside(pred):
				gem(pred,9,GOLD)
				txt(pred.x,pred.y+29,"鱼雷提前量",14,GOLD,regular,1,true)
	if g.navigate and f.state=="air":
		var diff:Vector3=f.p-g.home.pos
		if absf(diff.x)>240 or diff.z<145 or diff.z>2600 or absf(f.heading)>0.62:
			var waypoint:Vector3=g.home.pos+Vector3(0,136,1600)
			track(waypoint,GOOD,"进场点",f.p.distance_to(waypoint),2)
		else:
			for z in [1350,1000,700,470,290,166]:
				if diff.z<z+60: continue
				var height:float=17.55+(z-98)*0.079
				var center:Vector3=g.home.pos+Vector3(0,height,z)
				var a:=projection(center+Vector3.LEFT*10)
				var b:=projection(center+Vector3.RIGHT*10)
				if inside(a) and inside(b):
					line(a.x,a.y,a.x,a.y-7,GOOD,1.5)
					line(a.x,a.y,b.x,b.y,Color("8ceec77e"))
					line(b.x,b.y,b.x,b.y-7,GOOD,1.5)

func sight():
	var f=g.f
	if g.rear or f.state!="air": return
	var dest:Vector3=Basis(Vector3.UP,-f.target_h)*Basis(Vector3.RIGHT,f.target_p)*Vector3.FORWARD
	var pointer:=projection(f.p+dest*440)
	var p:=projection(f.p+g.war.gun_dir()*420)
	if not g.guidance:
		var clipped:=pointer.clamp(Vector2(156,104),Vector2(1284,654))
		ring(clipped,6,INK,3.9)
		ring(clipped,6,IVORY,2)
		if p.distance_to(clipped)>40: draw_line(p.lerp(clipped,0.08),p.lerp(clipped,0.93),Color("ffeebb6f"),1,true)
	for i in [0,1]:
		var c:=Color("09223394") if i==0 else GOLD
		var w:=3.8 if i==0 else 1.5
		ring(p,17,c,w)
		draw_circle(p,3 if i==0 else 1.6,c)
		for j in 4:
			var dir:=Vector2.RIGHT.rotated(j*PI/2)
			draw_line(p+dir*13,p+dir*24,c,w,true)
	if g.war.hit_time>0 and g.war.hit_time<0.5:
		for j in 4:
			var dir:=Vector2.RIGHT.rotated(j*PI/2+PI/4)
			draw_line(p+dir*21,p+dir*33,IVORY,2.8,true)
	if g.war.weapon=="bomb" or g.war.weapon=="rocket":
		var h:float=0
		if g.selected in g.ships: h=g.selected.height
		var impact:=projection(g.war.impact(h))
		if inside(impact):
			ring(impact,10,GOLD,1.8)
			line(impact.x-14,impact.y,impact.x+14,impact.y,GOLD,1.8)
			if g.war.weapon=="bomb":
				if p.distance_to(impact)>18: draw_line(p,impact,Color("ffbe5580"),1.5,true)
				txt(impact.x,impact.y+33,"航弹落点",14,GOLD,bold,1,true)
		elif g.war.weapon=="bomb": txt(720,538 if g.view==1 else 632,"↓  落点在下方，请俯冲或切换远视角",15,GOLD,bold,1,true)
	elif g.war.weapon=="torpedo":
		var fish:Vector3=g.war.impact()
		var d:Vector3=f.vel
		d.y=0
		var p1:=projection(fish)
		var p2:=projection(fish+d.normalized()*1450)
		if inside(p1) and inside(p2):
			draw_line(p1,p2,GOOD if g.war.fish_ok() else ALERT,2.2,true)
			gem(p1,8,IVORY)
		txt(720,538 if g.view==1 else 637,"可投放  /  入水后 170 m 解保" if g.war.fish_ok() else "需平飞  ·  高度 7–65 m  ·  速度 <414 km/h",16,GOOD if g.war.fish_ok() else GOLD,bold,1,true)

func landing():
	var f=g.f
	var diff:Vector3=f.p-g.home.pos
	var high:float=diff.y-17.55-maxf(0,(diff.z-98)*0.079)
	if diff.z>2700 or diff.z<120 or absf(diff.x)>330 or absf(f.heading)>0.64:
		txt(720,159,"绕到舰尾绿色进场点  /  高度 136 m  ·  向北 000° 对正",16,GOOD,bold,1,true)
		return
	plaque(445,129,550,76)
	txt(720,157,"中线 %+.1f m      下滑偏差 %+.1f m      下沉 %.1f m/s" % [diff.x,high,-f.vel.y],17,IVORY,bold,1)
	txt(720,186,"进场辅助已接通    /    Shift 复飞" if g.guidance else "目标空速 184 km/h   ·   G 轮   F 襟翼   H 尾钩   ·   L 辅助",16,GOOD if g.guidance else GOLD,regular,1)

func instruments():
	var f=g.f
	if f.flash>0:
		for i in 8:
			draw_rect(Rect2(6*i,6*i,1440-12*i,810-12*i),Color(1,0.17,0.04,(0.32-0.037*i)*f.flash),false,7)
	if g.show_info:
		compass()
		radar()
		parts_panel()
		status_panel()
		stores()
	if f.state=="air" and not g.rear:
		markers()
		sight()
		if g.navigate: landing()
	if f.message_time>0:
		txt(720,105,f.message,18,IVORY,bold,1,true)
	if g.war.hit_time>0:
		txt(720,239,g.war.last_hit,17,GOLD,bold,1,true)
	var tip:=""
	match f.state:
		"deck": tip="按住 Shift 推满油门，再按 B 松开轮刹" if f.brakes else "保持全油门，达到离舰速度后自动抬头"
		"rollout": tip="等待挂索   /   若漏索，按住 Shift 立即复飞"
		"wire": tip="第 %d 道索受力  ·  相对甲板速度 %.0f km/h" % [f.cable+1,f.ground_v*3.6]
		"parked": tip="已停稳   /   按 R 关车、维修并重新挂载"
		"service":
			tip=("检查机体及修复" if f.timer>5 else "拖回起飞位并补充挂载")+"    %.1f s" % f.timer
			box(489,585 if g.view==1 else 678,462,4,GRID)
			box(489,585 if g.view==1 else 678,462*(1-f.timer/10),4,GOOD)
		"air":
			if f.stall>0.15: tip="失速警告   /   压低机头，推满油门"
			elif f.p.y<18 and f.vel.y< -1.8: tip="高度过低  /  拉起"
			elif f.since_launch<10 and not g.navigate: tip="G 收轮    F 收襟翼    鼠标指向飞行    X 改平"
			elif g.rear: tip="后视"
	if not tip.is_empty():
		var top:=547 if g.view==1 and not g.rear else 644
		plaque(474,top,492,36)
		txt(720,top+25,tip,17,ALERT if f.stall>0.15 else GOLD,bold,1)
