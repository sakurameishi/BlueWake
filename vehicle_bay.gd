extends RefCounted
# Selection is outside the simulation. No new life is spent before confirmation.
const Armor=preload("res://armor.gd")
const Driver=preload("res://driver.gd")
const Models=preload("res://ground_models.gd")
const Airframe=preload("res://airframes.gd")
const US=["air","sherman","pershing","m16"]
const JP=["air","chi_ha","ha_go","tk94","ta_se"]
const NOTES={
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
var code:String
var origin:String
var retry:=false
var viewport:SubViewport
var model:Node3D
var camera:Camera3D
var spin:=0.0
var dragging:=false
var hover:=-1

func _init(game):g=game

func open(scenario:String,replace:=false):
	close()
	origin=g.mode
	retry=replace
	code=scenario
	options=JP if g.japanese else US
	index=1
	if retry:index=options.find(g.armor.u.vehicle if g.armor!=null else "air")
	g.mode="bay"
	g.capture()
	hover=-1
	dragging=false
	_preview()

func close():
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
		craft.build("player",g.japanese)
		model=craft
		camera.position=Vector3(0,5.2,14.6)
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
	if i<0 or i>=options.size() or i==index:return
	index=i
	_preview()

func launch():
	var choice:String=options[index]
	close()
	if retry:
		g.mode="reserve"
		g.replace_aircraft()
		if g.mode!="flying":
			open(code,true)
			return
	else:g.restart(false,false,code)
	if choice!="air":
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
		if ACTION.has_point(ev.position):launch()
		elif RETURN.has_point(ev.position):back()
		return
	match g.keys.action(ev,"menu"):
		"up":select(posmod(index-1,options.size()))
		"down":select((index+1)%options.size())
		"accept":launch()
		"back":back()
		"sound":g.pilot.toggle_sound()

func back():
	close()
	if retry:g.restart(false,true)
	else:
		g.mode=origin
		g.capture()

func label(id:String)->String:
	if id=="air":return "日军舰载机" if g.japanese else "美军舰载机"
	return Armor.TYPES[id].label

func draw(ui):
	var id:String=options[index]
	var info:Array=NOTES[id]
	var left:int=g.reserves if retry else g.SORTIE_LIMIT
	ui.box(0,0,1440,810,Color("07131df7"))
	ui.txt(78,69,"装甲与航空   /   "+("日军" if g.japanese else "美军")+"    ·    "+("硫磺岛" if code=="iwo" else "冲绳岛"),18,BRASS,ui.bold)
	ui.txt(76,130,"选择增援载具" if retry else "选择出击载具",37,WHITE,ui.bold)
	ui.txt(1356,73,"剩余出击    %02d   /   03"%left,20,WHITE,ui.bold,2)
	ui.fit(1356,126,794,(g.f.reason+"   ·   保留当前战况") if retry else "空地共用出击次数    /    可在下次出击更换载具",17,MUTED,ui.regular,2)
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
		ui.fit(155,r.position.y+34,296,label(k),22,WHITE,ui.bold)
		ui.txt(155,r.position.y+62,NOTES[k][0],16,BRASS if selected else MUTED)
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
	var fields=[["起降","航母 / 机场"],["挂载","火箭 · 航弹"],["地图",g.keys.hint("chart")],["整备","返航补给"]]
	if id!="air":
		var s:Dictionary=Armor.TYPES[id]
		fields=[["主武器",("4 × " if id=="m16" else "")+str(float(s.caliber)).trim_suffix(".0")+" mm"],["正面装甲","%d mm"%s.plates.x],["最高速度","%d km/h"%roundi(s.speed*3.6)],["乘员","%d 人"%s.crew]]
	for i in 4:
		ui.txt(545+i*205,579,fields[i][0],16,MUTED)
		ui.txt(545+i*205,615,fields[i][1],21,WHITE,ui.bold)
	ui.line(78,660,1356,660,Color("8da9b16b"))
	ui.draw_rect(RETURN,Color("304554") if hover==8 else Color("1b303f"))
	ui.txt(193,730,("返回机库" if retry else "返回")+"    "+g.keys.hint("back"),19,WHITE,ui.bold,1)
	ui.draw_rect(ACTION,Color("ffdb97") if hover==9 else BRASS)
	ui.txt(1196,731,("从甲板出击" if id=="air" else "从集结区出击")+"    "+g.keys.hint("accept"),21,Color("101d24"),ui.bold,1)
	if id!="air":
		var keys=g.keys
		ui.fit(334,728,675,"%s / %s 行驶     %s / %s 转向     %s 开火     %s 瞄准     %s 抢修"%[keys.hint("drive_forward"),keys.hint("drive_reverse"),keys.hint("drive_left"),keys.hint("drive_right"),keys.hint("trigger"),keys.hint("scope"),keys.hint("fix")],16,MUTED)
