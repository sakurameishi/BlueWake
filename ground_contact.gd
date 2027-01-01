extends RefCounted
# Local observations only. Never keep a reference to an enemy that may have
# moved behind cover, died or been recycled into a reinforcement wave.
const MEMORY:=7.0
var point:=Vector3.ZERO
var seen:=-INF
var vehicle:=false
var pressure:=0.0
var _last_hit:=-INF
const UP:=0
const KNEEL:=1
const DOWN:=2
const HEIGHT:=[1.88,1.39,.69]
const CENTER:=[1.034,.78,.32]
const EYE:=[1.49,1.06,.43]
var stance:=UP
var _pin_until:=-INF
var _spread:=Vector3.ZERO
var _next_cover:=-INF
# Spatial index of eligible structures. The masonry itself is never
# cached as opaque. Each prospective position must still pass the live
# movement and sight tests, including after a shell has opened a gap.
class Shelters:
	const CELL:=24.
	var _bins:={}
	var _count:=0
	var _claims:={}
	var _source:=[]
	func _index(sites:Array):
		if not is_same(sites,_source) or _count>sites.size():
			_bins.clear()
			_claims.clear()
			_count=0
			_source=sites
		while _count<sites.size():
			var s:Dictionary=sites[_count]
			_count+=1
			if s.get("kind","") not in ["sandbags","wall","trench","barricade","wreck","revetment","masonry"]:continue
			if s.has("shape") and s.shape.size.y<.5:continue
			var k:=Vector2i(floori(s.pos.x/CELL),floori(s.pos.z/CELL))
			if not _bins.has(k):_bins[k]=[]
			_bins[k].append(s)

	func find(now:float,id:int,at:Vector3,threat:Vector3,desired:Vector3,sites:Array,sample:Callable,escape:bool)->Vector3:
		_index(sites)
		var focus:=at.move_toward(desired,7.)
		var key:=Vector2i(floori(focus.x/CELL),floori(focus.z/CELL))
		var best:=INF
		var selected:=Vector3.INF
		var token:Vector2i
		var checks:=0
		for cell in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,Vector2i(1,1),Vector2i(1,-1),Vector2i(-1,1),Vector2i(-1,-1)]:
			if not _bins.has(key+cell):continue
			for s in _bins[key+cell]:
				if s.get("dead",false) or s.get("health",1.)<=0:continue
				var frame:Transform3D=s.frame
				if frame.origin.distance_squared_to(focus)>26*26:continue
				var trench:bool=s.kind=="trench" and not s.has("shape")
				var normal:=frame.basis.z
				if (threat-frame.origin).dot(normal)>0:normal=-normal
				var space:=1.58
				var width:=3.
				if s.kind=="wall":width=5.
				elif trench:width=11.
				elif s.has("shape"):
					width=minf(s.shape.size.x*.38,4.8)
					space=s.shape.size.z*.5+1.06
				elif s.kind in ["barricade","wreck","masonry","revetment"]:space=2.85
				var across:=frame.basis.x
				var shift:=float(id%5-2)*1.32
				var x:=clampf((focus-frame.origin).dot(across)+shift,-width,width)
				var p:Vector3=frame.origin+across*x
				if not trench:p+=normal*space
				p.y=at.y
				var d:=at.distance_squared_to(p)
				if d>15.*15. or d<1.8:continue
				if not escape and (p-at).dot(desired-at)<-6:continue
				var pin:=Vector2i(roundi(p.x/2.7),roundi(p.z/2.7))
				if _claims.get(pin,0.)>now:continue
				var cost:=d*.32+p.distance_squared_to(focus)
				if cost>=best:continue
				if checks>=5:break
				checks+=1
				var grade:int=sample.call(at,p,threat,false)
				if grade<=0:continue
				# A high screen is ideal during an incoming barrage. During
				# a bound prefer a low parapet that allows a return shot.
				if (grade==2)!=escape:cost+=22.
				if cost<best:
					best=cost
					selected=p
					token=pin
		if selected!=Vector3.INF:_claims[token]=now+4.1
		return selected

func use_cover(now:float,id:int,pos:Vector3,sites:Array,places:Shelters,sample:Callable):
	if now<_next_cover or not alert(now):return
	if phase not in ["evade","cover","hold","bound","flank","advance"]:return
	if phase=="evade" and refuge:return
	if phase in ["bound","flank"] and until-now<1.2:return
	if phase=="cover" and _paired and id%3!=0 and stress(now)<.45:return
	_next_cover=now+2.55+float(id%7)*.18
	var fleeing:=phase=="evade" or stress(now)>.75
	# Check whether the current position already offers protection.
	if phase in ["cover","hold"] and sample.call(pos,pos,point,false)>0:
		refuge=true
		return
	var p:=places.find(now,id,pos,point,goal,sites,sample,fleeing)
	if p==Vector3.INF:return
	goal=p
	refuge=true
	if phase not in ["bound","flank","evade"]:phase="shelter"
	until=now+clampf(pos.distance_to(p)/4.1+.55,1.1,3.9)
	_next_cover=until+1.0

func pinned(now:float)->bool:
	return now<_pin_until and (not alert(now) or phase!="evade" or not refuge)

func settle(now:float,moving:bool):
	# An incoming burst can force a drop even without a target report.
	# Once a dash has started the section reaches its cover before firing.
	if now<_pin_until and not moving:
		stance=DOWN
	elif not moving and alert(now):
		stance=KNEEL
	else:
		stance=UP

func volume()->AABB:
	var length:=1.95 if stance==DOWN else .82
	return AABB(Vector3(-.41,-.1,-length*.5),Vector3(.82,HEIGHT[stance],length))

func spread(pos:Vector3,goal_at:Vector3)->Vector3:
	if _spread==Vector3.ZERO:return goal_at
	var delta:=goal_at-pos
	var distance:=delta.length()
	if distance<.2:return goal_at
	var fwd:=delta/distance
	var lateral:=_spread-fwd*_spread.dot(fwd)
	return pos+(fwd+lateral*.43).normalized()*distance

# Sample a short fragment path from just above the impact, before any
# crater is excavated. The source must not self-occlude on the soil.
static func blast_scale(terrain,works,origin:Vector3,foot:Vector3,pose:int,server:bool)->float:
	var source:=origin+Vector3.UP*.12
	var delta:=foot-source
	var dist:=Vector2(delta.x,delta.z).length()
	var top:Vector3=foot+Vector3.UP*(HEIGHT[pose]-.18)
	var chest:Vector3=foot+Vector3.UP*CENTER[pose]
	var scale:=1.0
	if dist>1.0:
		var covered:bool=not works.first(source,top,.0,true).is_empty() if server else not works.trace(source,top).is_empty()
		var partial:bool=covered or (not works.first(source,chest,.0,true).is_empty() if server else not works.trace(source,chest).is_empty())
		# A narrow lip or a shell hole can hide the torso even when the
		# head is above the crest. Ignore the last few cm at the target.
		if not covered:
			var steps:=clampi(ceili(dist/1.3),3,17)
			for i in range(1,steps):
				var t:=float(i)/steps
				var p:=source.lerp(top,t)
				var y:float=terrain.height_at(p)
				if y>p.y+.035:
					covered=true
					break
				if y>lerpf(source.y,chest.y,t)+.035:partial=true
		if covered:scale=.022
		elif partial:scale=.10
	if pose!=UP:
		# Proximity still matters at the centre of an unscreened blast.
		scale*=lerpf(1.,.18 if pose==DOWN else .59,smoothstep(.9,4.5,dist))
	return scale

# Orders belong to the strategic layer. A fire team only exchanges the
# last observed point, never a target reference or permission to fire.
const BOUND:=4.0
var slot:=-1
var direct:=-INF
var _paired:=false
var _flanker:=false
var _partners:=0
var _front:=Vector3.ZERO
var _center:=Vector3.ZERO
var _contact_origin:=Vector3.ZERO
var _have_origin:=false
var _shift:=-1
var _cover_ready:=0
var _lane:=0.0
var _other_armor:=false

func urgent(now:float)->bool:
	return stress(now)>0.79 or phase=="evade"

# Assemble fresh local groups once per second. No peer references survive
# casualties or changes of ownership. Units that already have a role keep it
# unless casualties have left a wing entirely empty.
static func coordinate(now:float,roster:Array,sandbox:bool,driver=null):
	var sections:={}
	for u in roster:
		if sandbox:
			if u.aboard or u.hp<=0 or u.driver>0 or u.kind==2:continue
		elif u.dead or u==driver or u.kind not in ["rifle","tank"]:continue
		var c=u.encounter
		c._paired=false
		c._spread=Vector3.ZERO
		c._other_armor=false
		c._partners=0
		c._cover_ready=0
		var post:=int(u.post)*2+(int(u.team) if sandbox else int(u.us))
		if not sections.has(post):sections[post]=[]
		var groups:Array=sections[post]
		var pick:=-1
		var best:=68.0*68.0
		for i in groups.size():
			var squad:Array=groups[i]
			var dist:float=u.pos.distance_squared_to(squad[0].pos)
			if dist<best and squad.size()<14:
				best=dist
				pick=i
		if pick<0:groups.append([u])
		else:groups[pick].append(u)
	for groups in sections.values():
		for squad in groups:
			if squad.size()<2:continue
			_organize(now,squad,sandbox)

static func _organize(now:float,squad:Array,sandbox:bool):
	var freshest:=now-1.35
	var scout=null
	var feet:=[]
	var tanks:=[]
	var count:=[0,0]
	var center:=Vector3.ZERO
	for u in squad:
		var c=u.encounter
		if c.direct>freshest:
			freshest=c.direct
			scout=u
		if (u.kind==0 if sandbox else u.kind=="rifle"):
			feet.append(u)
			center+=u.pos
			if c.slot>=0:count[c.slot]+=1
		elif not u.spec.aa:tanks.append(u)
	# Only firsthand sightings can create a new report. A report can never
	# refresh itself when passed around a squad behind an intact wall.
	if scout!=null:
		for u in squad:
			var c=u.encounter
			if now-c.direct<1.25 or c.seen>=freshest or u.pos.distance_squared_to(scout.pos)>70*70:continue
			c.seen=freshest
			c.point=scout.encounter.point
			c.vehicle=scout.encounter.vehicle
	if feet.is_empty():return
	center/=float(feet.size())
	var front:=center
	var axis:=Vector3.ZERO
	if scout!=null:
		axis=scout.encounter.point-center
		axis.y=0
		axis=axis.normalized()
	var lane_axis:=Vector3(-axis.z,0,axis.x)
	var leading:=0.0
	for u in feet:
		var c=u.encounter
		if c.slot<0:
			c.slot=int(count[0]>count[1])
			count[c.slot]+=1
		var dist:float=(u.pos-center).dot(axis)
		if dist>leading:
			leading=dist
			front=u.pos
	if feet.size()>1 and mini(count[0],count[1])==0:
		var vacant:=int(count[1]==0)
		feet[-1].encounter.slot=vacant
		count[vacant]+=1
		count[1-vacant]-=1
	var ready:=0
	var support:=false
	var assigned:=[0,0]
	for u in feet:
		var c=u.encounter
		c._paired=feet.size()>1
		# Local separation is computed at the section cadence, never as
		# an all-army pairwise pass. Stagger the front as well as the files.
		for peer in feet:
			if peer==u:continue
			var gap:Vector3=u.pos-peer.pos
			gap.y=0
			var d2:=gap.length_squared()
			if d2>=24.0:continue
			if d2<.01:
				var number:int=u.index if sandbox else u.serial
				gap=Vector3(cos(number*2.4),0,sin(number*2.4))
			c._spread+=gap.normalized()*(1.0-minf(1.,sqrt(d2)*.2))
		c._spread=c._spread.limit_length(1.0)
		c._flanker=(assigned[c.slot]%2==0)
		assigned[c.slot]+=1
		if c._lane==0 and scout!=null:
			c._lane=-1.0 if (u.pos-center).dot(lane_axis)<0 else 1.0
		if now-c.direct<1.4 and not c.urgent(now):
			ready|=1<<c.slot
	for u in tanks:
		if now-u.encounter.direct<1.4 and not u.encounter.urgent(now):support=true
	for u in squad:
		var c=u.encounter
		c._center=center
		c._front=front
		c._partners=feet.size()
		c._cover_ready=ready
		c._other_armor=support

func observe(now:float,at:Vector3,armored:bool):
	point=at
	direct=now
	seen=now
	vehicle=armored

func alert(now:float)->bool:
	return now-seen<MEMORY

func incoming(now:float,amount:float):
	pressure=minf(2.0,stress(now)+amount)
	_last_hit=now
	if pressure>=.79:_pin_until=maxf(_pin_until,now+1.15+minf(1.0,pressure*.52))

func stress(now:float)->float:
	return maxf(0.0,pressure-0.32*(now-_last_hit))


# Short lived local destination. The front still owns the order and road leg.
var phase:="march"
var goal:=Vector3.ZERO
var until:=-INF
var refuge:=false
var _recover:=-INF
var _blocked_until:=-INF
var _last_shift:=-INF

func obstructed(now:float):
	if now-_last_shift<4.0:return
	_blocked_until=now+0.95

func holding(pos:Vector3)->bool:
	return phase in ["hold","support","cover"] or Vector2(pos.x-goal.x,pos.z-goal.z).length_squared()<1.6

func resume():
	_have_origin=false
	_lane=0
	phase="march"
	refuge=false
	until=-INF
	_blocked_until=-INF

func decide(now:float,id:int,pos:Vector3,order:Vector3,armor:bool,ready:float,can_fire:bool,sample:Callable,guard:=false,aa:=false):
	if not alert(now):
		resume()
		return
	if not _have_origin:
		_contact_origin=pos
		_have_origin=true
	var shift:=floori(now/BOUND)
	if _shift!=shift and phase in ["cover","bound","flank","support","follow"]:
		until=-INF
	_shift=shift
	var delta:=point-pos
	delta.y=0
	var facing:=delta.normalized()
	var right:=Vector3(-facing.z,0,facing.x)
	var side:=1 if id%2==0 else -1
	var pressed:=stress(now)>0.79 or (not armor and vehicle and now-seen<1.6 and delta.length_squared()<125*125)
	if pressed and now>=_recover:
		phase="evade"
		until=now+3.2
		_recover=now+6.5
		# Favour a route to real protection. A negative score denotes
		# water, an obstacle along the route or an impassable slope.
		goal=pos
		refuge=false
		var best:=-1
		for offset:Vector2 in [Vector2(7,-5),Vector2(-7,-5),Vector2(10,0),Vector2(-10,0),Vector2(3,-9)]:
			var p:=pos+right*offset.x*side+facing*offset.y
			var score:int=sample.call(pos,p,point,armor)
			if score>best:
				best=score
				goal=p
			if best==2:
				refuge=true
				break
		return
	if phase=="evade" and now<until:return
	# If a friendly is in the lane, move to a new firing position instead
	# of staying in an endless sequence of aborted shots.
	if _blocked_until>now and can_fire:
		_last_shift=now
		_blocked_until=-INF
		for sign_x in [side,-side]:
			var p:Vector3=pos+right*sign_x*(9.0 if armor else 5.6)
			if sample.call(pos,p,point,armor)!=0:continue
			phase="clear"
			goal=p
			refuge=false
			until=now+(2.9 if armor else 1.9)
			return
	if now<until and not (phase in ["advance","follow","search"] and can_fire and ready<=0.0):return
	refuge=false
	if not armor and vehicle and not can_fire and delta.length_squared()<125*125 and now-seen<1.2:
		# Do not immediately run back towards a tank after breaking away.
		phase="hold"
		goal=pos
		until=now+0.9
		return
	_maneuver(now,id,pos,order,armor,ready,can_fire,sample,guard,aa)

func _move_to(now:float,mode:String,at:Vector3,seconds:float):
	phase=mode
	goal=at
	until=now+seconds

func _maneuver(now:float,id:int,pos:Vector3,order:Vector3,armor:bool,ready:float,can_fire:bool,sample:Callable,guard:bool,aa:bool):
	var to_enemy:=point-pos
	to_enemy.y=0
	var heading:=to_enemy.normalized()
	var side:=Vector3(-heading.z,0,heading.x)
	var range_m:=to_enemy.length()
	var advancing:=order-pos
	advancing.y=0
	var forward:=advancing.normalized()
	var moving_group:=floori(now/BOUND)%2
	var backing:bool=_other_armor or (slot>=0 and (_cover_ready & (1<<(1-slot)))!=0)
	# A lapsed contact means short, bounded movement along the original
	# objective. Never chase a moving entity behind the ridge.
	if now-seen>1.6:
		_move_to(now,"search",pos.move_toward(order,5.0),0.9)
		return
	if armor and (_partners>0 or aa):
		var lead:=(_front-pos).dot(heading) if _partners>0 else 28.0
		var spacing:=30.0 if aa else 14.0
		var staged:=lead<spacing and range_m<(410.0 if aa else 305.0)
		if (can_fire and ready<0.7) or (staged and (guard or range_m<130 or aa or moving_group==0)):
			_move_to(now,"support",pos,1.0)
		else:
			var next:=pos.move_toward(order,10.0)
			if lead>spacing+6 and not guard and _partners>0:
				var lane:=7.0 if id%2 else -7.0
				next=pos.move_toward(_front-heading*spacing+side*lane,11.0)
			_move_to(now,"follow",next,1.4)
		return
	if not armor and _paired:
		# The covering half must be able to see the contact. When that
		# half is pinned or screened, the first free rifleman covers it.
		if can_fire and (slot!=moving_group or not backing):
			_move_to(now,"cover",pos,0.8)
			return
		if range_m<25 and can_fire:
			_move_to(now,"cover",pos,0.85)
			return
		if not backing and not can_fire and now-direct>1.5:
			_move_to(now,"search",pos.move_toward(order,6.0),1.1)
			return
		# Short hooks out of the column, then close from the new angle.
		# Never draw a garrison away from its own defensive perimeter.
		var wide:=(_flanker or not can_fire) and range_m>33.0
		var lane:=_lane if _lane!=0.0 else (1.0 if id%2 else -1.0)
		var along:float=(pos-_contact_origin).dot(side)*lane
		var radius:=13.0 if guard else 31.0
		var step:=clampf(radius-along,0.0,10.5)
		var push:=forward
		if not guard and range_m>42 and forward.dot(heading)>-0.28:
			push=(forward*0.5+heading).normalized()
		if guard:push=Vector3.ZERO if advancing.length()<10 else forward
		var best:=pos
		var score:=-1
		var mode:="bound"
		for choice in 3:
			var dx:float=(step if wide else 3.2)*lane
			if choice==1:dx=-dx*0.67
			if choice==2:dx=0.0
			var step_pos:=pos+side*dx+push*((6.6 if absf(dx)>5 else 11.5)+float(id%5-2)*.87)+_spread*2.3
			if guard and step_pos.distance_squared_to(_contact_origin)>22*22:step_pos=pos.move_toward(order,6.0)
			if step_pos.distance_squared_to(order)>pos.distance_squared_to(order)+480.0 and not guard:continue
			var grade:int=sample.call(pos,step_pos,point,false)
			if grade>score:
				best=step_pos
				score=grade
				mode="flank" if absf((best-pos).dot(side))>5 else "bound"
			if grade>0:break
		if score<0:best=pos.move_toward(order,6.0)
		_move_to(now,mode,best,clampf(BOUND-fmod(now,BOUND),0.25,3.65))
		return
	if can_fire and ready<0.55:
		_move_to(now,"hold",pos,1.5 if armor else 1.0)
	else:
		_move_to(now,"advance",pos.move_toward(order,9.0),0.6)
