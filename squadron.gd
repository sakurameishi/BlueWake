extends RefCounted
# Stores are charged when assigning a group, restocked after recovery.
const Wingman = preload("res://wingman.gd")
const CALLS = {"cap":"海燕", "escort":"猎隼", "strike":"雷鸟", "scout":"信天翁", "ground":"雨燕"}
const ORDERS = {"cap":"母舰防空","escort":"编队护航","strike":"对舰攻击","scout":"海域搜索","ground":"对地支援"}
var g
var fighters := 10
var bombers := 6
var bombs := 12
var deck_cd := 0.0
var kills := 0
var losses := 0
var serial := 0
var final_plane
var servicing := []
var vip_launched := false
var rotation := false
var next_wave := 0.0
var launch_gap := 0.0
var launches := 0
var recoveries := 0
var reserve_clock:=0.0
var go_arounds := 0
var _turn := 0
var _last_automatic := false

func _init(game):
	g = game

func active_count() -> int:
	var count := 0
	for a in g.allies:
		if not a.gone and not a.dead: count += 1
	return count

func _deny(text:String) -> bool:
	g.ops.radio("舰桥 · " + text)
	return false

func player_in_pattern() -> bool:
	if g.land!=null and g.f.runway:return false
	if g.f.state in ["wire","rollout","parked","service"]: return true
	if g.f.state!="air": return false
	var r:Vector3 = g.f.p - g.home.pos
	# Extended gear over the bow is normal just after launch.
	if g.f.launches>0 and g.f.since_launch<3 and r.z<125 and g.f.vel.y>0: return false
	return r.z>-150 and r.z<1650 and absf(r.x)<180 and r.y<150 and absf(g.f.heading)<0.56 and g.f.gear_cmd>0

func deck_reserved()->bool:
	return (g.f.state=="deck" and not g.f.runway) or player_in_pattern()

func wire_index()->int:
	if final_plane==null or final_plane.dead: return -1
	return final_plane.contact.cable if final_plane.state in ["wire","secure"] else -1

func wire_lift()->float:
	if final_plane==null or final_plane.dead: return 0.0
	if final_plane.state in ["final","rollout","wire","secure"]: return 1.0
	if final_plane.state=="tow": return smoothstep(2.2,3.0,final_plane.timer)
	return 0.0

func wire_pull()->float:
	if wire_index()<0: return 0.0
	return smoothstep(0.0,1.15,final_plane.timer) if final_plane.state=="secure" else 1.0

func wire_tip()->Vector3:
	if wire_index()<0: return Vector3.ZERO
	return final_plane.pos+final_plane.contact.hook_eye()

func recovery_count()->int:
	var count:=0
	for a in g.allies:
		if a.returning and not a.gone and not a.dead: count+=1
	return count

func enable_rotation():
	if rotation or g.practice: return
	rotation=true
	next_wave=maxf(next_wave,13.5 if g.ops.id=="strike" else 17.0)

func dispatch(order:String,automatic:=false) -> bool:
	if g.practice: return _deny("训练空域不安排支援")
	if order=="recall":
		var count := 0
		var cancelled := 0
		for a in g.allies:
			if a.dead or a.gone or a.returning or (a.vip and not a.dropped): continue
			if a.staged:
				_recover(a, true)
				cancelled+=1
			else: a.rtb()
			count += 1
		if cancelled>0 and launch_gap<=0: deck_cd=0
		if count==0 and not rotation: return _deny("无可召回的友机")
		next_wave=maxf(next_wave,65)
		g.ops.radio("舰桥 · 召回 %d 架，暂停自动放飞 65 秒"%count)
		return true
	if not order in CALLS: return false
	# Send the player's instruction straight to an existing automatic
	# search or escort flight. No extra planes are charged for redirecting.
	if not automatic and g.home.usable() and g.home.parts.bridge>0:
		var confirm:bool=order=="scout" and g.ops.id=="recon" and not g.ops.contact and not g.ops.scout_lead
		var cover:bool=order=="escort" and g.ops.id=="escort" and not g.ops.escort_released
		var sweep:bool=order=="cap" and g.ops.id=="defend" and g.ops._awaiting_patrol
		if confirm or cover or sweep:
			var sent:=false
			for a in g.allies:
				if a.order==order and not a.dead and not a.gone and not a.returning and (a.automatic or cover or sweep):
					a.automatic=false
					sent=true
			if sent:
				g.ops.direct(order,null)
				g.ops.radio(CALLS[order]+" · 已转达指令，执行"+ORDERS[order])
				return true
	if not g.home.usable(): return _deny("飞行甲板不可用")
	if g.home.parts.bridge<=0: return _deny("舰桥受损，无法放飞")
	if player_in_pattern(): return _deny("优先保障本机着舰")
	# A human order can queue behind a recovering aircraft, but two distinct
	# manual orders must still respect the same deck cooldown as before.
	if deck_cd>0 and (automatic or not _last_automatic): return _deny("甲板暂时占用")
	var n := 1 if order=="scout" else 2
	if active_count()+n>(6 if g.low_spec else 10): return _deny("空中编队已满，请先召回友机")
	var target
	if order=="strike":
		if not g.ops.contact: return _deny("需先查明目标位置")
		target=_secondary() if automatic else g.selected
		if not automatic and (target not in g.ships or target.friendly or target.sinking or target.gone): target=g.flagship
		if target==null or target.sinking or target.gone: return _deny("请选中一艘敌舰")
	elif order=="ground" and g.land==null: return _deny("没有地面战场")
	var heavy:=order=="strike" or (order=="ground" and bombers>=n and bombs>=2*n and (not automatic or bombs>=8))
	if heavy:
		if bombers<n: return _deny("待命攻击机不足")
		if bombs<n*2: return _deny("航弹储备不足")
	elif fighters<n: return _deny("待命战斗机不足")
	if order=="scout":
		if g.ops.contact: return _deny("敌情已明，无需重复侦察")
		if _flying("scout")>0: return _deny("已有侦察机搜索中")
	for i in n:
		_add(order,target,i,false,automatic,heavy)
	_last_automatic=automatic
	deck_cd=7.0 if n==1 else 12.0
	if not automatic:
		next_wave=maxf(next_wave,23.0)
		g.ops.direct(order,target)
	g.ops.radio("%s · %d 架待飞，%s%s"%[CALLS[order],n,ORDERS[order]," · "+target.label if target!=null else ""])
	return true

func _secondary():
	# Keep the flagship and a two-plane strike in reserve for the player's
	# designated attack. Avoid sending concurrent attacks to the same escort.
	var closest
	var best:=INF
	for ship in g.ships:
		if ship.friendly or ship.kind=="carrier" or ship.sinking or ship.gone: continue
		var distance:float=g.home.pos.distance_to(ship.pos)
		for a in g.allies:
			if a.target==ship and not a.gone and not a.dead and not a.returning: distance+=6000
		if distance<best:
			best=distance
			closest=ship
	return closest

func _flying(task:String)->int:
	var count:=0
	for a in g.allies:
		if a.order==task and not a.gone and not a.dead and not a.returning: count+=1
	return count

func _rotate(d:float):
	if not rotation or g.ops.done or not g.combat or g.mode!="flying" or deck_reserved(): return
	next_wave=maxf(0,next_wave-d)
	if next_wave>0 or deck_cd>0 or final_plane!=null or launch_gap>0: return
	if not g.home.usable() or g.home.parts.bridge<=0: return
	next_wave=3.0
	# Leave two open slots for a manual group. Light mode keeps the
	# smaller complement when the quality setting changes in flight.
	# A lone scout makes an odd-sized formation. Keep room for the
	# player's attack pair even while that scout is returning.
	var limit:=4 if g.low_spec else 6
	if g.low_spec and g.ops.id=="recon" and _flying("strike")==0: limit=2
	if active_count()>limit: return
	for a in g.allies:
		if a.staged and not a.gone: return
	var patrol:=_flying("cap")
	var escorts:=_flying("escort")
	var task:=""
	if g.land!=null:
		if _flying("ground")<2 or (escorts>=2 and _turn%2==0): task="ground"
		else: task="escort"
	elif g.ops.id=="defend" or g.ops.counter:
		# Keep the deck and interceptors available to the incoming raid.
		# A player may still order an offensive sortie during a lull.
		task="cap" if patrol<4 or escorts>=2 else "escort"
	elif g.ops.id=="escort":
		task="escort" if escorts<4 else "cap"
	elif g.ops.id=="recon" and not g.ops.contact and _flying("scout")==0:
		task="scout"
	elif g.ops.id=="recon" and escorts<4:
		# A search flight needs a forward screen before the carrier is
		# located. The second pair protects the subsequent designated strike.
		task="escort"
	elif patrol==0:
		task="cap"
	elif g.ops.contact and bombers>=4 and bombs>=8 and _flying("strike")==0 and _secondary()!=null:
		task="strike"
	elif escorts==0: task="escort"
	else: task="cap" if patrol<=escorts else "escort"
	var needs_fighters:=task!="strike" and not (task=="ground" and bombers>=2 and bombs>=8)
	if needs_fighters and fighters<2: return
	if dispatch(task,true):
		_turn+=1
		next_wave=13.5 if g.ops.id=="strike" else 17.0+float(_turn%3)*3.0

func _add(order:String, target, i:int, vip:bool, automatic:=false, heavy:=true):
	var bomber:=order=="strike" or (order=="ground" and heavy)
	if bomber:
		bombers-=1
		bombs-=2
	else: fighters-=1
	serial+=1
	# Refit a retired frame while preserving the previous pilot's record.
	# Stale enemy references then continue to see a gone aircraft.
	var slot:=-1
	var plane=Wingman.new()
	for n in g.allies.size():
		var old=g.allies[n]
		if (old.ready or (g.land!=null and old.dead and old.gone)) and not old.vip:
			slot=n
			plane.model=old.model
			break
	plane.label=("苍鹰" if vip else CALLS[order])+" %02d"%serial
	plane.serial=serial
	plane.automatic=automatic
	plane.setup(g,order,target,i,vip,bomber)
	if slot<0: g.allies.append(plane)
	else: g.allies[slot]=plane

func launch_escort_mission():
	if vip_launched:
		for a in g.allies:
			if a.vip: return
	vip_launched=true
	for i in 2: _add("strike",g.flagship,i,true)
	g.ops.radio("苍鹰 · 双机已编队，请掩护我们进入投弹航线")

func _stock(a):
	if a.ready: return
	a.ready=true
	if a.bomber:
		bombers+=1
		bombs+=a.stores.bomb
	else: fighters+=1

func _recover(a, cancelled:bool):
	a.gone=true
	a.model.visible=false
	a.returning=true
	if cancelled:
		_stock(a)
		a.status="取消"
		return
	a.landed=true
	a.status="整备"
	a.state="service"
	servicing.append({"plane":a,"time":16.0 if a.bomber else 12.0})
	recoveries+=1
	g.ops.radio(a.label+" · 已回收，转入整备")
	if final_plane==a:final_plane=null
	if not a.airbase:deck_cd=maxf(deck_cd,2.0)

func step(d:float):
	if g.land!=null and g.combat and not g.ops.done:
		reserve_clock+=d
		if reserve_clock>=48:
			reserve_clock-=48
			# Replace some losses on long campaigns, respecting the cap
			# on active flights and keeping manual orders available.
			if fighters<4:fighters+=1
			if bombers<2:bombers+=1
			if bombs<8:bombs+=2
	deck_cd=maxf(0,deck_cd-d)
	launch_gap=maxf(0,launch_gap-d)
	for i in range(servicing.size()-1,-1,-1):
		var entry=servicing[i]
		entry.time-=d
		if entry.time<=0:
			_stock(entry.plane)
			entry.plane.status="待命"
			entry.plane.state="ready"
			servicing.remove_at(i)
	if final_plane!=null and (final_plane.dead or final_plane.gone): final_plane=null
	_rotate(d)
	for a in g.allies:
		if a.gone: continue
		if a.staged and (g.home.parts.bridge<=0 or not g.home.usable() or (a.automatic and g.ops.done)):
			_recover(a,true)
			g.ops.radio("舰桥 · 取消待飞任务")
			continue
		a.step(d,g,self)
		if a.landed: _recover(a,false)
