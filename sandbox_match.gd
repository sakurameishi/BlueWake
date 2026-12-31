extends "res://net_match.gd"
# Offline sessions and the UDP server run this exact same simulation.
const Plan=preload("res://sandbox_plan.gd")
const TerrainWar=preload("res://sandbox_ground.gd")
const Theatre=preload("res://theatre.gd")
const HOLD:=45.0
var plan:Dictionary
var ground
var progress:=[0,0,0]
var strips:=[]
var lanes:={}
var held:=0.0
var local_only:=false

class Strip extends RefCounted:
	var heading:float
	var basis:Basis
	var pos:Vector3
	var vel:=Vector3.ZERO
	var sinking:=false
	var half_length:float
	var half_width:float
	func _init(spec:Dictionary):
		heading=spec.heading
		basis=Basis(Vector3.UP,-heading)
		pos=spec.center-Vector3.UP*Flight.DECK_Y
		half_length=spec.half_length
		half_width=spec.half_width
	func operational()->bool:return true
	func usable()->bool:return true

func _init(config:Dictionary):
	plan=Plan.clean(config)
	assert(not plan.is_empty())
	super("sandbox")

func _seat(id:int,side:int,index:int,peer:int,bomber:bool)->Dictionary:
	var f=Flight.new()
	f.japanese=side==1
	f.state="queued"
	f.p=combat.ships[side].pos+Vector3.UP*60
	var a:={"id":id,"team":side,"slot":index,"bot":peer==0,"peer":peer,
		"f":f,"kills":0,"deaths":0,"shoot":false,"drop":false,"attacker":0,
		"weapon":"rocket","loadout":1 if id>8 and not bomber else 0,"seq":-1,"wait":0.0,
		"age":0.0,"input":[],"quiet":0.0,"generation":round_id*10000,"ticket":0,
		"base":side,"bomber":bomber,"due":1.0+10.0*index,"climb":0.0,"spent":false}
	combat.reset_pilot(a)
	return a

func reset():
	round_id+=1
	var old:=players
	players={}
	elapsed=0
	score=[0,0]
	winner=-1
	restart_in=0
	order=0
	held=0
	progress=[0,0,0]
	lanes.clear()
	strips.clear()
	ground=null
	combat=Combat.new()
	combat.setup("fleet")
	combat.ships.clear()
	combat.custom=true
	if plan.map!="sea":
		ground=TerrainWar.new(plan)
		combat.ground=ground
		for spec in Theatre.fields(plan.map):strips.append(Strip.new(spec))
	var count:=[0,0]
	for row in Plan.hulls(plan):
		var side:int=row[0]
		var center:=Plan.center(plan,side,plan.teams[side].station)
		var n:int=count[side]
		if n>0:
			var toward:=signf(-center.x) if plan.map=="sea" else signf(center.x)
			center+=Vector3(toward*(420+((n-1)%4)*345),0,((n-1)/4-1.5)*475+((n-1)%2)*185)
		var ship:=Combat.Base.new(side,row[1],center)
		ship.gun_timer=10.0+float(n)*1.6
		if plan.map!="sea":ship.vel=Vector3.ZERO
		combat.ships.append(ship)
		count[side]+=1
	for i in 8:
		var peer:int=old[i+1].peer if i+1 in old else 0
		var a:=_seat(i+1,i>>2,i%4,peer,false)
		players[i+1]=a
		if peer!=0:
			_queue(a)
			a.due=0.0
	count=[0,0]
	for slot in Plan.air_units(plan):
		var side:int=slot[0]
		var id:=players.size()+1
		players[id]=_seat(id,side,count[side],0,slot[1])
		count[side]+=1
	_launch()

func join(peer:int,preferred:int)->int:
	if preferred not in [0,1] or peer<=0:return 0
	for a in players.values():
		if a.peer==peer:return a.id
	for i in 4:
		var id:=1+4*preferred+i
		if players[id].peer!=0:continue
		var a:=_seat(id,preferred,i,peer,false)
		a.generation=players[id].generation+1
		players[id]=a
		_queue(a)
		a.due=elapsed
		_launch()
		return id
	return 0

func leave(peer:int):
	for id in range(1,9):
		var a:Dictionary=players[id]
		if a.peer!=peer:continue
		combat.clear_owner(id,players)
		a.peer=0
		a.bot=true
		a.f.state="queued"
		a.generation+=1
		return

func _carrier(team:int)->int:
	for i in combat.ships.size():
		var s=combat.ships[i]
		if s.team==team and s.kind=="carrier" and not s.sinking and s.parts.deck>0.07:return i
	return -1

func _vacant(base:int)->bool:
	if elapsed<lanes.get(base,0.0):return false
	for a in players.values():
		if a.base!=base:continue
		if a.f.state in ["deck","wire","service","parked","rollout"]:return false
		if base>=0 and a.f.state=="air" and a.f.gear_cmd>0:
			var q:Vector3=a.f.p-combat.ships[base].pos
			if absf(q.x)<90 and q.y<126 and q.z>0 and q.z<1300:return false
	return true

func _lane(a:Dictionary)->int:
	if a.bot and ground!=null:
		var owns:=false
		for i in strips.size():
			var n:int=(a.slot+i)%strips.size()
			if ground.owners[2+n*2]!=a.team:continue
			owns=true
			if _vacant(-1-n) and ground.clear_strip(n,a.team):return -1-n
		if owns:return -99
	for i in combat.ships.size():
		var s=combat.ships[i]
		if s.team!=a.team or s.kind!="carrier" or s.sinking or s.parts.deck<=0.07:continue
		if a.bot and s.parts.bridge<=0:continue
		if _vacant(i):return i
		if not a.bot:break
	return -99

func _launch():
	var queue:=[]
	for a in players.values():
		if a.f.state!="queued" or a.spent or a.due>elapsed or (a.id<=8 and a.bot):continue
		queue.append(a)
	queue.sort_custom(func(a,b):return a.ticket<b.ticket if a.bot==b.bot else not a.bot)
	for a in queue:
		var base:=_lane(a)
		if base==-99:continue
		a.base=base
		_spawn(a)

func _spawn(a:Dictionary):
	var f=a.f
	var strip:bool=a.base<0
	var base=strips[-1-a.base] if strip else combat.ships[a.base]
	f.use_strip(base if strip else null)
	f.respot(base)
	a.generation+=1
	a.wait=0.0
	a.age=0.0
	a.input=[]
	a.quiet=0.0
	a.climb=0.0
	combat.reset_pilot(a)
	_load(a)
	if a.bot:
		f.brakes=false
		f.power=1.0
		if a.bomber:a.bot_role="strike"
		lanes[a.base]=elapsed+9.0

func _taxi(a:Dictionary,d:float):
	var f=a.f
	var airstrip:bool=a.base<0
	if airstrip and not ground.clear_strip(-1-a.base,a.team):
		_queue(a)
		a.due=elapsed+4
		return
	var base=strips[-1-a.base] if airstrip else combat.ships[a.base]
	if not base.usable():
		f.die("起飞基地失守")
		return
	# Use the same gear, ground acceleration, lift threshold and runway transforms as the pilot.
	var pull:float=1.0 if airstrip or f.p.z-base.pos.z<0 else 0.0
	f.step(d,base,0,0,0,pull,false,false)
	if f.state=="air":
		lanes[a.base]=elapsed+2
		a.climb=4.5
		f.gear_cmd=0
		f.target_p=0.19

func _retire(a:Dictionary,loss:bool):
	var interval:int=plan.teams[a.team].wave
	_queue(a)
	a.generation+=1
	a.due=elapsed+maxi(interval,12)
	a.spent=loss and interval==0

func _objectives(d:float):
	var destroyed:=[0,0]
	var alive:=[0,0]
	for ship in combat.ships:
		if ship.kind!="carrier":continue
		if ship.sinking:destroyed[1-ship.team]+=1
		else:alive[ship.team]+=1
	var time_up:bool=plan.minutes>0 and elapsed>=plan.minutes*60
	if plan.mode in ["landing","fields"]:
		var occupied:int=ground.owners.count(0) if plan.mode=="landing" else int(ground.owners[2]==0)+int(ground.owners[4]==0)
		held=held+d if occupied>=plan.goal else 0.0
		progress=[occupied,(9 if plan.mode=="landing" else 2)-occupied,mini(45,int(held))]
		if held>=HOLD:winner=0
		elif time_up or alive[0]==0:winner=1
	elif plan.mode=="free":
		progress=[score[0],score[1],0]
		if time_up:winner=2
	else:
		var points:Array=destroyed if plan.mode=="fleet" else score
		progress=[points[0],points[1],0]
		if time_up or maxi(points[0],points[1])>=plan.goal:
			winner=2 if points[0]==points[1] else int(points[1]>points[0])
		elif alive[0]==0 or alive[1]==0:
			winner=2 if alive[0]==alive[1] else int(alive[0]==0)
	if winner<0 and local_only:
		for a in players.values():
			if not a.bot and (a.spent or alive[a.team]==0):
				winner=1-a.team
	if winner>=0:restart_in=15

func step(d:float):
	tick+=1
	if winner>=0:
		if local_only:return
		restart_in-=d
		if restart_in<=0:reset()
		return
	elapsed+=d
	if ground!=null:
		ground.step(d,players,combat)
		for s in combat.ships:
			if s.kind=="carrier":s.vel=Vector3.ZERO
		for a in players.values():
			if a.base>=0 and a.f.state=="deck" and not a.f.brakes:combat.ships[a.base].vel=Vector3.FORWARD*11
	for a in players.values():
		var f=a.f
		a.age+=d
		if a.spent or f.state=="queued":continue
		if f.state=="dead":
			if a.wait<=0:continue
			a.wait=maxf(0,a.wait-d)
			if a.wait<=0:
				if a.bot:_retire(a,true)
				else:
					_queue(a)
					a.due=elapsed
			continue
		if a.base>=0 and combat.ships[a.base].sinking:
			var relief:=_carrier(a.team)
			if f.state=="air" and relief>=0:
				a.base=relief
			elif f.state!="air":f.die("母舰沉没")
		if f.state=="dead":continue
		if not a.bot:
			if f.state=="deck" and f.brakes and a.age>25.0:
				for waiting in players.values():
					if waiting.team!=a.team or waiting.spent or waiting.f.state!="queued" or (waiting.id<=8 and waiting.bot) or waiting.due>elapsed:continue
					_queue(a)
					a.due=elapsed+2.5
					break
			if f.state!="queued":_human(a,d)
		elif f.state=="deck":_taxi(a,d)
	combat.step(d,players)
	for a in players.values():
		var f=a.f
		if a.bot and a.bot_return and f.state=="air":
			_retire(a,false)
			continue
		if f.state!="dead" or a.wait>0 or a.spent:continue
		a.deaths+=1
		a.wait=RESPAWN
		a.shoot=false
		a.drop=false
		combat._event("splash" if f.p.y<2 else "boom",f.p,a.id)
		if players.has(a.attacker) and players[a.attacker].team!=a.team:
			var killer:Dictionary=players[a.attacker]
			killer.kills+=1
			score[killer.team]+=1
		var cap:int=plan.teams[a.team].lives
		if not a.bot and cap>0 and a.deaths>=cap:a.spent=true
	_launch()
	_objectives(d)
