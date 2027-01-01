extends RefCounted
# Presentation only. All geometry uses the game's 1440 x 810 design surface.
const Flight=preload("res://flight.gd")
const Ops=preload("res://operations.gd")
const GroundScene=preload("res://hangar_ground.gd")
const SUN:=Vector3(-0.67,0.119,0.73)
const CREAM:=Color("f5f2e6")
const BRASS:=Color("eebe73")
const PALE:=Color("c0c9c9")
const LINE:=Color("d2ded74c")
const DARK:=Color("101e23")
const KEY_WIDTH:=98.0
const INFO:={
	20:["出击","SORTIE"],21:["训练","TRAINING"],22:["设置","SETTINGS"],
	23:["海空作战","NAVAL OPERATIONS"],24:["岛屿战役","ISLAND CAMPAIGN"],32:["东线陆战","EASTERN FRONT   /   APR – MAY 1945"],
	31:["沙盒编辑器","SANDBOX"],6:["退出游戏","EXIT"],11:["联机对战","4 × 4"],8:["操纵设置",""],
	33:["性能测试",""],25:["声音",""],26:["画质",""],27:["返回",""],29:["确认退出",""]
}
const CODES:={0:"strike",1:"defend",2:"escort",3:"recon",4:"fleet",5:"training",9:"iwo",10:"okinawa",13:"seelow",14:"berlin",12:"school"}
const TYPES:={0:"对舰攻击",1:"舰队防空",2:"编队护航",3:"武装侦察",4:"舰队掩护",5:"进场挂索",9:"1945.02",10:"1945.04",13:"04.16 – 19",14:"04.28 – 05.02",12:"高空机动"}
const KEYS:={0:"mission1",1:"mission2",2:"mission3",3:"mission4",4:"mission5",5:"training",9:"mission6",10:"mission7",12:"school",11:"online",8:"settings",25:"sound",26:"quality",27:"back",7:"side",28:"accept",29:"accept"}
var g
var u
var title:=SystemFont.new()
var shade:GradientTexture2D
var floor_shade:GradientTexture2D
var selection:GradientTexture2D
var weather:Environment
var sunlight:DirectionalLight3D
var day_color:Color
var day_energy:float
var day_orientation:Basis
var day_distance:float
var day_bias:float
var day_normal_bias:float
var in_hangar:=false
var ground_preview:GroundScene

func _init(game):
	g=game
	title.font_names=PackedStringArray(["Microsoft YaHei UI","Microsoft YaHei","Noto Sans CJK SC","SimHei"])
	title.font_weight=900
	shade=_gradient([0.0,0.28,0.56,0.78,1.0],["08151afa","091720e8","0a1722cf","0c182350","0d1a2600"])
	floor_shade=_gradient([0.0,0.49,1.0],["030f1600","07131b5e","051118eb"],true)
	selection=_gradient([0.0,0.54,1.0],["f3c781","eac07d","deb374"])

func _gradient(stops:Array,colors:Array,vertical:=false)->GradientTexture2D:
	var t:=GradientTexture2D.new()
	var grad:=Gradient.new()
	grad.offsets=PackedFloat32Array(stops)
	var palette:=PackedColorArray()
	for c in colors:palette.append(Color(c))
	grad.colors=palette
	t.gradient=grad
	t.width=8 if vertical else 768
	t.height=256 if vertical else 8
	t.fill_from=Vector2.ZERO
	t.fill_to=Vector2.DOWN if vertical else Vector2.RIGHT
	return t

func scene(menu:bool):
	if DisplayServer.get_name()=="headless":return
	if in_hangar==menu:return
	if weather==null:
		sunlight=g.sky.get_node("Trade wind sun")
		day_color=sunlight.light_color
		day_energy=sunlight.light_energy
		day_orientation=sunlight.basis
		day_distance=sunlight.directional_shadow_max_distance
		day_bias=sunlight.shadow_bias
		day_normal_bias=sunlight.shadow_normal_bias
		weather=g.sky.weather.duplicate()
		weather.ambient_light_color=Color("b3c9e1")
		weather.ambient_light_energy=0.52
		weather.fog_light_color=Color("d0bba2")
		weather.fog_density=0.00052
		var cloud:=ShaderMaterial.new()
		cloud.shader=preload("res://hangar_sky.gdshader")
		cloud.set_shader_parameter("cloud_map",g.sky.weather.sky.sky_material.get_shader_parameter("cloud_map"))
		cloud.set_shader_parameter("toward_sun",SUN.normalized())
		weather.sky=Sky.new()
		weather.sky.radiance_size=Sky.RADIANCE_SIZE_128
		weather.sky.process_mode=Sky.PROCESS_MODE_QUALITY
		weather.sky.sky_material=cloud
	in_hangar=menu
	g.cam.environment=weather if menu else null
	sunlight.light_color=Color("ffdab0") if menu else day_color
	sunlight.light_energy=1.55 if menu else day_energy
	sunlight.directional_shadow_max_distance=94.0 if menu else day_distance
	sunlight.shadow_bias=0.025 if menu else day_bias
	sunlight.shadow_normal_bias=0.80 if menu else day_normal_bias
	sunlight.basis=Basis.looking_at(-SUN.normalized(),Vector3.UP) if menu else day_orientation
	g.sky.sea_material.set_shader_parameter("toward_sun",SUN.normalized() if menu else g.sky.SUN.normalized())

# These visuals belong to the parked scene only and never enter the
# fleet simulation. Restart frees them together with the old world.
func deck():
	if not in_hangar:return
	var bounce:=OmniLight3D.new()
	bounce.name="Skylight"
	bounce.light_color=Color("ffe5c9")
	bounce.light_energy=1.05
	bounce.omni_range=16.5
	bounce.omni_attenuation=0.62
	g.world.add_child(bounce)
	bounce.position=g.f.p+Vector3(7.3,4.9,-6.2)
	var escort=preload("res://ships.gd").new()
	g.world.add_child(escort)
	escort.build("destroyer",not g.japanese)
	escort.position=Vector3(-479,0,1275)
	escort.rotation.y=0.87
	# A small contact shadow beneath each parked tyre avoids the gap at
	# grazing sun angles and keeps the tyres grounded on the light preset.
	var falloff:=_gradient([0.0,0.24,0.56,1.0],["000000cd","00000091","0000003d","00000000"])
	falloff.width=64
	falloff.height=64
	falloff.fill=GradientTexture2D.FILL_RADIAL
	falloff.fill_from=Vector2(0.5,0.5)
	falloff.fill_to=Vector2(0.5,0)
	var shadow:=StandardMaterial3D.new()
	shadow.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow.transparency=BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow.albedo_texture=falloff
	for i in 3:
		var patch:=MeshInstance3D.new()
		var quad:=QuadMesh.new()
		quad.orientation=PlaneMesh.FACE_Y
		quad.size=Vector2(0.96,1.50)*(0.58 if i==2 else 1.0)
		quad.material=shadow
		patch.mesh=quad
		patch.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.world.add_child(patch)
		patch.position=g.f.p+g.f.body*Flight.AXLES[i]
		patch.position.y=Flight.DECK_Y+0.022

func _campaign()->String:
	var h=g.hangar
	var id:int=h.selected
	if h.page in [h.ISLANDS,h.EAST]:
		id=g.ui.hovered if g.ui.hovered in h.slots() else g.pilot.cursor
		if not CODES.has(id):
			for candidate in h.slots():
				if is_instance_valid(ground_preview) and CODES.get(candidate,"")==ground_preview.code:
					return ground_preview.code
			id=h.slots()[0]
	elif h.page!=h.BRIEF:return ""
	var code:String=CODES.get(id,"")
	return code if code in Ops.LAND else ""

func camera():
	var phase:=sin(g.menu_time*0.17)
	var code:=_campaign()
	if is_instance_valid(ground_preview) and (ground_preview.code!=code or ground_preview.defending!=g.japanese):
		ground_preview.free()
	if not code.is_empty():
		if not is_instance_valid(ground_preview):
			ground_preview=GroundScene.new()
			g.world.add_child(ground_preview)
			ground_preview.stage(code,g.japanese)
		ground_preview.frame(g.cam,phase)
		return
	g.cam.fov=34.8
	g.cam.position=g.f.p+Vector3(11.31+phase*0.48,2.34+0.13*phase,-13.53+phase*0.32)
	g.cam.look_at(g.to_global(g.f.p+Vector3(3.86,0.63,0)))

func rect(id:int)->Rect2:
	var list:Array=g.hangar.slots()
	var n:=list.find(id)
	if n<0:return Rect2()
	if id==6:return Rect2(78,718,134,54)
	if id==27 and g.hangar.page!=6:return Rect2(78,718,198,54)
	match g.hangar.page:
		-1:return Rect2(84,344+n*77,334,65)
		30:return Rect2(84,572,348,65) if id==28 else Rect2(84,246,446,66)
		6:return Rect2(84,365+n*79,354,62)
		23:return Rect2(84,242+n*75,434,64)
		_:return Rect2(84,296+n*80,416,66)

func _hot(i:int)->bool:
	return i==(u.hovered if u.hovered>=0 else g.pilot.cursor)

func _label(id:int)->String:
	if id==12:return "特技飞行"
	if CODES.has(id):return Ops.NAMES[CODES[id]]
	return INFO[id][0]

func _key(id:int)->String:
	if not KEYS.has(id):return ""
	var s:String=g.keys.hint(KEYS[id])
	return "" if s=="未绑定" else s

func _silhouette(center:Vector2,scale:float,ink:Color):
	var half:=[Vector2(0,-16),Vector2(1.7,-14),Vector2(2.3,-6),Vector2(14,-2.2),Vector2(15,1),Vector2(14,2.2),Vector2(2.2,0.9),Vector2(1.4,10),Vector2(6.2,12),Vector2(6.5,14),Vector2(1.4,13),Vector2(0,16)]
	var p:=PackedVector2Array()
	for v in half:p.append(center+v*scale)
	for i in range(half.size()-2,0,-1):p.append(center+half[i]*Vector2(-1,1)*scale)
	u.draw_colored_polygon(p,ink)

func _wings(o:Vector2,s:float):
	for sign_ in [-1,1]:
		for k in 4:
			var d:=Vector2(sign_*s,s)
			var wing:=PackedVector2Array([o+Vector2(23-k*0.9,-9+k*5)*d,o+Vector2(82-k*13,-14+k*7)*d,o+Vector2(76-k*13,-10+k*7)*d,o+Vector2(23-k*0.9,-5.8+k*5)*d])
			u.draw_colored_polygon(wing,BRASS)
	u.ring(o,19*s,BRASS,1.7)
	_silhouette(o,0.89*s,BRASS)

func _icon(id:int,p:Vector2,c:Color):
	var x:=p.x
	var y:=p.y
	if id==28 and CODES.get(g.hangar.selected,"") in Ops.LAND:
		u.line(x-13,y+7,x+11,y+7,c,3)
		u.line(x-12,y+2,x+14,y+2,c,4)
		u.line(x-17,y-5,x-2,y-5,c,2.5)
		u.box(x-6,y-8,13,7,c)
		for i in 4:u.draw_circle(Vector2(x-10+i*6,y+5),2.9,c)
		return
	match id:
		20,28:_silhouette(p,0.92,c)
		21:
			for side in [-1,1]:
				var d:=Vector2(side,1)
				u.draw_polyline(PackedVector2Array([p+Vector2(0,-8),p+Vector2(5,-11)*d,p+Vector2(14,-11)*d,p+Vector2(14,8)*d,p+Vector2(6,8)*d,p+Vector2(0,11)]),c,2.0,true)
				for i in 2:u.line(x+side*4,y-4+i*5,x+side*10,y-5+i*5,c,1.5)
			u.line(x,y-8,x,y+11,c,2)
		22:
			var wheel:=PackedVector2Array()
			for j in 8:
				for k in 4:
					wheel.append(p+Vector2.UP.rotated((j+(k-1.5)*0.21)*PI*0.25)*(14.0 if k in [1,2] else 10.5))
			wheel.append(wheel[0])
			u.draw_polyline(wheel,c,1.9,true)
			u.ring(p,4.6,c,2)
		6:
			u.draw_polyline(PackedVector2Array([p+Vector2(3,-5),p+Vector2(3,-10),p+Vector2(-9,-10),p+Vector2(-9,10),p+Vector2(3,10),p+Vector2(3,5)]),c,1.75,true)
			u.line(x-2,y,x+11,y,c,1.75)
			_chevron(x+11,y,c,4.5)
		27:
			u.line(x-10,y,x+9,y,c,2)
			u.line(x-10,y,x-3,y-7,c,2)
			u.line(x-10,y,x-3,y+7,c,2)

func _chevron(x:float,y:float,c:Color,r:=5.0):
	u.line(x-r,y-r,x,y,c,2)
	u.line(x-r,y+r,x,y,c,2)

func _band(r:Rect2):
	u.draw_texture_rect(selection,r,false)
	u.box(r.position.x-8,r.position.y,4,r.size.y,BRASS)
	_chevron(r.end.x-25,r.get_center().y,DARK,6)

func _shortcut(x:float,y:float,id:int,c:Color):
	var s:=_key(id)
	if s.is_empty():return
	var length:=clampf(u.digits.get_string_size(s,HORIZONTAL_ALIGNMENT_LEFT,-1,16).x+18.0,32.0,KEY_WIDTH)
	u.draw_rect(Rect2(x-length,y-13,length,26),Color(c,0.64),false,1.5)
	u.fit(x-length*0.5,y+5,length-7,s,16,c,u.digits,1)

func _footer():
	var id:=6 if g.hangar.page==-1 else 27
	if g.hangar.page!=6:
		var c:=BRASS if _hot(id) else PALE
		_icon(id,Vector2(97,745),c)
		u.txt(122,752,"退出游戏" if id==6 else "返回",18,c,u.regular)
		if id==27:_shortcut(271,745,27,c)
	u.txt(1355,753,"v"+str(ProjectSettings.get_setting("application/config/version","")),15,PALE,u.digits,2)

func _home():
	_wings(Vector2(251,119),1.0)
	for i in 4:u.txt(124+i*85,222,"碧海归航"[i],76,CREAM,title,1)
	u.line(88,258,142,258,Color(BRASS,0.67))
	u.line(360,258,414,258,Color(BRASS,0.67))
	u.txt(251,265,"B L U E   W A K E",20,BRASS,u.digits,1)
	for id in [20,21,22]:
		var r:=rect(id)
		var center:=r.get_center()
		var c:=DARK if _hot(id) else CREAM
		if _hot(id):_band(r)
		_icon(id,Vector2(124,center.y),c)
		u.txt(165,center.y+9,["出  击","训  练","设  置"][id-20],26,c,u.bold)

func _header(title_text:String,sub:String):
	_wings(Vector2(132,97),0.60)
	u.txt(199,103,sub,18,BRASS,u.digits)
	u.txt(82,195,title_text,54,CREAM,title)

# Reserve the keycap and selection chevron even while inactive. Eastern
# battles have no numeric shortcut, leaving room for the full date range.
func _detail_box(r:Rect2)->Rect2:
	var east:bool=g.hangar.page==g.hangar.EAST
	var width:=128.0 if east else 106.0
	var end_x:=r.end.x-48.0-(0.0 if east else KEY_WIDTH+14.0)
	return Rect2(end_x-width,r.position.y,width,r.size.y)

func _list():
	var page:int=g.hangar.page
	_header(INFO[page][0],INFO[page][1])
	if page==6:u.txt(86,274,"确定要退出《碧海归航》吗？",22,CREAM,u.regular)
	for id in g.hangar.slots():
		if id==27 and page!=6:continue
		var r:=rect(id)
		var y:=r.get_center().y
		var hot:=_hot(id)
		var c:=DARK if hot else CREAM
		var secondary:=DARK if hot else PALE
		if hot:_band(r)
		else:u.line(85,r.end.y+5,r.end.x-4,r.end.y+5,LINE)
		var label:=_label(id)
		var right:String=TYPES.get(id,"")
		if page==20:right={23:"5 项任务",24:"2 场战役",32:"苏军 / 德军",11:"4 对 4",31:"单人 / 联机"}[id]
		if id==25:right="关闭" if g.sound.muted else "开启"
		if id==26:right=g.quality_name()
		if id==33:right="柏林  /  22 秒"
		var box:=_detail_box(r)
		var left:=r.position.x+22.0
		var end_x:=r.end.x-48.0 if right.is_empty() else box.position.x-16.0
		u.fit(left,y+8,end_x-left,label,23,c,u.bold)
		u.fit(box.end.x,y+7,box.size.x,right,17,secondary,u.regular,2)
		if page!=6:_shortcut(r.end.x-48,y,id,secondary)

func _side():
	var r:=rect(7)
	var center:=r.get_center()
	var c:=BRASS if _hot(7) else CREAM
	u.box(84,246,r.size.x,66,Color("07131a75"))
	u.line(84,246,r.end.x,246,LINE)
	u.line(84,312,r.end.x,312,LINE)
	if _hot(7):u.draw_rect(r,c,false,2)
	var o:=Vector2(114,center.y)
	u.draw_circle(o,15,CREAM,true,-1,true)
	var east:bool=CODES.get(g.hangar.selected,"") in Ops.EAST
	if east and g.japanese:
		u.draw_circle(o,14,Color("303939"),true,-1,true)
		for angle in [0.0,PI*0.5]:
			var arm:=Vector2.UP.rotated(angle)*11
			u.draw_line(o-arm,o+arm,CREAM,6)
		for angle in [0.0,PI*0.5]:
			var arm:=Vector2.UP.rotated(angle)*11
			u.draw_line(o-arm,o+arm,DARK,3)
	elif g.japanese:u.draw_circle(o,9,Color("b03934"),true,-1,true)
	else:
		u.draw_circle(o,14,Color("9c4335" if east else "1e3956"),true,-1,true)
		var star:=PackedVector2Array()
		for i in 10:star.append(o+Vector2.UP.rotated(i*PI/5.0)*(13 if i%2==0 else 5.6))
		u.draw_colored_polygon(star,CREAM)
	var side:String=("德军  /  防御" if g.japanese else "苏军  /  进攻") if east else ("日军" if g.japanese else "美军")+"  /  "+g.carrier_name()
	if not east and CODES.get(g.hangar.selected,"") in Ops.LAND:
		side="日军  /  防御" if g.japanese else "美军  /  登陆"
	u.txt(145,center.y+8,side,22,c,u.bold)
	u.txt(400,center.y+6,"切换阵营",16,c,u.regular,2)
	_shortcut(r.end.x-18,center.y,7,c)

func _brief():
	var id:int=g.hangar.selected
	var code:String=CODES[id]
	var land:=code in Ops.LAND
	var training:=id in [5,12]
	var description:String=Ops.BRIEF.get(code,"练习筋斗、轴滚与桶滚")
	var detail:String=Ops.BONUS.get(code,"可观看演示，再自行操纵")
	var sub:="飞行训练" if training else ("岛屿战役" if land else "海空作战")
	if code in Ops.EAST:
		sub="东线陆战   /   1945   "+TYPES[id]
		if g.japanese:description="固守国会大厦，反击国王广场与桥头" if code=="berlin" else "守住高地，阻止苏军沿一号公路西进"
	elif land and g.japanese:
		description="掩护守军反扑，夺回机场与高地"
	elif code=="okinawa":
		description="支援西岸登陆，夺取双机场与首里"
	elif code=="iwo":
		description="掩护东南滩头，夺取双机场与北部高地"
	_header(_label(id),sub+"   /   "+("TRAINING" if training else "BRIEFING"))
	_side()
	u.txt(85,369,"训练目标" if training else "任务目标",17,BRASS,u.bold)
	u.fit(84,410,473,description,24,CREAM,u.bold)
	if land:
		detail="阻止美军连续控制全部九区 90 秒" if g.japanese else "占领全部九区，连续守住 90 秒"
		if code in Ops.EAST:
			detail="苏军须控制 4 个要点，含国会大厦，持续 90 秒" if code=="berlin" else "苏军须控制 3 个要点，持续 90 秒"
			if g.japanese:detail="守到时限，阻止苏军控制 4 个要点含国会大厦 90 秒" if code=="berlin" else "守到时限，阻止苏军连续控制 3 个要点 90 秒"
		u.fit(85,450,468,detail,18,CREAM,u.regular)
		u.fit(85,481,468,"额外目标    "+Ops.BONUS[code],17,PALE,u.regular)
	else:
		u.fit(85,450,476,("练习方式" if id==12 else "额外目标")+"    "+detail,18,PALE,u.regular)
	if id!=12:
		u.txt(85,528,"最佳战绩",17,PALE,u.regular)
		var stars:int=g.records.get(g.record_id(code),0)
		if stars>0:u.insignia(185,522,stars,10.0,PALE)
		else:u.txt(177,528,"暂无",17,PALE,u.regular)
		if not training:u.txt(508,528,("32 分钟    /    " if land else "")+("不限出击" if g.sortie_limit==0 else "%d 次出击"%g.sortie_limit),17,PALE,u.regular,2)
	var r:=rect(28)
	if _hot(28):_band(r)
	else:u.draw_rect(r,LINE,false,1.5)
	var c:=DARK if _hot(28) else CREAM
	_icon(28,Vector2(124,r.get_center().y),c)
	u.txt(164,r.get_center().y+9,"开始训练" if training else ("选择载具" if land else "出  击"),24,c,u.bold)
	_shortcut(r.end.x-48,r.get_center().y,28,c)

func draw(panel):
	u=panel
	u.draw_texture_rect(shade,Rect2(0,0,990 if g.hangar.page==30 else 924,810),false)
	u.draw_texture_rect(floor_shade,Rect2(0,603,1440,207),false)
	match g.hangar.page:
		-1:_home()
		30:_brief()
		_:_list()
	_footer()
	var remaining:float=g.hangar.notice_until-g.menu_time
	if remaining>0:
		u.txt(1355,712,g.hangar.notice,19,Color(CREAM,minf(1.0,remaining*4)),u.bold,2,true)
