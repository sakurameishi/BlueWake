extends Node3D
# All rays and positions in this file are in simulation coordinates. A hit is
# [point] on soil, [point, unit] on a vehicle or [point, site, piece] on cover.
const Unit=preload("res://ground_unit.gd")
const POWER:={
	"gun":Vector2(1.4,0.17), "rocket":Vector2(10,1.0), "bomb":Vector2(24,2.8),
	"raid":Vector2(24,2.8), "impact":Vector2(19,2.35), "shell":Vector2(18,1.8),
	"fuel":Vector2(17,1.3), "tank":Vector2(7.6,0.78), "rifle":Vector2(0.52,0.11)
}
var g
var terrain
var forts
var models
var units: Array=[]
var _next_serial:=0
var center:=Vector3(4250,0,-5450)
var code:String
var rng:=RandomNumberGenerator.new()
var clock:=0.0
var broken:=0
var hits:=0
var pilot_hits:=0
var friendly_hits:=0
var knocked_out:=0
var scars:=0
var marks:=[]
# Counters indexed by combat team (1 friendly, 2 hostile). Ground gunfire
# cannot consume the random stream for the ground battle or credit the pilot.
var air_hits:=[0,0,0]
var air_kills:=[0,0,0]
var mg_rounds:=[0,0,0]
var mg_rng:=RandomNumberGenerator.new()
var ground_rounds:=[0,0,0]
var flak_rounds:=[0,0,0]
var _cells:Dictionary={}
var _claims:Dictionary={}
var _haze
func _plume(p:Vector3,burning:bool):
	if DisplayServer.get_name()=="headless":return
	if _haze==null:
		_haze=preload("res://ground_haze.gd").new()
		add_child(_haze)
		_haze.build(preload("res://effects.gd")._maps[0],g.low_spec)
	_haze.mark(p,clock,burning)
const SPAN:=148.0

func _key(p:Vector3)->Vector2i:
	return Vector2i(floori(p.x/SPAN),floori(p.z/SPAN))

func _index(u):
	var k:=_key(u.pos)
	if not _cells.has(k):_cells[k]=[]
	_cells[k].append(u)

var _incoming:Array=[]
func _index_units():
	if _haze!=null:_haze.step(clock)
	for i in range(_incoming.size()-1,-1,-1):
		var shell:Array=_incoming[i]
		if shell[0]>clock:continue
		_incoming.remove_at(i)
		var contact:Array=shell[1]
		if contact.size()==2:
			var victim=contact[1]
			if victim.dead or not is_instance_valid(victim.model):continue
			if contact[0].distance_squared_to(victim.pos)>(21.0 if victim.kind=="tank" else 4.0):
				if shell[2]=="rifle":continue
				contact=[contact[0]]
		hit(contact,shell[2],shell[3])

	_cells.clear()
	_claims.clear()
	for u in units:
		if not u.dead:_index(u)

# A ground update can move a vehicle across a seam before the next rebuild.
# Expand the swept bounds for motion, keeping the exact oriented box test.
func _near(p:Vector3,r:float)->Array:
	var a:=_key(p-Vector3(r+8,0,r+8))
	var b:=_key(p+Vector3(r+8,0,r+8))
	if a==b:return _cells.get(a,[])
	if (b.x-a.x+1)*(b.y-a.y+1)>90:return units
	var result:=[]
	for x in range(a.x,b.x+1):
		for z in range(a.y,b.y+1):
			var key:=Vector2i(x,z)
			if _cells.has(key):result.append_array(_cells[key])
	return result


func _exit_tree():
	for u in units: u.release()

func point(x:float,z:float)->Vector3:
	var p:=center+Vector3(x,0,z)
	p.y=maxf(0,terrain.height_at(p))
	return p

func spawn(kind:String,us:bool,p:Vector3,angle:float,mg:=false):
	var u:=Unit.new()
	u.setup(self,models,kind,us,us!=g.japanese,p,angle,_next_serial,mg)
	_next_serial+=1
	u.pose(terrain,0.0)
	u.reload=rng.randf_range(0.3,1.55)
	u.lane=p.x-center.x
	units.append(u)
	_index(u)
	return u

func _outside(a:Vector3,b:Vector3)->bool:
	return minf(a.y,b.y)>330.0 or minf(a.x,b.x)>center.x+3850 or maxf(a.x,b.x)<center.x-3850 or minf(a.z,b.z)>center.z+3850 or maxf(a.z,b.z)<center.z-5390

func trace(a:Vector3,b:Vector3,pad:=0.0,with_units:=true)->Array:
	if _outside(a,b): return []
	var result:Array=terrain.trace(a,b,pad)
	var end:Vector3=b if result.is_empty() else result[0]
	var cover:Array=forts.trace(a,end,pad)
	if not cover.is_empty():
		result=cover
		end=cover[0]
	if not with_units: return result
	var bounds:=AABB(a,Vector3.ZERO).expand(end).grow(pad+6.6)
	var best:=a.distance_squared_to(end)+0.01
	for u in _near((a+end)*0.5,maxf(absf(end.x-a.x),absf(end.z-a.z))*0.5+pad+7):
		if u.dead or not bounds.has_point(u.pos): continue
		var p=u.contact(a,end,pad)
		if p!=null and p.distance_squared_to(a)<best:
			result=[p,u]
			best=p.distance_squared_to(a)
	return result

func avoid(p:Vector3,heading:float,speed:float)->float:
	var path:=Vector3(sin(heading),0,-cos(heading))*speed
	var climb:=-1.0
	if _outside(p,p+path*5.0): return climb
	for t:float in [0.0,1.0,2.3,3.8,5.0]:
		var altitude:float=terrain.height_at(p+path*t)
		if altitude>0:
			climb=maxf(climb,atan2(altitude+52-p.y,maxf(42.0,(t-0.7)*speed)))
	return minf(climb,0.48)

func hit(contact:Array,kind:String,team:int,cas:=false)->String:
	var p:Vector3=contact[0]
	var volcanic:=code=="iwo"
	if not POWER.has(kind):
		if kind=="torpedo":
			g.fx.earth_hit(p,2.8,volcanic,false)
			return "鱼雷触岸 · 失效"
		g.fx.earth_hit(p,0.55,volcanic,false)
		return ""
	var spec:Vector2=POWER[kind]
	var r:=spec.x
	var note:=""
	var strike_hit:=false
	var direct=contact[1] if contact.size()==2 else null
	var primary:Dictionary=contact[1] if contact.size()==3 else {}
	# Sample cover before the blast opens holes. Later shots can pass
	# through a breach, but a first hit cannot pass through an intact wall.
	var victims:Array=([direct] if direct!=null else []) if kind in ["rifle","gun"] else _near(p,r+8)
	if direct!=null and direct not in victims:victims=victims.duplicate()+[direct]
	for u in victims:
		if u.dead: continue
		var target:Vector3=u.aim_point()
		var distance:float=p.distance_to(target)
		if direct!=u and distance>r+2.0: continue
		var damage:=spec.y
		if u!=direct:
			if kind in ["rifle","gun"]: continue
			damage*=1.0-smoothstep(0.0,r+2.0,distance)
			if not forts.trace(p.lerp(target,0.03),target).is_empty(): damage*=0.19
		if u.kind=="rifle": damage*=9.8
		elif u.kind=="tank":
			if kind=="rifle": damage=0.0
			elif kind=="gun": damage*=0.39
			elif kind=="tank": damage*=0.74
		if damage<=0.0: continue
		var armed:bool=u.mg_ready()
		var killed:bool=u.hurt(damage,p,models)
		if cas and team in [1,2] and u.friendly==(team==2):
			strike_hit=true
			if killed: air_kills[team]+=1
		if killed and u.kind!="rifle":
			_plume(u.pos,true)
			g.fx.earth_hit(u.pos+Vector3.UP,4.2,volcanic)
			g.sound.at("boom",u.pos,0.7)
		if not u.friendly and team!=2:
			if team==1: friendly_hits+=1
			if killed: knocked_out+=1
			if team==0:
				hits+=1
				pilot_hits+=1
			if killed or note.is_empty(): note=u.label+(" · 击毁" if killed else " · 命中")
			if armed and not killed and not u.mg_ready(): note="车顶机枪已摧毁"
	if strike_hit: air_hits[team]+=1
	if kind!="rifle":
		var destroyed:int=forts.blast(p,r,spec.y,contact if contact.size()==3 else [])
		broken+=destroyed
		if destroyed>=3 or kind in ["fuel","bomb","raid","impact"]:_plume(p,true)
		elif kind in ["tank","shell","rocket"]:_plume(p,false)
		if not primary.is_empty():
			note=primary.label+(" · 坍塌" if primary.dead else (" · 破口" if destroyed>0 else " · 命中"))
		elif destroyed>0 and note.is_empty():
			note="摧毁 %d 处构件"%destroyed
		if destroyed>0 and team==0: hits+=1
	var small:=kind in ["rifle","gun"]
	if not small and terrain.height_at(p)>0.0 and p.y-terrain.height_at(p)<r*0.68:
		var crater:Vector2={"fuel":Vector2(8,1.1),"rocket":Vector2(5,1.5),"tank":Vector2(3,0.8),"shell":Vector2(11,3.2)}.get(kind,Vector2(15,4))
		terrain.crater(p,crater.x,crater.y)
		scars+=1
		marks.append([p,crater.x])
		if marks.size()>200: marks.pop_front()
	if p.y<0.24 and terrain.height_at(p)<0.0: g.fx.splash(p,r*0.39)
	else: g.fx.earth_hit(p,clampf(r*0.58,0.39,12.8),volcanic,kind!="rifle")
	if not small: g.sound.at("boom",p,clampf(r/19.0,0.44,1.1))
	return note


# Scan on a staggered schedule. A target hidden by a ridge or intact facade
# may be acquired again after a wall is breached.
func _scan(u):
	var closest:=600.0 if u.kind=="tank" else 235.0
	var candidate=null
	var a:Vector3=u.aim_point()
	var nearby:=_near(a,closest)
	var ranked:=PackedVector2Array()
	for i in nearby.size():
		var other=nearby[i]
		if other.us==u.us or other.dead or a.distance_squared_to(other.pos)>closest*closest+32.0: continue
		var b:Vector3=other.aim_point()
		var range_m:=a.distance_to(b)
		if range_m>closest: continue
		if u.kind=="rifle" and other.kind!="rifle": continue
		# Allied tanks prioritise the gun that can kill them, then AA
		# threatening the pilot. Cover still prevents target acquisition.
		var score:=range_m
		if u.kind=="tank":
			if other.kind=="tank" and other.turret>0: score-=360.0
			elif other.kind=="aa" and other.turret>0: score-=85.0
			elif other.kind=="landing" and other.cargo.is_empty(): continue
		ranked.append(Vector2(score,i))
	# Check cover in order of threat. Once the highest-ranked visible
	# target is found, the rest cannot change the outcome of this scan.
	ranked.sort()
	for pair in ranked:
		var other=nearby[int(pair.y)]
		var b:Vector3=other.aim_point()
		if not terrain.trace(a,b).is_empty(): continue
		if not forts.trace(a,b).is_empty(): continue
		candidate=other
		break
	u.target=candidate

func _fire(u,d:float)->bool:
	var v=u.target
	if v==null or v.dead: return false
	var p:Vector3=v.aim_point()
	if not u.train(p,d) or u.reload>0: return true
	var a:Vector3=u.barrel()
	var r:=p.distance_to(a)
	if r<0.7 or r>(630 if u.kind=="tank" else 251):return false
	var tank:bool=u.kind=="tank"
	var speed:=310.0 if tank else 530.0
	var error:float=(0.0041 if tank else 0.016)*r
	var lead:Vector3=p+v.vel*(r/speed)
	# Cancel unsafe shots on both sides. A short delay before retrying
	# prevents a blocked weapon from re-tracing the same lane every tick.
	u.reload=0.29
	if tank:
		for ally in _near(lead,9):
			if ally.us!=u.us or ally.dead or ally==u:continue
			if ally.pos.distance_squared_to(lead)<64:return true
	var block:=trace(a,lead,0.13)
	if not block.is_empty() and (block.size()!=2 or block[1].us==u.us):return true
	var dir:Vector3=lead-a+Vector3(rng.randf_range(-error,error),rng.randf_range(-error,error),rng.randf_range(-error,error))
	var distant:bool=a.distance_squared_to(g.cam.position)>1700*1700 and a.distance_squared_to(g.f.p)>1700*1700
	if distant:
		# Resolve a swept projectile in one pass beyond the detailed view.
		# Keep travel time and actual cover, armour and terrain destruction.
		var end:=a+dir.normalized()*(r+38.0)
		var strike:=trace(a,end,0.13)
		if not strike.is_empty():
			_incoming.append([clock+a.distance_to(strike[0])/speed,strike,u.kind,1 if u.friendly else 2])
	else:
		g.war.spawn(u.kind,a,dir.normalized()*speed,1 if u.friendly else 2,(r+38.0)/speed)
	ground_rounds[1 if u.friendly else 2]+=1
	if tank:
		u.reload=rng.randf_range(3.9,5.8)
	elif u.mg_ready() and u.volley<3:
		u.volley+=1
		u.reload=0.105
	else:
		u.volley=0
		u.reload=rng.randf_range(1.15,2.65)
	if distant and not tank:return true
	g.fx.flash(a,3.1 if tank else 0.66)
	if tank: g.fx.smoke(a,1.3,false,true)
	g.sound.at("light" if tank else "aa",a,0.64 if tank else 0.29)
	return true

# Rifle teams interrupt ground fire for a short burst. Tank pintles and
# main turrets have separate axes and reload clocks. Neither has a flak fuse.
func _close_air(u,d:float)->bool:
	if not u.mg_ready(): return false
	var infantry:bool=u.kind=="rifle"
	var speed:=560.0 if infantry else 640.0
	var reach:=260.0 if infantry else 365.0
	u.mg_cooldown-=d
	u.mg_firing=false
	var aim:=Vector2.INF
	var lead:=Vector3.ZERO
	var pool:Array=g.planes if u.friendly else g.allies+[g.f]
	if u.mg_cooldown<=0.4 and u.suppressed<=0:
		for aircraft in pool:
			if aircraft==g.f:
				if aircraft.state!="air": continue
			elif aircraft.gone or aircraft.dead or (not u.friendly and aircraft.staged): continue
			var at:Vector3=g.f.p if aircraft==g.f else aircraft.pos
			var distance:float=u.pos.distance_to(at)
			if distance>reach or at.y-u.pos.y<10 or at.y-u.pos.y>218: continue
			var point:Vector3=at+aircraft.vel*(distance/speed)
			var angles:Vector2=u.mg_angles(point)
			if angles==Vector2.INF: continue
			aim=angles
			lead=point
			reach=distance
	if aim==Vector2.INF:
		u.mg_follow=false
		return not u.mg_turn(Vector2.ZERO,d)
	if not u.mg_turn(aim,d) or u.mg_cooldown>0: return true
	var origin:Vector3=u.mg_barrel()
	var miss:=mg_rng.randf_range(8.0,17.0)
	var goal:=lead+Vector3(mg_rng.randf_range(-miss,miss),mg_rng.randf_range(-miss,miss),mg_rng.randf_range(-miss,miss))
	var dir:Vector3=goal-origin
	if dir.y<0 or not trace(origin,lead,0.02,false).is_empty() or not trace(origin,goal,0.02).is_empty():
		u.mg_cooldown=0.65
		u.mg_follow=false
		return true
	# Do not fire through a friendly aircraft crossing the sight line.
	var nearby:Array=g.allies+[g.f] if u.friendly else g.planes
	for other in nearby:
		if other==g.f:
			if other.state!="air": continue
		elif other.dead or other.gone or (u.friendly and other.staged): continue
		var pos:Vector3=other.p if other==g.f else other.pos
		if pos.distance_squared_to(lead)<22.0*22.0: return true
		if pos.distance_squared_to(Geometry3D.get_closest_point_to_segment(pos,origin,goal))<121: return true
	var team:=1 if u.friendly else 2
	var shot:Dictionary=g.war.spawn("escort" if u.friendly else "enemy",origin,dir.normalized()*speed,team,dir.length()/speed+0.09)
	shot.field_mg=true
	shot.aa_scale=0.10
	mg_rounds[team]+=1
	g.fx.flash(origin,0.62 if infantry else 0.84)
	g.sound.at("aa",origin,0.32 if infantry else 0.44)
	u.mg_firing=true
	u.mg_follow=not u.mg_follow
	u.mg_cooldown=0.1 if u.mg_follow else mg_rng.randf_range(1.70,2.75)
	return true

func _anti_air(u,d:float):
	var closest:=970.0
	var priority:=INF
	var track=null
	var pool:Array=g.planes if u.friendly else g.allies+[g.f]
	for plane in pool:
		if plane==g.f:
			if plane.state!="air": continue
		elif plane.gone or plane.dead or (not u.friendly and plane.staged): continue
		var at:Vector3=g.f.p if plane==g.f else plane.pos
		var distance:float=u.pos.distance_to(at)
		# Spread batteries across attackers instead of converging every
		# mount on the player. The extra streams retain their visible paths.
		var cost:float=distance+(_claims[plane].size()*260 if _claims.has(plane) else 0)
		if distance<970 and cost<priority and at.y>u.pos.y+2:
			priority=cost
			closest=distance
			track=plane
	if track==null:
		u.mg_follow=false
		return
	if not _claims.has(track):_claims[track]={}
	var mounts:Dictionary=_claims[track]
	if not mounts.has(u.serial):mounts[u.serial]=mounts.size()
	var guns:int=mounts[u.serial]
	var t:=closest/465.0
	var p:Vector3=(g.f.p if track==g.f else track.pos)+track.vel*t
	if not u.train(p,d) or u.reload>0: return
	var a:Vector3=u.barrel()
	if not terrain.trace(a,p).is_empty() or not forts.trace(a,p).is_empty():
		u.mg_follow=false
		return
	# The twin mount re-aims between rounds. Only the lead round of a
	# distant pair can carry a time fuse, fixed when the round leaves.
	var err:=mg_rng.randf_range(9,34)
	var dir:=p-a+Vector3(mg_rng.randf_range(-err,err),mg_rng.randf_range(-err,err),mg_rng.randf_range(-err,err))
	var timed:bool=not u.mg_follow and guns==0 and closest>550.0 and mg_rng.randf()<0.09
	var kind:="flak" if timed else ("escort" if u.friendly else "aa")
	var shot:Dictionary=g.war.spawn(kind,a,dir.normalized()*465,1 if u.friendly else 2,dir.length()/465 if timed else 2.5)
	# Divide the former battery damage budget over intersecting arcs.
	# The first mount retains its full effectiveness in an isolated pass.
	shot.aa_scale=0.28/(1.0+4.0*guns)
	flak_rounds[1 if u.friendly else 2]+=1
	g.fx.flash(a,1.36)
	g.sound.at("aa",a,0.82)
	u.mg_follow=not u.mg_follow
	u.reload=0.10 if u.mg_follow else mg_rng.randf_range(0.55,0.78)

func _traversable(u,p:Vector3)->bool:
	if p.y<0.26 or absf(p.y-u.pos.y)>1.35: return false
	var clearance:=1.15 if u.kind=="tank" else 0.33
	var above:=Vector3.UP*(clearance+0.33)
	return forts.trace(u.pos+above,p+above,clearance).is_empty()

func _move_unit(u,d:float,goal:Vector3,speed:float):
	u.vel=Vector3.ZERO
	var delta:Vector3=goal-u.pos
	delta.y=0.0
	if delta.length_squared()<1.0 or u.tracks<=0.0: return
	var facing:=atan2(delta.x,-delta.z)
	var turn:float=1.05 if u.kind=="tank" else 3.9
	u.heading=rotate_toward(u.heading,facing,turn*d)
	u.blocked=maxf(u.blocked-d,0.0)
	var amount:=speed*d
	if u.blocked>0.0: u.heading=rotate_toward(u.heading,facing,-turn*d*0.72)
	if u.suppressed>0 and u.kind=="rifle": amount*=0.36
	for diff:float in [0.0,0.86,-0.86,1.52,-1.52]:
		var course:float=u.heading+u.route_side*diff
		var dir:=Vector3(sin(course),0,-cos(course))
		var p:Vector3=u.pos+dir*amount
		p.y=terrain.height_at(p)
		if not _traversable(u,p): continue
		u.vel=(p-u.pos)/d
		u.pos=p
		if diff!=0.0:
			u.heading=course
			u.blocked=1.5
			if diff<0: u.route_side=-u.route_side
		return

func _remains(u,d:float):
	if u.burn_time<=0: return
	u.burn_time-=d
	u.smoke_time-=d
	if u.smoke_time<=0:
		u.smoke_time=0.26
		g.fx.smoke(u.pos+Vector3.UP*1.5,3.4,u.burn_time>9.0)
