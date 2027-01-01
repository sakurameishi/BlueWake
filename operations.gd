extends RefCounted
# Player objectives and intelligence are kept separate from flight / damage.
const IDS := ["strike","defend","escort","recon","fleet"]
const EAST := ["seelow","berlin"]
const LAND := ["iwo","okinawa","seelow","berlin"]
const NAMES := {"seelow":"泽洛高地","berlin":"柏林 · 国会大厦","iwo":"硫磺岛","okinawa":"冲绳岛","strike":"破晓行动","defend":"长空警戒","escort":"同翼远征","recon":"海雾寻踪","fleet":"舰队决战","training":"着舰训练"}
const BRIEF := {
	"seelow":"沿一号公路从奥得低地向西突破泽洛高地",
	"berlin":"夺取毛奇桥南岸，穿过国王广场攻占国会大厦",
	"iwo":"掩护东南滩头，夺取两座机场并向北推进",
	"okinawa":"支援西岸登陆，争夺读谷和嘉手纳机场，突破首里防线",
	"strike":"突破三支编队，击沉来援航母",
	"defend":"拦截八波空袭，守住母舰",
	"escort":"护送三批轰炸机，每批护回一架",
	"recon":"侦察三片海域，击沉各队航母",
	"fleet":"掩护舰队，击退三支航母编队",
	"training":"修正航迹，挂住阻拦索并停稳"
}
const HINT := {
	"seelow":"利用堤岸和洼地掩护步兵，沿公路坡道推进。",
	"berlin":"经毛奇桥渡河，派步兵掩护街口与装甲侧翼。",
	"iwo":"优先打掉滩头高炮和反击装甲，掩护步兵推进。",
	"okinawa":"房屋和石墙会阻挡射击。炸开缺口，改变地面交火。",
	"strike":"击沉航母后拦截反击，可派机接力轰炸。",
	"defend":"亲自截击或派遣巡逻队，注意低空雷击机。",
	"escort":"跟紧蓝色双菱形，或派护航队领航。",
	"recon":"飞入搜索区或派侦察机，确认航母后再攻击。",
	"fleet":"可直袭每支编队的旗舰。先命中或下令，舰炮将协同攻击。",
	"training":"沿引导门手动着舰，或开启自动着陆。"
}
const BONUS := {"seelow":"亲自命中地面目标","berlin":"亲自命中地面目标","iwo":"亲自命中地面目标","okinawa":"亲自命中地面目标","strike":"亲自击落敌机","defend":"拦截至少四架攻击机","escort":"六架轰炸机全部撤离","recon":"亲自率先发现敌航母","fleet":"保住己方战列舰","training":"全程手动着舰"}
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
const STAGES:=3
const RAID_TIMES:=[0,62,128,200,264,335,407,478]
var _relief_ship
const GROUP_NAMES:=["前锋","侧翼","主力"]
var stage:=1
var counter:=false
var engaged:=false
var attack_open:=false
var escort_released:=false
var escort_saved:=0
var scout_lead:=false
var _awaiting_patrol:=false
var _contacted_by_scout:=false
var _defeated:=[]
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
var survival_star:=false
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

func briefing_hint(code:String)->String:
	if code=="training":
		var cap:String=g.keys.hint("ils")
		return "沿引导门手动着舰，或按 %s 自动着陆。"%cap if cap!="未绑定" else HINT[code]
	var order:int={"strike":4,"defend":1,"escort":2,"recon":3}.get(code,0)
	var cap:String=g.hints.command(order) if order>0 else (g.hints.key("chart") if code=="iwo" else "")
	return HINT[code]+("   "+cap if not cap.is_empty() else "")

func _order_hint(order:int)->String:
	var cap:String=g.hints.command(order)
	return "" if cap.is_empty() else "  ·  "+cap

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
		radio("旗舰决战  /  前锋、侧翼、主力共三队，可直袭航母。")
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
		radio("指挥舰  /  主攻敌航母，留意来袭轰炸机。")
	elif id=="defend":
		g.add_ship("cruiser",false,origin+Vector3(900,0,770),-0.08)
		g.add_ship("destroyer",false,origin+Vector3(-820,0,380),-0.13)
		radio(g.carrier_name() + "  /  守住母舰，八波来袭。亲自截击或在作战图派遣防空队。")
	elif id=="escort":
		g.add_ship("cruiser",false,origin+Vector3(-1350,0,520),-0.15)
		g.add_ship("destroyer",false,origin+Vector3(950,0,840),-0.09)
		g.wing.launch_escort_mission()
		survivors=2
		radio("远征队  /  三批双机待命，跟队领航或指派护航。")
	else:
		g.add_ship("battleship",false,origin+Vector3(-1010,0,400),-0.09)
		g.add_ship("cruiser",false,origin+Vector3(970,0,450),-0.12)
		g.add_ship("destroyer",false,origin+Vector3(-510,0,1190),-0.08)
		g.add_ship("destroyer",false,origin+Vector3(720,0,1310),-0.15)
		radio("情报组  /  搜索区已标出，侦察三片海域，击沉各队航母。")

func visible_target(unit)->bool:
	if unit==null: return false
	if unit==g.land: return not done
	if id in EAST and unit==g.home:return true
	if unit in g.ships:
		if id=="recon" and unit==_relief_ship:return false
		return not unit.sinking and (unit.friendly or contact)
	if unit not in g.planes or unit.dead or unit.gone:return false
	# The reconnaissance chart must not mark the exact position of an
	# unidentified carrier simply because a fighter is rolling on deck.
	return (contact and not (counter and id=="recon")) or (unit.roll_ship==null and not unit.launched)

func recommended():
	if done and g.home!=null: return g.home
	if id in LAND: return g.land
	if not counter and (id in ["strike","fleet"] or (id=="recon" and contact)):
		if visible_target(g.flagship): return g.flagship
	var nearest
	var priority:=INF
	for enemy in g.planes:
		if not visible_target(enemy): continue
		var score:float=enemy.pos.distance_to(g.f.p)
		if enemy.bomber:
			if enemy.returning: score+=12000
			elif id=="defend" or counter: score-=10000
		if score<priority:
			nearest=enemy
			priority=score
	if nearest!=null: return nearest
	return g.home

func objective()->String:
	if id=="training": return "完成阻拦着舰并停稳"
	if done: return "已获胜  ·  返回" + g.carrier_name() + "着舰"
	if id in LAND: return g.land.objective()
	if counter:
		if g.raids.pending()>0:return "敌军反击  ·  来援航母正在放飞攻击机"
		return "敌军反击  ·  守住母舰  ·  来袭 %d 架"%threat_count if threat_count>0 else "守住母舰  ·  来袭弹药尚未解除"
	var count:="%d/%d"%[stage,STAGES]
	match id:
		"defend":
			if _awaiting_patrol: return "低飞越舰或派机巡逻"+_order_hint(1)
			if wave==0: return BRIEF[id]
			if not engaged: return "第 %d/8 波  ·  截击或派机"%wave+_order_hint(1)
			if g.raids.pending()>0:return "第 %d/8 波  ·  敌航母正在放飞攻击机"%wave
			if threat_count>0: return "第 %d/8 波  ·  来袭 %d 架"%[wave,threat_count]
			if wave<RAID_TIMES.size(): return "防空巡逻  ·  下波约 %d 秒"%ceili(RAID_TIMES[wave]-run_time)
			return "守住母舰  ·  来袭弹药尚未解除"
		"escort":
			if not escort_released: return "第 %s 批  ·  领航或派机"%count+_order_hint(2)
			if dropped==0 and not g.flagship.sinking: return "第 %s 批  ·  掩护轰炸机 %d/2"%[count,survivors]
			return "第 %s 批  ·  护回至少一架"%count
		"recon":
			if not contact: return "第 %s 区  ·  侦察敌舰"%count+_order_hint(3)
	return "%s  ·  击沉%s航母"%[count,GROUP_NAMES[stage-1]]+_order_hint(4)

func direct(order:String,target):
	# Only accepted player orders reach here. A cancelled airborne attack
	# never creates damage or a kill, and spotting still requires a lookout.
	if order=="cap" and id=="defend": engaged=true
	if order=="escort" and id=="escort": escort_released=true
	if order=="strike" and target==g.flagship: attack_open=true
	if order=="scout" and id=="recon": scout_lead=true

func complete_stage():
	if done or g.flagship in _defeated: return
	_defeated.append(g.flagship)
	if stage==STAGES:
		complete()
		return
	counter=true
	attackers.clear()
	_wave()
	radio("瞭望哨  /  "+GROUP_NAMES[stage-1]+"航母沉没！截击来袭敌机，准备迎战"+GROUP_NAMES[stage]+"。")

func _bearing_position(lateral:float,forward:float)->Vector3:
	# Bring relief in from open sea, never next to the player or an
	# existing formation. Prefer the far flank if the pilot flew ahead.
	var origin:Vector3=g.home.pos+Vector3(lateral,0,-forward)
	for i in 8:
		var clear:bool=origin.distance_to(g.f.p)>5600
		for ship in g.ships:
			if not ship.gone and ship.pos.distance_to(origin)<2250: clear=false
		if clear: break
		if i%2==0: origin.x=-lateral
		else:
			origin.x=lateral
			origin.z-=2400
	return origin

func _arrive(next:int):
	# The counterattack comes from the actual next carrier. Bring it
	# into the theatre once and retain its movement and damage.
	var sign_:float=-1 if next==2 else 1
	var origin:Vector3
	if id=="escort":
		origin=_bearing_position(sign_*3050,6850 if next==2 else 7580)
	elif id=="fleet":
		origin=_bearing_position(sign_*7410,5160)
	elif id=="recon":
		origin=_bearing_position(sign_*7060,8180)
	else:
		origin=_bearing_position(sign_*4830,9580 if next==2 else 11450)
	_relief_ship=g.add_ship("carrier",false,origin,sign_*0.21)
	_relief_ship.label+=" · "+GROUP_NAMES[next-1]
	_relief_ship.reserve=2 if id=="escort" else 9+next
	_relief_ship.launch_clock=1.0

func _relief():
	stage+=1
	counter=false
	attack_open=false
	var sign_:float=-1 if stage==2 else 1
	if _relief_ship==null:_arrive(stage)
	g.flagship=_relief_ship
	_relief_ship=null
	var origin:Vector3=g.flagship.pos
	if id=="recon":
		contact=false
		scout_lead=false
		_contacted_by_scout=false
		search_offset=Vector3(_rng.randf_range(-820,820),0,_rng.randf_range(-750,750))
		search_point=origin-search_offset
	g.flagship.launch_clock=18
	if id=="fleet":
		g.fleet.relief(sign_)
	else:
		var flank:="destroyer" if stage==2 else "cruiser"
		g.add_ship(flank,false,origin+Vector3(sign_*(2140 if id=="escort" else 860),0,760),sign_*0.21)
		if stage==3 and id!="escort":
			g.add_ship("battleship",false,origin+Vector3(-sign_*1100,0,980),sign_*0.21)
	# Deck replacements are finite, and do not refill the player's weapons.
	g.wing.fighters+=4
	g.wing.bombers+=4
	g.wing.bombs+=8
	if g.flagship.sinking and id not in ["escort","recon"]:
		# The pilot might have destroyed the relief carrier while its
		# attack flight was en route. Never replace or revive that ship.
		complete_stage()
		return
	if not g.navigate:g.selected=recommended()
	if id=="recon":
		radio("情报组  /  新搜索区已标出，等待目视确认。")
	elif id!="escort":
		radio("指挥舰  /  "+GROUP_NAMES[stage-1]+"编队抵达。预备机已补充，可返舰换机或派出攻击队。")
	g.f.notify(objective(),5)

func complete():
	if done: return
	done=true
	if id in EAST:
		g.navigate=false
		radio("前线  /  "+("阵地坚守至战斗结束" if g.japanese else "突破目标已经稳固"))
		return
	g.navigate=true
	g.selected=g.home
	g.f.notify("任务已完成  /  可返回" + g.carrier_name() + "练习着舰",6)
	radio(g.carrier_name() + "  /  作战目标已达成，舰尾开放进场。")

func on_sink(ship):
	if ship.friendly: return
	if id=="recon" and not contact: return
	radio("观察哨  /  确认击沉敌方"+ship.label+"。")
	if ship==g.flagship and id in ["strike","recon","fleet"]:
		complete_stage()
	elif ship==g.selected: g.pick()

func _wave():
	wave+=1
	if counter:_arrive(stage+1)
	var ship=_relief_ship if counter else g.flagship
	var offset:Vector3=ship.pos-g.home.pos
	var bearing:=posmod(roundi(rad_to_deg(atan2(offset.x,-offset.z))),360)
	if wave in [3,5,7] and not counter:
		g.wing.fighters+=3
		radio("甲板调度  /  三架预备战斗机加入轮换。")
	var number:=3 if (wave in [3,6,8] or counter and stage==2) else 2
	g.raids.queue_raid(ship,number,wave==8)
	radio("空袭警报  /  第 %d 波，方位 %03d°，攻击机 %d 架！" % [wave,bearing,number])
	g.f.notify("敌航母准备放飞攻击机   /   方位 %03d°" % bearing,4)
	g.sound.alert()

func _raid_clear()->bool:
	intercepts=0
	threat_count=g.raids.pending()
	for a in attackers:
		if a.dead: intercepts+=1
		elif not a.gone and not a.returning and not a.spent: threat_count+=1
	if threat_count>0 or not g.raids.raid_orders.is_empty(): return false
	for shot in g.war.shots:
		if shot.team==2 and shot.k in ["raid","torpedo"] and (id=="defend" or not shot.get("marine",false)): return false
	return true

func _defense():
	var available:bool=g.raids.can_launch(g.flagship)
	if available and wave<RAID_TIMES.size() and run_time>=RAID_TIMES[wave] and g.raids.raid_orders.is_empty():_wave()
	if not _raid_clear() or (available and wave<RAID_TIMES.size()):return
	if engaged and g.home.usable():
		complete()
	elif not _awaiting_patrol:
		_awaiting_patrol=true
		g.wing.fighters+=2
		radio("旗舰  /  空袭结束。派防空队扫清余敌，或亲自飞越母舰确认安全。")
	if _awaiting_patrol and g.f.state=="air" and g.f.p.distance_to(g.home.pos)<450 and g.f.p.y<160 and g.home.usable():
		engaged=true
		complete()

func _escort():
	survivors=0
	dropped=0
	for a in g.allies:
		if not a.vip: continue
		if not escort_released and not a.dead and not a.gone and g.f.state=="air" and g.f.p.distance_to(g.home.pos)>2200 and g.f.p.distance_to(a.pos)<1100:
			escort_released=true
			radio("苍鹰  /  长机已到位，开始突击。")
		if a.dropped: dropped+=1
		if a.dead or (a.gone and not a.landed): continue
		survivors+=1
		if a.landed or (not a.staged and (a.dropped or (g.flagship.sinking and a.returning)) and a.pos.distance_to(g.home.pos)<=1800):
			if a not in vips_escaped:
				vips_escaped.append(a)
				radio("远征队  /  一架轰炸机已进入母舰保护区。")
	escaped=vips_escaped.size()
	if escaped>0:
		if stage==STAGES:
			complete()
		elif not done:
			escort_saved+=escaped
			for a in g.allies:
				if a.vip:
					a.vip=false
					if not a.returning and not a.dead and not a.gone: a.rtb()
			escort_released=false
			vips_escaped.clear()
			_handed_over=false
			_attack_warning=false
			dropped=0
			escaped=0
			survivors=2
			_relief()
			g.wing.launch_escort_mission()
			radio("远征队  /  第 %d 批就绪，等待领航或护送。"%stage)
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
			if not a.automatic or scout_lead:
				observed=true
			elif not _contacted_by_scout:
				_contacted_by_scout=true
				radio("信天翁  /  发现疑似编队，请派机辨认或抵近至 1,800 米。")
	if not observed: return
	contact=true
	if g.flagship.sinking:
		radio("侦察确认  /  敌航母沉没，已取得战果。")
		complete_stage()
		return
	if not g.navigate: g.selected=g.flagship
	radio(("长机" if spotted_self else "侦察队")+"  /  发现敌航母，目标坐标已传送。")
	g.f.notify("敌舰队已定位"+_order_hint(4),6)

func tick(d:float):
	radio_left=maxf(0,radio_left-d)
	if id=="training" or not g.combat: return
	run_time+=d
	if id in EAST:return
	if g.home.parts.deck<0.52 and not deck_alert:
		deck_alert=true
		radio("损管组  /  飞行甲板受创，急需空中掩护。")
	if done:
		if id=="escort" and escaped<2: _escort()
		return
	if counter:
		if _raid_clear(): _relief()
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
		"escort": return escort_saved+escaped==STAGES*2
	return false

func grade(landed:=false):
	# Record success as soon as the objective is secured. A voluntary return
	# can add a star, but subsequent damage cannot take away a recorded win.
	bonus_earned=bonus_earned or bonus()
	landing_star=landing_star or (landed and g.f.recoveries>0 and g.f.touchdown<=3.8)
	survival_star=survival_star or (id in LAND and g.armor!=null and g.replacements==0 and not g.armor.u.dead)
	stars=1+int(bonus_earned)+int(landing_star or survival_star)
	if stars>g.records.get(g.record_id(id),0):
		best_updated=true
		g.records[g.record_id(id)]=stars
		if not g.headless:
			var cfg:=ConfigFile.new()
			for key in g.records: cfg.set_value("stars",key,g.records[key])
			cfg.save("user://flight_records.cfg")
