extends RefCounted
## Authoritative, camera-independent island game. All positions are metres,
## centered on the surveyed island origin. Team 0 assaults, team 1 defends.
const Terrain=preload("res://sandbox_terrain.gd")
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
const SIZE:=[Vector3(0.86,1.88,0.86),Vector3(3.05,2.77,6.12),Vector3(3.88,2.63,3.8)]

# The layout generator also runs on the dedicated server. It places collision
# proxies exactly at the historical emplacements, without constructing meshes.
class Works:
	var sites:=[]
	var cells:={}
	const SPACE:=96.0
	const DIMENSIONS:={"house":Vector3(10,5,9),"bunker":Vector3(12,3,8),"tower":Vector3(5,10,5),
		"wall":Vector3(10,2,0.6),"sandbags":Vector3(6,1,1.2),"hangar":Vector3(30,11,28),
		"revetment":Vector3(12,1.3,4),"stores":Vector3(4,2,4),"fuel":Vector3(12,6,10),
		"post":Vector3(6,4,6),"cave":Vector3(12,3,6),"obstacle":Vector3(2,1.4,2),
		"airframe":Vector3(10,3.5,9),"shed":Vector3(9,4,8),"tree":Vector3(1,6,1)}
	func place(k:String,p:Vector3,yaw:float)->Dictionary:
		if not DIMENSIONS.has(k):return {"pos":p}
		var size:Vector3=DIMENSIONS[k]
		var shape:=AABB(Vector3(-size.x/2,0,-size.z/2),size)
		var frame:=Transform3D(Basis(Vector3.UP,yaw),p)
		var site:={"pos":p,"frame":frame,"inv":frame.inverse(),"shape":shape,"bounds":frame*shape,
			"health":1.7 if k in ["bunker","cave"] else 0.7}
		sites.append(site)
		var rect:AABB=site.bounds.grow(4.0)
		for x in range(floori(rect.position.x/SPACE),floori(rect.end.x/SPACE)+1):
			for z in range(floori(rect.position.z/SPACE),floori(rect.end.z/SPACE)+1):
				var key:=Vector2i(x,z)
				if not cells.has(key):cells[key]=[]
				cells[key].append(site)
		return site

	func at(p:Vector3)->Array:
		return cells.get(Vector2i(floori(p.x/SPACE),floori(p.z/SPACE)),[])

	func blocked(p:Vector3,r:float)->bool:
		for site in at(p):
			if site.health>0 and site.shape.grow(r).has_point(site.inv*p):return true
		return false

	func first(a:Vector3,b:Vector3)->Array:
		var nearest:=[]
		var dist:=INF
		for x in range(floori(minf(a.x,b.x)/SPACE),floori(maxf(a.x,b.x)/SPACE)+1):
			for z in range(floori(minf(a.z,b.z)/SPACE),floori(maxf(a.z,b.z)/SPACE)+1):
				for site in cells.get(Vector2i(x,z),[]):
					if site.health<=0:continue
					var hit=site.shape.intersects_segment(site.inv*a,site.inv*b)
					if hit==null:continue
					var p:Vector3=site.frame*hit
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
var _cells:={}
var _events:=[]
var _event_id:=0
var _shots:=[]
var _shot_id:=0
var _supply:=[[],[]]
var _changed:=true
var _snapshot:=[]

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
				units.append(u)
				if team==0:_embark(u,j)
				else:
					var post:=_station(team,allocation)
					_deploy(u,post,allocation[post])
					allocation[post]+=1
				u.cooldown=_rng.randf_range(0.6,3.0)
				strength[team][k]+=1
	_index()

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
		var dock:Vector3=_beach.pos+_beach.right*(6*((17*n+20)%41-20))
		var dir:Vector3=_beach.dir
		for i in range(-90,110,2):
			if height(dock+dir*i)>0.22:
				dock+=dir*i
				break
		var pos:=dock-dir*(160+27*(n/7))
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
			var p:Vector3=_beach.pos+_beach.dir*106+_beach.right*(int(u.index*17%61)-30)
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
		var wave_size:int=strength[team][0]+strength[team][1]
		var total:=0
		for i in 9:
			if owners[i]==team:total+=t.garrison[i]
		for u in units:
			if u.team!=team or u.kind==2 or u.hp<=0 or u.aboard or u.leg>0:continue
			var i:=u.post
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
	_replan=elapsed+5.0

func _reinforce(team:int):
	var t:Dictionary=plan.teams[team]
	if t.wave==0 or elapsed<_waves[team]:return
	_waves[team]=elapsed+t.wave
	# Severed beach roads force the next American wave to reopen the coast.
	# Defenders use the northern/southern rear HQ, falling back to the last
	# surviving inland position if that original command post has fallen.
	var source:int=_beach.post if team==0 else owners.rfind(1)
	var supply:Array=_supply[team]
	supply.clear()
	if source>=0 and owners[source]==team:supply.append(source)
	for i in supply:
		for j in _routes[i]:
			if owners[j]==team and j not in supply:supply.append(j)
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
		u.cooldown=1.4
		u.stalled=0
		strength[team][u.kind]+=1

func _move(u:Unit,dt:float):
	var dst:=u.anchor
	if u.leg>0:
		if u.leg<u.road.size()-1 and u.pos.distance_to(u.road[u.leg])<36:u.leg+=1
		if u.leg==u.road.size()-1:
			if u.pos.distance_to(zones[u.post])<RADIUS: u.leg=0
		else:
			var across:Vector3=(u.road[u.leg]-u.road[u.leg-1]).cross(Vector3.UP).normalized()
			dst=u.road[u.leg]+across*(int(u.index*13%33)-16)
	var dir:=dst-u.pos
	dir.y=0
	if dir.length_squared()<4:return
	var speed:=10.7 if u.kind==1 else 5.2
	if u.leg==0:speed*=0.58
	var heading:=atan2(dir.x,-dir.z)
	var side:=-1.0 if u.index%2 else 1.0
	if u.stalled>3.0:
		heading+=side*1.42
		if u.stalled>=6.2:u.stalled=0
	for delta:float in [0.0,0.54,-0.54,1.32,-1.32,1.82]:
		var angle:=heading+side*delta
		var p:=u.pos+Vector3(sin(angle),0,-cos(angle))*dt*speed
		p.y=height(p)
		if p.y<0.10:continue
		if forts.blocked(p,1.4 if u.kind==1 else 0.4):continue
		if u.stalled>3.0 or p.distance_squared_to(dst)>=u.pos.distance_squared_to(dst)-0.4:
			u.stalled+=dt
		else:u.stalled=maxf(0,u.stalled-dt*0.45)
		u.heading=rotate_toward(u.heading,angle,dt*(2.5 if u.kind==1 else 4.7))
		u.pos=p
		return
	u.stalled+=dt

func _capture(dt:float):
	var margin:=[0,0,0,0,0,0,0,0,0]
	for u in units:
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
	for u in units:
		if u.hp<=0:continue
		var key:=Vector2i(floori(u.pos.x/175),floori(u.pos.z/175))
		if not _cells.has(key):_cells[key]=[]
		_cells[key].append(u)

func _near(p:Vector3,r:float)->Array:
	var found:=[]
	for x in range(floori((p.x-r)/175),floori((p.x+r)/175)+1):
		for z in range(floori((p.z-r)/175),floori((p.z+r)/175)+1):
			var key:=Vector2i(x,z)
			if _cells.has(key):found.append_array(_cells[key])
	return found

func _visible(a:Vector3,b:Vector3)->bool:
	var steps:=ceili(a.distance_to(b)/24)
	for i in range(1,steps):
		var probe:=a.lerp(b,float(i)/steps)
		if probe.y<height(probe):return false
	return forts.first(a,b).is_empty()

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
	if plane==null or not _visible(base,plane.p):return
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
		strength[u.team][u.kind]-=1
		_changed=true

func _fire(u:Unit):
	var tank:=u.kind==1
	var range_m:=495.0 if tank else 212.0
	var origin:=u.pos+Vector3.UP*(2.1 if tank else 1.5)
	var best:=INF
	var enemy:Unit
	for v:Unit in _near(origin,range_m):
		if v.team==u.team or v.hp<=0 or (not tank and v.kind==1):continue
		var distance:=origin.distance_squared_to(v.pos)
		if distance>range_m*range_m:continue
		if tank and v.kind==1:distance*=0.28
		if distance>=best:continue
		best=distance
		enemy=v
	u.cooldown=_rng.randf_range(0.7,1.3)
	if enemy==null:return
	var dst:Vector3=enemy.pos+Vector3.UP*(1 if enemy.kind==0 else 1.6)
	if not _visible(origin,dst):return
	var dir:=dst-origin
	u.aim=atan2(dir.x,-dir.z)
	u.raised=0.0
	u.cooldown=_rng.randf_range(4,7) if tank else _rng.randf_range(1.5,2.6)
	u.flash=true
	var probability:float=clampf(0.75-dir.length()/1000,0.21,0.75) if tank else clampf(0.25-dir.length()/960,0.045,0.25)
	if _rng.randf()<probability:
		var power:=0.58 if tank else 0.43
		if enemy.kind==0:power=1.0 if tank else 0.56
		_damage(enemy,power)
	if _shots.size()>=18:_shots.pop_front()
	_shots.append(u.index|(enemy.index<<8))
	_shot_id+=1

func step(d:float,players:Dictionary,combat):
	if terrain==null:return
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
			u.flash=false
			if u.hp<=0 or u.aboard:continue
			if u.kind!=2:_move(u,STEP)
			u.cooldown-=STEP
			if u.cooldown>0:continue
			if u.kind==2 or u.mg:_gun(u,players,combat)
			if u.kind!=2 and u.cooldown<=0:_fire(u)
		_capture(STEP)

func target(team:int)->Vector3:
	if terrain==null:return Vector3.ZERO
	var p:Vector3=zones[plan.teams[team].route]
	var cost:=INF
	var best:=p
	for u in units:
		if u.hp<=0 or u.team==team:continue
		var d:=p.distance_to(u.pos)
		if u.kind==2:d-=400
		if u.kind==1:d-=210
		if d<cost:
			best=u.pos
			cost=d
	return best+Vector3.UP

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
	for u:Unit in _near((start+end)/2,8+0.5*start.distance_to(end)):
		if u.hp<=0 or u.team==s.team:continue
		var size:Vector3=SIZE[u.kind]
		var box:=AABB(Vector3(-size.x/2,-0.1,-size.z/2),size).grow(0.12)
		var inv:=Basis(Vector3.UP,u.heading)
		var v=box.intersects_segment(inv*(start-u.pos),inv*(end-u.pos))
		if v!=null:
			direct=u
			end=u.pos+inv.transposed()*v
	if soil.is_empty() and direct==null and contact.is_empty():return false
	var radius:float=BLAST[k]
	var power:float=FORCE[k]
	var struck:=false
	if k!=5:
		for u:Unit in _near(end,radius+8):
			if u.hp<=0 or u.team==s.team:continue
			var at:=u.pos+Vector3.UP
			var amount:=power
			if direct!=u:
				if k==0 or end.distance_to(at)>radius+2:continue
				amount*=1.0-smoothstep(0,radius+2,end.distance_to(at))
				if not forts.first(end.lerp(at,0.05),at).is_empty():amount*=0.19
			if u.kind==0:amount*=9.8
			if u.kind==1 and k==0:amount*=0.39
			if amount>0:
				_damage(u,amount)
				struck=true
		if not contact.is_empty() and direct==null:
			contact[1].health-=power
			struck=true
		if k!=0:
			for site in forts.sites:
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
	if combat!=null:
		if struck:combat._event("hit",end,s.get("owner",0))
		if k!=0:combat._event("boom" if k!=5 else "splash",end,s.get("owner",0))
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
	var progress:=[]
	for i in 9:progress.append(roundi(control[i])|(owners[i]<<7))
	var soldiers:=[]
	for u in units:
		soldiers.append(_xy(u.pos)|(u.team<<32)|(u.kind<<33)|(int(u.hp<=0)<<35)|
			(_angle(u.heading)<<36)|(_angle(u.aim)<<42)|(int(u.mg)<<48)|
			(int(u.aboard)<<49)|(int(u.flash)<<50)|(int(u.raised>0.25)<<51))
	var boats:=[]
	for b in _boats:
		if b.drop>32:continue
		boats.append(_xy(b.pos)|(clampi(roundi(b.drop*10),0,15)<<32))
	_snapshot=[progress,soldiers,boats,_event_id,_events.duplicate(),_shot_id,_shots.duplicate(),
		[ceili(repairs[0]),ceili(repairs[1])]]
	_changed=false
	return _snapshot

static func _int(v,limit:int)->bool:
	return (v is int or v is float) and is_finite(v) and v>=0 and v<=limit and int(v)==v

static func valid(data)->bool:
	if not data is Array:return false
	if data.is_empty():return false
	if data.size()!=8:return false
	for i in [0,1,2,4,6,7]:
		if not data[i] is Array:return false
	if data[0].size()!=9 or data[1].size()>248 or data[2].size()>40 or data[7].size()!=2:return false
	if not _int(data[3],2147483647) or not _int(data[5],2147483647):return false
	if data[4].size()>mini(data[3],MAX_EVENTS) or data[6].size()>mini(data[5],18):return false
	for v in data[0]:
		if not _int(v,228) or (int(v)&127)>100:return false
	for v in data[1]:
		if not _int(v,(1<<52)-1) or ((int(v)>>33)&3)>2:return false
	for v in data[2]:
		if not _int(v,(1<<36)-1):return false
	for v in data[4]:
		if not _int(v,(1<<47)-1):return false
	for v in data[6]:
		if not _int(v,65535) or (int(v)&255)>=data[1].size() or (int(v)>>8)>=data[1].size():return false
	for v in data[7]:
		if not _int(v,48):return false
	return true
