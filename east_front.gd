extends "res://island_front.gd"
## Overland columns follow a surveyed street graph. A sector can receive
## reserves only while linked to its own map edge, and the crossing into
## Berlin remains a bottleneck until the bridgehead has actually fallen.
const East=preload("res://east_layout.gd")
const Armor=preload("res://armor.gd")
const ORDERS:={"cover":"掩护","capture":"夺点","flank":"侧击"}
const LIFE:=150.0
var _names:Array
var _urban:=false
var _needs:=3
var _squad_size:=12
var _goal_cache:={}
var _active:={}
var _next_wave:=32.0
var _heavy:=[0,0]

func _open(p:Vector3,kind:String)->bool:
	if _urban:
		var gap:=6.0 if kind=="tank" else 3.5
		for u in l.field_guns:
			if p.distance_squared_to(u.pos)<gap*gap:return false
	return super._open(p,kind)

func _init(land):
	super(land)
	_urban=l.code=="berlin"
	_names=East.names(l.code)
	_needs=4 if _urban else 3
	_squad_size=12 if l.expanded else 8
	for i in l.zones.size():links.append({})
	var routes:Array=East.routes(l.code)
	var lines:Array=East.lines(l.code)
	for k in routes.size():
		var a:int=routes[k][0]
		var b:int=routes[k][1]
		var path:=PackedVector3Array()
		for p:Vector2 in lines[k]:
			path.append(l.point(p.x,p.y))
		links[a][b]=path
		var back:=path.duplicate()
		back.reverse()
		links[b][a]=back
	rebuild()

func vehicle_id(side:int)->String:
	# Infantry tanks and assault guns support rather than replace the
	# medium companies. Count surviving heavies, not the number issued.
	var slot:int=[0,0,2,0,1,0,2,0,0,1,2,0][_issued[side]%12]
	if slot==1:
		if _heavy[side]>=(2 if l.expanded else 1):slot=0
		else:_heavy[side]+=1
	return Armor.EAST_ROSTERS[1-side][slot]

func rebuild():
	supplied=[{},{}]
	axes=[{},{}]
	for t in 2:
		var start:=0 if t==1 else 8
		var queue:=[start]
		var known:Dictionary=supplied[t]
		var forward:Dictionary=axes[t]
		known[start]=true
		for i in queue:
			for j in links[i]:
				if known.has(j):continue
				if not l.neutral(j) and l.owners[j]==(t==1):
					known[j]=true
					queue.append(j)
				elif j!=0 and j!=8:
					if not forward.has(j):forward[j]=[]
					forward[j].append(i)

# Each packet is placed beside its own route, never in the river or
# inside a house. A portion of the garrison starts behind the first line.
func _deploy_group(us:bool,from:int,to:int,n:int,armor:bool):
	var path:PackedVector3Array=links[from][to]
	var dir:Vector3=path[1]-path[0]
	dir.y=0
	dir=dir.normalized()
	var across:=dir.cross(Vector3.UP)
	var spread:=0.58 if _urban else 1.0
	var anchor:=path[0]+spread*(across*(float((n*17)%7-3)*12.0)+dir*(float((n*31)%9-4)*9.0))
	var first:=1
	# Reconnaissance elements have already followed the highway and canal
	# tracks. Place them short of the capture circles, approaching on the
	# correct leg of the road instead of starting the lowlands in silence.
	if not _urban and n<2:
		first=path.size()-1
		var behind:=145.0 if armor else 106.0
		while first>1 and path[first].distance_to(path[first-1])<behind:
			behind-=path[first].distance_to(path[first-1])
			first-=1
		dir=path[first]-path[first-1]
		dir.y=0
		dir=dir.normalized()
		across=dir.cross(Vector3.UP)
		anchor=path[first]-dir*behind
	if armor:anchor+=across*(10.0 if n%2==0 else -10.0)
	for j in (1 if armor else _squad_size):
		var offset:=_offset(j,n)
		var p:=anchor+across*offset.x+dir*offset.y
		var u=place("tank" if armor else "rifle",us,p,dir,from,not armor and j==2)
		if u==null:continue
		if n%3!=2 and (to in [2,3] or (from==0 and to==1)):
			assign(u,to,path,from,first)
		else:
			_goal_cache[u.serial]={"post":from,"mode":"","p":u.pos}

func deploy():
	for station in East.at_sites(l.code):
		var at:Vector2=station[1]
		var axis:Vector2=station[2]-at
		var piece=l.spawn("at",station[0],l.point(at.x,at.y),atan2(axis.x,-axis.y))
		# Sector fire missions can suppress the crew. Orders, ownership and
		# the mobile replacement pool never count a fixed gun as a rifleman.
		piece.post=l._nearest(piece.pos)
		# The two forward guns are already laid on the crossing. Stagger
		# the next pairs equally; spawn order gives neither side a head start.
		piece.reload=0.8+float(piece.serial%3)*0.52
		l.field_guns.append(piece)
	for us in [true,false]:
		var lanes:Array
		if _urban:
			lanes=[[1,2],[0,1],[1,2],[0,1],[1,2]] if us else [[3,2],[4,2],[6,3],[5,4],[7,6],[8,7]]
		else:
			lanes=[[0,2],[1,3],[1,2],[0,1],[1,3]] if us else [[4,2],[4,3],[5,3],[6,4],[7,5],[8,6]]
		for n in (21 if l.expanded else 18):
			var pair:Array=lanes[n%lanes.size()]
			_deploy_group(us,pair[0],pair[1],n,false)
		for n in (12 if l.expanded else 8):
			var pair:Array=lanes[n%lanes.size()]
			_deploy_group(us,pair[0],pair[1],n,true)

func order_name(i:int)->String:
	var order:Dictionary=l.orders[i].get("task",{})
	return ORDERS[order.kind] if not order.is_empty() and order.expires>l.clock else ""

func _mode(i:int,us:bool)->String:
	if us==l.g.japanese or order_name(i)=="":return ""
	return l.orders[i].task.kind

func guarding(u,i:int)->bool:
	var kind:=_mode(i,u.us)
	return kind=="cover" or (kind=="" and not l.neutral(i) and l.owners[i]==u.us)

func destination(u,i:int)->Vector3:
	var kind:=_mode(i,u.us)
	var cached:Dictionary=_goal_cache.get(u.serial,{})
	var token:float=l.orders[i].task.issued if kind!="" else -1
	if not cached.is_empty() and cached.post==i and cached.mode==kind and cached.get("token",-1)==token:
		return cached.p
	var angle:float=u.serial*2.4
	var dist:float=l.radius()*(0.18+float(u.serial%7)*0.086)
	var base:Vector3=l.zones[i]
	var side:=Vector3(cos(angle),0,sin(angle))
	if kind!="":
		var order:Dictionary=l.orders[i].task
		var line:Vector3=order.axis
		var wing:=line.cross(Vector3.UP)
		if kind=="cover":
			base=order.at-line*(28 if u.kind=="rifle" else 44)
			side=wing*(1 if u.serial%2 else -1)
			dist*=0.7
		elif kind=="flank":
			base+=wing*order.sign_x*l.radius()*0.54
			dist*=0.41
		elif kind=="capture":dist*=0.55
	var goal:Vector3=l.zones[i]
	for j in 5:
		var p:Vector3=base+side*dist
		p.y=l.terrain.height_at(p)
		if _open(p,u.kind):
			goal=p
			break
		side=side.rotated(Vector3.UP,1.57)
		dist*=0.75
	_goal_cache[u.serial]={"post":i,"mode":kind,"token":token,"p":goal}
	return goal

func command(kind:String,at:Vector3)->bool:
	if l.phase>=l.zones.size() or l.g.f.mission_failed:return false
	if kind=="infantry":kind="capture"
	if kind=="armor":kind="flank"
	if kind!="fire" and not ORDERS.has(kind):return false
	at.y=l.terrain.height_at(at)
	if at.y<0.3 or l.terrain.blocked(at):
		l.g.ops.radio("指挥所  /  请标定陆上位置。")
		return false
	var i:int=l._nearest(at)
	if kind=="fire":
		if l.fire_cd>0:
			l.g.ops.radio("炮兵  /  正在装填。")
			return false
		l.fire_cd=45
		var sign_x:=1 if not l.g.japanese else -1
		for j in 4:
			var p:=at+Vector3([0,-9,8,3][j],0,[0,5,9,-7][j])
			p.y=l.terrain.height_at(p)
			l.barrages.append({"time":1.9+j*0.64,"p":p,"offset":Vector3(127*sign_x,195,86*sign_x)})
		l.g.ops.radio("炮兵  /  四发急射，约五秒后落弹，注意避让！")
	else:
		if i==0 or i==8:
			l.g.ops.radio("指挥所  /  后方基地不参与争夺，请标定前线。")
			return false
		var us:bool=not l.g.japanese
		var line:Vector3=l.zones[i]-l.zones[0 if us else 8]
		line.y=0
		line=line.normalized()
		var lateral:float=(at-l.zones[i]).dot(line.cross(Vector3.UP))
		var marker:Vector3=at if at.distance_squared_to(l.zones[i])<l.radius()*l.radius() else l.zones[i]
		l.orders[i]={"task":{"kind":kind,"axis":line,"at":marker,"sign_x":1 if lateral>=0 else -1,"issued":l.clock,"expires":l.clock+LIFE}}
		_active[i]=l.clock
		l.destinations["task_"+str(i)]=marker
		l.phase=i
		l._next_call=l.clock+33.0
		next=minf(next,l.clock+0.25)
		l.g.ops.radio(_names[i]+"  /  "+ORDERS[kind]+"命令已下达，沿补给线调动。")
	l.ordered[kind]=true
	l.designations+=1
	l.g.ambience.command_pending=true
	return true

# Route through friendly junctions to the next exposed post. A flank
# order favours an alternate entrance, but cannot skip a lost bridge.
func _route(team:int,start:int,goal:int,flank:bool)->Array:
	if start==goal:return [start]
	var frontier:=[start]
	var paths:={start:[start]}
	var costs:={start:0.0}
	var seen:={}
	while not frontier.is_empty():
		var index:=0
		for n in frontier.size():
			if costs[frontier[n]]<costs[frontier[index]]:index=n
		var i:int=frontier.pop_at(index)
		if i==goal:return paths[i]
		seen[i]=true
		for j in links[i]:
			if seen.has(j):continue
			if j!=goal and not supplied[team].has(j):continue
			var cost:float=costs[i]+l.zones[i].distance_to(l.zones[j])
			if flank and j==goal:
				var order:Dictionary=l.orders[goal].task
				var delta:Vector3=l.zones[i]-l.zones[j]
				var wing:Vector3=order.axis.cross(Vector3.UP)*order.sign_x
				cost+=640*(1.0-delta.normalized().dot(wing))
			if costs.get(j,INF)<=cost:continue
			costs[j]=cost
			paths[j]=paths[i]+[j]
			if not frontier.has(j):frontier.append(j)
	return []

func _priority(team:int)->int:
	var us:=team==1
	var primary:=-1
	var best:=-INF
	for i in axes[team]:
		var score:float=4.0 if l.neutral(i) else 0.0
		if i==7 and _urban:score+=12
		if l.clock-l.last_change[i]<112:score+=6
		if l.key_posts().has(i):score+=4
		if us!=l.g.japanese and l.support_until[i]>l.clock:score+=5
		score+=float(posmod(i*7+wave/3,5))
		if score>best:
			best=score
			primary=i
	if us!=l.g.japanese:
		var stamp:=-INF
		for i in _active:
			if _active[i]<=stamp:continue
			stamp=_active[i]
			if supplied[team].has(i) or axes[team].has(i):
				primary=i
			else:
				var distance:=INF
				for j in axes[team]:
					var d:float=l.zones[j].distance_squared_to(l.zones[i])
					if d<distance:
						distance=d
						primary=j
	return primary

func _release_group(team:int,from:int,to:int,group:Array):
	if group.is_empty() or from==to:return
	var us:=team==1
	var intent:=_mode(to,us)
	var path:=_route(team,from,to,intent=="flank")
	if path.size()<2:return
	var leave:=8 if l.expanded else 5
	var threatened:bool=axes[1-team].has(from)
	if threatened:leave+=6
	if _mode(from,us)!="":leave+=12
	if not us and from==7 and _urban:leave+=11
	if from==0 or from==8:leave=0
	var tanks:=int(threatened)
	var sent:=0
	var tank_wave:=0
	var max_foot:=_squad_size*(2 if intent!="" else 1)
	for u in group:
		if u.kind=="rifle":
			if leave>0:
				leave-=1
				continue
			if sent>=max_foot:continue
			sent+=1
		else:
			if tanks>0:
				tanks-=1
				continue
			if tank_wave>=(2 if intent!="" else 1):continue
			tank_wave+=1
		_goal_cache.erase(u.serial)
		assign(u,path[1],links[from][path[1]],from)

func regroup():
	if not pending.is_empty():return
	wave+=1
	next=l.clock+11.0
	rebuild()
	for i in _active.keys():
		if order_name(i).is_empty():
			_active.erase(i)
			l.destinations.erase("task_"+str(i))
	var groups:=[{},{}]
	var totals:=[[0,0],[0,0]]
	_heavy=[0,0]
	for u in l.units:
		if u.dead or u==l.driver or u.post<0 or u.kind=="at":continue
		var team:=int(u.us)
		totals[team][int(u.kind=="tank")]+=1
		if u.vehicle in ["is2","panther"]:_heavy[team]+=1
		if u.tracks<=0 or u.turret<=0 or march.has(u.serial):continue
		if not groups[team].has(u.post):groups[team][u.post]=[]
		groups[team][u.post].append(u)
	var depleted:=false
	for team in 2:
		var primary:=_priority(team)
		var candidates:Array=axes[team].keys()
		if primary<0:continue
		for i in groups[team]:
			if not supplied[team].has(i):continue
			var to:=primary
			if not candidates.is_empty() and (i+wave)%3==0:
				to=candidates[(i+wave/3)%candidates.size()]
			_release_group(team,i,to,groups[team][i])
		if l.clock<_next_wave:continue
		var rear:=0 if team==1 else 8
		var path:=_route(team,rear,primary,false)
		if path.size()<2:continue
		# Forward assembly is possible only at a connected, quiet post.
		# Otherwise replacements march from deeper behind the line.
		for k in range(path.size()-2,0,-1):
			var candidate:int=path[k]
			var safe:bool=l.clock-l.last_change[candidate]>62
			if safe:
				for enemy in l._near(l.zones[candidate],175,2-team):
					if not enemy.dead and enemy.pos.distance_squared_to(l.zones[candidate])<175*175:
						safe=false
						break
			if safe:
				rear=candidate
				path=path.slice(k)
				break
		for type in 2:
			var cap:int=([252,12] if l.expanded else [144,8])[type]
			var gap:int=cap-totals[team][type]
			var squads:=2
			if type==0 and gap>4*_squad_size:
				depleted=true
				squads=5 if gap>8*_squad_size else 4
			var need:int=mini((squads*_squad_size if type==0 else 1),gap)
			if need>0:
				pending.append({"us":team==1,"i":path[1],"origin":rear,"kind":"rifle" if type==0 else "tank","sent":0,"count":need})
	if l.clock>=_next_wave:_next_wave=l.clock+(19.0 if depleted else 31.0)
	for id in _goal_cache.keys():
		if not l._last_tick.has(id):_goal_cache.erase(id)

func _bring(us:bool,i:int,from:int,kind:String,j:int):
	if not supplied[int(us)].has(from):return null
	var path:PackedVector3Array=links[from][i]
	var dir:Vector3=(path[1]-path[0]).normalized()
	var delta:=_offset(j,wave)
	var at:=path[0]+dir.cross(Vector3.UP)*delta.x+dir*(delta.y-16.0)
	var u=place(kind,us,at,dir,from,kind=="rifle" and j%_squad_size==2)
	if u!=null:assign(u,i,path,from)
	return u

func dispatch():
	var i:=_priority(int(not l.g.japanese))
	if i<0 or i==l.phase:return
	l.phase=i
	l.g.ops.radio(_names[i]+"  /  "+action_text())

func _secure(i:int)->bool:
	# Ownership changes slowly. A counterattack that already has local
	# superiority denies consolidation immediately, before the flag flips.
	return l.owners[i] and not l.neutral(i) and l.strength_us[i]>=l.strength_jp[i]

func _secure_count()->int:
	var n:=0
	for i in l.key_posts():
		if _secure(i):n+=1
	return n

func _breakthrough()->bool:
	return (not _urban or _secure(7)) and _secure_count()>=_needs

func progress(d:float):
	var secured:=_breakthrough()
	var changed:=false
	for i in range(1,8):
		var diff:int=l.strength_us[i]-l.strength_jp[i]
		if diff==0:continue
		var us:=diff>0
		var gain:=clampf(0.47+0.052*absf(diff),0.52,1.18)
		if us!=l.g.japanese:
			if l.support_until[i]>l.clock:gain+=0.24
			if _mode(i,us)=="capture":gain+=0.18
			if l.driver!=null and not l.driver.dead and l.driver.pos.distance_squared_to(l.zones[i])<l.radius()*l.radius():gain+=0.30
		l.control[i]=clampf(l.control[i]+signi(diff)*gain*d/l.CAPTURE,0.0,1.0)
		if not l.neutral(i) and l.owners[i]==us:continue
		if l.control[i]!=(1.0 if us else 0.0):continue
		changed=true
		l._neutral.erase(i)
		l.owners[i]=us
		l.results[i]="taken" if us!=l.g.japanese else "lost"
		l.last_change[i]=l.clock
		l.post_flips[i]+=1
		l.flips+=1
		l.g.ops.radio(_names[i]+("已控制，警戒反扑。" if us!=l.g.japanese else "落入敌手，准备反击！"))
	if changed:
		rebuild()
		next=minf(next,l.clock+1)
	if secured and _breakthrough():l.hold_time+=d
	else:
		if l.hold_time>0:
			l.g.ops.radio("前线  /  德军反扑占优，苏军稳固计时归零。")
		l.hold_time=0.0
	if l.hold_time>=l.SECURE:l._finish(true)
	elif l.clock>=l.LIMIT:l._finish(false)

func objective()->String:
	if l.phase>=l.zones.size():return "苏军突破防线" if l.hold_time>=l.SECURE else "德军守住防线"
	if _breakthrough():
		return ("进圈压过苏军" if l.g.japanese else "巩固阵地")+"  ·  %d 秒"%ceili(l.SECURE-l.hold_time)
	var t:=ceili(maxf(0.0,l.LIMIT-l.clock))
	var name:String=_names[l.phase]
	if _urban and not _secure(7) and _secure_count()>=3:name=_names[7]
	return "%s  ·  苏军稳固 %d/%d  %02d:%02d"%[name,_secure_count(),_needs,t/60,t%60]

func rule_text()->String:
	var objective_text:="国会大厦及另3点" if _urban else "5点中3点"
	return "限32分，苏军连守"+objective_text+"90秒。必要点德军占优即重计。"

func action_text()->String:
	if l.phase>=l.zones.size():return objective()
	if _urban and not l.owners[7] and l.controlled(true)>=3:
		return "守住国会大厦，切断广场增援。" if l.g.japanese else "突破广场防线，夺取国会大厦。"
	if _breakthrough() or (l.controlled(true)>=_needs and (not _urban or l.owners[7])):
		return "必要据点圈内德军占优，计时即归零。"
	if not order_name(l.phase).is_empty():return order_name(l.phase)+"命令执行中，炮兵可帮助打开缺口。"
	if l.neutral(l.phase):return "争夺中，护送步兵进入控制圈。"
	return "掩护步兵反击，切断敌方增援。" if l.g.japanese else "循路突进，掩护步兵控制路口。"
