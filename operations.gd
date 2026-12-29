extends RefCounted
# Player objectives and intelligence are kept separate from flight / damage.
const IDS := ["strike","defend","escort","recon","fleet"]
const LAND := ["iwo","okinawa"]
const NAMES := {"iwo":"硫磺岛","okinawa":"冲绳岛","strike":"破晓行动","defend":"长空警戒","escort":"同翼远征","recon":"海雾寻踪","fleet":"舰队决战","training":"着舰训练"}
const BRIEF := {
	"iwo":"攻占黑沙滩、元山机场和北部高地",
	"okinawa":"攻占西岸村庄、谷地公路和首里山脊",
	"strike":"突破护航舰队，击沉敌方航母",
	"defend":"守住母舰，抵御三波空袭",
	"escort":"掩护轰炸机出击，至少护回一架",
	"recon":"找到并击沉敌方航母",
	"fleet":"掩护己方舰队，击沉敌方航母",
	"training":"修正航迹，完成挂索与甲板整备"
}
const HINT := {
	"iwo":"O 打开陆战图，指挥装甲推进，呼叫舰炮开辟通道。",
	"okinawa":"房屋和石墙会阻挡射击。炸开缺口，改变地面交火。",
	"strike":"沿舰身方向投弹，或从侧面投雷攻击轮机。",
	"defend":"巡逻机将自动升空，优先拦截低空雷击机。",
	"escort":"保护蓝色双菱形标记的两架轰炸机，至少护回一架。",
	"recon":"侦察机将先行搜索。发现航母后按 O 派出攻击机。",
	"fleet":"可绕过护航圈直袭旗舰。按 O 查看炮战和鱼雷航迹。",
	"training":"按 H 放尾钩，可用 L 修正下滑线。停稳后按 R 整备。"
}
const BONUS := {"iwo":"亲自命中地面目标","okinawa":"亲自命中地面目标","strike":"亲自击落敌机","defend":"拦截至少四架攻击机","escort":"双机均完成撤离","recon":"亲自率先发现敌航母","fleet":"保住己方战列舰","training":"未使用进场辅助"}
var g
var id:String
var title:String
var done:=false
var contact:=true
var search_point:=Vector3.ZERO
var search_offset:=Vector3.ZERO
var messages:Array[String]=[]
var radio_left:=0.0
var run_time:=0.0
var wave:=0
var attackers:=[]
var intercepts:=0
var threat_count:=0
var survivors:=0
var escaped:=0
var dropped:=0
var assisted:=false
var spotted_self:=false
var stars:=0
var best_updated:=false
var bonus_earned:=false
var landing_star:=false
var deck_alert:=false
var vips_escaped:=[]
var _rng:=RandomNumberGenerator.new()
var _close_alert:=false
var _clock:=0.0
var _reported_down:=0
var _handed_over:=false
var _attack_warning:=false

func _init(game, code:String):
	g=game
	id=code
	title=NAMES[code]
	contact=(id!="recon")
	if g.headless: _rng.seed=194508
	else: _rng.randomize()

func radio(text:String):
	if g.mode=="flying": g.ambience.radio(g.sound)
	if messages.size()>=40: messages.pop_front()
	if g.chart!=null: g.chart.scroll=0
	messages.append("%02d:%02d    %s" % [int(g.seconds/60),int(g.seconds)%60,text])
	radio_left=6.0

func deploy():
	if id=="training": return
	if id in LAND:
		g.land.deploy(g,id)
		return
	if id=="fleet":
		g.fleet.deploy()
		radio("旗舰决战  /  可绕开护航舰队，直击敌方航母。")
		return
	var origin:=Vector3(235,0,-5160)
	if id=="recon":
		search_point=Vector3(_rng.randf_range(-2600,2600),0,-6470)
		search_offset=Vector3(_rng.randf_range(-830,830),0,_rng.randf_range(-590,590))
		origin=search_point+search_offset
	elif id=="defend":
		origin=Vector3(-1050,0,-7920)
	elif id=="escort":
		origin=Vector3(70,0,-5460)
	g.flagship=g.add_ship("carrier",false,origin,-0.11)
	if id=="strike":
		g.add_ship("battleship",false,Vector3(1120,0,-4370),-0.14)
		g.add_ship("cruiser",false,Vector3(-945,0,-4520),-0.07)
		g.add_ship("destroyer",false,Vector3(-500,0,-3450),-0.16)
		g.add_ship("destroyer",false,Vector3(680,0,-3610),-0.08)
		g.new_enemy("fighter",Vector3(-820,415,-3540),PI,1)
		g.new_enemy("fighter",Vector3(680,610,-4240),PI,-1)
		g.new_enemy("bomber",Vector3(-85,280,-5690),PI,1)
		g.new_enemy("bomber",Vector3(232,300,-6460),PI,-1)
		radio("指挥舰  /  主攻敌航母，留意来袭轰炸机。")
	elif id=="defend":
		g.add_ship("cruiser",false,origin+Vector3(900,0,770),-0.08)
		g.add_ship("destroyer",false,origin+Vector3(-820,0,380),-0.13)
		g.flagship.reserve=0
		radio(g.carrier_name() + "  /  守住母舰，敌机将分三波来袭。")
	elif id=="escort":
		g.add_ship("cruiser",false,origin+Vector3(-1350,0,520),-0.15)
		g.add_ship("destroyer",false,origin+Vector3(950,0,840),-0.09)
		g.flagship.reserve=1
		g.flagship.launch_clock=57
		g.new_enemy("fighter",Vector3(-510,410,-3660),PI,1)
		g.new_enemy("fighter",Vector3(890,510,-4780),PI,-1)
		g.wing.launch_escort_mission()
		survivors=2
		radio("远征队  /  两架轰炸机准备就绪，至少护回一架。")
	else:
		g.add_ship("battleship",false,origin+Vector3(-1010,0,400),-0.09)
		g.add_ship("cruiser",false,origin+Vector3(970,0,450),-0.12)
		g.add_ship("destroyer",false,origin+Vector3(-510,0,1190),-0.08)
		g.add_ship("destroyer",false,origin+Vector3(720,0,1310),-0.15)
		g.new_enemy("fighter",Vector3(-660,440,-3950),PI,1)
		g.new_enemy("fighter",Vector3(1500,280,-4720),PI,-1)
		g.flagship.launch_clock=115
		radio("情报组  /  搜索区已标出，找到并击沉敌方航母。")

func visible_target(unit)->bool:
	if unit==null: return false
	if unit==g.land: return not done
	if unit in g.ships: return not unit.sinking and (unit.friendly or contact)
	return unit in g.planes and not unit.dead and not unit.gone

func recommended():
	if done and g.home!=null: return g.home
	if id in LAND: return g.land
	if id in ["strike","fleet"] or (id=="recon" and contact):
		if visible_target(g.flagship): return g.flagship
	var nearest
	var priority:=INF
	for enemy in g.planes:
		if not visible_target(enemy): continue
		var score:float=enemy.pos.distance_to(g.f.p)
		if enemy.bomber:
			if enemy.returning: score+=12000
			elif id=="defend": score-=10000
		if score<priority:
			nearest=enemy
			priority=score
	if nearest!=null: return nearest
	return g.home

func objective()->String:
	if id=="training": return "完成阻拦着舰并整备"
	if done: return "已获胜  ·  返回" + g.carrier_name() + "着舰"
	if id in LAND: return g.land.objective()
	match id:
		"fleet": return "击沉敌航母  ·  己方 %d  /  敌方 %d 艘" % [g.fleet.afloat(true),g.fleet.afloat(false)]
		"defend":
			if wave==0: return "保护母舰，抵御三波空袭"
			if wave==3 and threat_count==0:
				return "守住母舰  ·  来袭弹药尚未解除"
			return "保护母舰  ·  第 %d/3 波  ·  来袭 %d 架" % [wave,threat_count]
		"escort":
			if dropped==0 and not g.flagship.sinking: return "护回至少一架轰炸机  ·  存活 %d/2" % survivors
			return "掩护撤离  ·  安全抵达 %d/2" % escaped
		"recon":
			if not contact: return "搜索海域，确认敌方航母"
	return "击沉敌方航空母舰"

func complete():
	if done: return
	done=true
	g.navigate=true
	g.selected=g.home
	g.f.notify("任务已完成  /  可返回" + g.carrier_name() + "练习着舰",6)
	radio(g.carrier_name() + "  /  作战目标已达成，舰尾开放进场。")

func on_sink(ship):
	if ship.friendly: return
	if id=="recon" and not contact: return
	radio("观察哨  /  确认击沉敌方"+ship.label+"。")
	if ship==g.flagship and id in ["strike","recon","fleet"]:
		complete()
	elif ship==g.selected: g.pick()

func _wave():
	wave+=1
	var heading:float=[0.0,-1.19,1.27][wave-1]+_rng.randf_range(-0.13,0.13)
	var direction:=Vector3(sin(heading),0,-cos(heading))
	var side:=Vector3(cos(heading),0,sin(heading))
	var number:=3 if wave==3 else 2
	var bearing:=posmod(roundi(rad_to_deg(heading)),360)
	for i in number:
		var low:bool=(i==0 or wave==3 and i==2)
		var offset:float= (i-(number-1)*0.5)*330.0
		var p:Vector3=g.home.pos+direction*(3730+i*305)+side*offset
		p.y=71 if low else 295
		var a=g.new_enemy("bomber",p,heading+PI,1 if i%2==0 else -1)
		a.torpedo_run=low
		if low: a.label="低空雷击机"
		attackers.append(a)
	var cover:=clampi((5 if g.low_spec else 7)-g.raids.count(g),0,2 if g.low_spec else 4)
	for i in cover:
		var flank:=1 if i%2==0 else -1
		var point:Vector3=g.home.pos+direction*(3450+floorf(i*0.5)*685)+side*flank*(540+130*i)
		g.new_enemy("fighter",point+Vector3.UP*(335+i*69),heading+PI,flank)
	if not g.navigate: g.selected=recommended()
	radio("空袭警报  /  第 %d 波，方位 %03d°，攻击机 %d 架！" % [wave,bearing,number])
	g.f.notify(g.carrier_name() + "遭遇空袭   /   方位 %03d°" % bearing,4)
	g.sound.alert()

func _defense():
	if wave==0 or (wave==1 and run_time>=42) or (wave==2 and run_time>=85): _wave()
	intercepts=0
	threat_count=0
	for a in attackers:
		if a.dead: intercepts+=1
		elif not a.gone and not a.returning and not a.spent: threat_count+=1
	if wave!=3 or threat_count>0: return
	for shot in g.war.shots:
		if shot.team==2 and shot.k in ["raid","torpedo"]: return
	if g.home.usable(): complete()

func _escort():
	survivors=0
	dropped=0
	for a in g.allies:
		if not a.vip: continue
		if a.dropped: dropped+=1
		if a.dead or (a.gone and not a.landed): continue
		survivors+=1
		if a.landed or ((a.dropped or g.flagship.sinking) and a.pos.distance_to(g.home.pos)<=1800):
			if a not in vips_escaped:
				vips_escaped.append(a)
				radio("远征队  /  一架轰炸机已进入母舰保护区。")
	escaped=vips_escaped.size()
	if escaped>0:
		complete()
	elif survivors==0:
		g.f.fail("远征队的两架轰炸机均已损失")
	elif survivors<2 and not _handed_over:
		_handed_over=true
		radio("远征队  /  僚机损失，请掩护最后一架！")
	elif dropped>0 and not _attack_warning:
		_attack_warning=true
		radio("远征队  /  投弹完毕，掩护我们返航。")

func _recon():
	if contact: return
	search_point=g.flagship.pos-search_offset
	search_point.y=0
	spotted_self=g.f.state=="air" and g.f.p.distance_to(g.flagship.pos)<1800
	var observed:=spotted_self
	for a in g.allies:
		if a.order=="scout" and not a.returning and not a.dead and not a.gone and not a.staged and a.pos.distance_to(g.flagship.pos)<1800:
			observed=true
	if not observed: return
	contact=true
	if g.flagship.sinking:
		radio("侦察确认  /  敌航母沉没，已取得战果。")
		complete()
		return
	if not g.navigate: g.selected=g.flagship
	radio(("长机" if spotted_self else "侦察队")+"  /  发现敌航母，目标坐标已传送。")
	g.f.notify("敌舰队已定位  /  按 O 派遣攻击队",6)

func tick(d:float):
	radio_left=maxf(0,radio_left-d)
	if id=="training" or not g.combat: return
	run_time+=d
	if g.home.parts.deck<0.52 and not deck_alert:
		deck_alert=true
		radio("损管组  /  飞行甲板受创，急需空中掩护。")
	if done:
		if id=="escort" and escaped<2: _escort()
		return
	match id:
		"defend": _defense()
		"escort": _escort()
		"recon": _recon()
	_clock-=d
	if _clock<=0 and not done:
		_clock=0.8
		if id=="strike":
			for p in g.planes:
				if p.bomber and not p.dead and not p.gone and not p.returning and not _close_alert and p.pos.distance_to(g.home.pos)<3300:
					_close_alert=true
					radio("雷达站  /  轰炸机接近母舰，申请紧急拦截。")
					g.sound.alert()
		var down:int=g.f.aces+g.wing.kills
		if down>_reported_down:
			_reported_down=down
			radio("空战管制  /  我方机群累计击落 %d 架。" % down)

func bonus()->bool:
	if id in LAND: return g.land.hits>0
	match id:
		"training": return not assisted
		"strike": return g.f.aces>0
		"fleet": return not g.fleet.guard.sinking
		"recon": return spotted_self
		"defend": return intercepts>=4
		"escort": return escaped==2
	return false

func grade(landed:=false):
	# Record success as soon as the objective is secured. A voluntary return
	# can add a star, but subsequent damage cannot take away a recorded win.
	bonus_earned=bonus_earned or bonus()
	landing_star=landing_star or (landed and g.f.recoveries>0 and g.f.touchdown<=3.8)
	stars=1+int(bonus_earned)+int(landing_star)
	if stars>g.records.get(g.record_id(id),0):
		best_updated=true
		g.records[g.record_id(id)]=stars
		if not g.headless:
			var cfg:=ConfigFile.new()
			for key in g.records: cfg.set_value("stars",key,g.records[key])
			cfg.save("user://flight_records.cfg")
