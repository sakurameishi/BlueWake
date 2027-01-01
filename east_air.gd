extends RefCounted
## Separate field schedules. No deck queue, carrier reserve, instant air
## placement or hidden air kills. A returning flight owns the same runway
## and uses the same landing dynamics as a departing one.
const Wingman=preload("res://wingman.gd")
var g
var elapsed:=0.0
var issued:=[0,0]
var due:=[5.0,12.0]
var recovered:=[0,0]
var _urban:=false

func _init(game):
	g=game
	_urban=g.ops.id=="berlin"
	if _urban:due[1]=28.0

func limit(side:int)->int:
	return 2 if _urban or g.low_spec else 3

func _traffic(side:int)->Array:
	return g.allies if side==int(g.japanese) else g.planes

func active(side:int)->int:
	var n:=0
	for a in _traffic(side):
		if not a.gone and not a.dead:n+=1
	return n

func reserve():
	# The player is about to appear on the runway after a vehicle change.
	# Aircraft still on the ground clear to the dispersal area. Those
	# already flying remain in the simulation and keep their stores.
	var side:=int(g.japanese)
	var base=g.fields[side]
	var a=base.traffic
	if a==null:return
	due[side]=maxf(due[side],elapsed+12.0)
	if base._plane!=null and base._plane.state=="air":
		if base.stage=="depart":
			a.state="climb"
			a.status="离场爬升"
			a.age=0.0
			a.timer=4.6
			a.contact.gear=base._plane.gear
			base.departures+=1
			base._release()
		else:
			base._leave(a,true)
			a.returning=true
			a.status="复飞等待"
			g.wing.go_arounds+=1
		return
	a.gone=true
	a.model.visible=false
	a.status="滑出跑道"
	base._release()

func _friend(ground:bool,index:int):
	var a=Wingman.new()
	g.wing.serial+=1
	a.serial=g.wing.serial
	var slot:=-1
	for i in g.allies.size():
		var prior=g.allies[i]
		if prior.gone and prior.bomber==ground:
			a.model=prior.model
			slot=i
			break
	a.label=("地援" if ground else "警戒")+" %02d"%a.serial
	a.automatic=true
	a.setup(g,"ground" if ground else "cap",g.land,index%2,false,ground)
	a.staged=false
	a.state="launch"
	a.status="机场起飞"
	if slot>=0:g.allies[slot]=a
	else:g.allies.append(a)
	return a

func _enemy(base,ground:bool,index:int):
	var slot:=1.0 if index%2==0 else -1.0
	var a=g.new_enemy("bomber" if ground else "fighter",base.center,base.heading,slot,true)
	a.label=("苏军" if base.us else "德军")+("攻击机" if ground else "战斗机")
	a.ground_attack=ground
	a.guard=not ground
	a.patrol_offset=Vector3(730*slot,335,585)
	a.climb_axis=-base.basis.z
	return a

func _schedule(side:int):
	if elapsed<due[side]:return
	due[side]=elapsed+0.75
	var friendly:=side==int(g.japanese)
	var base=g.fields[side]
	if not base.cleared(friendly):return
	var count:=0
	var strike:=false
	var screen:=false
	for a in _traffic(side):
		if a.gone or a.dead:continue
		if a.returning:return
		count+=1
		if a.bomber:strike=true
		else:screen=true
	if count>=limit(side):return
	# The same strength limit for both armies. Soviet attack planes lead,
	# German fighters go up first and their strike aircraft follow.
	var ground:bool=not strike and (side==0 or screen)
	var a=_friend(ground,issued[side]) if friendly else _enemy(base,ground,issued[side])
	if not base.depart(a,friendly):
		a.gone=true
		a.model.visible=false
		return
	issued[side]+=1
	if friendly:g.wing.launches+=1
	due[side]=elapsed+(32.0 if side==1 and _urban else 22.0)
	if issued[side]==1 and g.ops.radio_left<=0:
		g.ops.radio("空情  /  "+("我军战机滑跑起飞。" if friendly else "发现敌机从机场起飞。"))

func _fly(side:int,d:float):
	var base=g.fields[side]
	var friendly:=side==int(g.japanese)
	for a in _traffic(side):
		if a.gone:continue
		# Interrupted approaches rejoin the pattern when the player leaves
		# the runway. No waiting aircraft is diverted to a non-existent ship.
		if not a.dead and a.returning and a.airbase<0 and (not friendly or a.state!="waveoff") and base.cleared(friendly):
			a.airbase=side
		if friendly:
			a.step(d,g,g.wing)
			if a.landed:
				a.gone=true
				a.model.visible=false
				a.status="整备"
				g.wing.recoveries+=1
		else:a.update(d,g)
		if a.gone and not a.dead:
			recovered[side]+=1
			due[side]=maxf(due[side],elapsed+19)

func step(d:float):
	if not g.combat or g.fields.size()<2:return
	elapsed+=d
	for side in 2:
		_fly(side,d)
		if not g.ops.done and g.mode!="crash":_schedule(side)
