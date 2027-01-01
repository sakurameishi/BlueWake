extends RefCounted
# The same bounded, versioned document is used in the editor, save files and room handshake.
const Armor=preload("res://armor.gd")
const MODES:=["landing","fields","fleet","air","free"]
const NAMES:={"landing":"登岛攻防","fields":"机场争夺","fleet":"舰队决战","air":"空中歼击","free":"自由混战"}
const MAPS:=["sea","iwo","okinawa"]
const CAPS:={"fighter":8,"bomber":8,"carrier":3,"battleship":3,"cruiser":4,"destroyer":6,
	"rifle":256,"tank":16,"aa":12,"beach":2,"route":8,"station":2,"wave":120,"lives":99}
const MAX_GROUND:=2*(CAPS.rifle+CAPS.tank+CAPS.aa)
const MAX_BOATS:=(CAPS.rifle+7)/8+CAPS.tank+CAPS.aa

static func defaults()->Dictionary:
	var teams:=[]
	for t in 2:
		teams.append({"fighter":3,"bomber":2,"carrier":1,"battleship":1,"cruiser":1,"destroyer":2,
			"rifle":252 if t==0 else 248,"tank":10 if t==0 else 7,"aa":5 if t==0 else 9,
			"beach":1,"route":4 if t==0 else 2,"station":1,"wave":45,"lives":3,
			"garrison":[1,2,3,1,3,1,1,1,1]})
	return {"mode":"landing","map":"iwo","minutes":30,"goal":6,"teams":teams}

# Older plans only contain a mobile armor total. Assign those vehicles in
# a stable order so the host, late joiners and the preview agree on each type.
static func distribution(t:Dictionary,side:int)->Array:
	if t.has("mix"):return t.mix.duplicate()
	var mix:=[0,0,0] if side==0 else [0,0,0,0]
	var cycle:=[0,0,2,1,0] if side==0 else [0,1,3,0,2]
	for i in int(t.tank):mix[cycle[i%cycle.size()]]+=1
	return mix

static func vehicle(plan:Dictionary,side:int,index:int)->String:
	var counts:=distribution(plan.teams[side],side)
	# Feed different types to the lead sections and landing boats.
	for n in CAPS.tank:
		for k in counts.size():
			if counts[k]<=n:continue
			if index==0:return Armor.ROSTERS[side][k]
			index-=1
	return Armor.ROSTERS[side][0]

static func change_mode(p:Dictionary,id:String):
	if id not in MODES:return
	p.mode=id
	if id in ["landing","fields"] and p.map=="sea":p.map="iwo"
	if id in ["air","fleet"]:p.map="sea"
	p.goal={"landing":6,"fields":2,"fleet":1,"air":12,"free":0}[id]

static func center(p:Dictionary,team:int,station:int)->Vector3:
	var direction:=1 if team==0 else -1
	if p.map=="sea":
		return Vector3(-direction*(2300+250*station),0,(station-1)*1600)
	var west:bool=(p.map=="okinawa")== (team==0)
	return Vector3(-3980 if west else 4430,0,(station-1)*2350)

static func _num(n,limit:int)->bool:
	return (n is int or n is float) and is_finite(n) and n>=0 and n<=limit and int(n)==n

static func issue(p:Dictionary)->String:
	if p.size()!=5 or not p.get("mode") is String or p.mode not in MODES or not p.get("map") is String or p.map not in MAPS:return "方案格式有误"
	if p.mode in ["landing","fields"] and p.map=="sea":return "请为地面战选择岛屿"
	if p.mode in ["air","fleet"] and p.map!="sea":return "请切换至远海战区"
	if not _num(p.get("minutes"),60) or (p.minutes!=0 and p.minutes<5):return "时限可设为 5–60 分钟，或不限时"
	if not p.get("teams") is Array or p.teams.size()!=2:return "请配置双方兵力"
	var carriers:=3
	for team in 2:
		var t=p.teams[team]
		if not t is Dictionary or t.size()!=CAPS.size()+1+int(t.has("mix")):return "请检查编制"
		if t.has("mix"):
			if not t.mix is Array or t.mix.size()!=Armor.ROSTERS[team].size():return "请检查装甲编制"
			var total:=0
			for n in t.mix:
				if not _num(n,CAPS.tank):return "装甲编制超限"
				total+=int(n)
			if total!=t.get("tank"):return "装甲编制与总数不符"
		for k in CAPS:
			if not _num(t.get(k),CAPS[k]):return "编制超出允许范围"
		if t.carrier<1:return "双方各需至少一艘母舰"
		carriers=mini(carriers,t.carrier)
		if t.wave!=0 and t.wave<15:return "增援间隔最少 15 秒"
		if t.fighter+t.bomber>8:return "每方同时出动的 AI 战机上限为 8 架"
		if not t.get("garrison") is Array or t.garrison.size()!=9:return "请检查驻军"
		for n in t.garrison:
			if not _num(n,3):return "驻军权重应为 0–3"
	if p.mode in ["landing","fields"] and p.teams[0].rifle+p.teams[0].tank==0:return "登陆方至少需要一支步兵或坦克部队"
	var high:int={"landing":9,"fields":2,"fleet":carriers,"air":50,"free":0}[p.mode]
	if not _num(p.get("goal"),high) or (p.goal==0 and high>0):return "请检查胜利条件，目标不能超过可用兵力"
	return ""

static func clean(data)->Dictionary:
	if not data is Dictionary or not issue(data).is_empty():return {}
	var p:Dictionary=data.duplicate(true)
	p.minutes=int(p.minutes)
	p.goal=int(p.goal)
	for t in p.teams:
		for k in CAPS:t[k]=int(t[k])
		if t.has("mix"):
			for j in t.mix.size():t.mix[j]=int(t.mix[j])
		for i in 9:t.garrison[i]=int(t.garrison[i])
	return p

static func decode(raw:String)->Dictionary:
	if raw.length()>8192:return {}
	return clean(JSON.parse_string(raw))

# A full plan fits in a single authenticated join request, even with all values at maximum.
static func pack(p:Dictionary)->Array:
	var a:=[1,MODES.find(p.mode),MAPS.find(p.map),p.minutes,p.goal]
	for t in p.teams:
		for k in CAPS:a.append(t[k])
		a.append_array(t.garrison)
	if p.teams[0].has("mix") or p.teams[1].has("mix"):
		a[0]=2
		for side in 2:
			var t:Dictionary=p.teams[side]
			if t.has("mix"):a.append_array(t.mix)
			else:
				for j in Armor.ROSTERS[side].size():a.append(-1)
	return a

static func unpack(a)->Dictionary:
	var prefix:=5+2*(CAPS.size()+9)
	if not a is Array or a.size() not in [prefix,prefix+7]:return {}
	for j in prefix:
		# Individual fields are checked against their own caps in issue().
		if not _num(a[j],CAPS.rifle):return {}
	if a[0]!=(1 if a.size()==prefix else 2) or a[1]>=MODES.size() or a[2]>=MAPS.size():return {}
	var p:=defaults()
	p.mode=MODES[int(a[1])]
	p.map=MAPS[int(a[2])]
	p.minutes=int(a[3])
	p.goal=int(a[4])
	var i:=5
	for t in p.teams:
		for k in CAPS:
			t[k]=int(a[i])
			i+=1
		for j in 9:
			t.garrison[j]=int(a[i])
			i+=1
	if a[0]==2:
		for side in 2:
			var mix:=[]
			for j in Armor.ROSTERS[side].size():
				if not _num(a[i],CAPS.tank) and a[i]!=-1:return {}
				mix.append(int(a[i]))
				i+=1
			if mix.count(-1)==0:p.teams[side].mix=mix
			elif mix.count(-1)!=mix.size():return {}
		if not p.teams[0].has("mix") and not p.teams[1].has("mix"):return {}
	return p if issue(p).is_empty() else {}

static func hulls(p:Dictionary)->Array:
	var list:=[[0,"carrier"],[1,"carrier"]]
	for side in 2:
		for key in ["carrier","battleship","cruiser","destroyer"]:
			for i in int(p.teams[side][key])-int(key=="carrier"):list.append([side,key])
	return list

static func air_units(p:Dictionary)->Array:
	# Slots 1..8 are reserved for pilots, AI aircraft have their own persistent identities.
	var rows:=[]
	for side in 2:
		var t:Dictionary=p.teams[side]
		for i in maxi(t.fighter,t.bomber):
			if i<t.fighter:rows.append([side,false])
			if i<t.bomber:rows.append([side,true])
	return rows
