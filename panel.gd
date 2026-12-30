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
const Ops=preload("res://operations.gd")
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
# Reassigned keys and device labels vary in width. Keep them within the
# original instrument, button or column at every canvas resolution.
func fit(x:float,y:float,width:float,s:String,sz:int=16,c:Color=IVORY,font:Font=regular,align:=0,edge:=false):
	if s.is_empty():return
	var measured:=font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x
	if measured>width:
		sz=maxi(12,floori(width*sz/measured))
		if font.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x>width:
			var lo:=0
			var hi:=s.length()
			while lo<hi:
				var mid:=ceili((lo+hi)*0.5)
				if font.get_string_size(s.left(mid)+"…",HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x<=width:lo=mid
				else:hi=mid-1
			s=s.left(lo)+"…"
	txt(x,y,s,sz,c,font,align,edge)

func key(action:String)->String:
	return g.keys.hint(action)

func pair(first:String,second:String)->String:
	return key(first)+" / "+key(second)

func throttle_key()->String:
	return key("boost" if g.keys.classic else "throttle_up")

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
	if i==8: return Rect2(1160,49,210,52)
	if i==6 and g.mode=="pause": return Rect2(753,101,231,56)
	if i==7: return Rect2(783,49,364,52)
	if g.mode=="hangar":
		if i==12: return Rect2(525,627,325,51)
		if i==11: return Rect2(525,567,325,51)
		if i in [9,10]: return Rect2(525,430+(i-9)*63,325,55)
		return Rect2(82,430+i*47,425,42)
	if g.mode=="pause": return Rect2(152,513+i*61,342,48)
	return Rect2(497,510+i*64,446,52)
func button_at(p:Vector2) -> int:
	if g.mode=="pause" and button_rect(6).has_point(p): return 6
	if g.mode=="hangar" and button_rect(8).has_point(p): return 8
	if g.mode=="hangar" and button_rect(7).has_point(p): return 7
	if g.mode=="hangar":
		for i in [9,10,11,12]:
			if button_rect(i).has_point(p): return i
	for i in (7 if g.mode=="hangar" else (2 if g.mode in ["clear","lost","reserve","victory"] else 3)):
		if button_rect(i).has_point(p): return i
	return -1
func button(i:int,title:String,key:String):
	var r:=button_rect(i)
	var hover:=i==hovered
	var primary:bool=i==0 and not g.pilot.menu_active
	var c := INK if primary or hover else IVORY
	draw_rect(r,Color("ffda88") if hover else (GOLD if primary else Color("112b3ad9")))
	if i>0 and not hover: draw_rect(r,GRID,false,1)
	var y:=r.position.y+r.size.y*0.5
	var x:=r.position.x
	txt(x+22,y+7,title,19,c,bold)
	fit(r.end.x-43,y+6,72 if i in [9,10] else (104 if i<5 else 89),key,16,c,digits,2)
	line(r.end.x-28,y-5,r.end.x-22,y,c,2)
	line(r.end.x-22,y,r.end.x-28,y+5,c,2)

func _draw():
	draws+=1
	if g==null or not g.f: return
	if g.mode=="flying" and g.f.state=="service" and (g.online==null or not g.online.active or g.online.state.winner<0):
		draw_rect(get_viewport_rect(),Color.BLACK)
		return
	hovered=g.pilot.cursor if g.pilot.menu_active else button_at(get_local_mouse_position())
	match g.mode:
		"hangar": hangar()
		"chart": g.chart.draw(self)
		"pause": manual()
		"clear","lost","reserve","victory": result()
		"flying":
			if g.online!=null and g.online.active:
				if g.f.state not in ["dead","queued"] and g.online.state.winner<0: instruments()
				g.online.draw_overlay(self)
			else:
				instruments()
				if g.school.active: g.school.draw(self)
		"controls": g.controls.draw(self)
		"crash": crash_view()

func crash_view():
	box(0,0,1440,46,Color("04111be0"))
	box(0,752,1440,58,Color("04111be0"))
	var impacted:bool=g.crash.impact_time>=0
	txt(60,30,"飞行记录   /   "+g.ops.title,16,DIM,bold)
	txt(1380,30,g.carrier_name()+"   ·   "+("日军航空队" if g.japanese else "美军航空队"),16,DIM,regular,2)
	txt(60,789,g.crash.report if impacted else g.f.reason+"   /   失去控制",19,GOLD,bold)
	if g.hints.visible:
		fit(1380,788,290,g.hints.prefix("accept")+("查看战报" if impacted else ("快进中" if g.crash.accelerating else "快进")),16,IVORY,regular,2)

func settings_link():
	var key:=8 if g.mode=="hangar" else 6
	var r:=button_rect(key)
	var hot:=hovered==key
	draw_rect(r,GOLD if hot else Color("0a2131ed"))
	draw_rect(r,GRID,false,1)
	txt(r.position.x+21,r.get_center().y+6,"操纵设置",18,INK if hot else IVORY,bold)
	fit(r.end.x-20,r.get_center().y+6,91,g.keys.hint("settings"),16,INK if hot else GOLD,digits,2)

func faction():
	var r:=button_rect(7)
	var hot:=hovered==7
	draw_rect(r,GOLD if hot else Color("0a2131ed"))
	draw_rect(r,GRID,false,1)
	var center:=r.position+Vector2(29,26)
	draw_circle(center,14,IVORY)
	if g.japanese:
		draw_circle(center,8.5,Color("ba3544"))
	else:
		draw_circle(center,13,Color("204168"))
		var star:=PackedVector2Array()
		for i in 10: star.append(center+Vector2.UP.rotated(i*PI/5.0)*(11.5 if i%2==0 else 5.0))
		draw_colored_polygon(star,IVORY)
	txt(r.position.x+54,r.position.y+33,("日军" if g.japanese else "美军")+"  /  "+g.carrier_name(),18,INK if hot else IVORY,bold)
	fit(r.end.x-18,r.position.y+32,137,"切换   "+key("side"),16,INK if hot else GOLD,regular,2)

func insignia(x:float,y:float,rating:int,r:=9.0,base:=DIM):
	for k in 3:
		var star:=PackedVector2Array()
		for i in 10: star.append(Vector2(x+k*r*2.72,y)+Vector2.UP.rotated(i*PI/5.0)*r*(1.0 if i%2==0 else 0.47))
		draw_colored_polygon(star,GOLD if k<rating else Color(base,0.32))

func hangar():
	draw_texture_rect(gradient,Rect2(0,0,1050,810),false)
	badge(136,78)
	faction()
	settings_link()
	txt(218,84,"CARRIER AIR GROUP   /   "+("IJN" if g.japanese else "USN"),16,IVORY,digits)
	txt(79,191,"碧 海 归 航",69,IVORY,bold)
	txt(85,235,"B L U E    W A K E",30,GOLD,digits)
	line(85,267,505,267,GRID)
	var codes:=Ops.IDS+["training"]
	var idx:=hovered if hovered>=0 and hovered<codes.size() else 0
	var code:String=Ops.LAND[hovered-9] if hovered in [9,10] else codes[idx]
	txt(85,303,"飞行教学   /   高空训练" if hovered==12 else "1945   /   西太平洋   ·   任务简报",17,GOLD,bold)
	var brief:String=Ops.BRIEF[code]
	var note:="起落架和襟翼已放下。自动着陆会放钩，手动着舰需自行放钩。" if code=="training" else "每关 3 架飞机，完成目标即可获胜，返舰自选。"
	if code in Ops.LAND:
		note="限时 32 分钟，3 架飞机。占稳九区 90 秒，防止敌军反扑。"
		if g.japanese:
			brief="支援"+Ops.NAMES[code]+"守军，掩护反攻，夺回机场"
			note="限时 32 分钟，3 架飞机。阻止美军占稳九区，守住最后据点。"
	if hovered==11:
		brief="航母决战或机场空战，双方各四架，AI 补位"
		note="输入服务器地址和房间口令加入。"
	elif hovered==12:
		brief="手飞练习，完成筋斗、轴滚和桶滚"
		note="%s / %s 选课，%s 看演示，%s 自己练习。"%[pair("lesson1","lesson2"),key("lesson3"),key("demo"),key("retry")]
	fit(85,344,690,brief,21,IVORY,bold)
	fit(85,382,690,note,16,DIM)
	for i in codes.size():
		var title:String=Ops.NAMES[codes[i]]
		if codes[i]!="training": title+="   ·   "+["对舰","防空","护航","侦察","海战"][i]
		button(i,title,key("training" if i==5 else "mission"+str(i+1)))
		var n:int=g.records.get(g.record_id(codes[i]),0)
		if n>0:
			var color:=INK if (i==0 and not g.pilot.menu_active) or hovered==i else GOLD
			for k in n: gem(Vector2(337+k*16,button_rect(i).get_center().y),4.2,color,2.4)
	plaque(521,392,333,166,Color("071d29e8"))
	txt(541,419,"岛屿战役    /    "+("阵地防御" if g.japanese else "登陆支援"),16,GOLD,bold)
	for j in 2:
		var campaign:String=Ops.LAND[j]
		button(9+j,Ops.NAMES[campaign]+"   ·   "+("二月" if j==0 else "四月"),key("mission"+str(j+6)))
		for k in g.records.get(g.record_id(campaign),0):
			gem(Vector2(729+k*14,button_rect(9+j).get_center().y),4,INK if hovered==9+j else GOLD,2)
	button(11,"联机对战   ·   4 对 4",key("online"))
	button(12,"飞行教学   ·   空中特技",key("school"))
	button(6,"结束游戏","" if key("exit")=="未绑定" else key("exit"))
	fit(84,785,735,key("sound")+"  "+("开启声音" if g.sound.muted else "关闭声音")+"     /     "+key("settings")+" 操纵设置     /     "+key("quality")+" 画质",15,DIM)
	plaque(873,631,497,116,Color("081c2be3"))
	box(873,631,4,116,GOLD)
	txt(1347,664,str(ProjectSettings.get_setting("application/config/version","")),14,DIM,digits,2)
	if hovered==12:
		txt(896,664,"手飞操纵    /    空中特技",17,GOLD,bold)
		fit(896,697,449,"%s 俯仰，%s 滚转，%s 踩舵。"%[pair("pitch_up","pitch_down"),pair("roll_left","roll_right"),pair("yaw_left","yaw_right")],17,IVORY)
		fit(896,727,449,"鼠标移杆，%s 回中。普通任务中按 %s 切换驾驶。"%[key("level"),key("mode")],15,DIM)
		return
	if hovered==11:
		txt(896,664,"多人对战    /    海空战区",17,GOLD,bold)
		txt(896,697,"击沉敌方航母，或从陆地机场起飞争夺制空权。",17,IVORY)
		txt(896,727,"损失后 10 秒补机    ·    安全降落后 1 秒换机",15,DIM)
		return
	txt(896,664,"飞行提示    /    "+Ops.NAMES[code],17,GOLD,bold)
	fit(896,697,449,g.ops.briefing_hint(code),17,IVORY)
	txt(896,727,"额外目标    "+Ops.BONUS[code],15,DIM)

func manual():
	box(0,0,1440,810,Color("02122096"))
	plaque(94,70,1252,670,Color("091d2bf8"))
	box(94,70,1252,4,GOLD)
	txt(152,146,"飞行暂停",36,IVORY,bold)
	txt(153,181,"FLIGHT MANUAL    /    27",16,GOLD,digits)
	txt(153,246,"飞 行 教 学" if g.school.active else ("起 飞 程 序" if g.f.state=="deck" else "返 航 程 序"),19,BLUE,bold)
	var notes = [
		"01   "+key("nav")+" 仅导航，"+key("ils")+" 自动着陆待命",
		"02   从南侧对正 000°，向 136 米高的门飞",
		"03   减速至 210–250 km/h，保持平翼",
		"04   接管后自动放轮、襟翼和钩",
		"05   再按 "+key("ils")+" 或动杆接手，加油复飞"]
	if g.f.state=="deck":
		notes=[
			"01   保持襟翼放下，"+throttle_key()+" 加至全油门",
			"02   "+key("brake")+" 松轮刹，留意滑跑进度",
			"03   显示可拉杆时，"+key("pitch_up")+" 抬头起飞",
			"04   离地后松杆，"+key("gear")+" 收轮",
			"05   速度稳定后 "+key("flaps")+" 收襟翼"]
	var lessons:=pair("lesson1","lesson2")+" / "+key("lesson3")
	if g.school.active:
		notes=["01   "+lessons+" 切换课程","02   "+key("retry")+" 重练当前动作","03   "+key("level")+" 将鼠标杆回中","04   %s 切换视角，%s 放大"%[key("view"),key("zoom")],"05   飞行中按 "+key("lesson_exit")+" 返回机库"]
	for i in notes.size(): fit(153,289+38*i,374,notes[i],16,IVORY)
	button(0,"继续飞行",key("back"))
	button(1,"重练当前动作" if g.school.active else ("结算胜利" if g.ops.stars>0 else "重新开始本关"),key("restart"))
	button(2,"返回主界面",key("hangar"))
	line(553,120,553,688,GRID)
	txt(610,146,"操纵与火控",23,IVORY,bold)
	settings_link()
	fit(1283,146,269,key("quality")+"   画质 · "+("轻量" if g.low_spec else "标准"),15,DIM,regular,2)
	var keys:=[
		[pair("pitch_up","pitch_down"),"拉杆 / 推杆",pair("roll_left","roll_right"),"向左 / 向右滚转"],
		[pair("yaw_left","yaw_right"),"左右方向舵",pair("throttle_up","throttle_down"),"增减油门"],
		[key("level"),"鼠标杆回中" if g.school.active else "自动改平",key("brake"),"轮刹开关 / 空中减速"],
		[pair("zoom","view"),"放大 / 切换视角",key("rear"),"按住后视"]]
	if g.school.active:
		keys.append_array([[lessons,"切换课程",key("retry"),"重新练习"],
			[key("demo"),"教练演示",key("demo_pause"),"暂停演示"],
			[key("lesson_pause"),"暂停",key("lesson_exit"),"飞行中返回机库"]])
	else:
		var cycle:=pair("prev_weapon","next_weapon")
		if g.keys.slot("prev_weapon",1)==-4 and g.keys.slot("next_weapon",1)==-5:
			cycle="滚轮 ↑↓" if g.keys.slot("prev_weapon",0)==0 and g.keys.slot("next_weapon",0)==0 else cycle+" · 滚轮"
		keys.append_array([
			[key("mode"),"切换驾驶方式",pair("gear","flaps")+" / "+key("hook"),"起落架 / 襟翼 / 尾钩"],
			[key("shoot"),"发射当前武器",key("aim"),"切换光学瞄准"],
			[key("gunsight"),"选择机炮",key("drop"),"快投上次所选挂载"],
			[cycle,"上一个 / 下一个武器",key("target"),"切换目标"],
			[pair("rocket","bomb")+" / "+key("torpedo"),"火箭 / 航弹 / 鱼雷",key("loadout"),"甲板上更换挂载"],
			[key("assist"),"光学辅助",pair("sight_minus","sight_plus"),"座舱调表"],
			[key("ils"),"自动着陆开关",key("nav"),"返航导航"],
			[key("info"),"精简仪表",key("sound"),"声音开关"],
			[key("chart"),"作战图 / 派遣",throttle_key(),"全油门" if g.keys.classic else "按住加至全油门"]])
	for i in keys.size():
		var y:=184+i*32
		for j in 2:
			var x:=612+344*j
			fit(x,y,132,keys[i][j*2],16,GOLD,bold)
			fit(x+141,y,187,keys[i][j*2+1],16,IVORY)
		line(610,y+14,1283,y+14,GRID)
	if g.school.active:
		fit(611,630,668,"白圈显示鼠标杆位置，金点显示实际舵面偏转。%s 让鼠标杆回中。"%key("level"),16,DIM)
		fit(611,665,668,"教练按默认 80%% 键盘灵敏度演示。实战中按 %s 切换驾驶。"%key("mode"),16,DIM)
		return
	fit(611,630,668,g.land.rule_text()+" 炸毁掩体可打开射界。" if g.land!=null else "鱼雷在 7–65 米高度平投，速度低于 414 km/h。入水后航行 170 米解保。",16,DIM)
	fit(611,665,668,key("chart")+(" 打开陆战图，指挥步兵、坦克、舰炮、护航、召回或空袭。" if g.land!=null else " 打开作战图，派遣巡逻、护航、侦察、打击或召回。"),16,DIM)

func result():
	var win:bool=g.mode in ["clear","victory"]
	var spare:bool=g.mode=="reserve"
	var offer:bool=g.mode=="victory"
	var accent:Color=GOOD if win else (GOLD if spare else ALERT)
	box(0,0,1440,810,Color("06152597"))
	plaque(368,116,704,570,Color("081d2bf5"))
	box(368,116,704,4,accent)
	txt(720,165,g.ops.title+"     /     "+g.carrier_name(),17,DIM,bold,1)
	if win: insignia(666,211,g.ops.stars,20)
	else: badge(720,208)
	var title:="任务失败"
	if win: title="着舰合格" if g.practice else "任务胜利"
	elif spare: title="本机损失，尚有 %d 架备用机"%g.reserves
	txt(720,265,title,34,IVORY,bold,1)
	if offer:
		var outcome:="战果已保存"
		if g.land!=null:
			outcome=("守住 %d 处，失守 %d 处"%[g.land.results.count("held"),g.land.results.count("lost")]) if g.japanese else "已控制全岛九处据点"
		fit(720,301,646,outcome+"。可直接结算，或继续飞回母舰。",18,IVORY,regular,1)
		txt(720,332,"挂索停稳且接地下沉率不超过 3.8 m/s，可再获一星。",16,GOLD,regular,1)
	elif win:
		var record:="刷新纪录    /    " if g.ops.best_updated else ""
		txt(720,300,record+("着舰训练通过" if g.practice else "作战目标达成")+"    /    "+("轻着舰达成" if g.ops.landing_star else "未获轻着舰星"),17,IVORY,regular,1)
		txt(720,331,"额外目标    "+g.ops.BONUS[g.ops.id]+("    ✓" if g.ops.bonus_earned else "    未达成"),16,GOOD if g.ops.bonus_earned else DIM,regular,1)
	else:
		var report:String=g.f.reason
		if not g.crash.report.is_empty() and not g.f.mission_failed: report+="    /    "+g.crash.report
		fit(720,302,646,report,17,accent,regular,1)
		if spare: txt(720,332,"从移动母舰重新起飞，保留战果、友军和战场进度。",16,IVORY,regular,1)
		elif not g.practice and not g.f.mission_failed: txt(720,332,"备用机已耗尽",16,ALERT,regular,1)
	line(423,357,1017,357,GRID)
	for i in 5:
		var val=[g.f.aces,g.wing.kills,g.war.sinks,g.f.recoveries,int(g.seconds)][i]
		txt(476+i*122,411,str(val),30,IVORY,digits,1)
		txt(476+i*122,441,["个人击落","友机击落","合计击沉","着舰","用时 / 秒"][i],15,DIM,regular,1)
	if offer:
		button(0,"直接结算",key("accept"))
		button(1,"继续返舰",key("restart"))
	else:
		button(0,"驾驶备用机继续" if spare else "重新开始本关",key("accept"))
		button(1,"返回主界面",key("back"))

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
		if not g.ops.visible_target(obj): continue
		var world:Vector3=obj.pos-f.p
		var loc:=Vector2(world.x,world.z).rotated(-f.heading)*90/op_range
		var friend:bool=is_ship and obj.friendly
		var point:=mid+loc.limit_length(90)
		if loc.length()>90 and obj!=g.selected and obj!=g.home: continue
		var color:=BLUE if friend else ALERT
		if is_ship:
			var direction:=Vector2(-obj.course.z.x,-obj.course.z.z).rotated(-f.heading)
			draw_line(point-direction*3,point+direction*4,color,4,true)
			if obj==g.home: ring(point,7,BLUE,1.2)
		else:
			gem(point,4.6,ALERT,2)
		if obj==g.selected: ring(point,9.5,GOLD,1)
	for unit in g.allies:
		if unit.dead or unit.gone or unit.staged: continue
		var rel:Vector3=unit.pos-f.p
		var q:=Vector2(rel.x,rel.z).rotated(-f.heading)*90/op_range
		if q.length()<=90:
			gem(mid+q,4.2,BLUE,1.7)
			if unit.vip: gem(mid+q,7,BLUE,1.1)
	if not g.ops.contact:
		var to_zone:Vector3=g.ops.search_point-f.p
		var delta:Vector2=Vector2(to_zone.x,to_zone.z).rotated(-f.heading)*90/op_range
		ring(mid+delta.limit_length(83),10,GOLD)
	if g.navigate:
		var dest:Vector3=g.approach.point()-f.p
		var dp:=mid+(Vector2(dest.x,dest.z).rotated(-f.heading)*90/op_range).limit_length(90)
		gem(dp,6,GOOD)
	if g.land!=null and not g.ops.done:
		for i in g.land.zones.size():
			var rel:Vector3=g.land.zones[i]-f.p
			var pin:=Vector2(rel.x,rel.z).rotated(-f.heading)*90/op_range
			if pin.length()<87:
				var tone:=BLUE if g.land.owners[i]!=g.japanese else ALERT
				if i==4:box(mid.x+pin.x-4,mid.y+pin.y-4,8,8,tone)
				else:draw_circle(mid+pin,3,tone)
		var goal:Vector3=g.land.locked-f.p
		var land_mark:=Vector2(goal.x,goal.z).rotated(-f.heading)*90/op_range
		gem(mid+land_mark.limit_length(89),7,GOLD,2.4)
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

# Stack the left instruments from the bottom up. Leave a full damage
# stack clear of the radio even when the optic needs both lines.
const STORES_TOP := 722
const AIR_DATA_TOP := STORES_TOP-195-8
const OPTICS_TOP := AIR_DATA_TOP-57-8

func parts_panel():
	var f=g.f
	var top:=AIR_DATA_TOP
	plaque(32,top,301,195)
	txt(49,top+30,"空速",15,DIM)
	txt(193,top+30,"高度",15,DIM)
	txt(49,top+69,"%03d" % roundi(f.speed*3.6),36,ALERT if f.stall>0.15 else IVORY,digits)
	txt(119,top+66,"km/h",15,DIM,digits)
	txt(193,top+69,"%d" % roundi(f.p.y),34,IVORY,digits)
	txt(307,top+66,"m",16,DIM,digits,2)
	txt(49,top+99,"油门  %3d%%" % roundi(100*f.power),16,IVORY)
	txt(193,top+99,"升降  %+.1f" % f.vel.y,16,IVORY)
	box(50,top+113,264,4,GRID)
	box(50,top+113,264*f.power,4,GOLD)
	for i in 3:
		var n:float = [f.gear,f.flaps,f.hook][i]
		var c:=GOOD if n>0.96 else (DIM if n<0.03 else GOLD)
		var part_name:String=["轮","襟翼","钩"][i]+(" ↓" if n>0.96 else (" ↑" if n<0.03 else " ·"))
		var heading:String=g.hints.prefix(["gear","flaps","hook"][i])+part_name
		if bold.get_string_size(heading,HORIZONTAL_ALIGNMENT_LEFT,-1,12).x>85:heading=part_name
		fit(49+91*i,top+149,85,heading,15,c,bold)
	txt(49,top+179,"燃油   %d%%" % roundi(f.fuel*100),15,DIM)
	txt(314,top+179,"失速线 %d km/h" % roundi(f.stall_speed()*3.6),14,DIM,regular,2)
	var base:=OPTICS_TOP if g.view==1 and not g.rear and f.state=="air" else AIR_DATA_TOP
	var row:=0
	for part in f.hp:
		if f.hp[part]>0.999: continue
		var y:=base-13-28*row
		box(32,y-21,164,26,PLATE)
		txt(44,y-1,g.war.DAMAGE[part],15,IVORY)
		txt(185,y-1,"%d%%" % roundi(f.hp[part]*100),15,ALERT if f.hp[part]<0.5 else GOLD,digits,2)
		row+=1

# Pictograms in local coordinates. The differing profiles and angles stay
# legible when scaled down, including on an empty or unavailable station.
func weapon_icon(i:int,center:Vector2,c:Color):
	match i:
		0: # Cannon receiver, drum, cooling jacket and muzzle
			draw_set_transform(center,-0.19)
			box(-23,-4,5,7,c)
			box(-19,-6,18,11,c)
			box(-2,-4,14,6,c)
			box(12,-2.5,10,3,c)
			box(21,-4,5,6,c)
			for x in [1,5,9]:box(x,-2,2,2,INK)
			draw_circle(Vector2(-11,6),5.5,c,true,-1,true)
			draw_circle(Vector2(-11,6),2.4,INK,true,-1,true)
		1: # Pointed rocket with an exhaust plume
			draw_set_transform(center,-0.44)
			draw_colored_polygon(PackedVector2Array([Vector2(-14,-3),Vector2(10,-3),Vector2(15,-2),Vector2(21,0),Vector2(15,2),Vector2(10,3),Vector2(-14,3)]),c)
			for s in [-1,1]:
				draw_colored_polygon(PackedVector2Array([Vector2(-15,s*2),Vector2(-15,s*8),Vector2(-11,s*8),Vector2(-4,s*2)]),c)
			box(7,-3,1.5,6,INK)
			draw_colored_polygon(PackedVector2Array([Vector2(-17,-2.5),Vector2(-25,0),Vector2(-17,2.5)]),c)
		2: # Bomb with a broad casing and boxed tail
			draw_set_transform(center,0.41)
			draw_colored_polygon(PackedVector2Array([Vector2(-15,-2),Vector2(-6,-7),Vector2(7,-7),Vector2(7,7),Vector2(-6,7),Vector2(-15,2)]),c)
			draw_circle(Vector2(7,0),7,c,true,-1,true)
			box(13,-1.5,4,3,c)
			box(6,-7,1.5,14,INK)
			draw_colored_polygon(PackedVector2Array([Vector2(-19,-7),Vector2(-15,-7),Vector2(-11,0),Vector2(-15,7),Vector2(-19,7)]),c)
		3: # Blunt torpedo, tail planes and screw
			draw_set_transform(center)
			box(-10,-5,27,10,c)
			draw_circle(Vector2(17,0),5,c,true,-1,true)
			box(10,-5,1.5,10,INK)
			draw_colored_polygon(PackedVector2Array([Vector2(-21,-1),Vector2(-10,-5),Vector2(-10,5),Vector2(-21,1)]),c)
			box(-18,-8,4,16,c)
			line(-23,-4,-21,4,c,2.5)
	draw_set_transform(Vector2.ZERO)

func stores():
	var opt=g.cockpit.sight
	var selected:int=opt.selected(g)
	var x:=32
	plaque(x,STORES_TOP,301,64)
	for i in 4:
		var k:String=opt.MODES[i]
		var count:int=g.f.ammo[k]
		var capacity:int=g.ammo_max[k]
		var width:=85 if i==0 else 72
		var mid:=x+width*0.5
		var c:=GOLD if selected==i else (IVORY if capacity>0 else Color(DIM,0.62))
		if i>0:box(x,STORES_TOP+8,1,48,GRID)
		if selected==i:
			box(x,STORES_TOP,width,64,Color(GOLD,0.12))
			box(x,STORES_TOP,width,3,GOLD)
		weapon_icon(i,Vector2(mid,STORES_TOP+19),c)
		var empty:=count==0 and capacity>0
		fit(mid,STORES_TOP+53,width-6,"%d/%d"%[count,capacity],19,ALERT if empty else c,digits,1)
		if i==0:
			box(x+8,STORES_TOP+58,width-16,3,GRID)
			box(x+8,STORES_TOP+58,(width-16)*clampf(g.war.heat,0,1),3,ALERT if g.war.overheated else GOLD)
		x+=width

func status_panel():
	if g.online!=null and g.online.active:
		g.online.draw_status(self)
		return
	var f=g.f
	var w=g.war
	var o=g.selected
	plaque(32,28,337,95)
	box(32,28,4,95,GOLD)
	txt(53,56,g.ops.title,17,GOLD,bold)
	if not g.practice:
		var stock:="已获胜" if g.ops.stars>0 else ("备用机 × %d"%g.reserves if g.reserves>0 else "最后一架")
		txt(260,56,stock,15,GOOD if g.ops.stars>0 else (IVORY if g.reserves>0 else ALERT),bold,2)
	var shown:=int(g.seconds)
	txt(350,56,"%02d:%02d" % [int(shown/60),shown%60],17,GOLD if g.land!=null else DIM,digits,2)
	var objective:String=g.ops.objective()
	fit(53,85,302,objective,17,IVORY,bold)
	var score:="击落 %02d   合计击沉 %02d"%[f.aces,w.sinks]
	if g.land!=null:
		var secured:String="我方 %d/9"%g.land.owners.count(not g.japanese)
		score=secured+"   歼敌 %02d   易手 %d"%[g.land.knocked_out,g.land.flips]
	var shortcut:String=g.hints.key("pause" if g.practice else "chart")
	if not shortcut.is_empty():
		score+="   /   "+shortcut+(" 操纵指南" if g.practice else (" 陆战图" if g.land!=null else " 战术图"))
	fit(53,110,299,score,14,DIM)
	if not g.practice:
		plaque(32,128,337,36)
		if g.land!=null:
			var cd:int=ceili(g.land.fire_cd)
			var alt:float=f.p.y-maxf(0,g.land.terrain.height_at(f.p))
			txt(53,152,("舰炮  就绪" if cd==0 else "舰炮  %d s"%cd)+"   /   离地 %d m   /   友机 %d"%[roundi(alt),g.airborne_allies()],15,BLUE,bold)
		else: txt(53,152,"在空 %d   /   待命战斗机 %d   攻击机 %d" % [g.airborne_allies(),g.wing.fighters,g.wing.bombers],15,BLUE,bold)
		if g.ops.radio_left>0 and not g.ops.messages.is_empty():
			var msg:String=g.ops.messages[-1]
			var sz:=15
			while sz>12 and regular.get_string_size(msg,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x>451: sz-=1
			var width:=minf(500,maxf(337,regular.get_string_size(msg,HORIZONTAL_ALIGNMENT_LEFT,-1,sz).x+30))
			plaque(32,172,width,42)
			box(32,172,3,42,ALERT if "警报" in msg or "鱼雷" in msg else BLUE)
			fit(47,199,width-30,msg,sz,IVORY)
	if g.field!=null and not g.ops.done:
		var base_color:=GOOD if g.field.usable() else (GOLD if not g.field.operational() else ALERT)
		plaque(32,220,337,32)
		box(32,220,3,32,base_color)
		fit(48,242,306,g.field.label+"   /   "+g.field.status(),15,base_color,bold)
	if g.field!=null and o==g.home and f.runway:
		plaque(1100,28,305,84)
		txt(1117,56,g.field.label,17,BLUE,bold)
		txt(1387,56,distance_text(f.p.distance_to(g.field.center)),16,IVORY,digits,2)
		fit(1117,95,266,g.field.status(),16,IVORY,bold)
		return
	if not g.ops.visible_target(o): return
	if g.land!=null and o==g.land:
		plaque(1100,28,305,108 if g.hints.visible else 83)
		var a:Vector3=g.land.locked
		fit(1117,56,186,"地面目标  /  "+g.land.sector(),17,GOLD,bold)
		txt(1387,56,distance_text(a.distance_to(f.p)),16,IVORY,digits,2)
		line(1117,68,1386,68,GRID)
		fit(1117,95,266,g.land.status_line(),16,IVORY,bold)
		if g.hints.visible:fit(1117,120,266,g.hints.prefix("chart")+"地面调度    /    "+g.hints.prefix("target")+"切换",14,DIM)
		return
	var ship:bool=o in g.ships
	var clr:=BLUE if ship and o.friendly else ALERT
	plaque(1110,28,298,185 if ship else (125 if g.hints.visible else 91))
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
		if not g.hints.key("target").is_empty():fit(1389,192,135,g.hints.prefix("target")+"切换",14,DIM,regular,2)
	else:
		txt(1127,101,"高度  %d m       航速  %d km/h" % [roundi(o.pos.y),roundi(o.vel.length()*3.6)],16,IVORY)
		if g.hints.visible:fit(1127,132,262,"提前量圆圈    /    "+g.hints.prefix("target")+"切换目标",14,DIM)


func projection(point:Vector3) -> Vector2:
	var rendered:Vector3=g.to_global(point)
	if g.cam.is_position_behind(rendered): return Vector2(-2000,-2000)
	return g.cam.unproject_position(rendered)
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
	var torpedo:bool=g.cockpit.sight.selected(g)==3
	if g.land!=null and not g.ops.done and not g.navigate:
		var at:Vector3=g.land.locked
		track(at,GOLD,g.land.sector() if not g.land.pending else "标定点",f.p.distance_to(at),2)
		for ground in g.land._near(f.p,1050):
			if ground.dead or ground.kind=="rifle" or ground.pos.distance_to(f.p)>1050: continue
			var screen:=projection(ground.aim_point())
			if not inside(screen): continue
			gem(screen,6,BLUE if ground.friendly else ALERT,1.9)
			if ground.kind=="aa" and not ground.friendly: txt(screen.x,screen.y-12,"高炮",13,ALERT,bold,1,true)
	for o in g.ships+g.planes:
		var ship:bool=o in g.ships
		if not g.ops.visible_target(o): continue
		var distance:float = f.p.distance_to(o.pos)
		if o==g.home and f.runway and g.field!=null:
			var range_m:float=f.p.distance_to(g.field.center)
			if range_m>210:track(g.field.center,BLUE,g.field.label,range_m,2)
			continue
		if o==g.home and distance<200: continue
		if o!=g.selected and distance>5500: continue
		var c:=BLUE if ship and o.friendly else ALERT
		var focus:bool=o==g.selected
		var q:Vector3 = o.pos+Vector3.UP*(o.height+5 if ship else 0)
		track(q,c,o.label,distance,2 if focus else 0)
		if g.view!=1 and not ship and distance<1350 and focus:
			var dt:float=distance/810
			var lead:Vector3 = o.pos+(o.vel-f.vel)*dt+Vector3.UP*(4.905*dt*dt)
			var p:=projection(lead)
			if inside(p):
				if inside(projection(o.pos)): draw_line(projection(o.pos),p,Color("fff7de77"),1.0,true)
				ring(p,8,IVORY)
		if g.view!=1 and ship and focus and distance<3400 and not o.friendly and torpedo:
			var time:=distance/26.0
			for i in 3:
				time=(o.pos+o.vel*time-f.p).length()/26.0
			var water:Vector3 = o.pos+o.vel*time+Vector3.UP*2
			var pred:=projection(water)
			if inside(pred):
				gem(pred,9,GOLD)
				txt(pred.x,pred.y+29,"鱼雷提前量",14,GOLD,regular,1,true)
	for a in g.allies:
		if a.staged or a.gone or a.dead: continue
		var pt:=projection(a.pos)
		var range_m:float=f.p.distance_to(a.pos)
		if not inside(pt):
			if a.vip and not g.ops.done and not g.navigate: track(a.pos,BLUE,a.label,range_m,1)
			continue
		gem(pt,6,INK,3.7)
		gem(pt,6,BLUE,2)
		if a.vip:
			gem(pt,11,BLUE,1.7)
			if not g.navigate: txt(pt.x,pt.y+32,a.label+" "+distance_text(range_m),14,BLUE,bold,1,true)
	if not g.ops.contact and not g.navigate:
		track(g.ops.search_point,GOLD,"搜索海域",f.p.distance_to(g.ops.search_point),2)

func optical_readout():
	if not g.show_info: return
	var opt=g.cockpit.sight
	var i:int=opt.mode
	var status:String=opt.TITLES[i]+"   /   "+("辅助" if opt.assist else "手动")+"   ·   "+opt.reading(i)
	if opt.active_scope:
		status="投弹下视镜   /   "+("辅助" if opt.assist else "手动")+"   ·   %.1f°"%rad_to_deg(opt.tilted)
	var note:=""
	if g.f.ammo[opt.MODES[i]]<=0:note="弹药耗尽"
	elif i==3:
		note="投放窗口正常" if opt.valid else "投放窗口外"
	elif g.hints.visible:
		var trim:=pair("sight_minus","sight_plus")
		if g.pilot.aiming:note=g.hints.prefix("aim")+"退出瞄准    "+trim+" 调镜"
		elif opt.active_scope or g.zoom:note=g.hints.prefix("zoom")+"返回前视    "+trim+" 调镜"
		elif i==2:note=g.hints.prefix("zoom")+"打开下视投弹镜"
		else:note=g.hints.prefix("assist")+"辅助    "+trim+" 调表    "+g.hints.prefix("zoom")+"靠近"
	var y:=OPTICS_TOP
	plaque(32,y,301,32 if note.is_empty() else 57)
	fit(183,y+21,282,status,15,GOLD,bold,1)
	fit(183,y+43,282,note,14,ALERT if i==3 and not opt.valid else IVORY,regular,1)

func sight():
	var f=g.f
	if g.rear or f.state!="air": return
	if g.view==1:
		optical_readout()
		# This small command marker is the mouse flight director, never
		# the gun line. Keep it outside the glass and clear of the dials.
		if g.show_info and not g.guidance and not f.manual_flight and not g.zoom and g.cockpit.sight.assist:
			var command:Vector3=Basis(Vector3.UP,-f.target_h)*Basis(Vector3.RIGHT,f.target_p)*Vector3.FORWARD
			var dot:=projection(f.p+command*440).clamp(Vector2(160,115),Vector2(1280,501))
			if absf(dot.x-720)>129 or dot.y<304:
				ring(dot,5,INK,3.8)
				ring(dot,5,IVORY,1.8)
		return
	var p:=projection(f.p+g.war.gun_dir()*420)
	if not g.guidance and not f.manual_flight:
		var dest:Vector3=Basis(Vector3.UP,-f.target_h)*Basis(Vector3.RIGHT,f.target_p)*Vector3.FORWARD
		var pointer:=projection(f.p+dest*440)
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
	var mode:int=g.cockpit.sight.selected(g)
	if mode==2 or mode==1:
		var h:float=0
		if g.selected in g.ships: h=g.selected.height
		var impact:=projection(g.war.impact(h))
		if inside(impact):
			ring(impact,10,GOLD,1.8)
			line(impact.x-14,impact.y,impact.x+14,impact.y,GOLD,1.8)
			if mode==2:
				if p.distance_to(impact)>18: draw_line(p,impact,Color("ffbe5580"),1.5,true)
				txt(impact.x,impact.y+33,"航弹落点",14,GOLD,bold,1,true)
		elif mode==2 and g.hints.visible:
			var hint:="航弹落点在视野外" if f.manual_flight else "落点在下方，请俯冲或切换远视角"
			txt(720,632,hint,15,GOLD,bold,1,true)
	elif mode==3:
		var fish:Vector3=g.war.impact()
		var d:Vector3=f.vel
		d.y=0
		var p1:=projection(fish)
		var p2:=projection(fish+d.normalized()*1450)
		if inside(p1) and inside(p2):
			draw_line(p1,p2,GOOD if g.war.fish_ok() else ALERT,2.2,true)
			gem(p1,8,IVORY)
		var window:="可投放" if g.war.fish_ok() else "投放窗口外"
		if g.hints.visible:window="可投放  /  入水后 170 m 解保" if g.war.fish_ok() else "需平飞  ·  高度 7–65 m  ·  速度 <414 km/h"
		txt(720,538 if g.view==1 else 637,window,16,GOOD if g.war.fish_ok() else GOLD,bold,1,true)

func takeoff():
	var f=g.f
	var rotate:float=f.rotation_speed()
	var speed:float=f.speed
	var left:=maxf(0.0,g.approach.delta().z+(f.strip_length if f.runway else 127.0))
	var ready:bool=not f.brakes and speed>=rotate
	var urgent:bool=f.ground_v>1 and left<maxf(24.0,f.ground_v*0.85)
	var close:bool=not f.brakes and speed>=rotate-7.0
	var state:="轮刹锁定" if f.brakes else ("可拉杆" if ready else ("准备拉杆" if close else "滑跑中"))
	if urgent:state="立即拉杆" if ready else ("跑道将尽" if f.runway else "甲板将尽")
	var color:=ALERT if urgent else (GOOD if ready else (GOLD if close else BLUE))
	plaque(476,116,488,54)
	box(476,116,4,54,color)
	txt(495,141,state,17,color,bold)
	txt(722,141,"空速  %d / %d km/h"%[roundi(speed*3.6),roundi(rotate*3.6)],16,IVORY,bold,1)
	txt(946,141,("跑道" if f.runway else "甲板")+"余 %d m"%floori(left),16,ALERT if urgent else DIM,bold,2)
	box(495,153,451,5,GRID)
	box(495,153,451*clampf(speed/rotate,0,1),5,color)
	box(944,149,2,13,GOOD)

# Three-dimensional brackets, kept open in the middle to leave the deck
# and the nose visible. Project each corner independently during banks.
func approach_gate(at:Vector3,w:float,h:float,tone:Color):
	var center:=projection(at)
	if not inside(center):return
	var edge:Vector3=g.f.strip_basis.x*w
	var span:=projection(at+edge)
	if not inside(span) or center.distance_to(span)<7:return
	for sx in [-1,1]:
		for sy in [-1,1]:
			var corner:Vector3=at+edge*sx+Vector3.UP*sy*h
			var p:=projection(corner)
			if not inside(p):continue
			var a:=projection(corner-edge*sx*0.38)
			var b:=projection(corner-Vector3.UP*sy*h*0.55)
			if not inside(a) or not inside(b):continue
			var path:=PackedVector2Array([a,p,b])
			draw_polyline(path,Color(INK,tone.a*0.72),4.0,true)
			draw_polyline(path,tone,2.0,true)

func landing():
	var f=g.f
	var ap=g.approach
	var gate:Vector3=ap.point()
	var delta:Vector3=gate-f.p
	var q:Vector3=ap.delta()
	var dz:float=q.z-ap.touch_z()
	var high:float=q.y-ap.FLOOR-maxf(dz,0.0)*ap.SLOPE
	var on_path:bool=g.guidance or (dz>0 and dz<ap.LEAD+180 and absf(q.x)<=ap.half_width() and absf(ap.heading_error())<0.46)
	var status:String=ap.status()
	var tone:=ALERT if ap.going_around else (GOOD if g.guidance else (GOLD if ap.armed else BLUE))
	var right:=""
	var detail:=""
	if ap.going_around:
		right="爬升中   %+.1f m/s"%f.vel.y
		detail="高度 %d m    ·    空速 %d km/h    ·    航向 %03d°"%[roundi(f.p.y),roundi(f.speed*3.6),ap.bearing()]
	elif on_path:
		right=("跑道" if f.runway else "甲板")+"   距接地点 "+distance_text(maxf(0,dz))
		var lateral:="中线" if absf(q.x)<0.5 else ("右偏" if q.x>0 else "左偏")+" %d m"%roundi(absf(q.x))
		var slope:="下滑线上" if absf(high)<0.5 else ("偏高" if high>0 else "偏低")+" %d m"%roundi(absf(high))
		detail="%s    ·    %s    ·    下沉 %.1f m/s    ·    目标 %d km/h"%[lateral,slope,-f.vel.y,roundi(f.approach_speed()*3.6)]
	else:
		var bearing:=posmod(roundi(rad_to_deg(atan2(delta.x,-delta.z))),360)
		right="进场门   %03d°   %s"%[bearing,distance_text(delta.length())]
		detail="高度 %d m    ·    对正 %03d°    ·    建议 210–250 km/h"%[roundi(gate.y),ap.bearing()]
	if not ap.going_around and not (g.view==1 and g.zoom):
		if not on_path and not inside(projection(gate)):
			track(gate,GOOD,"进场门",delta.length(),2)
		elif dz>ap.LEAD+75 and not g.guidance:
			approach_gate(gate,ap.half_width(),ap.GATE_HEIGHT,GOOD)
			var mark:=projection(gate+Vector3.UP*ap.GATE_HEIGHT)
			if inside(mark) and mark.y>203:
				txt(mark.x,mark.y-11,"进场门   "+distance_text(delta.length()),15,GOOD,bold,1,true)
		if on_path or (dz>ap.LEAD and absf(ap.heading_error())<0.62):
			for range_m in [1220,900,620,400,240,130,55]:
				if dz<range_m+68:continue
				var at:Vector3=g.landing_base().pos+f.strip_basis*Vector3(0,ap.FLOOR+range_m*ap.SLOPE,ap.touch_z()+range_m)
				approach_gate(at,10.0+range_m*0.027,5.0+range_m*0.010,Color(GOOD,0.74))
	plaque(455,115,530,55)
	box(455,115,4,55,tone)
	fit(473,137,295,status,17,tone,bold)
	fit(968,137,193,right,15,IVORY,bold,2)
	fit(720,160,504,detail,15,IVORY,regular,1)

func approach_hint()->String:
	if not g.hints.visible:return ""
	var ap=g.approach
	var button:String=g.hints.key("ils")
	if ap.going_around:return "爬升后交还操纵"
	if g.guidance:
		var off:="" if button.is_empty() else button+" 退出    "
		return off+"动杆接手    "+g.hints.prefix("throttle_up")+"加油复飞"
	if ap.armed:
		return "进入引导门后自动接管"+("" if button.is_empty() else "    "+button+" 取消待命")
	var missing:=PackedStringArray()
	if g.f.gear_cmd<1:missing.append(g.hints.prefix("gear")+"放轮")
	if g.f.flap_cmd<1:missing.append(g.hints.prefix("flaps")+"放襟翼")
	if not g.f.runway and g.f.hook_cmd<1:missing.append(g.hints.prefix("hook")+"放钩")
	var manual:="沿引导门下降，保持机翼水平" if missing.is_empty() else "手动   "+"    ".join(missing)
	return manual+("" if button.is_empty() else "    "+button+" 自动着陆")

# Project world down into the instrument plane. At the vertical the
# entire dial shows sky or ground, with no arbitrary roll reference.
func attitude_dial(center:Vector2,body:Basis):
	const R:=33.0
	const EARTH:=Color("965738")
	var height:=clampf(-body.z.y*2.0,-1.0,1.0)
	draw_circle(center,R,EARTH if height<=-0.999 else Color("326b86"))
	if absf(height)<0.999:
		var down:=Vector2(-body.x.y,body.y.y).angle()
		var half_arc:=acos(height)
		var ground:=PackedVector2Array()
		for i in 33: ground.append(center+Vector2.from_angle(down+half_arc*(i/16.0-1.0))*R)
		draw_colored_polygon(ground,EARTH)
		draw_line(ground[0],ground[-1],IVORY,1.5,true)
	ring(center,R,GRID,2)
	for side in [-1,1]:
		draw_line(center+Vector2(side*23,0),center+Vector2(side*8,0),GOLD,2.5,true)
		draw_line(center+Vector2(side*8,0),center+Vector2(0,5),GOLD,2.5,true)

func manual_panel():
	var f=g.f
	var lesson:bool=g.school.active
	var y:=28 if lesson else 229
	plaque(1094,y,314,249 if lesson else 150)
	box(1094,y,4,36,BLUE)
	txt(1110,y+25,"仪表" if lesson else ("横滚" if g.pointer.active else ("直操" if g.drive.active else "手飞")),18,BLUE,bold)
	txt(1162,y+24,"过载  %+.1f G"%f.load_g,16,IVORY,bold)
	var status:=""
	if g.hints.visible:
		if lesson:status=g.hints.prefix("level")+"杆回中"
		elif g.pointer.active:status="松杆收平"
		elif not g.hints.key("mode").is_empty():status=g.hints.prefix("mode")+"切换"
	if g.drive.leveling:status="自动改平中"
	if f.stall>0.15: status="失速"
	fit(1391,y+24,119,status,15,ALERT if f.stall>0.15 else GOLD,bold,2)
	line(1108,y+36,1393,y+36,GRID)
	var body:Basis=f.body
	attitude_dial(Vector2(1150,y+82),body)
	txt(1150,y+138,"姿态",14,DIM,regular,1)
	var pitch:=rad_to_deg(f.pitch)
	var bank:="—" if absf(f.track.z.y)>0.9999 else "%+d°"%roundi(rad_to_deg(f.bank))
	txt(1250,y+71,"航迹   %+d°"%roundi(pitch),15,IVORY,regular,1)
	txt(1250,y+99,"坡度   "+bank,15,IVORY,regular,1)
	var center:=Vector2(1353,y+82)
	draw_rect(Rect2(center-Vector2.ONE*32,Vector2.ONE*64),GRID,false,1.5)
	line(center.x-32,center.y,center.x+32,center.y,GRID)
	line(center.x,center.y-32,center.x,center.y+32,GRID)
	ring(center+Vector2(f.stick.x,-f.stick.y)*30,6,IVORY,1.5)
	draw_circle(center+Vector2(f.roll_cmd,-f.pitch_cmd)*30,3.7,GOLD)
	txt(center.x,y+138,"杆位",14,DIM,regular,1)
	if not lesson: return
	line(1108,y+150,1393,y+150,GRID)
	txt(1150,y+174,"空速 km/h",14,DIM,regular,1)
	txt(1250,y+174,"高度 m",14,DIM,regular,1)
	txt(1350,y+174,"升降 m/s",14,DIM,regular,1)
	txt(1150,y+202,"%d"%roundi(f.speed*3.6),24,ALERT if f.stall>0.15 else IVORY,digits,1)
	txt(1250,y+202,"%d"%roundi(f.p.y),24,IVORY,digits,1)
	txt(1350,y+202,"%+.1f"%f.vel.y,22,IVORY,digits,1)
	txt(1110,y+232,"油门  %d%%"%roundi(f.power*100),14,DIM)
	box(1204,y+223,187,5,GRID)
	box(1204,y+223,187*f.power,5,GOLD)

func instruments():
	var f=g.f
	if g.school.active:
		compass()
		manual_panel()
		if f.message_time>0: txt(720,104,f.message,16,IVORY,bold,1,true)
		return
	if f.flash>0:
		for i in 8:
			draw_rect(Rect2(6*i,6*i,1440-12*i,810-12*i),Color(1,0.17,0.04,(0.32-0.037*i)*f.flash),false,7)
	var scope:bool=g.view==1 and not g.rear and g.cockpit.sight.active_scope
	if g.show_info:
		if not scope:compass()
		radar()
		parts_panel()
		status_panel()
		if f.manual_flight and f.state=="air": manual_panel()
		stores()
	if f.state=="air" and not g.rear:
		# Selected-track labels and steering cues must not sit in the
		# optical path or overlay the downward view with forward targets.
		if g.view!=1:markers()
		sight()
		if g.navigate and not scope: landing()
	if f.message_time>0:
		fit(720,35 if scope else 105,635,f.message,18,IVORY,bold,1,true)
	if g.war.hit_time>0:
		txt(720,789 if scope else 239,g.war.last_hit,17,GOLD,bold,1,true)
	var tip:=""
	match f.state:
		"deck":
			takeoff()
			if not g.hints.visible:return
			var gas:=throttle_key()
			var source:="推满油门" if gas=="未绑定" else "按住 "+gas+" 推满油门"
			if f.brakes:tip=source+"，"+g.hints.prefix("brake")+"松开轮刹"
			elif f.speed>=f.rotation_speed():tip=g.hints.prefix("pitch_up")+"拉起机头，离地后松杆"
			else:tip="保持全油门，达到起飞空速后 "+g.hints.prefix("pitch_up")+"拉杆"
			if f.brakes and not g.practice:
				var y:=524 if g.view==1 else 624
				var stores_info:String="机场截击 · 机炮与火箭" if f.runway and g.land==null else g.hints.prefix("loadout")+"挂载 · "+g.loadout_name()
				fit(720,y,680,stores_info+"    /    "+g.hints.prefix("chart")+("战绩" if g.online!=null and g.online.active else "战术图与友机派遣"),16,IVORY,bold,1,true)
		"rollout":
			if g.guidance:
				tip=g.approach.status()+"   ·   滑跑速度 %.0f km/h"%(f.ground_v*3.6)
			elif g.hints.visible:
				tip="收油并按住 "+g.hints.prefix("brake")+"轮刹至停稳" if f.runway else "等待挂索   /   漏索后全油门立即复飞"
		"wire": tip="第 %d 道索受力  ·  相对甲板速度 %.0f km/h" % [f.cable+1,f.ground_v*3.6]
		"parked": tip="跑道着陆  /  飞机已停稳" if f.runway else "阻拦完成  /  飞机已停稳"
		"air":
			var rel:Vector3=g.approach.delta()
			var landing_zone:bool=f.gear>=0.96 and absf(rel.x)<(f.strip_width if f.runway else 13.0) and absf(rel.z)<(f.strip_length if f.runway else 127.0) and f.vel.y>=-5.7
			if f.stall>0.15: tip="失速警告   /   减小杆量，推满油门" if f.manual_flight else "失速警告   /   压低机头，推满油门"
			elif f.p.y<18 and f.vel.y< -1.8 and not landing_zone: tip="高度过低  /  立即改出" if f.manual_flight else "高度过低  /  拉起"
			elif g.rear:tip="后视"
			elif g.navigate and not scope:tip=approach_hint()
			elif g.hints.visible and g.pointer.active:tip="指向横滚   /   松杆收平   ·   "+g.hints.prefix("mode")+"切换驾驶"
			elif g.hints.visible and f.since_launch<10 and not g.navigate:
				tip=g.hints.prefix("gear")+"收轮    "+g.hints.prefix("flaps")+"收襟翼"
				if not g.hints.key("mode").is_empty():tip+="    "+g.hints.prefix("mode")+"切换驾驶"
				if not g.hints.key("level").is_empty():tip+="    "+g.hints.prefix("level")+"改平"
	if not tip.is_empty():
		var top:=547 if g.view==1 and not g.rear else 644
		if scope:top=766
		plaque(474,top,492,36)
		fit(720,top+25,467,tip,17,ALERT if f.stall>0.15 else GOLD,bold,1)
