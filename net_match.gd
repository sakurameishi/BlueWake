extends RefCounted
const Flight=preload("res://flight.gd")
const Combat=preload("res://net_combat.gd")
const Wire=preload("res://net_protocol.gd")
const RESPAWN:=10.0
const TARGET:=20
const ROUND_SECONDS:=600
var kind:String
var players:={}
var combat
var elapsed:=0.0
var tick:=0
var round_id:=0
var score:=[0,0]
var winner:=-1
var restart_in:=0.0
var order:=0

func _init(type:String):
	kind=type
	reset()

func reset():
	round_id+=1
	var old:=players
	players={}
	elapsed=0.0
	score=[0,0]
	winner=-1
	restart_in=0.0
	combat=Combat.new()
	combat.setup(kind)
	for i in 8:
		var id:=i+1
		var team:=i>>2
		var f=Flight.new()
		f.japanese=team==1
		f.runway=kind=="air"
		var peer:int=old[id].peer if id in old else 0
		var a:={"id":id,"team":team,"slot":i%4,"bot":peer==0,"peer":peer,
			"f":f,"kills":0,"deaths":0,"shoot":false,"drop":false,"attacker":0,
			"weapon":"rocket","loadout":1 if kind=="air" else 0,"seq":-1,"wait":0.0,
			"age":0.0,"input":[],"quiet":0.0,"generation":round_id*10000,"ticket":0}
		players[id]=a
		if a.bot: _spawn(a)
		else:
			_load(a)
			_queue(a)
	_launch()

func join(peer:int,preferred:int)->int:
	var count:=[0,0]
	for a in players.values():
		if not a.bot:
			if a.peer==peer: return a.id
			count[a.team]+=1
	var team:int=preferred if count[0]==count[1] else (0 if count[0]<count[1] else 1)
	for a in players.values():
		if a.team!=team or not a.bot: continue
		combat.clear_owner(a.id,players)
		a.loadout=1 if kind=="air" else 0
		a.f.variant=0
		a.bot=false
		a.peer=peer
		a.kills=0
		a.deaths=0
		a.seq=-1
		a.f.launches=0
		a.f.recoveries=0
		_queue(a)
		_launch()
		return a.id
	return 0

func leave(peer:int):
	for a in players.values():
		if a.peer!=peer: continue
		combat.clear_owner(a.id,players)
		a.f.variant=0
		a.loadout=1 if kind=="air" else 0
		a.f.launches=0
		a.f.recoveries=0
		a.peer=0
		a.bot=true
		a.kills=0
		a.deaths=0
		_spawn(a)
		return

func _queue(a:Dictionary):
	order+=1
	a.ticket=order
	a.f.state="queued"
	a.wait=0.0
	a.age=0.0
	a.shoot=false
	a.drop=false
	a.input=[]

func _launch():
	for team in 2:
		var first=null
		var occupied=null
		var inbound:=false
		var home=combat.ships[team]
		if not home.usable(): continue
		for a in players.values():
			if a.team!=team or a.bot: continue
			var f=a.f
			if f.state=="queued":
				if first==null or first.ticket>a.ticket: first=a
			elif f.state=="deck": occupied=a
			elif f.state in ["service","parked","wire","rollout"]: inbound=true
			elif f.state=="air" and f.gear_cmd>0:
				var p:Vector3=f.p-home.pos
				if p.z>0 and p.z<1100 and absf(p.x)<75 and p.y<90 and absf(f.heading)<0.35: inbound=true
		if occupied!=null:
			if occupied.f.brakes and (inbound or (first!=null and occupied.age>25)):
				_queue(occupied)
			else: continue
		if first!=null and not inbound: _spawn(first)

func _load(a:Dictionary):
	var f=a.f
	f.ammo=Flight.stores(f.variant,a.loadout,false,kind=="air")
	a.weapon="rocket"
	if f.ammo.torpedo>0 and (f.variant==2 or a.loadout==2):a.weapon="torpedo"
	elif f.ammo.bomb>0 and (f.variant!=0 or a.loadout==2):a.weapon="bomb"

func _spawn(a:Dictionary):
	var f=a.f
	var home=combat.ships[a.get("base",a.team)]
	f.respot(home)
	f.reason=""
	f.timer=0
	f.message_time=0
	a.age=0.0
	a.wait=0.0
	a.generation+=1
	a.shoot=false
	a.drop=false
	a.input=[]
	a.bot_return=false
	a.quiet=0.0
	combat.reset_pilot(a)
	_load(a)
	if a.bot:
		var side:=1.0 if a.team==0 else -1.0
		f.state="air"
		f.p=home.pos+Vector3(side*(240+86*a.slot),245+58*a.slot,(a.slot-1.5)*310)
		f.heading=side*PI/2
		f.target_h=f.heading
		f.power=0.95
		f.rpm=0.95
		f.speed=105.0
		f.gear=0
		f.gear_cmd=0
		f.flaps=0
		f.flap_cmd=0
		f.vel=f.forward()*f.speed
		f.attitude()

func control(id:int,c:Array)->bool:
	if not players.has(id) or not Wire.valid_control(c): return false
	var a:Dictionary=players[id]
	if a.bot or int(c[1])<=a.seq or int(c[2])!=a.generation: return false
	a.seq=int(c[1])
	a.quiet=0.0
	a.input=c
	var f=a.f
	if f.state not in ["air","rollout","deck"] or winner>=0: return true
	if f.state=="deck":
		# Use deck-relative motion and the server's brake state, so a rolling
		# aircraft cannot reload by reporting the brakes and a new model.
		if f.brakes and f.ground_v<=0.1:
			var variant:int=int(c[22]) if c.size()==23 else f.variant
			var loadout:=1 if kind=="air" else clampi(int(c[18]),0,2)
			if variant!=f.variant or loadout!=a.loadout:
				f.variant=variant
				a.loadout=loadout
				_load(a)
		f.brakes=c[14]>0
	if f.state!="rollout":
		# The server tests the actual airframe before handing back control.
		# Never use the client's heading or pitch to complete a mode change.
		var manual:bool=c.size()>=22 and c[21]>0
		if f.state=="air" and manual!=f.manual_flight:
			f.set_manual(manual)
		elif not f.manual_flight:
			f.target_h=wrapf(float(c[3]),-PI,PI)
			f.target_p=clampf(c[4],-1.28,1.25)
		f.power=clampf(c[5],0,1)
		f.flap_cmd=float(c[12]>0)
		if f.state=="air":
			f.gear_cmd=float(c[11]>0)
			f.hook_cmd=float(c[13]>0 and kind!="air")
	a.weapon=Wire.WEAPONS[clampi(int(c[15]),0,2)]
	a.shoot=c[16]>0
	a.drop=c[17]>0
	return true

func _human(a:Dictionary,d:float):
	var f=a.f
	var home=combat.ships[a.get("base",a.team)]
	a.quiet+=d
	var c:Array=a.input
	var before:String=f.state
	if a.quiet>0.38 or c.is_empty():
		a.shoot=false
		a.drop=false
		if f.state=="deck":f.target_p=0.0
		f.step(d,home,0,0,0,0,false,false)
	else:
		var trim:bool=c[20]>0 and not f.manual_flight and f.state=="air"
		if trim:f.manual_turn=false
		f.step(d,home,clampf(c[19],-1,1),clampf(c[6],-1.6,1.6),clampf(c[7],-1.6,1.6),clampf(c[8],-1.6,1.6),c[9]>0,c[10]>0,trim)
	if f.state=="parked":
		f.begin_service(home)
		a.shoot=false
		a.drop=false
	if before=="service" and f.state=="deck":
		_spawn(a)
	if f.state=="air" and f.p.distance_to(home.pos)>16500: f.die("离开战区")

func step(d:float):
	tick+=1
	if winner>=0:
		restart_in-=d
		if restart_in<=0: reset()
		return
	elapsed+=d
	for a in players.values():
		var f=a.f
		a.age+=d
		if f.state=="queued": continue
		if f.state=="dead":
			a.wait=maxf(0,a.wait-d)
			if a.wait<=0.00001:
				if a.bot: _spawn(a)
				else: _queue(a)
			continue
		if not a.bot: _human(a,d)
	combat.step(d,players)
	for a in players.values():
		var f=a.f
		if a.bot and a.get("bot_return",false) and f.state=="air":
			_spawn(a)
		if f.state!="dead" or a.wait>0: continue
		a.deaths+=1
		a.wait=RESPAWN
		a.shoot=false
		a.drop=false
		combat.events.append(["splash" if f.p.y<2 else "boom",f.p,a.id])
		if players.has(a.attacker) and players[a.attacker].team!=a.team:
			var killer:Dictionary=players[a.attacker]
			killer.kills+=1
			score[killer.team]+=1
	_launch()
	if kind=="air":
		if elapsed>=ROUND_SECONDS or maxi(score[0],score[1])>=TARGET:
			winner=2 if score[0]==score[1] else (0 if score[0]>score[1] else 1)
	elif combat.ships[0].sinking or combat.ships[1].sinking:
		winner=2 if combat.ships[0].sinking and combat.ships[1].sinking else (1 if combat.ships[0].sinking else 0)
	if winner>=0: restart_in=15.0
