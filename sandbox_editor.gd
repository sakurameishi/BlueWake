extends RefCounted
# The player's seat and the force currently being edited are independent.
# Only validated plans go to disk or across the network.
const Armor=preload("res://armor.gd")
const Plan=preload("res://sandbox_plan.gd")
const Map=preload("res://sandbox_editor_map.gd")
const MODES:=Plan.MODES
const MODE_NAMES:=["登岛攻防","机场争夺","舰队决战","空中歼击","自由混战"]
const MAP_NAMES:={"sea":"西太平洋","iwo":"硫磺岛","okinawa":"冲绳岛"}
const SIDES:=["美军","日军"]
const STATIONS:=["甲","乙","丙"]
const BRANCHES:=["fighter","bomber","carrier","battleship","cruiser","destroyer","rifle","tank","aa","wave","lives"]
const NAMES:=["战斗机","轰炸机","航母","战列舰","巡洋舰","驱逐舰","步兵","装甲车辆总计","固定高炮","增援间隔","玩家总次数"]
const WEIGHTS:=["不驻防","轻兵","常规","重兵"]
const INK:=Color("0a1920")
const CREAM:=Color("f5f2e6")
const DIM:=Color("adc2c7")
const GOLD:=Color("eebe73")
const RULE:=Color("9fc3c842")
const HL:=Color("243a41")
const ERROR:=Color("ffa18a")
const TINT:=[Color("91d6ed"),Color("f49981")]
const FILES:=6
const STORAGE:="user://battle_plans"
var g
var plan:Dictionary
var team:=0
var side:=0
var post:=2
var page:=0
var layer:="route"
var chart:=Map.new()
var _storage:String
var _slots:Array=[]
var _focus:=""
var _buttons:={}
var _tabs:=["规则","兵力","部署","方案"]
var _opened:=false
var _prompt:=""
var _message:=""
var _until:=0
var _alert:=false
var _repeat:=""
var _delta:=0
var _next:=0
var _mouse:=false
var _mouse_pos:=Vector2.ZERO
var _u

func _init(game,storage:=STORAGE):
	g=game
	_storage=storage
	plan=preload("res://battle_rules.gd").new().defaults()

func open():
	g.mode="sandbox"
	g.capture()
	if not _opened:
		team=int(g.japanese)
		_opened=true
	set_page(page)

func set_page(index:int):
	page=posmod(index,4)
	_prompt=""
	_until=0
	_repeat=""
	_mouse=false
	_mouse_pos=Vector2.ZERO
	if page==2:
		layer="station" if plan.map=="sea" else "route"
	if page==3:_read_slots()
	_layout()
	_focus=["mode"+str(MODES.find(plan.mode)),"fighter"+str(side),"side","save0"][page]

func _status(message:String,warning:=false):
	_message=message
	_until=Time.get_ticks_msec()+3200
	_alert=warning

func _path(i:int)->String:
	return _storage.path_join("plan_%02d.json"%(i+1))

func _read_slots():
	_slots.clear()
	for i in FILES:
		var item:={}
		var file:=_path(i)
		if FileAccess.file_exists(file):
			var input:=FileAccess.open(file,FileAccess.READ)
			if input!=null and input.get_length()<=16384:
				item=Plan.decode(input.get_as_text())
				input.close()
		_slots.append(item)

func _write(i:int)->bool:
	var file:=_path(i)
	if DirAccess.make_dir_recursive_absolute(_storage)!=OK:return false
	var tmp:=file+".new"
	var output:=FileAccess.open(tmp,FileAccess.WRITE)
	if output==null:return false
	var body:=JSON.stringify(plan)
	output.store_string(body)
	output.flush()
	var ok:=output.get_error()==OK
	output.close()
	if not ok or FileAccess.get_file_as_string(tmp)!=body:return false
	return DirAccess.rename_absolute(tmp,file)==OK

func _archive(id:String):
	var i:=int(id.right(1))
	var save:=id.begins_with("save")
	if save and not Plan.issue(plan).is_empty():
		_status(Plan.issue(plan),true)
		return
	_read_slots()
	_layout()
	if not save and _slots[i].is_empty():
		_status("该位置没有可用的方案",true)
		return
	if (not save or FileAccess.file_exists(_path(i))) and _prompt!=id:
		_prompt=id
		_status("再次确认，覆盖方案 %02d"%(i+1) if save else "再次确认，用方案 %02d 替换当前编制"%(i+1))
		return
	_prompt=""
	if save:
		if _write(i):
			_read_slots()
			_layout()
			_status("方案 %02d 已保存到本机"%(i+1))
		else:_status("保存失败，请检查存档目录",true)
	else:
		plan=_slots[i].duplicate(true)
		set_page(0)
		_status("已载入方案 %02d"%(i+1))

func _layout():
	_buttons.clear()
	for i in 4:_buttons["tab"+str(i)]=Rect2(426+155*i,20,140,62)
	match page:
		0:
			for i in 5:_buttons["mode"+str(i)]=Rect2(54,166+i*55,524,51)
			_buttons.map=Rect2(54,458,524,58)
			_buttons.goal=Rect2(54,521,524,58)
			_buttons.minutes=Rect2(54,584,524,58)
		1:
			for i in BRANCHES.size():
				if plan.map=="sea" and i in [6,7,8]:continue
				for t in 2:
					_buttons[BRANCHES[i]+str(t)]=Rect2(209+188*t,_row(i),177,40)
			if plan.map!="sea":
				for t in 2:
					for j in Armor.ROSTERS[t].size():
						_buttons["mix%d%d"%[t,j]]=Rect2(648+t*363,281+j*81,346,72)
		2:
			_buttons.side=Rect2(54,167,524,51)
			_buttons.station=Rect2(54,241,524,56)
			if plan.map!="sea":
				if side==0:_buttons.beach=Rect2(54,303,524,56)
				_buttons.route=Rect2(54,365,524,56)
				_buttons.post=Rect2(54,483,524,56)
				_buttons.weight=Rect2(54,545,524,56)
		3:
			for i in FILES:
				_buttons["save"+str(i)]=Rect2(379,171+i*73,94,50)
				if not _slots[i].is_empty():_buttons["load"+str(i)]=Rect2(484,171+i*73,94,50)
			_buttons.reset=Rect2(54,614,226,41)
	_buttons.back=Rect2(54,724,125,54)
	_buttons.seat=Rect2(232,724,344,54)
	_buttons.join=Rect2(690,721,198,60)
	_buttons.host=Rect2(906,721,211,60)
	_buttons.solo=Rect2(1135,721,251,60)
	if not _buttons.has(_focus):_focus="tab"+str(page)

func _row(i:int)->int:
	if plan.map=="sea":return 181+53*(i if i<6 else i-3)
	return 160+42*i+int(i>=2)*5+int(i>=6)*5+int(i>=9)*7

func _hit(p:Vector2)->String:
	for id in _buttons:
		if _buttons[id].has_point(p):return id
	return ""

func _move_focus(id:String):
	if id.is_empty() or id==_focus:return
	_focus=id
	_prompt=""
	if page==2 and id in ["station","route","beach","post","weight"]:
		layer="post" if id=="weight" else id

func _maps()->Array:
	match plan.mode:
		"landing","fields":return ["iwo","okinawa"]
		"free":return ["iwo","okinawa","sea"]
		_:return ["sea"]

func _max_goal()->int:
	match plan.mode:
		"landing":return 9
		"fields":return 2
		"fleet":return mini(plan.teams[0].carrier,plan.teams[1].carrier)
		"air":return 50
		_:return 1

func _change(n:int,d:int,lo:int,hi:int,loop:=false)->int:
	if abs(d)>1:return lo if d<0 else hi
	if loop:return posmod(n+d-lo,hi-lo+1)+lo
	return clampi(n+d,lo,hi)

func _adjust(id:String,d:int):
	var unit:Dictionary=plan.teams[side]
	if id.begins_with("mix"):
		side=int(id[3])
		var slot:=int(id[4])
		unit=plan.teams[side]
		var mix:=Plan.distribution(unit,side)
		var max_value:int=Plan.CAPS.tank-unit.tank+mix[slot]
		if d>0 and max_value==mix[slot]:_status("该方装甲车辆已达 16 辆，请先减少其他车型",true)
		var amount:=_change(mix[slot],d,0,max_value)
		unit.tank+=amount-int(mix[slot])
		mix[slot]=amount
		unit.mix=mix
		return
	match id:
		"seat":team=1-team
		"map":
			var maps:=_maps()
			plan.map=maps[_change(maps.find(plan.map),d,0,maps.size()-1,true)]
		"minutes":
			plan.minutes=_change(maxi(0,plan.minutes-4),d,0,56)
			if plan.minutes:plan.minutes+=4
		"goal":
			if plan.mode!="free":plan.goal=_change(plan.goal,d,1,_max_goal())
		"side":
			side=1-side
			if layer=="beach":layer="route"
		"station":unit.station=_change(unit.station,d,0,2,true)
		"beach":unit.beach=_change(unit.beach,d,0,2,true)
		"route":unit.route=_change(unit.route,d,0,8,true)
		"post":post=_change(post,d,0,8,true)
		"weight":unit.garrison[post]=_change(unit.garrison[post],d,0,3)
		_:
			var key:=id.left(-1)
			var i:=BRANCHES.find(key)
			if i<0:return
			side=int(id.right(1))
			unit=plan.teams[side]
			var hi:int=Plan.CAPS[key]
			if key=="tank":unit.erase("mix")
			if key in ["fighter","bomber"]:
				hi-=unit.bomber if i==0 else unit.fighter
				if d>0 and unit[key]>=hi:
					_status("该方 AI 战机已达上限，先减少另一机种，再增加"+NAMES[i],true)
			if key=="carrier" and d<0 and unit.carrier==1:_status("双方各需保留一艘母舰供玩家起降")
			if key=="wave":
				unit.wave=_change(maxi(0,unit.wave-14),d,0,106)
				if unit.wave:unit.wave+=14
			else:
				unit[key]=_change(unit[key],d,1 if key=="carrier" else 0,hi)
			if key=="carrier" and plan.mode=="fleet":plan.goal=mini(plan.goal,_max_goal())
	_layout()

func _activate(id:String):
	if id.begins_with("tab"):set_page(int(id.right(1)))
	elif id.begins_with("mode"):
		var code:String=MODES[int(id.right(1))]
		if code!=plan.mode:Plan.change_mode(plan,code)
	elif id.begins_with("save") or id.begins_with("load"):_archive(id)
	elif id=="reset":
		if _prompt=="reset":
			plan=preload("res://battle_rules.gd").new().defaults()
			set_page(0)
			_status("已恢复默认编制")
		else:
			_prompt="reset"
			_status("再次确认，恢复默认编制。已保存的方案会保留")
	elif id=="back":
		g.mode="hangar"
		g.hangar.show_page(g.hangar.DEPLOY,g.hangar.SANDBOX)
		g.capture()
	elif id in ["host","solo","join"]:
		var issue:String=Plan.issue(plan)
		if id!="join" and not issue.is_empty():
			_status(issue,true)
			return
		if id=="solo":g.online.solo(plan.duplicate(true),team)
		else:g.online.open_sandbox(plan.duplicate(true),team,id=="host")
	elif page==1 and id.left(-1) in BRANCHES:
		_move_focus(id.left(-1)+str(1-int(id.right(1))))
	else:_adjust(id,1)

func _click(p:Vector2):
	_repeat=""
	if chart.AREA.has_point(p) and (page!=1 or plan.map=="sea"):
		var spot:Array=chart.pick(self,p)
		if not spot.is_empty():
			if page!=2:set_page(2)
			var id:String=spot[0]
			var index:int=spot[1]
			if id=="station":side=spot[2]
			if id=="beach":side=0
			if id=="post" and layer=="route":id="route"
			if id=="post":post=index
			else:plan.teams[side][id]=index
			_layout()
			_move_focus(id)
			layer=id
		return
	var id:=_hit(p)
	if id.is_empty():return
	_move_focus(id)
	var r:Rect2=_buttons[id]
	if id.begins_with("mix"):
		if p.x<r.end.x-135:return
		_delta=-1 if p.x<r.end.x-76 else 1
		_adjust(id,_delta)
		_repeat=id
		_next=Time.get_ticks_msec()+360
	elif id in ["side","seat"]:
		var split:=r.get_center().x if id=="side" else 452.0
		if (side if id=="side" else team)!=int(p.x>split):_adjust(id,1)
	elif id in ["map","goal","minutes","station","route","beach","post","weight"] or id.left(-1) in BRANCHES:
		if r.size.x>200 and p.x<r.position.x+218:return
		var part:=p.x-r.position.x-(218 if r.size.x>200 else 0)
		if id.left(-1) in BRANCHES and part>42 and part<r.size.x-42:
			# Drag for large changes. Wheel and arrows still step by one.
			_scale(p)
			_repeat="scale"
			return
		_delta=-1 if part<48 else 1
		_adjust(id,_delta)
		if id in ["minutes","goal","weight"] or id.left(-1) in BRANCHES:
			_repeat=id
			_next=Time.get_ticks_msec()+360
	else:_activate(id)

func _scale(p:Vector2):
	var key:=_focus.left(-1)
	var i:=BRANCHES.find(key)
	if i<0:return
	var r:Rect2=_buttons[_focus]
	var t:=clampf((p.x-r.position.x-42)/(r.size.x-84),0.0,1.0)
	var unit:Dictionary=plan.teams[int(_focus.right(1))]
	var hi:int=Plan.CAPS[key]
	if key=="tank":unit.erase("mix")
	if i<2:hi-=unit.bomber if i==0 else unit.fighter
	if key=="wave":
		unit.wave=roundi(t*106)
		if unit.wave>0:unit.wave+=14
	else:
		unit[key]=roundi(lerpf(1 if key=="carrier" else 0,hi,t))
		if key=="carrier" and plan.mode=="fleet":plan.goal=mini(plan.goal,_max_goal())

func event(ev):
	if ev is InputEventMouseMotion:
		_mouse=true
		_mouse_pos=ev.position
		if _repeat=="scale" and ev.button_mask&MOUSE_BUTTON_MASK_LEFT:_scale(ev.position)
		return
	if ev is InputEventMouseButton:
		_mouse=true
		_mouse_pos=ev.position
		if ev.button_index==MOUSE_BUTTON_LEFT:
			if ev.pressed:_click(ev.position)
			else:_repeat=""
			return
	var act:String=g.keys.action(ev,"settings")
	if act.is_empty():return
	_repeat=""
	var ids:Array=_buttons.keys()
	var current:=ids.find(_focus)
	_mouse=ev is InputEventMouseButton
	if not _mouse:_mouse_pos=Vector2.ZERO
	match act:
		"back","resume":
			if not _prompt.is_empty():_prompt="";_until=0
			else:_activate("back")
		"accept":_activate(_focus)
		"tab":set_page(page+1)
		"up","down":
			var d:=-1 if act=="up" else 1
			if page==1 and _focus.left(-1) in BRANCHES:
				var target:int=current+d*2
				if d<0 and target<4:target=1
				if d>0 and ids[target].left(-1) not in BRANCHES:target=ids.find("mix00") if _buttons.has("mix00") else ids.find("back")
				_move_focus(ids[target])
			else:_move_focus(ids[posmod(current+d,ids.size())])
		"left","right","first","last","scroll_up","scroll_down":
			if _mouse:
				var id:=_hit(ev.position)
				if id.is_empty():return
				_move_focus(id)
			var dir:int={"left":-1,"right":1,"first":-2,"last":2,"scroll_up":1,"scroll_down":-1}[act]
			if _focus.begins_with("tab"):set_page(int(_focus.right(1))+signi(dir))
			elif _focus.begins_with("mode"):
				var next:=posmod(MODES.find(plan.mode)+dir,5)
				_move_focus("mode"+str(next))
				_activate(_focus)
			elif _focus in ["back","join","host","solo"] or _focus.begins_with("save") or _focus.begins_with("load"):
				_move_focus(ids[posmod(current+signi(dir),ids.size())])
			else:_adjust(_focus,dir)

func _hot(id:String)->bool:
	return _buttons[id].has_point(_mouse_pos) if _mouse else id==_focus

func _header():
	_u.box(0,0,1440,810,Color("071820f9"))
	_u.box(0,0,1440,90,Color("0d202af2"))
	_u.badge(105,47)
	_u.txt(179,57,"沙盒编辑器",30,CREAM,_u.bold)
	_u.line(54,89,1386,89,RULE)
	for i in 4:
		var id:="tab"+str(i)
		var r:Rect2=_buttons[id]
		var c:=GOLD if i==page or _hot(id) else DIM
		if _hot(id):_u.draw_rect(r,HL)
		if i==page:_u.box(r.position.x+11,87,r.size.x-22,3,GOLD)
		_u.txt(r.position.x+23,56,"0%d"%(i+1),17,c,_u.digits)
		_u.txt(r.position.x+58,58,_tabs[i],22,c,_u.bold)
	_u.txt(1386,55,"O P E R A T I O N S   /   1 9 4 5",15,DIM,_u.digits,2)

func _section(y:int,title:String,detail:=""):
	_u.txt(55,y,title,18,GOLD,_u.bold)
	_u.fit(577,y,355,detail,15,DIM,_u.regular,2)

func _arrow(x:float,y:float,dir:int,c:Color):
	_u.line(x-4*dir,y-7,x+3*dir,y,c,1.8)
	_u.line(x+3*dir,y,x-4*dir,y+7,c,1.8)

func _selector(id:String,label:String,value:String,locked:=false,active:=false):
	var r:Rect2=_buttons[id]
	var y:=r.get_center().y
	var hot:=_hot(id)
	if hot or active:_u.draw_rect(r,HL if hot else Color("152f3a"))
	if active:_u.box(r.position.x,y-27,3,54,GOLD)
	_u.line(54,r.end.y,578,r.end.y,RULE)
	var tone:=GOLD if hot or active else CREAM
	_u.txt(70,y+7,label,19,DIM,_u.regular)
	_u.fit(425,y+7,213,value,20,DIM if locked else tone,_u.bold,1)
	if not locked:
		_arrow(296,y,-1,tone)
		_arrow(554,y,1,tone)

func _rules():
	_section(147,"作战类型","选择任务后，可调整战区与胜利条件")
	var detail:=["登陆并占领指定数量的据点","争夺跑道与前进基地","击沉敌方航母","率先达到击落目标","不设主目标，自由交战"]
	for i in 5:
		var id:="mode"+str(i)
		var r:Rect2=_buttons[id]
		var y:=r.get_center().y
		var active:bool=plan.mode==MODES[i]
		var c:=INK if active else CREAM
		if active or _hot(id):_u.draw_rect(r,GOLD if active else HL)
		if active:_u.box(47,r.position.y,3,r.size.y,GOLD)
		_u.ring(Vector2(76,y),7,c,1.4)
		if active:_u.draw_circle(Vector2(76,y),3.6,c,true,-1,true)
		_u.txt(99,y+7,MODE_NAMES[i],20,c,_u.bold)
		_u.txt(560,y+6,detail[i],16,INK if active else DIM,_u.regular,2)
	_selector("map","作战区域",MAP_NAMES[plan.map],_maps().size()<2)
	var condition:String={"landing":"占领 %d 区","fields":"占领 %d 座机场","fleet":"击沉 %d 艘航母","air":"击落 %d 架","free":""}[plan.mode]
	_selector("goal","胜利目标","无" if condition.is_empty() else condition%plan.goal,_max_goal()==1)
	_selector("minutes","作战时限",_minutes(plan))

func _minutes(p:Dictionary)->String:
	return "%d 分钟"%p.minutes if p.minutes>0 else "不限时"

func _insignia(x:float,y:float,t:int):
	var point:=Vector2(x,y)
	_u.draw_circle(point,11,CREAM,true,-1,true)
	if t==1:_u.draw_circle(point,6.7,Color("c1443b"),true,-1,true)
	else:
		_u.draw_circle(point,10,Color("21425c"),true,-1,true)
		var star:=PackedVector2Array()
		for j in 10:star.append(point+Vector2.UP.rotated(j*PI/5.0)*(9 if j%2==0 else 4))
		_u.draw_colored_polygon(star,CREAM)

func _forces():
	_u.txt(55,145,"双方编制",18,GOLD,_u.bold)
	for t in 2:
		var x:=297+188*t
		_insignia(x-33,138,t)
		_u.txt(x+6,145,SIDES[t],19,TINT[t],_u.bold,1)
		for i in BRANCHES.size():
			var key:String=BRANCHES[i]
			var id:=key+str(t)
			if not _buttons.has(id):continue
			var r:Rect2=_buttons[id]
			var y:=r.get_center().y
			var hot:=_hot(id)
			var value:int=plan.teams[t][key]
			var label:=str(value)
			if key=="rifle":label="%d 人"%value
			if key=="wave":label="%d 秒"%value if value else "关闭"
			if key=="lives" and value==0:label="无限"
			if t==0:
				if i in [2,6,9]:_u.line(54,y-24,574,y-24,RULE)
				_u.txt(55,y+6,NAMES[i],18,CREAM,_u.regular)
			_u.draw_rect(r,HL if hot else Color("102933"))
			if hot:_u.draw_rect(r,GOLD,false,1.3)
			var c:Color=GOLD if hot else DIM
			for k in [-1,1]:_u.line(x+k*69-6,y,x+k*69+6,y,c,1.9)
			_u.line(x+69,y-6,x+69,y+6,c,1.9)
			_u.txt(x,y+5,label,18,CREAM,_u.bold,1)
			var amount:float=float(value)/Plan.CAPS[key]
			_u.box(x-46,y+14,92,2,RULE)
			if value>0:_u.box(x-46,y+14,92*amount,2,TINT[t])

func _switch(id:String,title:String,n:int):
	var r:Rect2=_buttons[id]
	var y:=r.get_center().y
	var w:float=r.size.x*0.5 if id=="side" else 124
	if id=="seat":_u.txt(236,y+7,title,18,DIM,_u.regular)
	for t in 2:
		var x:=r.end.x-(2-t)*w
		var selected:=n==t
		var b:=Rect2(x+1,r.position.y,w-2,r.size.y)
		_u.draw_rect(b,HL if selected else Color("102833"))
		if selected:
			_u.box(x+1,r.end.y-3,w-2,3,TINT[t])
			if _hot(id):_u.draw_rect(b,GOLD,false,1)
		_insignia(x+w*0.5-29,y,t)
		_u.txt(x+w*0.5+12,y+6,SIDES[t],18,TINT[t] if selected else DIM,_u.bold,1)

func _deploy():
	var data:Dictionary=plan.teams[side]
	_section(147,"部署兵力","选择要部署的部队")
	_switch("side","",side)
	_selector("station","舰队集结区",STATIONS[data.station]+" 区",false,layer=="station")
	if plan.map=="sea":
		for t in 2:
			var a:Dictionary=plan.teams[t]
			var y:=364+120*t
			_u.txt(55,y,SIDES[t]+"舰队    /    "+STATIONS[a.station]+" 区",20,TINT[t],_u.bold)
			_u.txt(55,y+38,"航母 %d    战列舰 %d    巡洋舰 %d    驱逐舰 %d"%[a.carrier,a.battleship,a.cruiser,a.destroyer],18,CREAM,_u.regular)
		return
	var sectors:Array=Map.SECTORS[plan.map]
	if side==0:
		var i:int=data.beach
		_selector("beach","登陆滩头",["A","B","C"][i]+"  /  "+Map.BEACHES[plan.map][i],false,layer=="beach")
	else:_u.txt(70,338,"守军优先使用己方机场起飞",17,DIM,_u.regular)
	_selector("route","主攻方向" if side==0 else "反攻方向",sectors[data.route],false,layer=="route")
	_section(466,"驻军分配","占领据点后按权重分兵" if side==0 else "按权重分配各据点的守军")
	_selector("post","驻防据点",sectors[post],false,layer=="post")
	_selector("weight","驻军权重",WEIGHTS[data.garrison[post]],false,layer=="post")
	_u.txt(70,636,"地图上的短杠表示该阵营的驻军权重",16,DIM,_u.regular)

func _button(id:String,text:String,main:=false):
	var r:Rect2=_buttons[id]
	var hot:=_hot(id)
	var active:=_prompt==id or main
	_u.draw_rect(r,(Color("ffe0a0") if hot else GOLD) if active else (HL if hot else Color("102a36")))
	if not active or hot:_u.draw_rect(r,GOLD if hot else RULE,false,1.4)
	_u.fit(r.get_center().x,r.get_center().y+7,r.size.x-16,"确认" if _prompt==id else text,21 if main else 18,INK if active else (GOLD if hot else CREAM),_u.bold,1)

func _archives():
	_section(147,"本机方案","可保留六套作战配置")
	for i in FILES:
		var entry:Dictionary=_slots[i]
		var y:=196+73*i
		_u.txt(56,y+6,"%02d"%(i+1),18,GOLD,_u.digits)
		_button("save"+str(i),"保存")
		if entry.is_empty():_u.txt(99,y+6,"空位",18,DIM,_u.regular)
		else:
			_u.txt(99,y-2,Plan.NAMES[entry.mode]+"   /   "+MAP_NAMES[entry.map],18,CREAM,_u.bold)
			_u.txt(99,y+20,_minutes(entry),15,DIM,_u.regular)
			_button("load"+str(i),"载入")
		_u.line(54,y+36,578,y+36,RULE)
	_button("reset","恢复默认编制")

func _footer():
	_u.line(54,702,1386,702,RULE)
	var message:String
	match page:
		0:
			message="修改规则后，在兵力与部署页安排双方阵容"
			if plan.mode in ["landing","fields"]:message="美军占领目标并守住 45 秒，日军负责阻击"
		1:message="每方最多 8 架 AI 战机。按住加减键连调，拖动数字可快速调整"
		2:message="先选左侧部署项，再点地图上的位置，或用两侧箭头调整"
		_:message="方案只记录作战规则、双方编制与战区部署"
	var issue:String=Plan.issue(plan)
	var c:=DIM
	if not issue.is_empty():message=issue;c=ERROR
	if _until>Time.get_ticks_msec():
		message=_message
		c=ERROR if _alert else GOLD
	_u.fit(55,681,770,message,16,c,_u.regular)
	var hints:String="%s / %s 选择     %s / %s 调整     %s 确认"%[g.keys.hint("up"),g.keys.hint("down"),g.keys.hint("left"),g.keys.hint("right"),g.keys.hint("accept")]
	_u.fit(1385,681,525,hints,16,DIM,_u.regular,2)
	_button("back","返回")
	_switch("seat","我方阵营",team)
	_button("join","加入房间")
	_button("host","创建房间")
	_button("solo","单人出击",true)

func draw(ui):
	_u=ui
	if _repeat!="" and _repeat!="scale" and Time.get_ticks_msec()>=_next:
		if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _hit(_mouse_pos)==_repeat:
			_adjust(_repeat,_delta)
			_next=Time.get_ticks_msec()+72
		else:_repeat=""
	_header()
	match page:
		0:_rules()
		1:_forces()
		2:_deploy()
		3:_archives()
	if page==1 and plan.map!="sea":_vehicles()
	else:chart.draw(ui,self)
	_footer()

func _vehicles():
	_u.box(620,120,766,526,Color("0c2029"))
	_u.txt(648,158,"装甲分队",22,CREAM,_u.bold)
	_u.fit(1356,156,525,"调整左侧总数可恢复自动配车，玩家载具单独选择",16,DIM,_u.regular,2)
	_u.line(648,181,1358,181,RULE)
	for t in 2:
		var x:=648+t*363
		var team_data:Dictionary=plan.teams[t]
		var mix:=Plan.distribution(team_data,t)
		_insignia(x+14,219,t)
		_u.txt(x+40,226,SIDES[t],20,TINT[t],_u.bold)
		_u.txt(x+330,225,"%02d  /  16"%team_data.tank,20,CREAM,_u.digits,2)
		_u.box(x,245,346,4,RULE)
		_u.box(x,245,346*team_data.tank/16.0,4,TINT[t])
		for j in mix.size():
			var spec:Dictionary=Armor.TYPES[Armor.ROSTERS[t][j]]
			var id:="mix%d%d"%[t,j]
			var r:Rect2=_buttons[id]
			var y:=r.get_center().y
			var hot:=_hot(id)
			_u.draw_rect(r,HL if hot else Color("132d37"))
			if hot:_u.draw_rect(r,GOLD,false,1.3)
			_u.box(x,y-16,3,32,GOLD if spec.aa else TINT[t])
			_u.fit(x+16,y-2,185,spec.label,18,CREAM,_u.bold)
			_u.fit(x+16,y+21,185,"%s    %s mm"%[spec.class_label,str(spec.caliber)],14,DIM,_u.regular)
			var c:Color=GOLD if hot else DIM
			for h in [x+233,x+321]:_u.line(h-7,y,h+7,y,c,2)
			_u.line(x+321,y-7,x+321,y+7,c,2)
			_u.txt(x+277,y+7,str(mix[j]),20,CREAM,_u.bold,1)
	_u.fit(648,632,700,"自行防空车随装甲部队推进，固定高炮守卫阵地和跑道。",16,DIM)
