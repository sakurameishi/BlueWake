extends RefCounted
# Movement orders are attached to real units. A route opens only when its
# starting point has fallen and is still connected to a beach or rear HQ.
const Theatre=preload("res://theatre.gd")
var l
var links:Array[Dictionary]=[]
var beaches:Array[Dictionary]=[]
var strips:Array[Dictionary]=[]
var march:={}
var staging:={}
var supplied:=[{},{}]
var axes:=[{},{}]
var distances:=[{},{}]
var next:=7.6
var wave:=0
var pending:=[]
# Armoured elements rotate independently of infantry numbers and render
# quality. Both initial beach groups and follow-up waves get mixed roles.
const ARMOUR:=[
	["chi_ha","ha_go","ta_se","chi_ha","tk94","ha_go","chi_ha","ta_se"],
	["sherman","sherman","sherman","pershing","m16","sherman","sherman","m16"]]
var _issued:=[0,0]

func _init(land):
	l=land
	if l.east:return
	strips=Theatre.fields(l.code)
	for f in strips:
		f.basis=Basis(Vector3.UP,-f.heading)
		f.center+=l.center
	for i in l.zones.size():links.append({})
	var routes:=Theatre.routes(l.code)
	var lines:=Theatre.lines(l.code)
	for i in routes.size():
		var a:int=routes[i][0]
		var b:int=routes[i][1]
		var path:=PackedVector3Array()
		for p:Vector2 in lines[i]:
			path.append(l.point(p.x,p.y))
		links[a][b]=path
		var back:=path.duplicate()
		back.reverse()
		links[b][a]=back
	for entry in Theatre.beaches(l.code):
		var direction:=Vector3(entry[1].x,0,entry[1].y).normalized()
		var p:Vector3=l.point(entry[0].x,entry[0].y)
		# Refine the beach edge after terrain grid interpolation.
		p.y=0
		for j in range(-90,92,2):
			if l.terrain.height_at(p+direction*j)>0.5:
				p+=direction*j
				break
		beaches.append({"edge":p,"inland":direction,"i":entry[2]})
	rebuild()

func _open(p:Vector3,kind:String)->bool:
	if p.y<0.55:return false
	if l.east and l.terrain.blocked(p):return false
	for f in strips:
		var off:Vector3=(p-f.center)*f.basis
		if absf(off.z)<f.half_length+24 and absf(off.x)<f.half_width+17:return false
	return l.forts.trace(p+Vector3.UP*0.5,p+Vector3.UP*2.6,0.42 if kind=="rifle" else 1.65).is_empty()

func place(kind:String,us:bool,p:Vector3,direction:Vector3,i:int,mg:=false):
	for j in 61:
		var candidate:=p+Vector3(cos(j*2.4),0,sin(j*2.4))*j*2.8
		candidate.y=l.terrain.height_at(candidate)
		if not _open(candidate,kind):continue
		var id:=""
		if kind=="tank":
			var occupied:=false
			for other in l._near(candidate,9):
				if not other.dead and other.kind in ["tank","aa"] and candidate.distance_squared_to(other.pos)<64.0:
					occupied=true
					break
			if occupied:continue
			var side:=int(us)
			id=vehicle_id(side) if l.east else ARMOUR[side][_issued[side]%ARMOUR[side].size()]
			_issued[side]+=1
		var u=l.spawn(kind,us,candidate,atan2(direction.x,-direction.z),mg,id)
		u.post=i
		return u
	return null

func vehicle_id(_side:int)->String:
	return ""

func land_unit(beach:Dictionary,kind:String,j:int,depth:float,across:float,mg:bool):
	var dir:Vector3=beach.inland
	var p:Vector3=beach.edge+dir*depth+dir.cross(Vector3.UP)*across
	var u=place(kind,true,p,dir,beach.i,mg)
	if u!=null:
		var turn:Vector3=beach.edge+dir*105+dir.cross(Vector3.UP)*across*0.55
		if depth<80 and turn.distance_to(l.zones[beach.i])>200:
			assign(u,beach.i,PackedVector3Array([p,turn,l.zones[beach.i]]))
	return u

# Small, irregular detachments. The shore normal and the actual road
# approaches determine the formation, not world-space grid coordinates.
func _offset(j:int,seed_id:int)->Vector2:
	var angle:=j*2.4+seed_id*1.73
	var radius:=4.1*sqrt(float(j)+0.5)
	return Vector2(cos(angle)*1.25,sin(angle))*radius

func _beach_detail(b:Dictionary,n:int,low:bool):
	var d:Vector3=b.inland
	var right:=d.cross(Vector3.UP)
	var count:=6 if low else 7
	var men:=8 if low else 12
	for s in count:
		var lane:float=(s-0.5*(count-1))*38.0
		var depth:=37.0+float((s*23+n*17)%39)
		for j in men:
			var delta:=_offset(j,s+n*7)
			land_unit(b,"rifle",j,depth+delta.y,lane+delta.x,j==1 and (not low or s%3!=2))
	# Two flanking screens near the coastal works and a deeper reserve
	# behind the central path. Keep the air-defense guns a minority.
	for s in 3:
		var across:=float(s-1)*107.0
		var depth:=214.0 if s==1 else 159.0+float((n*17+s*11)%23)
		for j in men:
			var delta:=_offset(j,n*3+s+21)
			var p:Vector3=b.edge+d*(depth+delta.y)+right*(across+delta.x)
			place("rifle",false,p,-d,b.i,j==2 and (not low or s!=1))

func _garrison(i:int,low:bool):
	var roads:=links[i].keys()
	for s in (1 if low else 2):
		var entry:int=roads[(i+s)%roads.size()]
		var path:PackedVector3Array=links[i][entry]
		var axis:=Vector3(path[1].x-path[0].x,0,path[1].z-path[0].z).normalized()
		var side:=axis.cross(Vector3.UP)
		var center:Vector3=l.zones[i]+axis*(46.0+12*s)+side*(-33.0 if s==0 else 36.0)
		for j in 8:
			var delta:=_offset(j,i+s*9)
			place("rifle",false,center+side*delta.x+axis*delta.y,axis,i,s==0 and j==2)

func deploy():
	var low:bool=not l.expanded
	# First wave ashore. The beach screen and the hill garrisons are
	# distinct groups. No US units begin on inland objectives.
	for n in beaches.size():
		var b:=beaches[n]
		var d:Vector3=b.inland
		var right:=d.cross(Vector3.UP)
		var at:Vector3=b.edge
		_beach_detail(b,n,low)
		for j in (([3,4,3] if low else [6,6,5])[n]):
			land_unit(b,"tank",j,33+29*(j/3),43.0*(j%3-1)+17.0*(j/3),j%3==1)
		place("tank",false,at+d*232-right*28,-d,b.i,n==1)
		if not low or n<2:l._add_battery(b.i,true,at+d*27-right*45)
		if not low and n==1:l._add_battery(b.i,true,at+d*28+right*54)
		var boat=l.spawn("landing",true,at-d*(185+17*n),atan2(d.x,-d.z))
		boat.post=b.i
		l.transports.append(boat)
		for j in (6 if low else 8):
			var passenger:Node3D=l.models.build("rifle",true,j==2)
			boat.model.add_child(passenger)
			passenger.position=Vector3(-0.57 if j%2==0 else 0.57,0.31,-3.69+floori(j/2.0)*1.78)
			boat.cargo.append(passenger)
	for i in l.zones.size():
		var at:Vector3=l.zones[i]
		_garrison(i,low)
		var count:=int(i in [1,2,3,5,8]) if low else 1+int(i==4)
		for j in count:
			place("tank",false,at+Vector3(43-82*j,0,39),Vector3.BACK,i,i%3==1)
	var sites:=Theatre.batteries(l.code)
	for j in sites.size():
		if low and j not in [0,2,4,6,8,10,11,13,15,17]:continue
		var p:Vector2=sites[j][0]
		l._add_battery(sites[j][1],false,l.point(p.x,p.y))

func rebuild():
	supplied=[{},{}]
	axes=[{},{}]
	distances=[{},{}]
	for team in 2:
		var us:=team==1
		var known:Dictionary=supplied[team]
		var attack:Dictionary=axes[team]
		var visit:=[]
		if us:
			for n in beaches.size():
				var i:int=beaches[n].i
				if l.owners[i]:
					if not known.has(i):visit.append(i)
					known[i]=true
				else:
					if not attack.has(i):attack[i]=[]
					attack[i].append(-n-1)
		elif not l.owners[8]:
			known[8]=true
			visit.append(8)
		for i in visit:
			for j in links[i]:
				if known.has(j):continue
				if l.owners[j]==us:
					known[j]=true
					visit.append(j)
				else:
					if not attack.has(j):attack[j]=[]
					attack[j].append(i)

		# A captured cul-de-sac must send its surplus back out through
		# friendly junctions. Breadth first distances prevent patrol loops.
		var steps:Dictionary=distances[team]
		var queue:=[]
		for j in attack:
			for i in attack[j]:
				if i<0 or steps.has(i):continue
				steps[i]=0
				queue.append(i)
		for i in queue:
			for j in links[i]:
				if not known.has(j) or steps.has(j):continue
				steps[j]=steps[i]+1
				queue.append(j)

func assign(u,i:int,road:PackedVector3Array,from:=-1,first:=1):
	u.post=i
	var offset:=float((u.serial*19)%47-23)
	if l.east:offset*=0.18 if l.code=="berlin" else 0.55
	march[u.serial]={"path":road,"leg":first,"from":from,"offset":offset}

# Match the live collision queries. A low obstruction can screen the legs
# without preventing rifle fire, a high wall offers full concealment.
func _shelter(a:Vector3,p:Vector3,enemy:Vector3,tank:bool)->int:
	var pad:=1.15 if tank else 0.33
	var rise:=Vector3.UP*(pad+0.33)
	p.y=l.terrain.height_at(p)
	var mid:float=l.terrain.height_at(a.lerp(p,0.5))
	if l.east and (l.terrain.blocked(p) or l.terrain.blocked(a.lerp(p,0.5))):return -1
	if minf(mid,p.y)<0.26 or maxf(absf(a.y-mid),absf(mid-p.y))>2.6:return -1
	if not l.forts.trace(a+rise,p+rise,pad).is_empty():return -1
	var eye:=p+Vector3.UP*(1.7 if tank else 1.03)
	if not l.trace(eye,enemy,0.0,false).is_empty():return 2
	if not l.trace(p+Vector3.UP*0.43,enemy,0.0,false).is_empty():return 1
	return 0

var _protection=preload("res://ground_contact.gd").Shelters.new()

func drive(u,d:float):
	var i:int=u.post
	if i<0:return
	var target:Vector3=l.zones[i]
	var tank:bool=u.kind=="tank"
	var route:Dictionary=march.get(u.serial,{})
	var traveling:=not route.is_empty()
	if traveling:
		var path:PackedVector3Array=route.path
		var j:int=route.leg
		var threshold:=44.0
		if l.east:threshold=9.5 if l.code=="berlin" else 21.0
		if j<path.size()-1 and u.pos.distance_squared_to(path[j])<threshold*threshold:
			j+=1
			route.leg=j
			if route.from>=0:
				var key:=Vector3i(route.from,i,int(u.us))
				staging[key]=maxi(staging.get(key,0),j-1)
		if j<path.size()-1:
			var side:Vector3=(path[j]-path[j-1]).cross(Vector3.UP).normalized()
			target=path[j]+side*route.offset
		else:
			var stop:float=l.radius()*0.89 if l.east else 165.0
			if u.pos.distance_squared_to(target)<stop*stop:
				march.erase(u.serial)
				traveling=false
	if not traveling:
		if u.friendly and l.orders[i].has(u.kind):target=l.orders[i][u.kind].at
		var angle:float=u.serial*2.4
		if l.east:target=l.front.destination(u,i)
		else:target+=Vector3(cos(angle),0,sin(angle))*((59 if tank else 31)+8*(u.serial%5))
		for f in strips:
			var local:Vector3=(target-f.center)*f.basis
			if absf(local.z)<f.half_length+30 and absf(local.x)<f.half_width+21:
				local.x=(f.half_width+21)*signf(local.x+0.001)
				target=f.center+f.basis*local
	target.y=u.pos.y
	var c=u.encounter
	var active:bool=c.alert(l.clock)
	if active or c.phase!="march":
		var acquired:bool=u.target!=null and not u.target.dead
		var guarding:bool=not traveling and l.owners[i]==u.us and not (u.friendly and l.orders[i].has(u.kind))
		if l.east:guarding=not traveling and l.front.guarding(u,i)
		c.decide(l.clock,u.serial,u.pos,target,tank,u.reload,acquired,_shelter,guarding,tank and u.spec.aa)
		if active:
			if not tank:c.use_cover(l.clock,u.serial,u.pos,l.forts.sites,_protection,_shelter)
			if c.holding(u.pos):
				u.vel=Vector3.ZERO
				return
			target=c.goal
			target.y=u.pos.y
	if not tank:
		if c.pinned(l.clock):
			u.vel=Vector3.ZERO
			return
		if not active and traveling and target.distance_squared_to(u.pos)>12.*12.:
			target=c.spread(u.pos,target)
	var distance:float=target.distance_squared_to(u.pos)
	var stop_sq:=1.6 if active else 81.0
	if l.east and traveling:stop_sq=3.0
	if distance<stop_sq or u.tracks<=0:
		u.vel=Vector3.ZERO
		return
	var speed:=5.5 if tank else 2.6
	if distance>180*180:speed=12.0 if tank else 6.8
	if active:speed=4.6 if tank else 4.1
	if tank and u.armor!=null:
		speed=minf(speed,u.spec.speed)*u.armor.speed_factor()
		if speed<0.01 or u.repairing:
			u.vel=Vector3.ZERO
			return
	var pieces:=ceili(d*speed/1.5)
	for k in pieces:l._move_unit(u,d/pieces,target,speed)

# Hold a small garrison. Once a column has physically secured a junction,
# its surplus troops are free to take the next road in either direction.
func _release(us:bool,i:int,available:Array):
	var outgoing:=[]
	var team:=int(us)
	for j in axes[team]:
		if i in axes[team][j]:outgoing.append(j)
	if outgoing.is_empty() and (us or l.owners.count(true)>3):
		var steps:Dictionary=distances[team]
		for j in links[i]:
			if steps.has(j) and steps[j]<steps.get(i,0):outgoing.append(j)
	if outgoing.is_empty():return
	var leave:=8 if l.expanded else 6
	var danger:int=(l.strength_jp if us else l.strength_us)[i]
	leave+=mini(danger,14)
	if axes[1-team].has(i):leave+=2 if us else 10
	var sent:=0
	for u in available:
		if u.post!=i or u.us!=us or march.has(u.serial):continue
		if u.pos.distance_squared_to(l.zones[i])>180*180:continue
		if u.friendly and l.orders[i].has(u.kind) and not l.orders[i][u.kind].arrived:continue
		if leave>0 and u.kind=="rifle":
			leave-=1
			continue
		var j:int=outgoing[(sent+wave)%outgoing.size()]
		assign(u,j,links[i][j],i)
		sent+=1

func _rear(i:int,us:bool)->int:
	if us:
		for n in beaches.size():
			if beaches[n].i==i:return -n-1
	# Choose the HQ side of the road when reinforcing a friendly post.
	for j in links[i]:
		if supplied[int(us)].has(j) and (j<i if us else j>i):return j
	for j in links[i]:
		if supplied[int(us)].has(j):return j
	return i

func _bring(us:bool,i:int,from:int,kind:String,j:int):
	var mg:bool=(wave+j)%(10 if kind=="rifle" else 5)==0
	var lateral:=float((wave*17+j*13)%43-21)
	if from<0:return land_unit(beaches[-from-1],kind,j,13+j*3,lateral,mg)
	var road:PackedVector3Array
	var start:=0
	var dispatch:Vector3
	var dir:Vector3
	if from!=i:
		road=links[from][i]
		# Follow-up columns can assemble at a waypoint actually reached by
		# our vanguard, never in the capture circle or on top of opposition.
		start=staging.get(Vector3i(from,i,int(us)),0)
		while start>0:
			var clear:=road[start].distance_to(road[-1])>265
			if clear:
				for v in l._near(road[start],175):
					if not v.dead and v.us!=us and v.pos.distance_squared_to(road[start])<175*175:
						clear=false
						break
			if clear:break
			start-=1
		dir=(road[start+1]-road[start]).normalized()
		dispatch=road[start]+dir*(minf(122,road[0].distance_to(road[1])*0.65) if start==0 else -27.0)
	else:
		# A final reserve leaves the reverse slope of the last stronghold.
		var fallback:=Vector3.FORWARD if l.code=="iwo" else Vector3.BACK
		dir=-fallback
		dispatch=l.zones[i]-dir*190
	var p:=dispatch+dir.cross(Vector3.UP)*lateral-dir*j*4
	var u=place(kind,us,p,dir,i,mg)
	if u!=null and not road.is_empty():assign(u,i,road,from,start+1)
	return u

# Reserve the full wave when the front is evaluated. Build the individual
# models and check their routes at arrival, one per 60 Hz frame. Fronts
# alternate so an attack on one beach cannot starve another of replacements.
func arrive(d:float):
	for turn in mini(pending.size(),maxi(1,roundi(d*60))):
		var batch:Dictionary=pending.pop_front()
		var u=_bring(batch.us,batch.i,batch.origin,batch.kind,batch.sent)
		if u!=null and batch.sent==0:l.wave_total+=1
		batch.sent+=1
		if batch.sent<batch.count:pending.append(batch)

func regroup():
	if not pending.is_empty():return
	next=l.clock+9.0
	wave+=1
	rebuild()
	for k:Vector3i in staging.keys():
		if not supplied[k.z].has(k.x):staging.erase(k)
	var available:=[]
	var totals:=[0,0,0,0]
	for u in l.units:
		if u==l.driver or u.dead or u.kind not in ["rifle","tank"] or u.post<0:continue
		totals[int(u.us)*2+int(u.kind=="tank")]+=1
		if u.tracks>0 and u.turret>0:available.append(u)
	for team in 2:
		for i in supplied[team]:_release(team==1,i,available)
	var counts:=[]
	for i in l.zones.size():counts.append([0,0,0,0])
	for u in available:counts[u.post][int(u.us)*2+int(u.kind=="tank")]+=1
	for n in l.zones.size():
		var i:int=(wave+n)%l.zones.size()
		var exposed:bool=axes[0].has(i) or axes[1].has(i)
		if not exposed:continue
		var backed:bool=l.clock<l.support_until[i] or l.clock<l.rally_until[i]
		var attack:bool=int((l.clock+51*i)/210.0)%3!=2
		if l.clock-l.last_change[i]<105:attack=not l.owners[i]
		if backed:attack=not l.g.japanese
		for team in 2:
			var us:=team==1
			var from:int
			if axes[team].has(i):
				var roads:Array=axes[team][i]
				from=roads[wave%roads.size()]
			elif supplied[team].has(i):from=_rear(i,us)
			else:continue
			var advantage:=1 if us==attack else -1
			if backed:advantage*=2
			if us and l.clock>750:advantage+=1
			if us and not l.owners[i]:advantage+=1
			if not us and l.owners[i] and backed:advantage-=1
			var target:=(62+20*advantage if l.expanded else 36+12*advantage)
			var armor:=maxi(0,(4 if l.expanded else 2)+advantage)
			for k in 2:
				var slot:=team*2+k
				var limit:int=([252,13,264,17] if l.expanded else [144,8,156,10])[slot]
				if l.clock>=900:
					var adjustment:int=([28,2] if l.expanded else [18,1])[k]
					limit+=adjustment if us else -adjustment
				var need:int=mini((target if k==0 else armor)-counts[i][slot],limit-totals[slot])
				var count:=mini(need,(12 if l.expanded else 8) if k==0 else 1)
				if count<=0:continue
				pending.append({"us":us,"i":i,"origin":from,"kind":"rifle" if k==0 else "tank","sent":0,"count":count})
				totals[slot]+=count
