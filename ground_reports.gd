extends RefCounted
## Each report refers to the friendly element's nearest sector. No enemy
## positions, unit counts or target locks travel with these two-bit codes.
const CONTACT:=1
const SUPPORT:=2
var mask:=0
var _allow:=1.5
var _rearm:={}
var _sent:={}

func level(i:int)->int:
	return (mask>>(2*i))&3

func update(land):
	mask=0
	for u in land.units:
		if u.dead or not u.friendly or u==land.driver or u.kind not in ["tank","rifle"]:continue
		if not u.encounter.alert(land.clock):continue
		var sector:int=land._nearest(u.pos)
		var value:=SUPPORT if u.encounter.urgent(land.clock) else CONTACT
		if value>level(sector):
			var shift:=2*sector
			mask=(mask&~(3<<shift))|(value<<shift)

func callout(game,now:float,names:Array):
	# The message is a battlefield event, independent of tutorial hints.
	# Never cut across a mission order or queue an obsolete call for later.
	for i in names.size():
		if not level(i):_sent.erase(i)
	if game.mode!="flying" or game.ops.done or game.ops.radio_left>0 or now<_allow:return
	var best:=-1
	var priority:=0
	for i in names.size():
		var urgency:=level(i)
		if urgency<=priority or urgency<=_sent.get(i,0) or now<_rearm.get(i,0.0):continue
		priority=urgency
		best=i
	if best<0:return
	_allow=now+24.0
	_rearm[best]=now+65.0
	_sent[best]=priority
	var detail:="遭到压制，请求火力支援！" if priority==SUPPORT else "发现敌军，正在交火。"
	game.ops.radio("地面  /  "+names[best]+"附近"+detail)

func label(i:int)->String:
	match level(i):
		CONTACT:return "交战"
		SUPPORT:return "求援"
	return ""

func summary()->String:
	var engaged:=0
	var urgent:=0
	for i in 9:
		if level(i)>0:engaged+=1
		if level(i)==SUPPORT:urgent+=1
	if engaged==0:return "暂无接敌报告"
	return "交战 %d 区    /    求援 %d 区"%[engaged,urgent]
