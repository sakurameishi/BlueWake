extends RefCounted
const Plan=preload("res://sandbox_plan.gd")
const Sectors=preload("res://island_ops.gd").SECTORS
var n
func _init(client):
	n=client

func _objective()->String:
	var p:Dictionary=n.plan
	var row:Array=n.state.progress
	match p.mode:
		"landing","fields":
			var unit:="据点" if p.mode=="landing" else "机场"
			var action:="争夺" if n.team==0 else "阻止美军占领"
			return "%s%s  %d / %d    固守 %d / 45 秒"%[action,unit,row[0],p.goal,row[2]]
		"air","fleet":
			return "%s %d  ·  我方 %d   敌方 %d"%["击落" if p.mode=="air" else "击沉航母",p.goal,row[n.team],row[1-n.team]]
	return "自由交战    我方击落 %d    敌方 %d"%[row[n.team],row[1-n.team]]

func hud(u):
	var p:Dictionary=n.plan
	var seconds:=int(n.state.time/1000.0)
	if p.minutes>0:seconds=maxi(0,p.minutes*60-seconds)
	u.plaque(32,28,370,113)
	u.box(32,28,4,113,u.BLUE)
	u.txt(50,56,Plan.NAMES[p.mode]+"    /    "+n.NAMES[n.team],18,u.GOLD,u.bold)
	u.txt(385,56,"%02d:%02d"%[int(seconds/60.0),seconds%60],17,u.IVORY,u.digits,2)
	u.fit(50,89,340,_objective(),18,u.IVORY,u.bold)
	var lives:int=p.teams[n.team].lives
	var text:="出击 %s    击毁 %d"%["不限" if not lives else "%d/%d"%[maxi(0,lives-n.local.d),lives],n.local.k]
	var key:String=n.g.keys.hint("chart")
	if key!="未绑定":text+="    "+key+" 战况"
	u.fit(50,120,335,text,15,u.DIM)
	if n.ground==null or n.g.navigate:return
	var route:int=p.teams[n.team].route
	var goal:Vector3=n.ground.zones[route]
	if p.mode in ["landing","fields"]:
		u.track(goal,u.GOLD,Sectors[p.map][route],goal.distance_to(n.g.f.p),2)
	for i in n.ground.zones.size():
		if i==route and p.mode in ["landing","fields"]:continue
		var at:Vector3=n.ground.zones[i]+Vector3.UP*46
		if at.distance_to(n.g.f.p)>6500:continue
		var pos:Vector2=u.projection(at)
		if pos.x<60 or pos.x>1380 or pos.y<155 or pos.y>650:continue
		var color:Color=u.BLUE if n.ground.owners[i]==n.team else u.ALERT
		u.draw_arc(pos,5,0,TAU,12,color,2,true)
		if i in [2,4] or i==p.teams[n.team].route or at.distance_to(n.g.f.p)<960:
			u.txt(pos.x,pos.y-10,Sectors[p.map][i],15,color,u.bold,1,true)

func board(u,ended:bool):
	var p:Dictionary=n.plan
	var state:Dictionary=n.state
	u.plaque(208,126,1024,450,Color("071d2af5"))
	u.box(208,126,1024,3,u.GOLD)
	u.txt(242,175,Plan.NAMES[p.mode]+"   /   "+{"sea":"西太平洋","iwo":"硫磺岛","okinawa":"冲绳岛"}[p.map],24,u.IVORY,u.bold)
	u.fit(1196,174,540,_objective(),18,u.GOLD,u.bold,2)
	for side in 2:
		var x:=242+side*492
		var ink:Color=u.BLUE if side==n.team else u.ALERT
		var air:=0
		var ships:=0
		for a in state.planes:
			if int(a.team)==side and a.s=="air":air+=1
		for s in state.ships:
			if int(s.team)==side and not s.sink:ships+=1
		u.txt(x,218,"%s    在空 %d    舰艇 %d    击落 %d"%[n.NAMES[side],air,ships,state.score[side]],18,ink,u.bold)
		for i in 4:
			var a=state.planes[side*4+i]
			var y:=253+i*32
			if a.bot:
				u.txt(x,y,"%02d      空席"%(i+1),16,u.DIM)
				continue
			u.txt(x,y,"%02d      %s"%( [i+1,"本机" if int(a.id)==n.link.slot else "玩家"] ),16,u.IVORY)
			var role:String=a.get("role","air")
			var status:String=n.LABELS.get(a.s,"")
			if role=="air" and a.s in ["deck","air"]:status=preload("res://flight.gd").VARIANTS[int(a.get("variant",0))]
			if role=="select":status="选择载具"
			if role=="vehicle":status="车辆损失" if a.car.dead else preload("res://armor.gd").TYPES[a.car.type].label
			u.fit(x+121,y,106,status,16,u.DIM)
			u.txt(x+238,y,"击落 %d     损失 %d"%[a.k,a.d],16,u.IVORY)
		if n.ground!=null:
			var units:Array=n.ground.strength[side]
			u.txt(x,395,"步兵 %d    装甲 %d    固定高炮 %d"%[units[0],units[1],units[2]],17,ink)
	u.line(242,416,1195,416,u.DIM)
	if n.ground!=null:
		for i in 9:
			var x:=244+i*106
			var c:Color=u.BLUE if n.ground.owners[i]==n.team else u.ALERT
			u.fit(x,450,101,Sectors[p.map][i],16,c,u.bold)
			u.box(x,464,89,5,u.ALERT if n.team==0 else u.BLUE)
			u.box(x,464,89.0*n.ground.control[i]/100,5,u.BLUE if n.team==0 else u.ALERT)
	else:
		u.txt(242,461,"蓝色为己方，红色为敌方。战绩包括 AI 编队。",17,u.DIM)
	var help:="    ".join([n.g.keys.hint("chart")+" 收起战况",n.g.keys.hint("leave_flight")+" 返回编辑器"])
	if ended:help=n.g.keys.hint("leave_flight")+" 返回编辑器"
	u.txt(242,535,help,17,u.DIM)
