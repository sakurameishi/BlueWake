extends RefCounted
# Shipboard reserves are debited at dispatch. Returning aircraft are not
# available for reuse until the recovery and turnaround have both finished.
const Wingman = preload("res://wingman.gd")
const CALLS = {"cap":"海燕", "escort":"猎隼", "strike":"雷鸟", "scout":"信天翁"}
const ORDERS = {"cap":"母舰防空","escort":"编队护航","strike":"对舰攻击","scout":"海域搜索"}
var g
var fighters := 6
var bombers := 4
var bombs := 8
var deck_cd := 0.0
var kills := 0
var losses := 0
var serial := 0
var final_plane
var servicing := []
var vip_launched := false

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
	if g.f.state in ["wire","rollout","parked","service"]: return true
	if g.f.state!="air": return false
	var r:Vector3 = g.f.p - g.home.pos
	# A departure also has extended gear and a heading along the centreline.
	# Let the launch order through as the player climbs over the bow.
	if g.f.launches>0 and g.f.since_launch<3 and r.z<125 and g.f.vel.y>0: return false
	return r.z>-150 and r.z<1250 and absf(r.x)<125 and r.y<125 and absf(g.f.heading)<0.46 and g.f.gear_cmd>0

func deck_reserved()->bool:
	# A replacement can issue orders from the deck. Other aircraft must
	# wait to start their roll or begin final approach until it clears.
	return g.f.state=="deck" or player_in_pattern()

func dispatch(order:String) -> bool:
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
		if cancelled>0 and not g.combat: deck_cd=0
		if count==0: return _deny("无可召回的友机")
		g.ops.radio("舰桥 · 已下达返航令，%d 架应答"%count)
		return true
	if not order in CALLS: return false
	if not g.home.usable(): return _deny("飞行甲板不可用")
	if g.home.parts.bridge<=0: return _deny("舰桥受损，无法放飞")
	if player_in_pattern(): return _deny("优先保障本机着舰")
	if deck_cd>0 or final_plane!=null: return _deny("甲板暂时占用")
	var n := 1 if order=="scout" else 2
	if active_count()+n>8: return _deny("空中编队已满，请先召回友机")
	var target
	if order=="strike":
		if not g.ops.contact: return _deny("需先查明目标位置")
		target = g.selected
		if not (target in g.ships) or target.friendly or target.sinking: target=g.flagship
		if target==null or target.sinking: return _deny("请选中一艘敌舰")
		if bombers<n: return _deny("待命攻击机不足")
		if bombs<n*2: return _deny("航弹储备不足")
	elif fighters<n:
		return _deny("待命战斗机不足")
	if order=="scout":
		if g.ops.contact: return _deny("敌情已明，无需重复侦察")
		for a in g.allies:
			if a.order=="scout" and not a.dead and not a.gone and not a.returning:
				return _deny("已有侦察机搜索中")
	for i in n:
		_add(order, target, i, false)
	deck_cd=7.0 if n==1 else 12.0
	g.ops.radio("%s · %d 架待飞，%s%s"%[CALLS[order],n,ORDERS[order]," · "+target.label if target!=null else ""])
	return true

func _add(order:String, target, i:int, vip:bool):
	if order=="strike":
		bombers-=1
		bombs-=2
	else: fighters-=1
	serial+=1
	var plane=Wingman.new()
	plane.label=("苍鹰" if vip else CALLS[order])+" %02d"%serial
	plane.setup(g, order, target, i, vip)
	g.allies.append(plane)

func launch_escort_mission():
	if vip_launched: return
	vip_launched=true
	for i in 2: _add("strike",g.flagship,i,true)
	g.ops.radio("苍鹰 · 双机已编队，请掩护我们进入投弹航线")

func _stock(a):
	if a.bomber:
		bombers+=1
		bombs+=a.stores.bomb
	else: fighters+=1

func _recover(a, cancelled:bool):
	a.gone=true
	a.model.visible=false
	a.returning=true
	if cancelled:
		a.model.queue_free()
		_stock(a)
		a.status="取消"
		return
	a.landed=true
	a.status="整备"
	servicing.append({"plane":a,"time":16.0 if a.bomber else 12.0})
	g.ops.radio(a.label+" · 已挂索，转入整备")
	final_plane=null
	deck_cd=3.0

func step(d:float):
	deck_cd=maxf(0,deck_cd-d)
	for i in range(servicing.size()-1,-1,-1):
		var entry=servicing[i]
		entry.time-=d
		if entry.time<=0:
			_stock(entry.plane)
			entry.plane.status="待命"
			servicing.remove_at(i)
	if final_plane!=null and (final_plane.dead or final_plane.gone): final_plane=null
	for a in g.allies:
		if a.gone: continue
		if a.staged and g.home.parts.bridge<=0:
			_recover(a,true)
			g.ops.radio("舰桥损坏  /  取消待飞任务")
			continue
		a.step(d,g,self)
		if a.landed: _recover(a,false)
