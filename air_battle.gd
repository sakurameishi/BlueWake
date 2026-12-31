extends RefCounted
# Single-player AI flights are orders until a runway or a flight deck is
# available. A waiting order has no aircraft, target marker or combat AI.
const ROLL_GAP:=7.0
var active:=false
var elapsed:=0.0
var next_check:=1.0
var land_reserve:=14
var land_restock:=0.0
var reinforcements:=0
var patrols:=0
var raid_orders:Array[String]=[]
var raid_source
var _pair:=0

func limit(g)->int:
	return 5 if g.low_spec else 8

func count(g,ground_only:=false)->int:
	var n:=0
	for a in g.planes:
		if a.dead or a.gone or (ground_only and (not a.ground_attack or a.returning)): continue
		n+=1
	return n

func start(g):
	if active or g.practice or g.ops.done: return
	active=true
	if g.land!=null:return
	var ship=g.flagship
	ship.reserve=9 if g.low_spec else 16
	if g.ops.id=="escort": ship.reserve=4 if g.low_spec else 6
	if g.ops.id=="defend": ship.reserve=27 # 19 bombers plus a fighter for each raid
	ship.launch_clock=1.0

func can_launch(ship)->bool:
	return ship!=null and ship.usable() and not ship.gone and ship.parts.bridge>0

func queue_raid(ship,number:int,extra_torpedo:bool):
	raid_source=ship
	for i in number:
		raid_orders.append("torpedo" if i==0 or (i==2 and extra_torpedo) else "bomb")
	raid_orders.append("cover")

func pending()->int:
	return raid_orders.count("torpedo")+raid_orders.count("bomb")

func _deck(g,ship,role:String):
	var bomber:=role in ["torpedo","bomb","ground"]
	var side:=1.0 if reinforcements%2==0 else -1.0
	var a=g.new_enemy("bomber" if bomber else "fighter",ship.model.transform*Vector3(0,17.55,83),atan2(-ship.course.z.x,ship.course.z.z),side,true)
	a.launched=true
	a.roll_ship=ship
	a.vel=ship.vel
	a.torpedo_run=role=="torpedo"
	a.ground_attack=role=="ground"
	a.guard=role=="patrol"
	if a.guard:
		a.patrol_offset=Vector3(side*930,380+55*(patrols%3),720)
		patrols+=1
	if a.torpedo_run:a.label="低空雷击机"
	if a.ground_attack:a.label="对地攻击机"
	ship.launch_clock=ROLL_GAP
	reinforcements+=1
	return a

func _land_flight(g):
	# Japan must hold a working runway. The landing force can also
	# scramble from its real carrier before it captures an airfield.
	var base=g.airbase_for(false)
	var ground:=_pair==0 and count(g,true)<(1 if g.low_spec else 2)
	if base!=null:
		var side:=1.0 if reinforcements%2==0 else -1.0
		var a=g.new_enemy("bomber" if ground else "fighter",base.center,base.heading,side,true)
		a.ground_attack=ground
		if ground:a.label="对地攻击机"
		if not base.depart(a,false):
			a.gone=true
			a.model.visible=false
			return false
		reinforcements+=1
	elif g.japanese and can_launch(g.flagship) and g.flagship.launch_clock<=0:
		_deck(g,g.flagship,"ground" if ground else "cover")
	else:
		return false
	land_reserve-=1
	return true

func _island(g,d:float):
	if g.land.phase>=g.land.zones.size():return
	if g.flagship!=null:g.flagship.launch_clock-=d
	land_restock+=d
	while land_restock>=29.0:
		land_restock-=29.0
		land_reserve=mini(14,land_reserve+2)
	if elapsed<next_check:return
	next_check=elapsed+1.0
	if land_reserve<=0 or count(g)>=limit(g) or not _land_flight(g):return
	_pair=1-_pair
	next_check=elapsed+(ROLL_GAP if _pair==1 else 18.0)
	if _pair==1:g.ops.radio("前线观察哨  /  敌机正在起飞，注意"+g.land.sector()+"上空。")

func step(g,d:float):
	if not active or g.ops.done or g.mode=="crash": return
	elapsed+=d
	if g.land!=null:
		_island(g,d)
		return
	var raid:=not raid_orders.is_empty()
	var ship=raid_source if raid else g.flagship
	if not can_launch(ship) or ship.reserve<=0:
		if raid:raid_orders.clear()
		return
	if not raid and (g.ops.id=="defend" or g.ops.counter):return
	ship.launch_clock-=d
	if ship.launch_clock>0 or count(g)>=limit(g):return
	# The deck is still occupied if the previous pilot has not rotated.
	for a in g.planes:
		if a.roll_ship==ship and not a.gone and not a.dead:return
	ship.reserve-=1
	if raid:
		var role:=raid_orders.pop_front() as String
		var a=_deck(g,ship,role)
		if a.bomber:
			g.ops.attackers.append(a)
			if not g.navigate and g.selected==g.home:g.selected=g.ops.recommended()
		if raid_orders.size()==1:ship.launch_clock=15
		return
	var role:="patrol" if _pair==0 else "cover"
	if g.ops.id in ["strike","fleet"]:
		if reinforcements==1:role="bomb"
		if reinforcements==3:role="torpedo" if g.ops.id=="fleet" else "bomb"
	_deck(g,ship,role)
	_pair=1-_pair
	if _pair==0:
		ship.launch_clock=17.0 if g.ops.id!="escort" else 50.0
		if g.ops.contact:g.ops.radio("瞭望哨  /  敌航母正在放飞战机。")
