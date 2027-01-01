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
# Armoured elements rotate independently of infantry numbers and render
# quality. Both initial beach groups and follow-up waves get mixed roles.
const ARMOUR:=[
	["chi_ha","ha_go","ta_se","chi_ha","tk94","ha_go","chi_ha","ta_se"],
	["sherman","sherman","sherman","pershing","m16","sherman","sherman","m16"]]
var _issued:=[0,0]

func _init(land):
	l=land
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
			id=ARMOUR[side][_issued[side]%ARMOUR[side].size()]
			_issued[side]+=1
		var u=l.spawn(kind,us,candidate,atan2(direction.x,-direction.z),mg,id)
		u.post=i
		return u
	return null

func land_unit(beach:Dictionary,kind:String,j:int,depth:float,across:float,mg:bool):
	var dir:Vector3=beach.inland
	var p:Vector3=beach.edge+dir*depth+dir.cross(Vector3.UP)*across
	var u=place(kind,true,p,dir,beach.i,mg)
	if u!=null:
		var turn:Vector3=beach.edge+dir*105
		if depth<80 and turn.distance_to(l.zones[beach.i])>200:
			assign(u,beach.i,PackedVector3Array([p,turn,l.zones[beach.i]]))
	return u

func deploy():
	var low:bool=not l.expanded
	# First wave ashore. The beach screen and the hill garrisons are
	# distinct groups. No US units begin on inland objectives.
	for n in beaches.size():
		var b:=beaches[n]
		var d:Vector3=b.inland
		var right:=d.cross(Vector3.UP)
		var at:Vector3=b.edge
		for j in (24 if low else 42):
			land_unit(b,"rifle",j,29+15*(j/7),24.0*(j%7-3)+2.0*(j/7),j%6==1)
		for j in (([3,4,3] if low else [6,6,5])[n]):
			land_unit(b,"tank",j,33+29*(j/3),43.0*(j%3-1)+17.0*(j/3),j%3==1)
		for j in (6 if low else 12):
			place("rifle",false,at+d*(188+13*(j/6))+right*(28.0*(j%6)-70),-d,b.i,j%6==2)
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
		for j in (6 if low else 10):
			var radial:=Vector3(cos(2.4*j+i),0,sin(2.4*j+i))
			place("rifle",false,at+radial*(40+13*(j%5)),-radial,i,j%6==2)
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
	march[u.serial]={"path":road,"leg":first,"from":from,"offset":float((u.serial*19)%47-23)}

# Match the live collision queries. A low obstruction can screen the legs
# without preventing rifle fire, a high wall offers full concealment.
func _shelter(a:Vector3,p:Vector3,enemy:Vector3,tank:bool)->int:
	var pad:=1.15 if tank else 0.33
	var rise:=Vector3.UP*(pad+0.33)
	p.y=l.terrain.height_at(p)
	var mid:float=l.terrain.height_at(a.lerp(p,0.5))
	if minf(mid,p.y)<0.26 or maxf(absf(a.y-mid),absf(mid-p.y))>2.6:return -1
	if not l.forts.trace(a+rise,p+rise,pad).is_empty():return -1
	var eye:=p+Vector3.UP*(1.7 if tank else 1.03)
	if not l.trace(eye,enemy,0.0,false).is_empty():return 2
	if not l.trace(p+Vector3.UP*0.43,enemy,0.0,false).is_empty():return 1
	return 0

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
		if j<path.size()-1 and u.pos.distance_squared_to(path[j])<44*44:
			j+=1
			route.leg=j
			if route.from>=0:
				var key:=Vector3i(route.from,i,int(u.us))
				staging[key]=maxi(staging.get(key,0),j-1)
		if j<path.size()-1:
			var side:Vector3=(path[j]-path[j-1]).cross(Vector3.UP).normalized()
			target=path[j]+side*route.offset
		else:
			if u.pos.distance_squared_to(target)<165*165:
				march.erase(u.serial)
				traveling=false
	if not traveling:
		if u.friendly and l.orders[i].has(u.kind):target=l.orders[i][u.kind].at
		var angle:float=u.serial*2.4
		target+=Vector3(cos(angle),0,sin(angle))*((59 if tank else 31)+8*(u.serial%5))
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
		c.decide(l.clock,u.serial,u.pos,target,tank,u.reload,acquired,_shelter,guarding,tank and u.spec.aa)
		if active:
			if c.holding(u.pos):
				u.vel=Vector3.ZERO
				return
			target=c.goal
			target.y=u.pos.y
	var distance:float=target.distance_squared_to(u.pos)
	if distance<(1.6 if active else 81.0) or u.tracks<=0:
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
	var leave:=4 if l.expanded else 3
	var danger:int=(l.strength_jp if us else l.strength_us)[i]
	leave+=mini(danger,7)
	if axes[1-team].has(i):leave+=1 if us else 5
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
	var mg:bool=(wave+j)%5==0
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

func regroup():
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
			var target:=(31+10*advantage if l.expanded else 18+6*advantage)
			var armor:=maxi(0,(4 if l.expanded else 2)+advantage)
			var arrivals:=0
			for k in 2:
				var slot:=team*2+k
				var limit:int=([126,13,132,17] if l.expanded else [72,8,78,10])[slot]
				if l.clock>=900:
					var adjustment:int=([14,2] if l.expanded else [9,1])[k]
					limit+=adjustment if us else -adjustment
				var need:int=mini((target if k==0 else armor)-counts[i][slot],limit-totals[slot])
				for j in mini(need, (7 if l.expanded else 4) if k==0 else 1):
					var u=_bring(us,i,from,"rifle" if k==0 else "tank",j)
					if u!=null:
						arrivals+=1
						totals[slot]+=1
			if arrivals>0:l.wave_total+=1
