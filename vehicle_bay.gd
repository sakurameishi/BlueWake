extends RefCounted
# The campaign waits for confirmation. In a sandbox the battle keeps running
# and only a server acknowledgement can put the player in a vehicle.
const Armor=preload("res://armor.gd")
const Driver=preload("res://driver.gd")
const Models=preload("res://ground_models.gd")
const Flight=preload("res://flight.gd")
const Airframe=preload("res://airframes.gd")
const Wire=preload("res://net_protocol.gd")
const Plan=preload("res://sandbox_plan.gd")
const US=["air","sherman","pershing","m16"]
const JP=["air","chi_ha","ha_go","tk94","ta_se"]
const EastBase=preload("res://east_base.gd")
const Ops=preload("res://operations.gd")
const NOTES={
	"t3485":["中型坦克","机动灵活，适合跟随步兵穿插与争夺街口。","苏军    /    中型坦克"],
	"is2":["重型坦克","重炮装填较慢。利用正面防护推进，留意两侧街口。","苏军    /    突破重坦"],
	"isu152":["自行火炮","152 mm 火炮，适合摧毁工事。先转车体对准目标。","苏军    /    固定战斗室    ±5°"],
	"pz4":["中型坦克","火力均衡，注意保护较薄的侧装甲。","德军    /    中型坦克"],
	"panther":["中型坦克","长身管炮适合控制开阔地和长街，避免暴露侧面。","德军    /    中型坦克"],
	"stug3":["突击炮","低矮车身便于隐蔽。调整车体方向，扼守路口。","德军    /    固定战斗室    ±10°"],
	"air":["舰载机","从母舰起飞，掩护地面推进。","可在甲板调整挂载"],
	"sherman":["中型坦克","均衡的炮塔防护与火力，适合跟随步兵攻坚。","太平洋战场"],
	"pershing":["重型坦克","正面防护更强，转向和装填较慢。","假想增援  /  未赶上冲绳战斗"],
	"m16":["自行防空车","四联装重机枪。可压制步兵，注意敞开炮位。","战时装备  /  扩展编制"],
	"ha_go":["轻型坦克","轻快灵活，适合转移阵地和抢占据点。","太平洋战场"],
	"chi_ha":["中型坦克","改进炮塔与长身管战车炮，适合机动防御。","太平洋战场"],
	"tk94":["豆战车","双人小车，仅配机枪。身形低矮，装甲很薄。","九四式轻装甲车  /  假想增援"],
	"ta_se":["自行防空车","高仰角机关炮，可切换穿甲弹和榴弹。","试验车  /  假想增援"]}
const ACTION=Rect2(1036,690,320,64)
const RETURN=Rect2(78,690,230,64)
const STAGE=Rect2(519,173,833,356)
const BRASS=Color("efb967")
const WHITE=Color("f3eedc")
const MUTED=Color("a8b7b9")
var g
var options:Array
var index:=1
var plane:=0
var code:String
var origin:String
var retry:=false
var viewport:SubViewport
var model:Node3D
var camera:Camera3D
var spin:=0.0
var dragging:=false
var hover:=-1
var _sent_until:=-1

func _init(game):g=game

func _sandbox()->bool:
	return g.online!=null and g.online.active and g.online.sandbox

func open_sandbox():
	if not _sandbox() or g.online.plan.map=="sea":return
	close()
	origin=g.mode
	retry=false
	plane=clampi(int(g.online.local.get("variant",0)),0,2)
	code=g.online.plan.map
	options=JP if g.online.team==1 else US
	index=0 if _deck_available() else 1
	g.mode="bay"
	g.capture()
	hover=-1
	dragging=false
	_preview()

# The network snapshot stores deck integrity in thousandths.
func _deck_available()->bool:
	if not _sandbox():return true
	var deck:=Wire.PARTS.find("deck")
	for ship in g.online.state.ships:
		if ship.team==g.online.team and ship.k=="carrier" and not ship.sink and ship.parts[deck]>70:
			return true
	return false

func _sorties()->String:
	var cap:int=g.sortie_limit
	var left:int=g.reserves if retry else cap
	if _sandbox():
		cap=g.online.plan.teams[g.online.team].lives
		left=maxi(0,cap-int(g.online.local.get("d",0)))
	return "出击不限" if cap==0 else "剩余出击    %02d   /   %02d"%[left,cap]

func _waiting()->bool:
	return _sandbox() and Time.get_ticks_msec()<_sent_until

func retry_selection():
	_sent_until=-1
	if index==0 and not _deck_available():select(1)

func open(scenario:String,replace:=false):
	close()
	origin=g.mode
	retry=replace
	plane=g.f.variant if replace else 0
	code=scenario
	options=Armor.EAST_ROSTERS[int(g.japanese)]+["air"] if code in Ops.EAST else (JP if g.japanese else US)
	index=0 if code in Ops.EAST else 1
	if code in Ops.EAST and not retry:plane=1
	if retry:index=maxi(0,options.find(g.armor.u.vehicle if g.armor!=null else "air"))
	g.mode="bay"
	g.capture()
	hover=-1
	dragging=false
	_preview()

func close():
	_sent_until=-1
	if is_instance_valid(viewport):viewport.free()
	model=null
	viewport=null

func _preview():
	if DisplayServer.get_name()=="headless":return
	if viewport==null:
		viewport=SubViewport.new()
		viewport.own_world_3d=true
		viewport.transparent_bg=true
		viewport.size=Vector2i(1000,428)
		viewport.msaa_3d=Viewport.MSAA_2X if not g.low_spec else Viewport.MSAA_DISABLED
		g.add_child(viewport)
		camera=Camera3D.new()
		camera.environment=Environment.new()
		camera.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
		camera.environment.ambient_light_color=Color("dae6fa")
		camera.environment.ambient_light_energy=0.58
		camera.fov=26
		viewport.add_child(camera)
		camera.current=true
		for i in 2:
			var lamp:=DirectionalLight3D.new()
			lamp.light_color=Color("ffe4be") if i==0 else Color("afdafa")
			lamp.light_energy=1.65 if i==0 else 1.05
			lamp.rotation_degrees=Vector3(-46,38,0) if i==0 else Vector3(-24,-152,0)
			viewport.add_child(lamp)
	if model!=null:model.free()
	var id:String=options[index]
	spin=-2.12
	if id=="air":
		var craft=Airframe.new()
		craft.east=code in Ops.EAST
		craft.build("player",g.japanese,plane)
		craft.pose(0,0,1,0,0,0,0,EastBase.stores(g.japanese,plane,0) if craft.east else Flight.stores(plane,0,not _sandbox()),Flight.HEALTH)
		model=craft
		camera.position=Vector3(0,5.2,14.6+plane*1.35)
		camera.look_at_from_position(camera.position,Vector3.ZERO,Vector3.UP)
	else:
		model=Models.new().build("tank",not g.japanese,false,id)
		var size:Vector3=Armor.TYPES[id].size
		var focus:=Vector3.UP*(size.y*0.39)
		camera.look_at_from_position(focus+Vector3(0,0.34,1)*maxf(size.z*2.01,size.y*3.86),focus)
	viewport.add_child(model)
	update(0)

func update(d:float):
	if model==null:return
	if not dragging:spin+=d*0.082
	model.rotation.y=spin

func select(i:int):
	if i<0 or i>=options.size() or i==index or _waiting():return
	index=i
	_preview()

func select_plane(type:int):
	if _waiting() or type<0 or type>=plane_count():return
	if plane==type and options[index]=="air":return
	plane=type
	index=options.find("air")
	_preview()

func plane_count()->int:return 2 if code in Ops.EAST else 3

func plane_rect(i:int)->Rect2:return Rect2(519+i*281,550,271,87)

func launch():
	if _sandbox():
		if _waiting() or (index==0 and not _deck_available()):return
		_sent_until=Time.get_ticks_msec()+1600
		g.online.select_vehicle(plane+4 if index==0 and plane>0 else index)
		return
	var choice:String=options[index]
	close()
	if retry:
		g.mode="reserve"
		g.replace_aircraft()
		if g.mode!="flying":
			open(code,true)
			return
	else:g.restart(false,false,code)
	if choice=="air":
		if code in Ops.EAST:g.eastern_flight(plane)
		else:g.change_airframe(plane)
	else:
		g.armor=Driver.new(g)
		g.armor.deploy(choice)
		g.look(0)
	g.guns_safe=true
	g.capture()

func row(i:int)->Rect2:return Rect2(78,175+i*91,403,79)

func event(ev):
	if ev is InputEventMouseMotion:
		if dragging:
			spin+=ev.relative.x*0.009
			return
		hover=-1
		for i in options.size():
			if row(i).has_point(ev.position): hover=i
		if options[index]=="air":
			for i in plane_count():
				if plane_rect(i).has_point(ev.position):hover=10+i
		if ACTION.has_point(ev.position):hover=9
		if RETURN.has_point(ev.position):hover=8
		return
	if ev is InputEventMouseButton and ev.button_index==MOUSE_BUTTON_LEFT:
		dragging=ev.pressed and STAGE.has_point(ev.position)
		if not ev.pressed:return
		for i in options.size():
			if row(i).has_point(ev.position):
				select(i)
				if ev.double_click:launch()
				return
		if options[index]=="air":
			for i in plane_count():
				if plane_rect(i).has_point(ev.position):
					select_plane(i)
					return
		if ACTION.has_point(ev.position):launch()
		elif RETURN.has_point(ev.position):back()
		return
	match g.keys.action(ev,"menu"):
		"left":select_plane(posmod(plane-1,plane_count()))
		"right":select_plane((plane+1)%plane_count())
		"up":select(posmod(index-1,options.size()))
		"down":select((index+1)%options.size())
		"accept":launch()
		"back":back()
		"sound":g.pilot.toggle_sound()

func back():
	close()
	if _sandbox():g.online.leave()
	elif retry:g.restart(false,true)
	else:
		g.mode=origin
		g.capture()

func label(id:String)->String:
	if id=="air" and code in Ops.EAST:return EastBase.NAMES[int(g.japanese)][plane]
	if id=="air":return ("日军 " if g.japanese else "美军 ")+Flight.VARIANTS[plane]
	return Armor.TYPES[id].label

func draw(ui):
	var id:String=options[index]
	var info:Array=NOTES[id]
	var sandbox:=_sandbox()
	var deck:=_deck_available()
	if id=="air":
		var stores:=Flight.stores(plane,0,not sandbox)
		var payload:="机炮 %d     火箭 %d     航弹 %d     鱼雷 %d"%[stores.gun,stores.rocket,stores.bomb,stores.torpedo]
		info=["舰载机",payload,["单座    /    机动拦截","双座    /    俯冲投弹","三座    /    低空雷击与水平轰炸"][plane]]
	if id=="air" and code in Ops.EAST:
		var kit:=EastBase.stores(g.japanese,plane,0)
		info=["陆基战机","机炮 %d     火箭 %d     航弹 %d"%[kit.gun,kit.rocket,kit.bomb],"野战机场起飞    /    航程压缩"]
	var blocked:=id=="air" and not deck
	var mission:String="沙盒   /   "+Plan.NAMES[g.online.plan.mode] if sandbox else "装甲与航空"
	var note:String=(g.f.reason+"   ·   保留当前战况") if retry else "空地共用出击次数    /    可在下次出击更换载具"
	if sandbox:note="战斗持续进行    /    可在补给区安全换乘，阵亡后可重新选择"
	if not deck:note="己方航母甲板不可用    /    请从集结区驾驶地面载具"
	ui.box(0,0,1440,810,Color("07131df7"))
	var side:="日军" if g.japanese else "美军"
	if code in Ops.EAST:
		mission="东线陆战    /    1945"
		side="德军" if g.japanese else "苏军"
		if not retry:note="装甲与航空共用出击次数    /    损失后可换乘"
	ui.txt(78,69,mission+"   /   "+side+"    ·    "+Ops.NAMES[code],18,BRASS,ui.bold)
	ui.txt(76,130,"选择增援载具" if retry else "选择出击载具",37,WHITE,ui.bold)
	ui.txt(1356,73,_sorties(),20,WHITE,ui.bold,2)
	ui.fit(1356,126,794,note,17,MUTED if deck else BRASS,ui.regular,2)
	ui.line(78,152,1356,152,Color("8da9b16b"))
	for i in options.size():
		var r:=row(i)
		var k:String=options[i]
		var selected:bool=i==index
		ui.draw_rect(r,Color("38413e") if selected else (Color("243949") if i==hover else Color("152633")))
		if selected:
			ui.draw_rect(r,BRASS,false,1)
			ui.box(r.position.x,r.position.y,5,r.size.y,BRASS)
		ui.txt(103,r.position.y+46,"%02d"%(i+1),18,BRASS if selected else MUTED,ui.digits)
		var locked:bool=k=="air" and not deck
		ui.fit(155,r.position.y+34,296,label(k),22,MUTED if locked else WHITE,ui.bold)
		ui.txt(155,r.position.y+62,"甲板不可用" if locked else (("两种机型可选" if code in Ops.EAST else "三种机型可选") if k=="air" else NOTES[k][0]),16,BRASS if selected or locked else MUTED)
	if code in Ops.EAST:
		ui.line(78,543,480,543,Color("8da9b16b"))
		ui.txt(83,577,"步坦协同    /    "+g.keys.hint("chart")+"  作战图",18,BRASS,ui.bold)
		ui.txt(83,608,"标定据点后指挥步兵掩护、夺点或侧击。",16,MUTED)
		ui.txt(83,638,"机场位于战区外，供起降和补给使用。",16,MUTED)
	ui.draw_rect(STAGE,Color("142733"))
	for i in 17:
		ui.line(535+i*50,182,535+i*50,518,Color("8fc8d00d"))
	for i in 7:ui.line(529,199+50*i,1342,199+50*i,Color("8fc8d00d"))
	ui.txt(548,212,info[2],17,BRASS,ui.bold)
	ui.txt(1325,212,"拖动查看",15,MUTED,ui.regular,2)
	if viewport!=null:
		ui.draw_set_transform(Vector2(939,453),0,Vector2(1,0.19))
		for n in 10:ui.draw_circle(Vector2.ZERO,174+n*10,Color("040d1511"))
		ui.draw_set_transform(Vector2.ZERO)
		ui.draw_texture_rect(viewport.get_texture(),STAGE,false)
	ui.fit(545,516,784,info[1],18,WHITE,ui.regular)
	var fields:=[]
	if id!="air":
		var s:Dictionary=Armor.TYPES[id]
		fields=[["主武器",("4 × " if id=="m16" else "")+str(float(s.caliber)).trim_suffix(".0")+" mm"],["正面装甲","%d mm"%s.plates.x],["最高速度","%d km/h"%roundi(s.speed*3.6)],["乘员","%d 人"%s.crew]]
	else:
		for i in plane_count():
			var r:=plane_rect(i)
			ui.draw_rect(r,Color("38413e") if plane==i else (Color("243949") if hover==10+i else Color("152633")))
			if plane==i:ui.draw_rect(r,BRASS,false,1.5)
			var c:Color=BRASS if plane==i else WHITE
			ui.txt(r.position.x+17,584,EastBase.NAMES[int(g.japanese)][i] if code in Ops.EAST else Flight.VARIANTS[i],21,c,ui.bold)
			ui.fit(r.position.x+17,614,237,["制空截击","对地支援"][i] if code in Ops.EAST else ["空中格斗 · 对地支援","四枚航弹 · 俯冲减速","低空投雷 · 水平轰炸" if sandbox else "三枚航弹 · 水平轰炸"][i],16,MUTED)
	for i in fields.size():
		ui.txt(545+i*205,579,fields[i][0],16,MUTED)
		ui.txt(545+i*205,615,fields[i][1],21,WHITE,ui.bold)
	ui.line(78,660,1356,660,Color("8da9b16b"))
	ui.draw_rect(RETURN,Color("304554") if hover==8 else Color("1b303f"))
	var cancel:="退出沙盒" if sandbox else ("返回机库" if retry else "返回")
	ui.fit(193,730,210,cancel+"    "+g.keys.hint("back"),19,WHITE,ui.bold,1)
	var action:String=(("从野战机场出击" if code in Ops.EAST else "从甲板出击") if id=="air" else "从集结区出击")+"    "+g.keys.hint("accept")
	if blocked:action="甲板不可用"
	elif _waiting():action="等待部署…"
	ui.draw_rect(ACTION,MUTED if blocked or _waiting() else (Color("ffdb97") if hover==9 else BRASS))
	ui.fit(1196,731,295,action,21,Color("101d24"),ui.bold,1)
	if id=="air":
		ui.fit(334,728,675,"%s / %s 选择机型    ·    起飞前可按 %s 换机、%s 换挂载"%[g.keys.hint("left"),g.keys.hint("right"),g.keys.hint("airframe"),g.keys.hint("loadout")],16,MUTED)
	else:
		var keys=g.keys
		ui.fit(334,728,675,"%s / %s 行驶     %s / %s 转向     %s 开火     %s 瞄准     %s 抢修"%[keys.hint("drive_forward"),keys.hint("drive_reverse"),keys.hint("drive_left"),keys.hint("drive_right"),keys.hint("trigger"),keys.hint("scope"),keys.hint("fix")],16,MUTED)
