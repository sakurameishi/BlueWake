extends RefCounted
## Authoritative, camera-independent island game. All positions are metres,
## centered on the surveyed island origin. Team 0 assaults, team 1 defends.
const Terrain=preload("res://sandbox_terrain.gd")
const Plan=preload("res://sandbox_plan.gd")
const Motor=preload("res://sandbox_motor.gd")
const Contact=preload("res://ground_contact.gd")
const Armor=preload("res://armor.gd")
const Theatre=preload("res://theatre.gd")
const Layout=preload("res://island_layout.gd")
const KINDS:=["rifle","tank","aa"]
const WEAPONS:=["gun","rocket","bomb","shell","impact","torpedo"]
const BLAST:=[1.4,10.0,24.0,18.0,19.0,0.0]
const FORCE:=[0.17,1.0,2.8,1.8,2.35,0.0]
const PIT:=[Vector2.ZERO,Vector2(5,1.5),Vector2(15,4),Vector2(11,3.2),Vector2(15,4),Vector2.ZERO]
const RADIUS:=118.0
const STEP:=0.20
const MAX_EVENTS:=112
const SLOT_BITS:=10
const SLOT_MASK:=(1<<SLOT_BITS)-1
const MAX_TRACERS:=48
const SIZE:=[Vector3(0.86,1.88,0.86),Vector3(3.05,2.77,6.12),Vector3(3.88,2.63,3.8)]

# The layout generator also runs on the dedicated server. It places collision
# proxies exactly at the historical emplacements, without constructing meshes.
class Works:
	var sites:=[]
	var cells:={}
	# A 48 m tile bounds the cost of short infantry sight lines while
	# keeping the full footprint of long-range obstacles in the index.
	const SPACE:=48.0
	const EMPTY:=[]
	const DIMENSIONS:={"house":Vector3(10,5,9),"bunker":Vector3(12,3,8),"tower":Vector3(5,10,5),
		"wall":Vector3(12,1.77,1),"hangar":Vector3(30,11,28),
		"revetment":Vector3(12,1.3,4),"stores":Vector3(4,2,4),"fuel":Vector3(12,6,10),
		"post":Vector3(6,4,6),"cave":Vector3(12,3,6),"obstacle":Vector3(2,1.4,2),
		"airframe":Vector3(10,3.5,9),"shed":Vector3(9,4,8),"tree":Vector3(1,6,1)}
	# Match the five individual sack arcs and the earthwork cross-section
	# used by fortifications.gd. The trench centre stays open, including
	# below its small splinter roof. Losing a section leaves its neighbours.
	func place(k:String,p:Vector3,yaw:float)->Dictionary:
		var frame:=Transform3D(Basis(Vector3.UP,yaw),p)
		if k=="wall":
			var centre:Dictionary
			for i in 6:
				var panel:=_register(k,frame.translated_local(Vector3(i*2-5,0,0)),Vector3(2.01,1.77,1.),.58)
				if i==3:centre=panel
			return centre
		if k=="trench":
			for j in range(-2,3):
				var facing:=Basis(Vector3.UP,float(j%2)*.39)
				var offset:=Vector3(5.78*j,0,0 if j%2==0 else 1.05*signi(j))
				for side in [-1.,1.]:
					var at:Vector3=offset+facing.z*side*1.91
					var bank:=Transform3D(facing,at-Vector3.UP*.42)
					_register(k,frame*bank,Vector3(6.16,1.70 if side<0 else 1.27,1.82),.79)
			return _register(k,frame.translated_local(Vector3.UP*1.05),Vector3(4.51,.34,3.18),.41)
		if k=="sandbags":
			var middle:Dictionary
			for bay in range(-2,3):
				var x:=bay*1.57
				var rotation:=-atan(.168*x)
				var arc:=Transform3D(Basis(Vector3.UP,rotation),Vector3(x,-.07,x*x*.084))
				var item:=_register(k,frame*arc,Vector3(1.62/cos(rotation),1.08,.69),.57)
				if bay==0:middle=item
			return middle
		if not DIMENSIONS.has(k):return {"pos":p}
		return _register(k,frame,DIMENSIONS[k],1.7 if k in ["bunker","cave"] else 0.7)

	func _register(k:String,frame:Transform3D,size:Vector3,hp:float)->Dictionary:
		var shape:=AABB(Vector3(-size.x/2,0,-size.z/2),size)
		var site:={"kind":k,"id":sites.size(),"pos":frame.origin,"frame":frame,"inv":frame.inverse(),
			"shape":shape,"bounds":frame*shape,"health":hp}
		sites.append(site)
		var rect:AABB=site.bounds.grow(4.0)
		for x in range(floori(rect.position.x/SPACE),floori(rect.end.x/SPACE)+1):
			for z in range(floori(rect.position.z/SPACE),floori(rect.end.z/SPACE)+1):
				var key:=Vector2i(x,z)
				if not cells.has(key):cells[key]=[]
				cells[key].append(site)
		return site

	# Overlapping cell margins must not multiply explosion damage.
	func blast_sites(p:Vector3,radius:float)->Array:
		var found:={}
		for x in range(floori((p.x-radius)/SPACE),floori((p.x+radius)/SPACE)+1):
			for z in range(floori((p.z-radius)/SPACE),floori((p.z+radius)/SPACE)+1):
				for site in cells.get(Vector2i(x,z),EMPTY):
					if site.health>0:found[site.id]=site
		return found.values()

	func at(p:Vector3)->Array:
		return cells.get(Vector2i(floori(p.x/SPACE),floori(p.z/SPACE)),EMPTY)

	func blocked(p:Vector3,r:float)->bool:
		for site in at(p):
			if site.health>0 and site.shape.grow(r).has_point(site.inv*p):return true
		return false

	func first(a:Vector3,b:Vector3,pad:=0.0,any_hit:=false)->Array:
		var nearest:=[]
		var dist:=INF
		# Broad phase only. A rotated local padding projects up to sqrt(2)
		# on a world axis, with a little slack for grazing contacts.
		var span:=AABB(a,Vector3.ZERO).expand(b).grow(1.5*pad+0.02)
		for x in range(floori(minf(a.x,b.x)/SPACE),floori(maxf(a.x,b.x)/SPACE)+1):
			for z in range(floori(minf(a.z,b.z)/SPACE),floori(maxf(a.z,b.z)/SPACE)+1):
				for site in cells.get(Vector2i(x,z),EMPTY):
					if site.health<=0 or not span.intersects(site.bounds):continue
					var shape:AABB=site.shape
					if pad>0.0:shape=shape.grow(pad)
					var hit=shape.intersects_segment(site.inv*a,site.inv*b)
					if hit==null:continue
					var p:Vector3=site.frame*hit
					if any_hit:return [p,site]
					var d:=a.distance_squared_to(p)
					if d<dist:
						nearest=[p,site]
						dist=d
		return nearest

class Unit:
	var index:int
	var kind:int
	var team:int
	var post:int
	var pos:Vector3
	var heading:=0.0
	var aim:=0.0
	var raised:=0.0
	var hp:=1.0
	var cooldown:=0.0
	var ready:=0.0
	var road:=PackedVector3Array()
	var leg:=0
	var aboard:=false
	var pier:=Vector3.ZERO
	var boat:=-1
	var flash:=false
	var mg:=false
	var anchor:=Vector3.ZERO
	var stalled:=0.0

	var armor
	var motor
	var spec:Dictionary={}
	var vehicle:=""
	var driver:=0
	var pilot:Dictionary={}
	var vel:=Vector3.ZERO
	var escort:=-1
	var encounter:=Contact.new()
	var next_scan:=0.0
	var sweep:=0
	var locked:=-1

var drivers:={}
var _claims:=[{},{}]
var _front:=[[],[]]
var plan:Dictionary
var code:String
var terrain
var center:=Vector3.ZERO
var forts:=Works.new()
var objectives:=[]
var zones:=[]
var owners:=[1,1,1,1,1,1,1,1,1]
var control:=[0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0]
var strength:=[[0,0,0],[0,0,0]]
var fields:=[]
var repairs:=[0.0,0.0]
var units:Array[Unit]=[]
var elapsed:=0.0
var _routes:=[]
var _distance:=[]
var _boats:=[]
var _beach:Dictionary
var _batteries:=[]
var _rng:=RandomNumberGenerator.new()
var _waves:=[0.0,0.0]
var _accum:=0.0
var _replan:=0.0
var _regroup:=0.0
var _cells:={}
var _sweep_cells:=[{},{}]
const CLOSE_CELL:=28.0
var _events:=[]
var dust:Array[Vector3]=[]
var _event_id:=0
var _shots:=[]
var _shot_id:=0
var _supply:=[[],[]]
var _depots:=[Vector3.INF,Vector3.INF]
var _changed:=true
var _snapshot:=[]
var _packed_units:=PackedByteArray()
var stances:=""

func _init(settings:Dictionary):
	plan=settings
	code=plan.map
	if code=="sea":return
	_rng.seed=19450219 if code=="iwo" else 19450401
	Terrain.survey(code)
	terrain=Terrain.new(code)
	fields=Theatre.fields(code)
	for f in fields:f.inv=Basis(Vector3.UP,f.heading)
	for pos:Vector2 in Theatre.posts(code):zones.append(point(pos.x,pos.y))
	Layout.new().build(self)
	_build_roads()
	var beach:Array=Theatre.beaches(code)[plan.teams[0].beach]
	var dir:=Vector3(beach[1].x,0,beach[1].y).normalized()
	var edge:=Vector3(beach[0].x,0,beach[0].y)
	for j in range(-96,100,2):
		if height(edge+dir*j)>0.4:
			edge+=dir*j
			break
	_beach={"pos":edge,"dir":dir,"right":dir.cross(Vector3.UP),"post":beach[2]}
	_batteries=Theatre.batteries(code)
	for team in 2:
		var t=plan.teams[team]
		_waves[team]=float(t.wave)
		for k in 3:
			var allocation:=[0,0,0,0,0,0,0,0,0]
			for j in int(t[KINDS[k]]):
				var u:=Unit.new()
				u.kind=k
				u.index=units.size()
				u.team=team
				u.mg=k<2 and j%6==2
				if k==1:
					u.motor=Motor.new(u,Plan.vehicle(plan,team,j))
					u.mg=false
				units.append(u)
				if team==0:_embark(u,j)
				else:
					var post:=_station(team,allocation)
					_deploy(u,post,allocation[post])
					allocation[post]+=1
				if k==1:u.motor.pose(self,u)
				u.cooldown=_rng.randf_range(0.6,3.0)
				strength[team][k]+=1
	_index()

func _supplied(team:int)->Array:
	var source:int=_beach.post if team==0 else owners.rfind(1)
	var connected:=[]
	if source>=0 and owners[source]==team:connected.append(source)
	for i in connected:
		for j in _routes[i]:
			if owners[j]==team and j not in connected:connected.append(j)
	return connected

func _nearest_post(p:Vector3)->int:
	var best:=INF
	var result:=0
	for i in zones.size():
		var distance:float=p.distance_squared_to(zones[i])
		if distance<best:
			best=distance
			result=i
	return result

# Use the beachhead and the far defensive sector for the duration of a
# match. A later spawn near a contested post must not move the rear base.
func _rear_site(side:int,spawn:Vector3)->Vector3:
	var center:Vector3=_beach.pos+_beach.dir*65
	if side==1:
		center=zones.back()
		var dir:Vector3=center-_beach.pos
		dir.y=0
		center+=dir.normalized()*108
	elif Armor.near_depot(spawn,center,25):return spawn
	for j in 160:
		var p:=center+Vector3(cos(j*2.4),0,sin(j*2.4))*sqrt(j)*8
		p.y=height(p)
		if p.y<.45 or _strip(p,9)>=0 or forts.blocked(p,4):continue
		if absf(height(p+Vector3.RIGHT*4)-p.y)>1.8 or absf(height(p+Vector3.BACK*4)-p.y)>1.8:continue
		return p
	return spawn

func deploy_driver(a:Dictionary,vehicle:String)->bool:
	if terrain==null or a.id<1 or a.id>8 or a.team not in [0,1] or vehicle not in Armor.ROSTERS[a.team]:return false
	var side:int=a.team
	var friendly:=_supplied(side)
	var post:int=_beach.post
	var forward:Vector3=_beach.dir*(1 if side==0 else -1)
	var center_at:Vector3=_beach.pos+_beach.dir*65
	if not friendly.is_empty():
		var best:=INF
		for i in friendly:
			var dist:float=zones[i].distance_to(_beach.pos)
			for j in _routes[i]:
				if owners[j]!=side:dist=minf(dist,zones[j].distance_to(zones[i])*0.48)
			if dist<best:
				best=dist
				post=i
		var goal:Vector3=zones[plan.teams[side].route]
		var gap:=INF
		for i in 9:
			if owners[i]==side:continue
			var dist:float=zones[post].distance_to(zones[i])
			if dist<gap:
				gap=dist
				goal=zones[i]
		if side==1 and owners[_beach.post]==1:goal=_beach.pos
		goal.y=zones[post].y
		if goal.distance_squared_to(zones[post])>1:forward=zones[post].direction_to(goal)
		center_at=zones[post]-forward*47
	elif side==1:return false
	var spawn:Vector3
	var best_gap:=-1.0
	for j in 120:
		var angle:float=j*2.4+a.id
		var p:=center_at+Vector3(cos(angle),0,sin(angle))*sqrt(j+1)*5.6
		p.y=height(p)
		if p.y<0.45 or _strip(p,9)>=0 or forts.blocked(p,3.5):continue
		if absf(height(p+forward*4)-p.y)>1.8 or absf(height(p-forward*4)-p.y)>1.8:continue
		var distance:=1000.0
		for v in _near(p,115):
			if v.hp<=0 or v.driver==a.id:continue
			var sep:float=p.distance_to(v.pos)
			if sep<(3.0 if v.kind==0 else 8.0):
				distance=-1
				break
			if side!=v.team:distance=minf(distance,sep)
		if distance>best_gap:
			spawn=p
			best_gap=distance
		if distance>115:break
	if best_gap<0:return false
	var u:=Unit.new()
	u.team=side
	u.kind=1
	u.driver=a.id
	u.pilot=a
	u.index=units.size()+a.id-1
	u.pos=spawn
	u.post=post
	u.heading=atan2(forward.x,-forward.z)
	u.aim=u.heading
	u.motor=Motor.new(u,vehicle)
	if _depots[side]==Vector3.INF:_depots[side]=_rear_site(side,spawn)
	u.motor.base=_depots[side]
	u.motor.pose(self,u)
	drivers[a.id]=u
	u.motor.locate(self,u)
	a.attacker=0
	return true

func remove_driver(id:int):
	drivers.erase(id)

func driver_state(id:int)->Dictionary:
	if not drivers.has(id):return {}
	var u:Unit=drivers[id]
	return u.motor.state(u)

func threatened(at:Vector3,team:int)->bool:
	for enemy in _near(at,Armor.DANGER_RADIUS,1-team):
		if enemy.hp>0 and not enemy.aboard and Armor.near_depot(at,enemy.pos,Armor.DANGER_RADIUS):return true
	return false

func can_supply(u:Unit,base:Vector3)->bool:
	var mask:=0
	for i in _supplied(u.team):mask|=1<<i
	if Armor.depot_status(u.pos,base,zones,mask,0)!=1:return false
	return not threatened(u.pos,u.team)

func height(p:Vector3)->float:
	return 0.0 if terrain==null else maxf(0.0,terrain.height_at(p))

func point(x:float,z:float)->Vector3:
	var p:=Vector3(x,0,z)
	p.y=height(p)
	return p

func clear_strip(i:int,team:int)->bool:
	return i>=0 and i<fields.size() and owners[fields[i].index]==team and repairs[i]<=0.0

func _strip(p:Vector3,pad:float)->int:
	for i in fields.size():
		var f:Dictionary=fields[i]
		var v:Vector3=f.inv*(p-f.center)
		if absf(v.x)<f.half_width+pad and absf(v.z)<f.half_length+pad:return i
	return -1

func _build_roads():
	for i in 9:
		_routes.append({})
		_distance.append([])
		for j in 9:_distance[i].append(0 if i==j else 100)
	var pairs:=Theatre.routes(code)
	var lines:=Theatre.lines(code)
	for i in pairs.size():
		var a:int=pairs[i][0]
		var b:int=pairs[i][1]
		var line:=PackedVector3Array()
		for v:Vector2 in lines[i]:line.append(point(v.x,v.y))
		_routes[a][b]=line
		var back:=line.duplicate()
		back.reverse()
		_routes[b][a]=back
		_distance[a][b]=1
		_distance[b][a]=1
	for k in 9:
		for a in 9:
			for b in 9:_distance[a][b]=mini(_distance[a][b],_distance[a][k]+_distance[k][b])

func _station(team:int,allocation:Array,reinforcement:=false)->int:
	var t:Dictionary=plan.teams[team]
	var choice:=-1
	var score:=-1.0
	for i in 9:
		if owners[i]!=team:continue
		if reinforcement and i not in _supply[team]:continue
		var priority:float=t.garrison[i]
		if i==t.route:priority*=1.75
		var weight:float=priority/(allocation[i]+1)
		if weight>score:
			score=weight
			choice=i
	if score<=0 and owners[t.route]==team and (not reinforcement or t.route in _supply[team]):return t.route
	return choice

func _clear(at:Vector3,k:int)->Vector3:
	for n in 72:
		var p:=at+Vector3(cos(2.4*n),0,sin(2.4*n))*n*2.3
		p.y=height(p)
		if p.y<0.32 or _strip(p,13)>=0 or forts.blocked(p,0.5 if k==0 else 1.9):continue
		return p
	return point(at.x,at.z)

func _deploy(u:Unit,i:int,n:int):
	u.post=i
	u.leg=0
	u.road=PackedVector3Array()
	u.aboard=false
	var phi:=i+n*2.4+u.kind
	var p:Vector3=zones[i]+Vector3(cos(phi),0,sin(phi))*(38+n%7*9+u.kind*4)
	# A reinforced garrison fields an inner squad plus a support line.
	# Spread the latter behind and to the sides of the post, not in the
	# same capture circle. They are available to counterattack a breach.
	if u.kind==0 and n>=12:
		var rear:Vector3=zones[i]-_beach.pos
		rear.y=0
		rear=rear.normalized()*(1 if u.team==1 else -1)
		p=zones[i]+rear*(132+9*(n%6))+rear.cross(Vector3.UP)*(sin(phi)*132)
	if u.kind==2:
		var places:=[]
		for v in _batteries:
			if v[1]==i:places.append(v[0])
		if n<places.size():p=Vector3(places[n].x,0,places[n].y)
	u.pos=_clear(p,u.kind)
	u.anchor=u.pos
	var dir:Vector3=_beach.pos-u.pos if u.team==1 else zones[plan.teams[0].route]-u.pos
	u.heading=atan2(dir.x,-dir.z)
	u.aim=u.heading

func _embark(u:Unit,j:int):
	var count:int=[8,1,1][u.kind]
	if j%count==0:
		var n:=_boats.size()
		# Preserve the original lanes for small rosters. Further waves
		# extend to both flanks rather than reusing occupied landing sites.
		var lane:=(17*n+20)%41-20
		if n>=41:lane=(21+(n-41)/2)*(1 if n%2 else -1)
		var dock:Vector3=_beach.pos+_beach.right*(6*lane)
		var dir:Vector3=_beach.dir
		for i in range(-90,110,2):
			if height(dock+dir*i)>0.22:
				dock+=dir*i
				break
		# A larger infantry complement must not queue every tank behind
		# thirty-two transports. Bring armored pairs in with the first waves.
		var wave:=j/3 if u.kind==1 else n/7
		var pos:=dock-dir*(132+23*wave)
		_boats.append({"pos":pos,"dock":dock,"drop":-1.0})
	u.boat=_boats.size()-1
	u.aboard=true
	u.post=_beach.post
	u.heading=atan2(_beach.dir.x,-_beach.dir.z)
	u.aim=u.heading
	u.pier=_beach.right*(0.57 if j%2 else -0.57)+_beach.dir*(3.6-1.78*(j%count/2)) if u.kind==0 else Vector3.ZERO
	u.pos=_boats[u.boat].pos+u.pier+Vector3.UP*0.31
	u.anchor=_clear(_boats[u.boat].dock+_beach.dir*(15.0+float(u.index%7)*4),u.kind)

func _land(dt:float):
	for b in _boats:
		if b.drop<0:
			b.pos=b.pos.move_toward(b.dock-_beach.dir*5.0,dt*7.1)
			if b.pos.distance_to(b.dock)<5.1:b.drop=0.0
		else:b.drop+=dt
	for u in units:
		if not u.aboard or u.hp<=0:continue
		var b:Dictionary=_boats[u.boat]
		u.pos=b.pos+u.pier+Vector3.UP*0.31
		if b.drop<1.5+0.25*(u.index%8):continue
		u.aboard=false
		u.pos=u.anchor
		if u.kind!=2:
			# Sections fan out from their own landing lane instead of
			# converging on the same narrow waypoint just past the surf.
			var p:Vector3=b.dock+_beach.dir*93+_beach.right*(int(u.index*17%19)-9)
			p.y=height(p)
			u.road=PackedVector3Array([u.pos,p,zones[u.post]])
			u.leg=1
			u.anchor=_station_point(u)

func _station_point(u:Unit)->Vector3:
	var phi:=u.index*2.4
	return _clear(zones[u.post]+Vector3(cos(phi),0,sin(phi))*(28+u.index%8*8),u.kind)

func _plan_orders():
	for team in 2:
		var t:Dictionary=plan.teams[team]
		var goal:int=t.route
		if plan.mode=="fields" and team==0 and (goal not in [2,4] or owners[goal]==team):goal=2 if owners[2]!=team else 4
		var cost:=[1000,1000,1000,1000,1000,1000,1000,1000,1000]
		for i in 9:
			for j in _routes[i]:
				if owners[i]!=team or owners[j]==team:continue
				cost[i]=mini(cost[i],_distance[j][goal]*2)
		for k in 9:
			for i in 9:
				if owners[i]!=team:continue
				for j in _routes[i]:
					if owners[j]==team:cost[i]=mini(cost[i],cost[j]+3)
		var assigned:=[0,0,0,0,0,0,0,0,0]
		_front[team].clear()
		for i in 9:
			if cost[i]>=1000:continue
			for j in _routes[i]:
				if owners[j]!=team:
					if i not in _front[team]:_front[team].append(i)
					if j not in _front[team]:_front[team].append(j)
		if _beach.post not in _front[team]:_front[team].append(_beach.post)
		var wave_size:int=strength[team][0]+strength[team][1]
		var total:=0
		for i in 9:
			if owners[i]==team:total+=t.garrison[i]
		for u in units:
			if u.team!=team or u.kind==2 or u.hp<=0 or u.aboard or u.leg>0:continue
			var i:=u.post
			var contested:bool=control[i]>20 if team==1 else control[i]<80
			if contested and u.kind==0 and u.anchor.distance_squared_to(zones[i])>RADIUS*RADIUS:
				u.anchor=_station_point(u)
				continue
			if owners[i]!=team or cost[i]>=1000:continue
			var hold:=mini(8,roundi(wave_size*0.27*t.garrison[i]/maxi(1,total)))
			if assigned[i]<hold:
				assigned[i]+=1
				continue
			var choices:=[]
			var best:=1000
			var direct:=[]
			for j in _routes[i]:
				var next:int=cost[j]+3 if owners[j]==team else _distance[j][goal]*2
				if owners[j]!=team:direct.append(j)
				if next<best:
					best=next
					choices.clear()
				if next==best:choices.append(j)
			# Some groups secure flanking roads while the main column follows
			# the editor's chosen objective. Never use an unoccupied shortcut.
			if not direct.is_empty() and u.index%4==0:choices=direct
			if choices.is_empty():continue
			var j:int=choices[u.index%choices.size()]
			u.post=j
			u.road=_routes[i][j]
			u.leg=1
			u.anchor=_station_point(u)
	var attached:={}
	for u in units:
		if u.hp>0 and u.kind==1 and u.spec.aa and not u.aboard:_escort(u,attached)
	_replan=elapsed+5.0

func _reinforce(team:int):
	var t:Dictionary=plan.teams[team]
	if t.wave==0 or elapsed<_waves[team]:return
	_waves[team]=elapsed+t.wave
	# Severed beach roads force the next American wave to reopen the coast.
	# Defenders use the northern/southern rear HQ, falling back to the last
	# surviving inland position if that original command post has fallen.
	_supply[team]=_supplied(team)
	var allocation:=[0,0,0,0,0,0,0,0,0]
	for u in units:
		if u.team==team and u.hp>0:allocation[u.post]+=1
	for u in units:
		if u.team!=team or u.hp>0 or u.ready>elapsed:continue
		var i:=_station(team,allocation,true)
		if i<0 and team==1:return
		# Reserves enter via a friendly rear point, or a fresh beach wave
		# when cut off. Never create an extra slot beyond the configured cap.
		if team==0 and i<0:
			u.pos=_clear(_beach.pos+_beach.dir*(16+u.index%7*4)+_beach.right*(u.index*7%103-51),u.kind)
			u.aboard=false
			u.post=_beach.post
			u.anchor=u.pos if u.kind==2 else _station_point(u)
			u.road=PackedVector3Array([u.pos,_beach.pos+_beach.dir*100,zones[u.post]])
			u.leg=1
		else:
			_deploy(u,i,allocation[i])
			allocation[i]+=1
		u.hp=1.0
		u.encounter=Contact.new()
		u.next_scan=0.0
		u.sweep=0
		u.locked=-1
		u.flash=false
		u.raised=0.0
		u.vel=Vector3.ZERO
		if u.kind==1:
			u.escort=-1
			u.motor=Motor.new(u,u.vehicle)
			u.motor.pose(self,u)
		u.cooldown=1.4
		u.stalled=0
		strength[team][u.kind]+=1

# Score a short movement and the cover it provides using the live map.
# Masking the standing silhouette is preferable to just covering the legs.
func _shelter(a:Vector3,p:Vector3,enemy:Vector3,tank:bool)->int:
	var pad:=1.4 if tank else 0.4
	p.y=height(p)
	var mid:=height(a.lerp(p,0.5))
	if minf(mid,p.y)<0.26 or maxf(absf(a.y-mid),absf(mid-p.y))>2.6:return -1
	var rise:=Vector3.UP*(pad+0.33)
	if not forts.first(a+rise,p+rise,pad,true).is_empty():return -1
	if not _visible(p+Vector3.UP*(1.7 if tank else 1.1),enemy):return 2
	if not _visible(p+Vector3.UP*0.43,enemy):return 1
	return 0

var _protection:=Contact.Shelters.new()

func _move(u:Unit,dt:float):
	var dst:=u.anchor
	if u.leg>0:
		if u.leg<u.road.size()-1 and u.pos.distance_to(u.road[u.leg])<36:u.leg+=1
		if u.leg==u.road.size()-1:
			if u.pos.distance_to(zones[u.post])<RADIUS: u.leg=0
		else:
			var across:Vector3=(u.road[u.leg]-u.road[u.leg-1]).cross(Vector3.UP).normalized()
			dst=u.road[u.leg]+across*(int(u.index*13%33)-16)
	if u.escort>=0:
		var leader:Unit=units[u.escort] if u.escort<units.size() else drivers.get(u.escort-units.size()+1)
		if leader==null or leader.hp<=0 or u.pos.distance_squared_to(leader.pos)>400*400:
			u.escort=-1
		else:
			u.post=leader.post
			var forward:=Vector3(sin(leader.heading),0,-cos(leader.heading))
			dst=leader.pos-forward*22+forward.cross(Vector3.UP)*(12 if u.index%2 else -12)
	# A local manoeuvre never replaces the strategic road leg or its post.
	var tank:=u.kind==1
	var c:=u.encounter
	# Long-range tank sightings can be shared long before the rifle
	# section reaches effective range. Keep closing under covering fire.
	var distance_sq:=u.pos.distance_squared_to(c.point)
	var close:=distance_sq<=(225.0*225.0 if tank else 212.0*212.0)
	var active:=c.alert(elapsed) and (close or c.stress(elapsed)>0.79 or (c.phase=="evade" and c.until>elapsed))
	if not active and c.phase!="march":
		c.resume()
	if active:
		var ready:float=maxf(u.motor.reload,u.cooldown) if tank else u.cooldown
		var guard:bool=u.leg==0 and owners[u.post]==u.team and u.pos.distance_squared_to(zones[u.post])<=RADIUS*RADIUS
		dst.y=u.pos.y
		c.decide(elapsed,u.index,u.pos,dst,tank,ready,u.locked>=0,_shelter,guard,tank and u.spec.aa)
		# A section of tanks leapfrogs its support element into a hostile
		# objective. Otherwise simultaneous support orders can pin the
		# entire wave outside the perimeter with no one moving to capture.
		if tank and not u.spec.aa and u.leg>0 and owners[u.post]!=u.team and c.phase in ["support","hold","follow"]:
			if u.index%2==floori(elapsed/Contact.BOUND)%2 and distance_sq>38*38:
				c.phase="advance"
				c.goal=u.pos.move_toward(dst,9.0)
				c.until=elapsed+STEP
		if c.phase!="march":
			if not tank:
				c.use_cover(elapsed,u.index,u.pos,forts.sites,_protection,_shelter)
				var threat:=c.point-u.pos
				u.aim=atan2(threat.x,-threat.z)
				u.heading=rotate_toward(u.heading,u.aim,dt*4.7)
			if c.holding(u.pos):return
			dst=c.goal
	if not tank:
		if c.pinned(elapsed):return
		if not active and u.leg>0:dst=c.spread(u.pos,dst)
	var dir:=dst-u.pos
	dir.y=0
	if dir.length_squared()<(1.6 if active else 4.0):return
	var speed:float=u.spec.speed*u.armor.speed_factor() if tank else 5.2
	if active:speed=minf(speed,6.3 if tank else 4.1)
	elif u.leg==0:speed*=0.58
	var heading:=atan2(dir.x,-dir.z)
	var reverse:=tank and c.phase=="evade" and cos(heading-u.heading)<0.0
	if reverse:speed=minf(speed,u.spec.speed*0.42)
	var side:=-1.0 if u.index%2 else 1.0
	if u.stalled>3.0:
		heading+=side*1.42
		if u.stalled>=6.2:u.stalled=0
	for delta:float in [0.0,0.54,-0.54,1.32,-1.32,1.82]:
		var angle:=heading+side*delta
		var p:=u.pos+Vector3(sin(angle),0,-cos(angle))*dt*speed
		p.y=height(p)
		if p.y<0.10 or absf(p.y-u.pos.y)>speed*dt*0.75+0.28:continue
		if forts.blocked(p,1.4 if u.kind==1 else 0.4):continue
		if not drivers.is_empty():
			var blocked:=false
			for other:Unit in drivers.values():
				if other.hp<=0:continue
				var gap:=p.distance_squared_to(other.pos)
				if gap<(25 if u.kind==1 else 6) and gap<u.pos.distance_squared_to(other.pos):
					blocked=true
					break
			if blocked:continue
		if u.stalled>3.0 or p.distance_squared_to(dst)>=u.pos.distance_squared_to(dst)-0.4:
			u.stalled+=dt
		else:u.stalled=maxf(0,u.stalled-dt*0.45)
		if tank or not active:
			u.heading=rotate_toward(u.heading,angle+(PI if reverse else 0),dt*(2.5 if tank else 4.7))
		u.pos=p
		return
	u.stalled+=dt

func _capture(dt:float):
	var margin:=[0,0,0,0,0,0,0,0,0]
	for u:Unit in units+drivers.values():
		if u.driver>0:u.post=_nearest_post(u.pos)
		if u.aboard or u.hp<=0 or u.kind==2:continue
		if u.pos.distance_squared_to(zones[u.post])<=RADIUS*RADIUS:
			margin[u.post]+=(1 if u.team==0 else -1)*(3 if u.kind==1 else 1)
	for i in 9:
		if margin[i]==0:continue
		var side:=0 if margin[i]>0 else 1
		var progress:=clampf(absf(margin[i])*0.14+0.92,1.0,2.65)
		control[i]=clampf(control[i]+signi(margin[i])*progress*dt,0,100)
		if owners[i]!=side and (control[i]==100 or control[i]==0):
			owners[i]=side
			_replan=elapsed

func _index():
	_cells.clear()
	for grid in _sweep_cells:grid.clear()
	for u in units:
		if u.hp<=0:continue
		var key:=Vector2i(floori(u.pos.x/175),floori(u.pos.z/175))
		# Keep the original spatial and roster order for tied hits. Filter
		# whole friendly columns here instead of in each passing projectile.
		if not _cells.has(key):_cells[key]=[[],[],[]]
		var bucket:Array=_cells[key]
		bucket[0].append(u)
		bucket[1+u.team].append(u)
		var fine:Dictionary=_sweep_cells[u.team]
		var tile:=Vector2i(floori(u.pos.x/CLOSE_CELL),floori(u.pos.z/CLOSE_CELL))
		if not fine.has(tile):fine[tile]=[]
		fine[tile].append(u)

# Bullet paths need only a few metres around their sweep. Keep the large
# observation bins separate so a burst never walks a whole beach column.
func _along(a:Vector3,b:Vector3,team:int)->Array:
	if team<0:return _near((a+b)*0.5,8+0.5*a.distance_to(b))
	var span:=AABB(a,Vector3.ZERO).expand(b).grow(6.0)
	var found:=[]
	for id in drivers:
		var u:Unit=drivers[id]
		if u.team==team and u.hp>0 and span.has_point(u.pos):found.append(u)
	# A tracked unit can have moved up to 15.2 m/s * STEP since indexing.
	var grid:Dictionary=_sweep_cells[team]
	var margin:=4.0
	for x in range(floori((span.position.x-margin)/CLOSE_CELL),floori((span.end.x+margin)/CLOSE_CELL)+1):
		for z in range(floori((span.position.z-margin)/CLOSE_CELL),floori((span.end.z+margin)/CLOSE_CELL)+1):
			var key:=Vector2i(x,z)
			if grid.has(key):found.append_array(grid[key])
	return found

func _near(p:Vector3,r:float,team:=-1)->Array:
	var found:=[]
	# Driver positions update every physics tick, independently of AI cells.
	for id in drivers:
		var u:Unit=drivers[id]
		if team>=0 and u.team!=team:continue
		if u.hp>0 and u.pos.distance_squared_to(p)<=(r+4.0)*(r+4.0):found.append(u)
	for x in range(floori((p.x-r)/175),floori((p.x+r)/175)+1):
		for z in range(floori((p.z-r)/175),floori((p.z+r)/175)+1):
			var key:=Vector2i(x,z)
			if _cells.has(key):found.append_array(_cells[key][team+1])
	return found

func _visible(a:Vector3,b:Vector3,air:=false)->bool:
	var steps:=ceili(a.distance_to(b)/(24.0 if air else 6.0))
	for i in range(1,steps):
		var probe:=a.lerp(b,float(i)/steps)
		if probe.y<terrain.height_at(probe):return false
	return forts.first(a,b,0.0,true).is_empty()

func _eye(u:Unit)->Vector3:
	return u.pos+Vector3.UP*(u.spec.turret_y*0.73 if u.kind==1 else (Contact.CENTER[u.encounter.stance] if u.kind==0 else 1.6))

func _contact(index:int)->Unit:
	if index<0:return null
	if index<units.size():return units[index]
	return drivers.get(index-units.size()+1)

# Limit sight tests in dense columns. Scan the best two candidates plus
# a rotating window, so a row of bunkers cannot permanently hide a flank.
func _scan(u:Unit):
	var tank:=u.kind==1
	var origin:Vector3=u.motor.origin(u) if tank else u.pos+Vector3.UP*Contact.EYE[u.encounter.stance]
	var reach:=590.0 if tank else 212.0
	var options:Array[Vector2]=[]
	var nearest:=Vector2(INF,INF)
	for v:Unit in _near(origin,reach,1-u.team):
		if v.hp<=0 or v.aboard:continue
		var distance:=origin.distance_to(v.pos)
		if distance>reach:continue
		var score:=distance
		if tank:
			if u.spec.aa or u.vehicle=="tk94":
				if v.kind==0:score-=125
				elif v.kind==1 and v.spec.plates.y>u.spec.pen:score+=470
			elif v.kind==1:score-=230
			elif v.kind==2:score-=110
		elif v.kind==1:
			# Close armor is an immediate threat, never a rifle target.
			score+=0.0 if distance<70.0 else 220.0
		var option:=Vector2(score,v.index)
		options.append(option)
		if option<nearest:nearest=option
	u.locked=-1
	u.next_scan=elapsed+0.8+0.2*(u.index%3)
	var offset:=u.sweep
	if options.size()>6:u.sweep=(offset+4)%(options.size()-2)
	for n in mini(6,options.size()):
		# A clear first choice needs no sort, even in a crowded sector.
		if n==1:options.sort()
		var i:=n
		if n>=2 and options.size()>6:i=2+(offset+n-2)%(options.size()-2)
		var v:=_contact(int(nearest.y if n==0 else options[i].y))
		if v==null:continue
		var p:=_eye(v)
		if not _visible(origin,p):continue
		u.encounter.observe(elapsed,p,v.kind==1)
		u.next_scan=elapsed+0.4+0.2*(u.index%2)
		if tank or v.kind!=1:u.locked=v.index
		return

# A stale sighting can steer a search, never a live gun. Refresh at the
# muzzle after moving, even when this unit is between scheduled scans.
func _target(u:Unit,origin:Vector3)->Unit:
	if u.next_scan<=elapsed:_scan(u)
	if u.locked<0:return null
	var v:=_contact(u.locked)
	var reach:=590.0 if u.kind==1 else 212.0
	if v!=null and v.hp>0 and v.team!=u.team and not v.aboard and origin.distance_squared_to(v.pos)<=reach*reach:
		var p:=_eye(v)
		if _visible(origin,p):
			u.encounter.observe(elapsed,p,v.kind==1)
			return v
	u.locked=-1
	u.next_scan=elapsed+STEP
	return null

func _lane_clear(u:Unit,a:Vector3,b:Vector3)->bool:
	var line:=b-a
	var length_sq:=line.length_squared()
	if length_sq<0.01:return false
	var allied:=_along(a,b,u.team) if length_sq<212*212 else _near((a+b)*0.5,sqrt(length_sq)*0.5+5.0,u.team)
	for v:Unit in allied:
		if v==u or v.aboard or v.hp<=0:continue
		var along:=(v.pos-a).dot(line)/length_sq
		if along<=0 or along>=1:continue
		var offset:=a+line*along-v.pos
		if offset.y<0 or offset.y>(Contact.HEIGHT[v.encounter.stance] if v.kind==0 else SIZE[v.kind].y):continue
		offset.y=0
		if offset.length_squared()<(0.3 if v.kind==0 else 5.3):
			u.encounter.obstructed(elapsed)
			return false
	return true

func _gun(u:Unit,players:Dictionary,combat):
	var base:=u.pos+Vector3.UP*(2.2 if u.kind==1 else 1.4)
	var distance:=1440.0 if u.kind==2 else 525.0
	var plane
	for a in players.values():
		if a.team==u.team or a.f.state!="air" or a.f.p.y<base.y:continue
		var range_m:float=a.f.p.distance_to(base)
		if range_m<distance:
			plane=a.f
			distance=range_m
	if plane==null or not _visible(base,plane.p,true):return
	var speed:=510.0
	var t:=distance/speed
	var width:=7.0+distance*0.021
	var point:Vector3=plane.p+plane.vel*t+Vector3(_rng.randf_range(-1,1),_rng.randf_range(-1,1),_rng.randf_range(-1,1))*width
	var dir:=base.direction_to(point)
	u.aim=atan2(dir.x,-dir.z)
	u.raised=asin(clampf(dir.y,-1,1))
	u.cooldown=_rng.randf_range(0.23,0.45) if u.kind==2 else _rng.randf_range(1.0,1.8)
	u.flash=true
	if combat!=null:
		# Most rounds fly past the aircraft. Only a minority use timed air bursts.
		var ttl:=maxf(0.1,base.distance_to(point)/speed)
		var solid:=u.kind!=2 or _rng.randf()>0.10
		if solid:ttl+=1.5
		var shot=combat._spawn("aa",u.team,0,base+dir*1.35,dir*speed,ttl)
		if solid and shot is Dictionary:shot.contact_only=true

func _damage(u:Unit,amount:float):
	if u.hp<=0:return
	u.hp-=amount
	if u.hp<=0:
		u.hp=0.0
		u.ready=elapsed+8
		if u.driver>0:return
		strength[u.team][u.kind]-=1
		_changed=true

func _fire(u:Unit):
	# Infantry exchanges alone use the lightweight hit model. A rifle
	# squad cannot destroy an armored vehicle by chipping its hit points.
	if u.encounter.phase!="march" and u.vel.length_squared()>0.01:return
	var origin:Vector3=u.pos+Vector3.UP*Contact.EYE[u.encounter.stance]
	var enemy:=_target(u,origin)
	if enemy==null or enemy.kind==1:return
	var dst:=_eye(enemy)
	if not _lane_clear(u,origin,dst):return
	var dir:=dst-origin
	u.aim=atan2(dir.x,-dir.z)
	if absf(angle_difference(u.heading,u.aim))>0.24:return
	u.raised=0.0
	u.cooldown=_rng.randf_range(1.5,2.6)
	u.flash=true
	var probability:=clampf(0.25-dir.length()/960,0.045,0.25)
	var hit:=_rng.randf()<probability
	enemy.encounter.incoming(elapsed,1.0 if hit else 0.36)
	if hit:
		_damage(enemy,0.56 if enemy.kind==0 else 0.43)
	if _shots.size()>=MAX_TRACERS:_shots.pop_front()
	_shots.append(u.index|(enemy.index<<SLOT_BITS))
	_shot_id+=1

func _escort(u:Unit,attached:Dictionary):
	# Guard the column from the flank. Distribute escorts across columns,
	# including player-driven tanks. Preserve the original route as fallback.
	var leader:Unit
	var best:=380.0
	for v:Unit in _near(u.pos,380,u.team):
		if v.hp<=0 or v.aboard or v.kind==2 or attached.has(v.index):continue
		if v.leg<=0 and v.driver==0:continue
		if v.kind==1 and v.spec.aa:continue
		var score:=v.pos.distance_to(u.pos)+(95 if v.kind==0 else 0)-(85 if v.driver>0 else 0)
		if v.index==u.escort:score-=75
		if score>=best:continue
		leader=v
		best=score
	u.escort=-1
	if leader!=null:
		u.escort=leader.index
		attached[leader.index]=true
		if leader.driver==0:
			u.post=leader.post
			u.leg=leader.leg
			u.road=leader.road
			u.anchor=_station_point(u)

func _armor_ai(u:Unit,players:Dictionary,combat):
	var m=u.motor
	m.pose(self,u)
	m.reload=maxf(0,m.reload-STEP)
	_main_gun(u,players,combat)
	if not m.guns.stations.is_empty():_machine_guns(u,players,combat)

# The ball, pintle and rear mounts can track a separate threat even while
# the main breech is reloading. The coax mount always follows the main axis.
func _machine_guns(u:Unit,players:Dictionary,combat):
	var m=u.motor
	var axis:Vector3=-(m.hull*Basis(Vector3.UP,m.turret)*Basis(Vector3.RIGHT,m.barrel)).z
	m.guns.step(STEP,u.armor,u.pos,m.hull,m.turret,m.barrel,axis)
	if m.fixing or combat==null:return
	var nearby:=_near(u.pos,290,1-u.team)
	for i in m.guns.stations.size():
		var s:Dictionary=m.guns.stations[i]
		if not s.ready or s.ammo==0:continue
		var origin:Vector3=s.origin
		var lead:=Vector3.ZERO
		var best:=INF
		if s.key=="roof":
			for a in players.values():
				if a.team==u.team or a.f.state!="air":continue
				var f=a.f
				var dist:=origin.distance_to(f.p)
				if dist>680 or dist>=best or f.p.y<origin.y or not _visible(origin,f.p,true):continue
				var point:Vector3=f.p
				for n in 2:point=f.p+f.vel*(origin.distance_to(point)/s.velocity)
				lead=point-origin
				best=dist
		if best==INF:
			var base:Basis=m.hull if s.key=="bow" else m.hull*Basis(Vector3.UP,m.turret)
			var mid:Vector3=axis if s.key=="coax" else -(base*Basis(Vector3.UP,s.zero)).z
			var limit:=cos(0.024 if s.key=="coax" else s.arc.x)
			for v:Unit in nearby:
				if v.kind!=0 or v.aboard or v.hp<=0:continue
				var point:=v.pos+Vector3.UP*1.12
				var dist:=origin.distance_to(point)
				if dist>290 or dist>=best or origin.direction_to(point).dot(mid)<limit:continue
				if not _visible(origin,point):continue
				lead=point-origin+v.vel*(dist/s.velocity)
				best=dist
		if not is_finite(best):continue
		lead.y+=4.905*lead.length_squared()/pow(s.velocity,2)
		m.guns.aim(i,lead)
		# Stagger short bursts across the column to bound the number of rounds.
		if (roundi(elapsed/STEP)+u.index+2*i)%9<3 and _lane_clear(u,origin,origin+lead):
			m.fire_station(self,u,combat,i,true)

func _main_gun(u:Unit,players:Dictionary,combat):
	var m=u.motor
	u.cooldown-=STEP
	if m.fixing:return
	var origin:Vector3=m.origin(u)
	var dir:=Vector3.ZERO
	var range_m:=INF
	var ammo:=2 if u.vehicle in ["tk94","m16"] else 0
	var airborne:=false
	if u.spec.aa:
		range_m=1280
		for seat in players.values():
			if seat.team==u.team or seat.f.state!="air":continue
			var f=seat.f
			var dist:float=origin.distance_to(f.p)
			if dist>=range_m or not _visible(origin,f.p,true):continue
			var lead:Vector3=f.p
			for i in 2:lead=f.p+f.vel*origin.distance_to(lead)/u.spec.velocity
			dir=lead-origin
			range_m=dist
			airborne=true
	if not airborne:
		var enemy:=_target(u,origin)
		if enemy==null:
			if u.encounter.alert(elapsed):m.train(u,u.encounter.point-origin,STEP)
			return
		dir=_eye(enemy)-origin+enemy.vel*origin.distance_to(enemy.pos)/u.spec.velocity
		if ammo==0 and enemy.kind!=1 and m.store.he>0:ammo=1
	if ammo<2 and m.store[Motor.AMMO[ammo]]==0:ammo=1-ammo
	dir.y+=4.905*dir.length_squared()/pow(u.spec.velocity,2)
	if not m.train(u,dir,STEP) or u.cooldown>0 or m.reload>0:return
	if not airborne and not _lane_clear(u,origin,origin+dir):return
	if m.fire(self,u,combat,ammo,true):
		u.cooldown=0.38 if airborne else (0.62 if u.spec.aa or ammo==2 else 0.0)

func _ai_tick(u:Unit,players:Dictionary,combat):
	var m=u.motor
	m.fixing=u.armor.fire>0 or u.armor.speed_factor()<=0 or u.armor.parts.breech<=0 or u.armor.parts.turret<=0
	if u.armor.step(STEP,m.fixing):
		_damage(u,2)
		if combat!=null:combat._event("boom",u.pos,0)
		return
	var previous:=u.pos
	if not m.fixing:_move(u,STEP)
	u.vel=(u.pos-previous)/STEP
	_armor_ai(u,players,combat)

func step(d:float,players:Dictionary,combat):
	if terrain==null:return
	for u:Unit in drivers.values():
		if u.hp>0:u.motor.tick(self,u,d,combat)
	_accum+=d
	while _accum+0.000001>=STEP:
		elapsed+=STEP
		_accum-=STEP
		_changed=true
		for i in 2:
			if repairs[i]>0:
				repairs[i]=maxf(0,repairs[i]-STEP)
				if repairs[i]==0:
					terrain.repair_strip(i)
					_mark(6+i,fields[i].center)
			_reinforce(i)
		if elapsed<100:_land(STEP)
		if elapsed>=_replan:_plan_orders()
		_index()
		for u in units:
			if u.hp<=0 or u.aboard or u.kind==2 or u.next_scan>elapsed:continue
			_scan(u)
		if elapsed+0.00001>=_regroup:
			Contact.coordinate(elapsed,units,true)
			_regroup=elapsed+1.0
		for u in units:
			u.flash=false
			if u.hp<=0 or u.aboard:continue
			if u.kind==1:
				_ai_tick(u,players,combat)
				continue
			if u.kind==0:
				var prior:=u.pos
				_move(u,STEP)
				u.vel=(u.pos-prior)/STEP
				u.encounter.settle(elapsed,u.vel.length_squared()>.01)
			u.cooldown=maxf(0,u.cooldown-STEP)
			if u.cooldown>0 or (u.kind==0 and u.encounter.stance==Contact.DOWN):continue
			if u.kind==2 or u.mg:_gun(u,players,combat)
			if u.kind!=2 and u.cooldown<=0:_fire(u)
		_capture(STEP)

func cover(team:int,phase:float,slot:int)->Vector3:
	var front:Array=_front[team]
	var at:Vector3=zones[front[slot%front.size()] if not front.is_empty() else _beach.post]
	if slot%2==0:
		for v:Unit in drivers.values():
			if v.team==team and v.hp>0:
				at=v.pos
				break
	return at+Vector3(cos(phase)*660,280+slot*36,sin(phase)*660)

func threatens_column(team:int,at:Vector3)->bool:
	for v:Unit in _near(at,820):
		if v.team==team and v.kind==1 and v.hp>0 and at.distance_squared_to(v.pos)<820*820:return true
	return false

func target(team:int,slot:=0,travel:=0.0)->Vector3:
	if terrain==null:return Vector3.ZERO
	# Pick threats against the front, not the far end of a fixed route.
	# Space out incoming strikes and retain assignments during a bomb run.
	var route:int=plan.teams[team].route
	var objective:Vector3=zones[route]
	var best:=INF
	var result:=Vector3.ZERO
	var contact:=false
	var claims:Dictionary=_claims[team]
	for key in claims.keys():
		if claims[key].until<elapsed:claims.erase(key)
	for u:Unit in units+drivers.values():
		if u.hp<=0 or u.team==team:continue
		var distance:=objective.distance_to(u.pos)
		var score:=distance*0.17
		if u.kind==2 or (u.kind==1 and u.spec.aa):score-=350
		elif u.kind==1:score-=215
		if u.aboard:score+=175
		if u.kind==0 and u.index%4!=slot%4:score+=22
		if u.post in _front[team]:score-=540
		if u.post in [2,4] and plan.mode=="fields":score-=250
		for key in claims:
			var sep:float=u.pos.distance_to(claims[key].point)
			if key==slot and sep<35:score-=205
			elif key!=slot and sep<105:score+=1400
		if score>=best:continue
		contact=true
		result=u.pos+u.vel*clampf(travel,0,8)
		best=score
	if not contact:
		claims.erase(slot)
		return objective+Vector3.UP
	claims[slot]={"point":result,"until":elapsed+5.0}
	return result+Vector3.UP

func bombing_clear(team:int,slot:int,p:Vector3)->bool:
	if not _claims[team].has(slot):return false
	for v:Unit in _near(p,35):
		if v.team==team and v.hp>0 and v.pos.distance_squared_to(p)<35*35:return false
	return true

func _soil(a:Vector3,b:Vector3)->Array:
	var steps:=maxi(1,ceili(a.distance_to(b)/4))
	var last:=a
	for i in range(0,steps+1):
		var p:=a.lerp(b,float(i)/steps)
		var h:float=terrain.height_at(p)
		if h>0 and p.y<=h:
			for j in 6:
				var q:=last.lerp(p,0.5)
				var ground:float=terrain.height_at(q)
				if ground>0 and q.y<ground:p=q
				else:last=q
			p.y=height(p)
			return [p]
		last=p
	return []

func _armor_hit(u:Unit,end:Vector3,dir:Vector3,s:Dictionary,amount:float,direct:bool,combat):
	var inv:Basis=u.motor.hull.transposed()
	var source:="blast"
	var ammo:="he"
	var distance:=amount
	if s.k=="gun" and direct:
		source=s.get("vehicle","gun")
		ammo=s.get("ammo_type","ap")
		distance=end.distance_to(s.get("origin",end))
	else:dir=end.direction_to(u.pos+Vector3.UP)
	var r:Dictionary=u.armor.strike(inv*(end-u.pos),inv*dir,distance,source,ammo,u.motor.turret,s.get("caliber",0.0))
	var owner:int=s.get("owner",0)
	if direct and drivers.has(owner) and s.has("vehicle"):
		var shooter:Unit=drivers[owner]
		if shooter.motor==s.get("motor"):shooter.motor.replay(u,r)
	u.motor.struck(u,dir,owner,not r.hit_parts.is_empty())
	if u.armor.dead:
		_damage(u,2)
		if u.driver==0 and combat!=null:combat._event("boom",u.pos,owner)

func impact(s:Dictionary,start:Vector3,finish:Vector3,combat)->bool:
	if terrain==null or minf(start.y,finish.y)>235:return false
	if minf(start.x,finish.x)>3840 or maxf(start.x,finish.x)<-3840:return false
	if minf(start.z,finish.z)>3840 or maxf(start.z,finish.z)<-5376:return false
	var soil:=_soil(start,finish)
	if s.k=="aa":return not soil.is_empty()
	var k:=WEAPONS.find(s.k)
	if k<0:return false
	var end:Vector3=soil[0] if not soil.is_empty() else finish
	var contact:=forts.first(start,end)
	if not contact.is_empty():end=contact[0]
	var direct:Unit
	# The 175 m cells serve long-range observation as well as short bullet
	# sweeps. All collision volumes, including a turned turret on a slope,
	# fit inside 6 m of their origin. Keep the exact local rays for survivors.
	var span:=AABB(start,Vector3.ZERO).expand(end).grow(6.0)
	var opposing:int=1-s.team if s.team==0 or s.team==1 else -1
	for u:Unit in _along(start,end,opposing):
		if u.hp<=0 or not span.has_point(u.pos):continue
		var inv:Basis=u.motor.hull.transposed() if u.kind==1 else Basis(Vector3.UP,u.heading)
		var v
		if u.kind==1:
			v=u.armor.contact(inv*(start-u.pos),inv*(end-u.pos),0.04 if s.k=="gun" else 0.15,u.motor.turret)
		else:
			var size:Vector3=SIZE[u.kind]
			var box:AABB=u.encounter.volume().grow(.12) if u.kind==0 else AABB(Vector3(-size.x/2,-0.1,-size.z/2),size).grow(0.12)
			v=box.intersects_segment(inv*(start-u.pos),inv*(end-u.pos))
		if v!=null:
			direct=u
			end=u.pos+inv.transposed()*v
	if soil.is_empty() and direct==null and contact.is_empty():return false
	var radius:float=BLAST[k]
	var power:float=FORCE[k]
	var struck:=false
	var explosive:bool=s.get("ammo_type","")=="he"
	if s.has("vehicle"):
		var scale:=clampf(s.caliber/75.0,0.24,1.20)
		if explosive:
			radius=7.6*scale
			power=0.78*scale
		else:power=clampf(s.caliber*0.011,0.12,1.0)
	if k!=5:
		var victims:Array=[direct] if k==0 and not explosive and direct!=null else _near(end,radius+8)
		for u:Unit in victims:
			if u.hp<=0 or u.team==s.team:continue
			var at:Vector3=_eye(u) if u.kind==0 else u.pos+Vector3.UP
			var amount:=power
			if direct!=u:
				if (k==0 and not explosive) or end.distance_to(at)>radius+2:continue
				amount*=1.0-smoothstep(0,radius+2,end.distance_to(at))
				if u.kind==0:
					amount*=Contact.blast_scale(terrain,forts,end,u.pos,u.encounter.stance,true)
				elif not forts.first(end.lerp(at,0.05),at,0.0,true).is_empty():amount*=0.19
			if u.kind==0:amount*=9.8
			if amount>0:
				if u.driver==0 and not u.aboard and u.kind!=2:
					var pressure:=1.15 if direct==u else minf(1.1,amount)
					if u.kind==0 and (k!=0 or explosive) and end.distance_to(at)<radius*.85:pressure=maxf(pressure,.9)
					u.encounter.incoming(elapsed,pressure)
				if u.kind==1:_armor_hit(u,end,start.direction_to(finish),s,amount,direct==u,combat)
				else:_damage(u,amount)
				struck=true
		if not contact.is_empty() and direct==null:
			contact[1].health-=power
			struck=true
			if k==0 and contact[1].health<=0:
				# A zero-code event denotes a confirmed breach. Use the
				# centre of the broken piece to disambiguate adjacent bays.
				var piece:Dictionary=contact[1]
				var section:bool=piece.kind in ["wall","trench","sandbags"]
				_mark(0,piece.frame*piece.shape.get_center() if section else end)
		if k!=0:
			for site in forts.blast_sites(end,radius):
				if site.health<=0 or end.distance_squared_to(site.pos)>pow(radius+20.0,2):continue
				var bounds:AABB=site.bounds
				var dist:=end.distance_to(end.clamp(bounds.position,bounds.end))
				site.health-=power*(1.0-smoothstep(0.0,radius,dist))
			var soil_hit:=end.y-height(end)<radius*0.68
			if soil_hit:
				var i:=_strip(end,radius*0.6)
				if i>=0:
					repairs[i]=maxf(repairs[i],19 if k==1 else 48)
					struck=struck or owners[fields[i].index]!=s.team
				terrain.crater(_point(_xy(end)),PIT[k].x,PIT[k].y)
			_mark(k,end,soil_hit)
	# A close player round can be spawned and removed between two
	# snapshots. Report the actual ground contact without awarding a hit.
	if k==0 and not explosive and s.has("vehicle") and s.get("owner",0)>0 and direct==null and contact.is_empty() and dust.size()<16:
		dust.append(end)
	if combat!=null:
		if struck:combat._event("hit",end,s.get("owner",0))
		if k!=0 or explosive:combat._event("boom" if k!=5 else "splash",end,s.get("owner",0))
	return true

# Fixed roster slots preserve identity across packets and reinforcement waves.
# 1/6 m precision, packed as 52-bit positive integers, lossless via JSON.
static func _xy(p:Vector3)->int:
	return clampi(roundi(p.x*6)+32768,0,65535)|(clampi(roundi(p.z*6)+32768,0,65535)<<16)

static func _point(bits:int)->Vector3:
	return Vector3((bits&65535)-32768,0,((bits>>16)&65535)-32768)/6

static func _angle(rad:float)->int:
	return roundi(rad*64/TAU)&63

func _mark(k:int,p:Vector3,pit:=false):
	_event_id+=1
	if _events.size()>=MAX_EVENTS:_events.pop_front()
	_events.append(_xy(p)|(k<<32)|(clampi(roundi(p.y*8),0,2047)<<35)|(int(pit)<<46))
	_changed=true

func snapshot()->Array:
	if terrain==null:return []
	if not _changed:return _snapshot
	_packed_units=PackedByteArray()
	var progress:=[]
	for i in 9:progress.append(roundi(control[i])|(owners[i]<<7))
	var soldiers:=[]
	var positions:=PackedByteArray()
	var guns:=[]
	for u in units:
		if u.kind==1 and not u.motor.guns.stations.is_empty():guns.append([u.index]+u.motor.gun_pose())
		positions.append(48+(u.encounter.stance if u.kind==0 and not u.aboard and u.hp>0 else 0))
		soldiers.append(_xy(u.pos)|(u.team<<32)|(u.kind<<33)|(int(u.hp<=0)<<35)|
			(_angle(u.heading)<<36)|(_angle(u.aim)<<42)|(int(u.mg)<<48)|
			(int(u.aboard)<<49)|(int(u.flash)<<50)|(int(u.raised>0.25)<<51))
	var boats:=[]
	for i in _boats.size():
		var b:Dictionary=_boats[i]
		if b.drop>32:continue
		boats.append(_xy(b.pos)|(clampi(roundi(b.drop*10),0,15)<<32)|(i<<36))
	stances=positions.get_string_from_ascii()
	_snapshot=[progress,soldiers,boats,_event_id,_events.duplicate(),_shot_id,_shots.duplicate(),
		[ceili(repairs[0]),ceili(repairs[1])],guns]
	_changed=false
	return _snapshot

# The server sends four flight snapshots per ground update, to both sides.
# Pack the immutable roster once, while keeping every UDP world independent.
func packed_units(rows:Array)->PackedByteArray:
	if _snapshot.is_empty() or not is_same(rows,_snapshot[1]):return PackedByteArray()
	if _packed_units.is_empty() and not rows.is_empty():
		_packed_units=PackedInt64Array(rows).to_byte_array().compress(FileAccess.COMPRESSION_DEFLATE)
	return _packed_units

static func _int(v,limit:int)->bool:
	return (v is int or v is float) and is_finite(v) and v>=0 and v<=limit and int(v)==v

static func valid(data)->bool:
	if not data is Array:return false
	if data.is_empty():return false
	if data.size()!=9:return false
	for i in [0,1,2,4,6,7,8]:
		if not data[i] is Array:return false
	if data[0].size()!=9 or data[1].size()>Plan.MAX_GROUND or data[2].size()>Plan.MAX_BOATS or data[7].size()!=2:return false
	if not _int(data[3],2147483647) or not _int(data[5],2147483647):return false
	if data[4].size()>mini(data[3],MAX_EVENTS) or data[6].size()>mini(data[5],MAX_TRACERS):return false
	for v in data[0]:
		if not _int(v,228) or (int(v)&127)>100:return false
	for v in data[1]:
		if not _int(v,(1<<52)-1) or ((int(v)>>33)&3)>2:return false
	var hull:=-1
	for v in data[2]:
		if not _int(v,(Plan.MAX_BOATS<<36)-1) or (int(v)>>36)<=hull:return false
		hull=int(v)>>36
	for v in data[4]:
		if not _int(v,(1<<47)-1):return false
	for v in data[6]:
		if not _int(v,(1<<(2*SLOT_BITS))-1) or (int(v)&SLOT_MASK)>=data[1].size() or (int(v)>>SLOT_BITS)>=data[1].size():return false
	for v in data[7]:
		if not _int(v,48):return false
	if data[8].size()>32:return false
	var last:=-1
	for row in data[8]:
		if not row is Array or row.size() not in [3,4]:return false
		if not _int(row[0],data[1].size()-1) or row[0]<=last:return false
		last=int(row[0])
		if (int(data[1][last])>>33)&3!=1:return false
		for i in range(1,row.size()):
			if not _int(row[i],(1<<23)-1):return false
	return true
