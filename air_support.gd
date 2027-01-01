extends RefCounted
# Per-airframe attack director. Positions, velocity and the aircraft bank
# are integrated by Wingman/Bandit. Only Combat advances or resolves rounds.
const G:=9.81
const BULLET:=705.0
var left:=2
var done:=false
var status:="进场"
var target
var rounds:=0
var passes:=0
var _sector:=-1
var _time:=0.0
var _search:=0.0
var _cooldown:=0.0
var _out:=0.0
var _exit:=Vector3.ZERO
var _finish:=false
var _strafing:=false
var _attempts:=0

func _choose(a,g,team:int):
	var best:=INF
	var choice=null
	var group:Array=g.allies if team==1 else g.planes
	var center:Vector3=g.land.zones[_sector]
	for u in g.land._near(center,485):
		if u.dead or u.friendly==(team==1) or u.kind=="landing": continue
		# Automatic flights suppress air defences first. A pilot can call
		# a dedicated strike on the map to go after the armoured column.
		if team==1 and a.automatic and not g.land.east and u.kind!="aa" and not u.mg_ready():continue
		# Leave the player and both assembly areas room to deploy. The
		# column itself is the target, even if a neutral point borders HQ.
		if g.land.east and (u==g.land.driver or u.post in [0,8]):continue
		var distance:float=u.pos.distance_to(center)
		if distance>485.0: continue
		var cost:float=distance*0.5+a.pos.distance_to(u.pos)*0.08
		if u.kind=="aa" and u.turret>0: cost-=225.0
		if u.kind=="tank": cost+=130.0 if _strafing else -260.0
		# The second pilot looks for a separate gun or vehicle to engage.
		for mate in group:
			if mate!=a and not mate.dead and not mate.gone and mate.cas.target==u:
				cost+=680
		if cost<best:
			best=cost
			choice=u
	return choice

func _near_lane(pos:Vector3,velocity:Vector3,start:Vector3,end:Vector3,t:float,margin:float)->bool:
	var p:=Geometry3D.get_closest_point_to_segment(Vector3.ZERO,start-pos,end-pos-velocity*t)
	return p.length_squared()<margin*margin

func _near_air(p:Vector3,v:Vector3,start:Vector3,end:Vector3,t:float,bomb:bool)->bool:
	if not bomb: return _near_lane(p,v,start,end,t,15.0)
	# At release a chord can lie tens of metres below the true ballistic arc.
	# Check the friendly plane's relative motion over four short segments.
	var prev:=start
	for i in 4:
		var u:float=(i+1)*0.25
		var point:=start.lerp(end,u)+Vector3.UP*(0.5*G*t*t*u*(1-u))
		if _near_lane(p+v*(t*i*0.25),v,prev,point,t*0.25,18.0): return true
		prev=point
	return p.distance_to(end)<38.0 or (p+v*t).distance_to(end)<38.0

func _safe(a,g,team:int,start:Vector3,end:Vector3,t:float,bomb:bool)->bool:
	for u in g.land.units:
		if u.dead or u.friendly!=(team==1): continue
		var p:Vector3=u.aim_point()
		if bomb:
			# Check the swept ground path as well as the current position in
			# case advancing troops stop before the bomb lands.
			if _near_lane(p,u.vel,end,end,t,41.0): return false
		elif _near_lane(p,u.vel,start,end+(end-start).normalized()*24.0,t+24/BULLET,7.0): return false
	var group:Array=g.allies if team==1 else g.planes
	if team==1 and g.f.state=="air" and _near_air(g.f.p,g.f.vel,start,end,t,bomb): return false
	for mate in group:
		if mate==a or mate.dead or mate.gone or (team==1 and mate.staged): continue
		if _near_air(mate.pos,mate.vel,start,end,t,bomb): return false
	return true

func _bomb(a,g,d:float,team:int):
	var rack:=Vector3(-2.6 if left==2 else 2.6,-0.82,-0.2)
	var origin:Vector3=a.pos+a.model.basis*rack
	var velocity:Vector3=a.vel
	var height:float=origin.y-target.pos.y
	if height<86.0 or absf(a.bank)>0.42: return
	# Match the semi-implicit integration in Combat, including vertical speed.
	var vy:=velocity.y-G*d*0.5
	var t:float=(vy+sqrt(vy*vy+2.0*G*height))/G
	var end:=origin+velocity*t-Vector3.UP*(0.5*G*t*(t+d))
	var miss:Vector3=target.pos+target.vel*t-end
	miss.y=0
	if miss.length_squared()>11.0*11.0: return
	_cooldown=0.045
	if not _safe(a,g,team,origin,end,t,true): return
	# A hillside or a roof can intercept the bomb before the planned impact.
	var last:=origin
	for i in range(1,9):
		var dt:float=t*i/8.0
		var next:=origin+velocity*dt-Vector3.UP*(0.5*G*dt*(dt+d))
		var block:Array=g.land.trace(last,next,0.13)
		if not block.is_empty():
			if block[0].distance_to(end)>13.0: return
			break
		last=next
	var shot=g.war.spawn("bomb",origin,velocity,team,16.0)
	shot.cas=true
	shot.designated=team==1 and not a.automatic
	shot.wingman=team==1
	left-=1
	if team==1:
		a.stores.bomb=left
		a.dropped=true
	elif left==0: a.spent=true
	g.sound.at("release",origin,0.85)
	_cooldown=0.14

func _strafe(a,g,d:float,team:int):
	var p:Vector3=target.aim_point()
	var t:float=a.pos.distance_to(p)/BULLET
	var end:Vector3=p+target.vel*t
	var aim:=end+Vector3.UP*(0.5*G*t*(t+d))
	if a.vel.normalized().dot((aim-a.pos).normalized())<0.997: return
	_cooldown=0.08
	if not _safe(a,g,team,a.pos,end,t,false): return
	var origin:Vector3=a.pos+a.model.basis*g.war.muzzle(a.model)
	var error:=t*2.7
	var angle:float=rounds*2.41+target.serial*0.83+a.slot
	aim+=Vector3(cos(angle),sin(angle*2.3)*0.58,sin(angle))*error
	var shot=g.war.spawn("gun",origin,(aim-origin).normalized()*BULLET,team,1.3)
	shot.cas=true
	shot.designated=team==1 and not a.automatic
	shot.wingman=team==1
	rounds+=1
	_cooldown=0.11 if rounds%5!=0 else 0.41

func _break_off(a,finish:bool):
	target=null
	_finish=finish
	_exit=Vector3(sin(a.heading),0,-cos(a.heading)).rotated(Vector3.UP,0.14*signf(a.slot))
	# Make room for a full turn before pointing the nose back at the front.
	_out=4.5 if finish else (21.0 if a.bomber else 14.0)
	status="拉起脱离"

func _climb(a)->Vector3:
	var p:Vector3=a.pos+_exit*640.0
	p.y=maxf(315.0+25.0*a.slot,a.pos.y)
	return p

func guide(a,g,d:float,team:int)->Vector3:
	if _time==0.0:
		left=(int(a.stores.bomb) if team==1 else 2) if a.bomber else 0
	_time+=d
	_cooldown-=d
	_search-=d
	if g.land==null or g.land.phase>=g.land.zones.size() or _time>132.0:
		done=true
		target=null
		return a.pos+a.vel*4
	if _out>0.0:
		_out-=d
		if _out<=0.0 and _finish: done=true
		return _climb(a)
	# Stay committed once rolling onto a target. A radio request from
	# another front should not pull the pilot across the island mid-dive.
	if _sector!=g.land.phase and (target==null or _sector<0):
		_sector=g.land.phase
		target=null
		_search=0
	if target!=null and target.dead:
		# A tank can be destroyed by naval fire while we are still kilometres
		# away. Retask en route, but do not yank across a low firing pass.
		if a.pos.distance_squared_to(target.pos)<800.0*800.0 or rounds>0:
			_break_off(a,_strafing and rounds>0)
			return _climb(a)
		target=null
		_search=0
	if target==null:
		if _search<=0:
			_strafing=left==0 or _attempts>=2
			target=_choose(a,g,team)
			_search=0.77
		if target==null:
			status="搜索地面目标"
			return g.land.zones[_sector]+Vector3(1240*signf(a.slot),310,850*sin(_time*0.1))
	var relative:Vector3=target.pos-a.pos
	relative.y=0
	var distance:=relative.length()
	var approach:float=relative.normalized().dot(Vector3(sin(a.heading),0,-cos(a.heading)))
	if distance<225 or (distance<1100 and approach<0.0):
		passes+=1
		if not _strafing: _attempts+=1
		_break_off(a,(_strafing and rounds>0) or passes>=4)
		return _climb(a)
	if _strafing:
		status="俯冲扫射"
		if _cooldown<=0.0 and distance<655 and approach>0.98 and rounds<12:
			_strafe(a,g,d,team)
		if rounds>=12:
			_break_off(a,true)
			return _climb(a)
		return target.aim_point()+target.vel*(distance/BULLET)+Vector3.UP*maxf(0,distance-1100)*0.3
	status="对地投弹"
	if distance<920 and _cooldown<=0 and approach>0.98:
		_bomb(a,g,d,team)
		if left==0:
			passes+=1
			_break_off(a,false)
			return _climb(a)
	var lead:Vector3=target.vel*minf(8.0,distance/maxf(55,a.vel.length()))
	var line:Vector3=a.pos+(relative+lead).limit_length(500)
	# Stay above light ground fire in transit. Reach the final approach
	# height before the rack opens, even on an oblique heading.
	line.y=target.pos.y+186.0+17.0*a.slot+168.0*smoothstep(1250,2500,distance)
	return line
