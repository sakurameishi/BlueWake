extends RefCounted
# Slots use positive Godot key codes, -1..-9 for mouse buttons, -100-n
# for pad buttons, and -200-2n / -201-2n for the two halves of a pad axis.
const PATH:="user://bindings.cfg"
# Only these default slots changed from the unversioned layout. A saved
# binding that differs from its old default (including 0) is a user edit.
const OLD_PRIMARY:={"wheel_up":-4,"wheel_down":-5,"drop":-2,"gunsight":KEY_0,
	"rocket":KEY_1,"bomb":KEY_2,"torpedo":KEY_3}
const FLY:="flying online"
const AIR:="flying online lesson"
const VIEWS:="flying online lesson demo"
const MENUS:="hangar menu pause result"
const CHART:="chart inspect"
const PAD_NAMES:=["A","B","X","Y","Back","Guide","Start","左摇杆按下","右摇杆按下","LB","RB","十字 ↑","十字 ↓","十字 ←","十字 →","扩展"]
const AXES:=["左杆 ←","左杆 →","左杆 ↑","左杆 ↓","右杆 ←","右杆 →","右杆 ↑","右杆 ↓","LT −","LT","RT −","RT"]
const MOUSE:=["","左键","右键","中键","滚轮 ↑","滚轮 ↓","滚轮 ←","滚轮 →","侧键 1","侧键 2"]
const CONTINUOUS:=["pitch_up","pitch_down","roll_left","roll_right","yaw_left","yaw_right","brake","throttle_up","throttle_down","boost","rear","shoot","drop","chart_select","drive_forward","drive_reverse","drive_left","drive_right","brake_track","trigger","coax","fix","turret_left","turret_right","elevate","depress"]
var groups:=["驾驶","武器与观察","机载设备","作战图","机库","菜单与界面","飞行教学","装甲驾驶"]
var g
var classic:=false
var custom:=false
var error:=false
var _pad:=false
var _rows:=[]
var _titles:={}
var _contexts:={}
var _defaults:={}
var _slots:={}
var _events:={}
var _axis_held:={}
var _path:String

func _init(game,path:=PATH):
	g=game
	_path="" if path==PATH and g.headless else path
	var cfg:=ConfigFile.new()
	var loaded:=not _path.is_empty() and cfg.load(_path)==OK
	classic=loaded and cfg.get_value("profile","classic",false)==true
	_layout()
	if loaded:
		var legacy:=not cfg.has_section_key("profile","layout")
		# Migrate only the untouched pair. Keep user inversions and unbound slots.
		var old_up=cfg.get_value("actions","pitch_up",[])
		var old_down=cfg.get_value("actions","pitch_down",[])
		var migrate_pitch:bool=cfg.get_value("profile","layout",0) in [0,1,2] and old_up is Array and old_down is Array and old_up.size()==3 and old_down.size()==3 and old_up[2]==-202 and old_down[2]==-203
		# Bindings are keyed by stable action names, not their row positions.
		# Ignore incompatible fields; never let a stale config alias two actions.
		for id in _slots:
			var saved=cfg.get_value("actions",id,[])
			if not saved is Array or saved.size()!=3:continue
			for c in 3:
				if migrate_pitch and c==2 and id in ["pitch_up","pitch_down"]:continue
				var k=saved[c]
				if k is int and (k==0 or (is_pad(k)==(c==2) and allowed(id,k))):
					if legacy:
						if c==0 and OLD_PRIMARY.get(id)==k:continue
						if c==1 and id in ["prev_weapon","next_weapon"] and k==0:continue
					if k!=_slots[id][c]:_assign(id,c,k)
	_rebuild()

func _row(group:int,id:String,name_:String,contexts:String,k:int=0,pad:int=0,k2:int=0):
	_rows[group].append(id)
	_titles[id]=name_
	_contexts[id]=contexts.split(" ")
	_defaults[id]=[k,k2,pad]

func _layout():
	_rows.clear()
	for i in groups.size(): _rows.append([])
	_defaults.clear()
	_row(0,"pitch_up","抬头 / 拉杆",AIR,KEY_UP if classic else KEY_W,-203)
	_row(0,"pitch_down","低头 / 推杆",AIR,KEY_DOWN if classic else KEY_S,-202)
	_row(0,"roll_left","左倾 / 左滚",AIR,KEY_A if classic else KEY_Q,-200)
	_row(0,"roll_right","右倾 / 右滚",AIR,KEY_D if classic else KEY_E,-201)
	_row(0,"yaw_left","左方向舵",AIR,KEY_Q if classic else KEY_A,-204)
	_row(0,"yaw_right","右方向舵",AIR,KEY_E if classic else KEY_D,-205)
	_row(0,"throttle_up","增加油门",AIR,KEY_W if classic else KEY_SHIFT,-206)
	_row(0,"throttle_down","减少油门",AIR,KEY_S if classic else KEY_CTRL,-207)
	_row(0,"boost","直推满油门",AIR,KEY_SHIFT if classic else 0)
	_row(0,"wheel_up","油门增加 5%",AIR)
	_row(0,"wheel_down","油门减少 5%",AIR)
	_row(0,"brake","轮刹 / 减速",AIR,KEY_B,-100)
	_row(0,"level","自动改平 / 教学回杆",AIR,KEY_X,-101)
	_row(0,"mode","直操 / 鼠标指向",FLY,KEY_R,-107)
	_row(1,"shoot","发射所选武器",FLY,-1,-211)
	_row(1,"aim","光学瞄准",FLY,-2)
	_row(1,"drop","发射 / 投放挂载",FLY,0,-209,KEY_SPACE)
	_row(1,"prev_weapon","上一种武器",FLY,0 if classic else KEY_Z,-109,-4)
	_row(1,"next_weapon","下一种武器",FLY,0 if classic else KEY_C,-110,-5)
	_row(1,"gunsight","机炮",FLY,KEY_1)
	_row(1,"rocket","火箭弹",FLY,KEY_2)
	_row(1,"bomb","航弹",FLY,KEY_3)
	_row(1,"torpedo","鱼雷",FLY,KEY_4)
	_row(1,"assist","光学辅助",FLY,KEY_Y)
	_row(1,"sight_minus","瞄具调低",FLY,KEY_BRACKETLEFT)
	_row(1,"sight_plus","瞄具调高",FLY,KEY_BRACKETRIGHT)
	_row(1,"target","切换目标",FLY,KEY_TAB,-112)
	_row(1,"view","切换视角",VIEWS,KEY_V,-108)
	_row(1,"zoom","放大视野",VIEWS,KEY_C if classic else KEY_U)
	_row(1,"rear","向后看",AIR,KEY_Z if classic else KEY_K)
	_row(2,"gear","起落架",FLY,KEY_G,-102)
	_row(2,"flaps","襟翼",FLY,KEY_F,-111)
	_row(2,"hook","尾钩",FLY,KEY_H,-103)
	_row(2,"airframe","起飞位更换机型","deck online_deck",KEY_P,-115)
	_row(2,"loadout","甲板更换挂载",FLY,KEY_J)
	_row(2,"nav","返航导航",FLY,KEY_N,-113)
	_row(2,"ils","自动着陆 / 待命",FLY,KEY_L,-114)
	_row(2,"info","精简仪表",FLY,KEY_I)
	_row(2,"chart","作战图 / 联机战绩",FLY+" "+CHART,KEY_O,-104)
	for i in 6:
		_row(3,"order"+str(i+1),["防空 / 步兵","护航 / 坦克","侦察 / 舰炮","攻击 / 护航","召回","地面空袭"][i],"chart",KEY_1+i,0,KEY_KP_1+i)
	_row(3,"chart_select","地图选点 / 近看拖动",CHART,-1)
	_row(3,"inspect","近看现场",CHART,KEY_V,-108)
	_row(3,"reset_target","重选任务目标","chart",KEY_R)
	_row(3,"prev_target","地图上一目标","chart",KEY_LEFT,-113)
	_row(3,"next_target","地图下一目标","chart",KEY_RIGHT,-114)
	_row(3,"scroll_up","向上滚动 / 拉近",CHART+" settings",-4,-109)
	_row(3,"scroll_down","向下滚动 / 拉远",CHART+" settings",-5,-110)
	_row(3,"exit_inspect","退出近看","inspect",-2)
	for i in 7:
		_row(4,"mission"+str(i+1),["破晓行动","长空警戒","同翼远征","海雾寻踪","舰队决战","硫磺岛","冲绳岛"][i],"hangar",KEY_1+i)
	_row(4,"online","联机对战","hangar",KEY_8)
	_row(4,"school","飞行教学","hangar",KEY_9)
	_row(4,"training","着舰训练","hangar",KEY_T)
	_row(4,"side","切换阵营","hangar",KEY_P,-102)
	_row(4,"exit","退出游戏","hangar")
	_row(5,"settings","操纵设置",MENUS+" settings",KEY_F2,-103)
	_row(5,"flight_settings","飞行时操纵设置",FLY,KEY_F2)
	_row(5,"quality","画质切换",MENUS+" "+VIEWS+" "+CHART,KEY_F3)
	_row(5,"sound","游戏声音",MENUS+" "+VIEWS+" "+CHART,KEY_M)
	_row(5,"pause","暂停 / 联机退出确认",FLY,KEY_F1,-106)
	_row(6,"lesson_pause","暂停教学","lesson demo",KEY_F1)
	_row(5,"back","返回 / 退出确认",MENUS+" "+CHART+" settings crash connect leaving",KEY_ESCAPE,-101)
	_row(5,"leave_flight","暂停 / 退出飞行",FLY,KEY_ESCAPE)
	_row(6,"lesson_exit","退出教学","lesson demo",KEY_ESCAPE,-106)
	_row(5,"resume","暂停时继续 / 返回","pause menu result chart settings",0,-106)
	_row(5,"accept","确认 / 选择",MENUS+" chart settings crash connect leaving",KEY_ENTER,-100,KEY_KP_ENTER)
	_row(5,"restart","重飞 / 胜利后返航","pause result",KEY_R)
	_row(5,"hangar","暂停时回机库","pause",KEY_BACKSPACE)
	_row(5,"up","上移选择",MENUS+" chart settings",KEY_UP,-111)
	_row(5,"down","下移选择",MENUS+" chart settings",KEY_DOWN,-112)
	_row(5,"left","向左调节","settings menu",KEY_LEFT,-113)
	_row(5,"right","向右调节","settings menu",KEY_RIGHT,-114)
	_row(5,"tab","下一选项","settings connect",KEY_TAB)
	_row(5,"first","调至最小","settings",KEY_HOME)
	_row(5,"last","调至最大","settings",KEY_END)
	_row(5,"reset","恢复默认","settings",KEY_R)
	_row(5,"edit_keys","编辑按键","settings",KEY_K,-102)
	_row(6,"lesson1","选择筋斗", "lesson demo",KEY_1)
	_row(6,"lesson2","选择轴滚", "lesson demo",KEY_2)
	_row(6,"lesson3","选择桶滚", "lesson demo",KEY_3)
	_row(6,"prev_lesson","上一课", "lesson demo",0,-109)
	_row(6,"next_lesson","下一课", "lesson demo",0,-110)
	_row(6,"demo","观看 / 重播", "lesson demo",KEY_P,-103)
	_row(6,"demo_pause","暂停 / 继续演示","demo",KEY_SPACE,-100)
	_row(6,"retry","重新练习","lesson demo",KEY_T,-104)
	_row(2,"deck_loadout","甲板挂载快捷键","deck online_deck",0,-107)
	_row(7,"drive_forward","前进","armor",KEY_W,-202)
	_row(7,"drive_reverse","倒车","armor",KEY_S,-203)
	_row(7,"drive_left","左转","armor",KEY_A,-200)
	_row(7,"drive_right","右转","armor",KEY_D,-201)
	_row(7,"brake_track","制动","armor",KEY_B,-100)
	_row(7,"trigger","主武器","armor",-1,-211)
	_row(7,"coax","机枪射击 / 联射","armor",KEY_SPACE,-110)
	_row(7,"mg_station","切换机枪位","armor",KEY_G,-112)
	_row(7,"scope","炮手瞄具","armor",-2,-209)
	_row(7,"armor_zoom","切换倍率","armor",KEY_V,-108)
	_row(7,"ap","穿甲弹","armor",KEY_1,-113)
	_row(7,"he","榴弹","armor",KEY_2,-114)
	_row(7,"cycle_shell","切换弹种","armor",-4,-109,-5)
	_row(7,"swap_vehicle","沙盒补给区换乘","armor",KEY_J,-103)
	_row(7,"fix","停车灭火 / 抢修","armor",KEY_F,-102)
	_row(7,"turret_left","炮塔向左","armor",KEY_LEFT,-204)
	_row(7,"turret_right","炮塔向右","armor",KEY_RIGHT,-205)
	_row(7,"elevate","抬高炮口","armor",KEY_UP,-206)
	_row(7,"depress","压低炮口","armor",KEY_DOWN,-207)
	for id in ["sound","quality","chart","flight_settings","pause","leave_flight"]:_contexts[id].append("armor")
	for id in _contexts:
		if id=="mode":continue
		if "flying" in _contexts[id]:_contexts[id].append("deck")
		if "online" in _contexts[id]:_contexts[id].append("online_deck")
	_slots=_defaults.duplicate(true)

func rows(group:int)->Array:return _rows[group]
func title(id:String)->String:return _titles.get(id,id)
func slot(id:String,col:int)->int:return _slots[id][col] if id in _slots else 0
func is_pad(token:int)->bool:return token<= -100
func allowed(id:String,token:int)->bool:
	if not id in _slots:return false
	if token==0:return true
	if token>0:return token<KEY_UNKNOWN and not OS.get_keycode_string(token).is_empty()
	if token<=-200:return token>=-211 and token not in [-208,-210]
	if token<=-100:return token>=-131
	return token>=-9 and not (id in CONTINUOUS and token in [-4,-5,-6,-7])

func text(token:int)->String:
	if token==0:return "未绑定"
	if token>0:
		match token:
			KEY_SPACE:return "空格"
			KEY_ESCAPE:return "Esc"
			KEY_BACKSPACE:return "退格"
			KEY_UP:return "↑"
			KEY_DOWN:return "↓"
			KEY_LEFT:return "←"
			KEY_RIGHT:return "→"
			KEY_KP_ENTER:return "小键盘回车"
			KEY_BRACKETLEFT:return "["
			KEY_BRACKETRIGHT:return "]"
		return OS.get_keycode_string(token)
	if token<=-200:return AXES[-token-200]
	if token<=-100:
		var i:=-token-100
		return PAD_NAMES[i] if i<PAD_NAMES.size() else "手柄 "+str(i)
	return MOUSE[-token]

func label(id:String,pad:=false)->String:
	var token:=slot(id,2 if pad else 0)
	if token==0 and not pad:token=slot(id,1)
	return text(token)

func hint(id:String)->String:
	if slot(id,2)!=0 and (_pad or (slot(id,0)==0 and slot(id,1)==0)):
		return "手柄 "+label(id,true)
	return label(id)

func conflicts(id:String,col:int,token:int)->Array:
	var result:=[]
	if token==0:return result
	for other in _slots:
		for i in 3:
			if (other==id and i==col) or _slots[other][i]!=token:continue
			for context in _contexts[id]:
				if context in _contexts[other]:
					result.append(other)
					break
	return result

func _rebuild():
	_events.clear()
	_axis_held.clear()
	for id in _slots:
		for c in 3:
			var token:int=_slots[id][c]
			if token==0:continue
			if not conflicts(id,c,token).is_empty():
				_slots[id][c]=0
				continue
			for context in _contexts[id]:
				if not _events.has(context):_events[context]={}
				_events[context][token]=id
	custom=_slots!=_defaults

func _save()->bool:
	_rebuild()
	if not _path.is_empty():
		var cfg:=ConfigFile.new()
		cfg.set_value("profile","classic",classic)
		cfg.set_value("profile","layout",3)
		for id in _slots:cfg.set_value("actions",id,_slots[id])
		error=cfg.save(_path)!=OK
	if g.hints!=null:g.hints.changed()
	return not error

# A saved custom key also wins over a newly introduced default in the
# same context, regardless of their row order in the editor.
func _assign(id:String,col:int,token:int):
	for other in conflicts(id,col,token):
		for i in 3:
			if _slots[other][i]==token:_slots[other][i]=0
	_slots[id][col]=token

func bind(id:String,col:int,token:int)->bool:
	if not allowed(id,token) or col<0 or col>2 or (token!=0 and is_pad(token)!=(col==2)):return false
	if _slots[id][col]==token and not error:return true
	_assign(id,col,token)
	return _save()

func preset(old:bool)->bool:
	classic=old
	_layout()
	if g.drive!=null and g.f!=null and not (g.school!=null and g.school.active):
		if g.guidance and g.approach.carrier_active():g.approach.was_direct=not classic
		elif g.f.state!="air":g.drive.reset(not classic and not g.practice)
		elif g.drive.active==classic:g.drive.toggle()
	return _save()

func capture(ev)->int:
	if ev is InputEventKey and ev.pressed and not ev.echo:
		return ev.keycode if ev.keycode!=KEY_NONE else ev.physical_keycode
	if ev is InputEventMouseButton and ev.pressed:return -ev.button_index
	if ev is InputEventJoypadButton and ev.pressed:return -100-ev.button_index
	if ev is InputEventJoypadMotion and absf(ev.axis_value)>0.68:
		return -200-2*ev.axis-int(ev.axis_value>0)
	return 0

func action(ev,context:String)->String:
	var token:=capture(ev)
	if ev is InputEventJoypadMotion:
		if absf(ev.axis_value)<0.36:_axis_held.erase(ev.axis)
		if token==0 or _axis_held.get(ev.axis,0)==token:return ""
		_axis_held[ev.axis]=token
	if token==0:return ""
	_pad=is_pad(token)
	if not _events.has(context):return ""
	return _events[context].get(token,"")

func _button(token:int)->bool:
	if token>0:return Input.is_key_pressed(token)
	if token<0 and token>=-9:return Input.is_mouse_button_pressed(-token)
	return false

func held(id:String)->bool:
	return _button(_slots[id][0]) or _button(_slots[id][1])

func pad(id:String,device:int)->float:
	if device<0:return 0
	var token:int=_slots[id][2]
	if token==0:return 0
	if token> -200:return float(Input.is_joy_button_pressed(device,-100-token))
	var half:=-token-200
	return maxf(0,Input.get_joy_axis(device,half>>1)*(1 if half%2 else -1))

func down(id:String,device:int)->bool:
	return held(id) or pad(id,device)>0.38

