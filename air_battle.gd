extends RefCounted
# Initial enemy patrols are already on station. Once battle is joined,
# replacements must come from a working carrier or the inland airfields.
var active:=false
var elapsed:=0.0
var next_check:=0.0
var land_reserve:=14
var land_restock:=0.0
var reinforcements:=0
var patrols:=0

func limit(g)->int:
	return 5 if g.low_spec else 8

func count(g,ground_only:=false)->int:
	var n:=0
	for a in g.planes:
		if a.dead or a.gone or (ground_only and (not a.ground_attack or a.returning)): continue
		n+=1
	return n

func _patrol(g,center:Vector3,index:int):
	var angle:=0.93+2.42*index
	var offset:=Vector3(sin(angle)*1230,380+index%4*116,cos(angle)*970)
	var p:=center+offset
	var direction:Vector3=g.home.pos-p
	var a=g.new_enemy("fighter",p,atan2(direction.x,-direction.z),1 if index%2==0 else -1)
	a.guard=true
	a.patrol_offset=offset
	patrols+=1

func _land_flight(g,index:int,ground:bool):
	var center:Vector3=g.land.zones[g.land.phase]
	var side:=1.0 if index%2==0 else -1.0
	var base=g.airbase_for(false) if index>=6 else null
	if base!=null:
		var launch=g.new_enemy("bomber" if ground else "fighter",base.pos,base.heading,side,true)
		launch.ground_attack=ground
		if ground:launch.label="对地攻击机"
		base.depart(launch,false)
		return
	var from_sea:bool=g.japanese
	var depth:=1.0 if from_sea else -1.0
	var p:=center+Vector3(side*(770+index%3*380),355+index%4*79,depth*(2110+index%3*630))
	# Keep reinforcements beyond the close fight, including on an overflight.
	if p.distance_to(g.f.p)<1600: p.x+=side*1930
	var to_target:Vector3=center-p
	var a=g.new_enemy("bomber" if ground else "fighter",p,atan2(to_target.x,-to_target.z),side)
	a.ground_attack=ground
	if ground: a.label="对地攻击机"

func start(g):
	if active or g.practice or g.ops.done: return
	active=true
	if g.ops.id=="defend": return
	if g.land!=null:
		for i in (3 if g.low_spec else 6):
			_land_flight(g,i,i in [0,2] and (i==0 or not g.low_spec))
		next_check=28
		return
	var initial:=4 if g.low_spec else (8 if g.ops.id=="strike" else 6)
	# A patrol over the search area does not disclose the carrier position.
	var center:Vector3=g.ops.search_point if not g.ops.contact else g.flagship.pos
	for i in maxi(0,initial-count(g)):
		_patrol(g,center,i)
	# Preserve the escort mission's one replacement and delayed scramble.
	# Its later groups each carry a fresh patrol of their own.
	if g.ops.id=="escort": return
	g.flagship.reserve=4 if g.low_spec else 8
	g.flagship.launch_clock=8.5

func step(g,d:float):
	if not active: return
	elapsed+=d
	if g.ops.done or g.mode=="crash" or g.ops.id=="defend": return
	if g.land==null or g.land.phase>=g.land.zones.size(): return
	land_restock+=d
	if land_restock>=29.0:
		land_restock-=29.0
		land_reserve=mini(14,land_reserve+2)
	if land_reserve<=0 or elapsed<next_check:return
	# Losing the airfield leaves a slower off-island reserve; a closed
	# runway still held by the enemy stops their launches until repaired.
	var distant:=true
	for base in g.fields:
		if base.us==g.japanese:distant=false
	if not distant and g.airbase_for(false)==null:
		next_check=elapsed+4.0
		return
	var n:=mini(1 if distant else 2,mini(land_reserve,limit(g)-count(g)))
	if n<=0:
		next_check=elapsed+5.0
		return
	for i in n:
		if not distant and g.airbase_for(false)==null:break
		_land_flight(g,reinforcements+6,count(g,true)<(1 if g.low_spec else 2))
		land_reserve-=1
		reinforcements+=1
	next_check=elapsed+(36.0 if distant else 24.0)
	g.ops.radio("前线观察哨  /  敌机正飞向"+g.land.sector()+"。")

func carrier_launch(g,ship):
	if active and (g.ops.done or count(g)>=limit(g)):
		ship.launch_clock=4.0
		return
	ship.reserve-=1
	ship.launch_clock=(9.0 if g.ops.id=="strike" and not g.low_spec else 17.0) if active else 76.0
	var side:=1.0 if ship.reserve%2==0 else -1.0
	var a=g.new_enemy("fighter",ship.model.transform*Vector3(0,17.55,83),atan2(-ship.course.z.x,ship.course.z.z),side,true)
	a.launched=true
	a.roll_ship=ship
	a.guard=ship.reserve%2==0
	a.patrol_offset=Vector3(side*930,380+55*(ship.reserve%3),720)
	reinforcements+=1
	if g.ops.contact and ship.reserve%2==1: g.ops.radio("瞭望哨  /  敌航母正在放飞战斗机。")
