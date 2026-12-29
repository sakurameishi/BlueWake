extends RefCounted

var model
var pos:Vector3
var vel:Vector3
var kind:String
var label:String
var hp := {"engine":1.0,"left":1.0,"right":1.0,"tail":1.0,"gear":1.0,"hook":1.0,"fuel":1.0,"guns":1.0}
var heading:float
var bank := 0.0
var pitch := 0.0
var dead := false
var gone := false
var age := 0.0
var smoke_time := 0.0
var attack_time := 0.0
var burst := 0
var egress := 0.0
var slot := 1.0
var bomber := false
var returning := false
var launched := false
var torpedo_run := false
var spent := false
var _target
var _retarget := 0.0
var _withdraw := 0.0
var _break_vector := Vector3.ZERO
var _abort_after := 0.0

func setup(mesh, type:String, xyz:Vector3, direction:float, side:float, swap_sides:=false):
	model = mesh
	kind = type
	bomber = type=="bomber"
	slot = side
	label = ("美军" if swap_sides else "日军")+("轰炸机" if bomber else "战斗机")
	pos = xyz
	heading = direction
	vel = -Basis(Vector3.UP,-heading).z*(85 if bomber else 103)
	model.build(type,swap_sides)
	model.transform = Transform3D(Basis(Vector3.UP,-heading),pos)
	attack_time = randf_range(1.0,4.0)
	model.pose(0,0.9,0,0,0,0,0,{},hp)

func hit(pt:Vector3, weapon:String, player:bool, g):
	if dead or gone: return
	var loc:Vector3 = model.transform.basis.transposed()*(pt-pos)
	var part := "engine"
	if absf(loc.x)>(2.45 if bomber else 1.46): part = "left" if loc.x<0 else "right"
	elif loc.z>1.8: part = "tail"
	elif loc.z>0: part = "fuel"
	var hit_power:float = (2.2 if weapon=="rocket" else (0.43 if weapon=="gun" else 0.26)) / (1.48 if bomber else 1.0)
	hp[part] = maxf(0,hp[part]-hit_power)
	if hp[part]<=0 or (hp.engine+hp.left+hp.right+hp.tail+hp.fuel)<3.28:
		dead = true
		if player:
			g.f.aces += 1
			g.f.notify("击落  /  "+label)
		g.fx.explode(pos,5.0)

func _choose_target(g):
	var score := INF
	var best = null
	if g.f.state=="air":
		score = pos.distance_to(g.f.p)
		best = g.f
	for ally in g.allies:
		if ally.dead or ally.gone or ally.staged: continue
		var weight:float = 1.0
		if ally.bomber and not ally.dropped:
			weight = 0.34 if ally.vip and g.ops.id=="escort" else 0.72
		elif ally.order=="escort" and not ally.bomber:
			weight = 0.9
		# Keep a committed pass unless a distinctly more valuable threat appears.
		if ally==_target: weight *= 0.82
		var cost:float = pos.distance_to(ally.pos)*weight
		if cost<score:
			best=ally
			score=cost
	return best

func _fighter(g, d:float) -> Vector3:
	_retarget -= d
	var player:bool = _target==g.f
	if _retarget<=0 or _target==null or (g.f.state!="air" if player else _target.dead or _target.gone or _target.staged):
		_target=_choose_target(g)
		_retarget=0.70
		player=_target==g.f
	if _target==null:
		return g.home.pos+Vector3(720*sin(age*0.3),340,720*cos(age*0.3))
	var dest:Vector3 = g.f.p if player else _target.pos
	var dist:=pos.distance_to(dest)
	var lead:Vector3 = dest+_target.vel*clampf(dist/560.0,0,3.0)
	var desired:=lead+Vector3(slot*clampf((dist-430)*0.23,0,275),clampf((dist-370)*0.15,0,260),0)
	if not player:
		# Approach the vulnerable side of the formation instead of converging head-on.
		var flank:Vector3 = Vector3(-_target.vel.z,0,_target.vel.x).normalized()
		desired=lead+flank*slot*clampf((dist-520)*0.22,0,275)+Vector3.UP*clampf((dist-520)*0.10,0,180)
	if dist<138 and egress<0:
		egress = 4.8
		slot = -slot
	if egress>0:
		desired = pos+vel*3.4 + Vector3(slot*280,230,0)
	if attack_time<=0 and dist<780 and dist>95 and vel.normalized().dot((lead-pos).normalized())>0.93:
		var aim:Vector3 = lead-pos+Vector3(randf_range(-19,19),randf_range(-13,13),randf_range(-19,19))
		var muzzle_offset:Vector3=model.basis*g.war.muzzle(model)
		g.war.spawn("enemy",pos+muzzle_offset,(aim-muzzle_offset).normalized()*555,2,1.65)
		burst += 1
		attack_time = 0.14
		if burst>=4:
			burst = 0
			attack_time = 3.1
	return desired

func _classic_run(g) -> Vector3:
	var desired:Vector3=g.home.pos+Vector3(slot*6,230,0)
	var impact_t := sqrt(maxf(0.0,(pos.y-16)*2/9.81))
	desired += g.home.vel*impact_t
	var drop:Vector3 = pos+vel*impact_t
	if not returning and (drop-desired).length()<50:
		g.war.spawn("raid",pos,vel,2,14.0)
		returning = true
		spent = true
	if pos.z>g.home.pos.z+300: returning = true
	if returning:
		desired = g.flagship.pos+Vector3(slot*130,370,-1250)
		if pos.distance_to(desired)<480 and g.flagship.usable():
			returning = false
			spent = false
	return desired

func _outbound(d:float) -> Vector3:
	if _withdraw<=0:
		_break_vector = Vector3(vel.x,0,vel.z).normalized().rotated(Vector3.UP,0.36*signf(slot))
	_withdraw += d
	if _withdraw>53.0:
		gone=true
		model.visible=false
	return pos+_break_vector*950+Vector3.UP*clampf(360-pos.y,0,290)

func _attack_run(g,d:float,speed:float) -> Vector3:
	# A formation has one attack run. A live weapon remains a threat after its
	# aircraft has turned away, and the next wave is scheduled by the mission.
	if returning: return _outbound(d)
	var home:Vector3 = g.home.pos
	var ship_v:Vector3 = g.home.vel
	var distance:=Vector2(home.x-pos.x,home.z-pos.z).length()
	if _abort_after<=0:
		_abort_after=age+distance/50.0+20
	var deck:float=0.1 if torpedo_run else g.home.height
	var flight_time:float=(vel.y+sqrt(maxf(0,vel.y*vel.y+19.62*(pos.y-deck))))/9.81
	var point:=home
	var aim_offset:=Vector3(0,0,slot*12)
	var altitude:=230.0
	if torpedo_run:
		altitude=27.0
		label="低空雷击机"
		# Close on a projected intercept. Account separately for travel as
		# aircraft, ballistic entry, and the much slower 26 m/s water run.
		for i in 6:
			var range_xz:=Vector2(point.x-pos.x,point.z-pos.z).length()
			var run_in:=maxf(0,range_xz-960.0)/speed
			var wet_leg:=maxf(0,minf(range_xz,960.0)-speed*flight_time)/26.0
			point=home+ship_v*(run_in+flight_time+wet_leg)+aim_offset
		var to_point:=Vector3(point.x-pos.x,0,point.z-pos.z)
		var flat:=Vector3(vel.x,0,vel.z)
		var length:=to_point.length()
		var aligned:=flat.normalized().dot(to_point.normalized())>0.997
		if length<=960 and length>flight_time*flat.length()+200 and aligned and pos.y<60 and absf(vel.y)<10:
			g.war.spawn("torpedo",pos,vel,2,104.0)
			var bearing:=posmod(roundi(rad_to_deg(atan2(pos.x-home.x,home.z-pos.z))),360)
			g.ops.radio("瞭望哨  /  方位 %03d° 敌机投雷，鱼雷正向母舰接近！" % bearing)
			spent=true
			returning=true
		elif length<360 or distance<190:
			returning=true
	else:
		# Aim at the moving deck, not the carrier's current world position.
		point = home + ship_v*maxf(distance/speed,flight_time)+aim_offset
		var predicted:Vector3=pos+vel*flight_time
		var target:Vector3=home+ship_v*flight_time+aim_offset
		var miss:=Vector2(predicted.x-target.x,predicted.z-target.z)
		if absf(miss.x)<10.0 and absf(miss.y)<32.0 and pos.y>55:
			g.war.spawn("raid",pos,vel,2,14.0)
			spent=true
			returning=true
		elif distance<200:
			returning=true
	if age>_abort_after: returning=true
	if returning: return _outbound(d)
	# Reach attack altitude well ahead of release, including on oblique runs.
	var path:=Vector3(point.x-pos.x,0,point.z-pos.z)
	return pos+path.limit_length(460 if torpedo_run else 750)+Vector3.UP*(altitude-pos.y)

func update(d:float,g):
	if gone: return
	age += d
	smoke_time -= d
	attack_time -= d
	egress -= d
	if dead:
		var previous:=pos
		vel.y -= d*11
		vel.x *= 1-d*0.23
		vel.z *= 1-d*0.23
		bank += d*1.85*signf(slot)
		pitch -= d*0.47
		pos += vel*d
		if g.crash.falling_ai(self,previous,d): return
	elif g.combat:
		var desired:Vector3
		var speed := 87.0 if bomber else 113.0
		speed *= (0.68+0.32*hp.engine)
		if bomber:
			if not torpedo_run and g.ops.id=="strike" and (not returning or g.flagship.usable()):
				desired = _classic_run(g)
			else:
				desired = _attack_run(g,d,speed)
				if gone: return
		else:
			desired = _fighter(g,d)
		if launched and age<6:
			speed = 62+age*5
			desired = pos - g.flagship.course.z*420 + Vector3.UP*112
		var delta := desired-pos
		var yaw := wrapf(atan2(delta.x,-delta.z)-heading,-PI,PI)
		var omega := (0.147 if bomber else 0.33)*minf(hp.left,hp.right)
		bank = move_toward(bank,clampf(yaw*2.7,-1,1)*(0.6 if bomber else 1.15),1.4*d)
		heading += clampf(yaw,-omega*d,omega*d)
		var climb := clampf(atan2(delta.y,maxf(75,Vector2(delta.x,delta.z).length())),-0.41,0.48)
		if pos.y<48 and not launched and not (torpedo_run and not returning): climb = maxf(0.22,climb)
		if g.land!=null:
			climb=maxf(climb,g.land.avoid(pos,heading,speed))
		pitch = move_toward(pitch,climb,d*0.39)
		vel = Vector3(sin(heading)*cos(pitch),sin(pitch),-cos(heading)*cos(pitch))*speed
		pos += vel*d
		if g.land!=null and pos.y<g.land.terrain.height_at(pos)+1.5:
			if g.crash.falling_ai(self,pos-vel*d,d): return
		if pos.distance_to(g.f.p)<7.4 and g.f.state=="air":
			g.f.die("空中相撞")
			dead = true
		if age>6: launched = false
	if pos.y<=0 or pos.distance_to(g.home.pos)>28000:
		gone = true
		model.visible = false
		if pos.y<=0: g.fx.splash(pos,4)
		return
	if dead and smoke_time<=0:
		var nearby:bool=pos.distance_squared_to(g.cam.position)<300.0*300.0
		smoke_time=0.0 if nearby else 0.08
		g.fx.falling_trail(pos,vel,d if nearby else 0.08,nearby)
	elif not dead and (hp.engine<0.59 or hp.fuel<0.7) and smoke_time<=0:
		smoke_time=0.115
		g.fx.smoke(pos,1.9,false)
	model.transform = Transform3D(Basis(Vector3.UP,-heading)*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,-bank),pos)
	if g.frames%3==0: model.pose(g.t,0 if dead else 0.95,0,0,0,bank,pitch,{},hp)
