extends RefCounted
# Friendly naval air group, entirely separate from the hostile air contacts.
const Frame=preload("res://airframes.gd")
var model
var land
var pos:=Vector3.ZERO
var vel:=Vector3.ZERO
var order:String
var label:String
var status:String
var bomber:=false
var vip:=false
var staged:=true
var dropped:=false
var dead:=false
var gone:=false
var landed:=false
var returning:=false
var hp:={"engine":1.0,"left":1.0,"right":1.0,"tail":1.0,"fuel":1.0}
var stores:={"bomb":0}
var target
var slot:=1.0
var speed:=0.0
var heading:=0.0
var bank:=0.0
var pitch:=0.0
var age:=0.0
var state:="queue"
var timer:=0.0
var smoke_t:=0.0
var fire_t:=0.0
var burst:=0
var break_t:=0.0
# Contacts stay in the sortie roster after leaving. Store indices so a fighter
# and an enemy tracking each other never form a RefCounted reference cycle.
var intercept_id:=-1
var scan_t:=0.0
var entry:=Vector3.ZERO
var tangent:=Vector3.ZERO
var glide_time:=0.0
var run_away:=0.0
var pattern_time:=0.0

func setup(g, task:String, objective, index:int, mission:bool):
	land=g.land
	order=task
	target=objective
	bomber=order=="strike"
	vip=mission
	slot=-1.0 if index==0 else 1.0
	stores.bomb=2 if bomber else 0
	model=Frame.new()
	g.world.add_child(model)
	model.build("player",g.japanese)
	pos=g.home.pos + Vector3(0,17.55,51)
	status="待飞"
	timer=0.2+index*4.8
	if vip:
		pos=g.home.pos+Vector3(95*slot,171+index*18,280+index*72)
		speed=82
		vel=Vector3.FORWARD*speed
		state="mission"
		status="编队"
		timer=0.0
		staged=false
	model.visible=not staged
	model.position=pos
	model.pose(g.t,0.88,0,0,0,0,0,stores,hp)

func hit(point:Vector3, weapon:String, g):
	if dead or gone or staged or state=="wire": return
	var local:Vector3=model.basis.transposed()*(point-pos)
	var part:="engine"
	if absf(local.x)>1.9: part="left" if local.x<0 else "right"
	elif local.z>1.6: part="tail"
	elif local.z>-1.2: part="fuel"
	var force:=0.32 if weapon=="enemy" else (0.21 if weapon=="flak" else 0.41)
	hp[part]=maxf(0,hp[part]-force)
	g.fx.flash(point,1.6)
	var total:float=hp.left+hp.right+hp.engine+hp.fuel+hp.tail
	if hp[part]<=0 or total<3.55:
		dead=true
		status="损失"
		g.wing.losses+=1
		g.fx.explode(pos,4.8)
		g.ops.radio("舰桥 · "+label+" 失联")
	elif total<4.35 and not returning and not vip:
		g.ops.radio(label+" · 机体受损，脱离返航")
		rtb()
	elif total>4.57:
		g.ops.radio(label+" · 遭到攻击，请求掩护")

func rtb():
	returning=true
	intercept_id=-1
	if state=="mission":
		state="return"
		status="返航"

func _fly(d:float, goal:Vector3, cruise:float, omega:float):
	var delta:=goal-pos
	var yaw:=wrapf(atan2(delta.x,-delta.z)-heading,-PI,PI)
	var limit:float=omega*(0.62+0.38*minf(hp.left,hp.right))
	var turn:=clampf(yaw/d,-limit,limit)
	var target_bank:=atan(turn*speed/9.81)
	bank=move_toward(bank,target_bank,d*1.65)
	heading=wrapf(heading+turn*d,-PI,PI)
	var vertical:=atan2(delta.y,maxf(90,Vector2(delta.x,delta.z).length()))
	if land!=null: vertical=maxf(vertical,land.avoid(pos,heading,speed))
	pitch=move_toward(pitch,clampf(vertical,-0.40,0.45 if land!=null else 0.39),0.49*d)
	speed=move_toward(speed,cruise*(0.83+0.17*hp.engine),5.4*d)
	vel=Vector3(sin(heading)*cos(pitch),sin(pitch),-cos(heading)*cos(pitch))*speed
	pos+=vel*d

func _pick_threat(g,center:Vector3,course:Vector3)->int:
	var best:=-1
	var score:=INF
	for i in g.planes.size():
		var enemy=g.planes[i]
		if enemy.dead or enemy.gone or (enemy.bomber and enemy.returning): continue
		var dist:float=center.distance_to(enemy.pos)
		var range_m:float=pos.distance_to(enemy.pos)
		var raid:bool=enemy.bomber
		if order=="cap" and dist>(4900 if raid else 2400): continue
		if order=="escort" and dist>2450: continue
		# Compare projected risks to the protected aircraft, not just range.
		var closing:float=(enemy.vel-course).dot(enemy.pos.direction_to(center))
		var value:=dist+range_m*0.36-clampf(closing,-60,140)*3.0
		if order=="cap" and raid:
			value-=7000
			if enemy.torpedo_run: value-=630
		elif order=="escort":
			if raid: value+=2650
			elif dist<1200 and enemy.vel.normalized().dot(enemy.pos.direction_to(center))>0.83:
				value-=1650
		# Keep a committed pass. Spread a pair over separate inbound threats,
		# but converge when there is only one priority attacker.
		if i==intercept_id: value-=500
		for other in g.allies:
			if other==self or other.dead or other.gone or other.returning: continue
			if other.intercept_id==i: value+=2100
		if value<score:
			score=value
			best=i
	return best

func _screen(g) -> Array:
	# Escorts pair with live strike aircraft. Without a strike group the
	# player's aircraft becomes their lead. CAP defends the home carrier.
	var center:Vector3=g.home.pos
	var course:Vector3=g.home.vel
	if order=="escort":
		if g.f.state=="air":
			center=g.f.p
			course=g.f.vel
		var leaders:=[]
		for a in g.allies:
			if not a.bomber or a.dead or a.gone or a.staged: continue
			if not a.returning or a.pos.distance_to(g.home.pos)>1800:
				leaders.append(a)
		if not leaders.is_empty():
			var leader=leaders[-1] if slot>0 else leaders[0]
			# One wingman stays with a separated player. Keep both protecting
			# the strike group while the player is still in formation.
			if slot>0 or g.f.state!="air" or g.f.p.distance_to(leader.pos)<700:
				center=leader.pos
				course=leader.vel
	if scan_t<=0 or intercept_id>=g.planes.size() or (intercept_id>=0 and (g.planes[intercept_id].dead or g.planes[intercept_id].gone)):
		intercept_id=_pick_threat(g,center,course)
		scan_t=0.28
	return [g.planes[intercept_id] if intercept_id>=0 else null,center,course]

# Hold fire if a friendly would cross the shot during its time of flight.
func _crossing(delta:Vector3,relative:Vector3,flight:float)->bool:
	var time:=clampf(-delta.dot(relative)/maxf(0.01,relative.length_squared()),0.0,flight)
	return (delta+relative*time).length_squared()<14.0*14.0

func _clear_shot(g,aim:Vector3)->bool:
	var flight:=aim.length()/608.0
	var bullet:=aim.normalized()*608.0
	if g.f.state=="air" and _crossing(g.f.p-pos,g.f.vel-bullet,flight): return false
	for a in g.allies:
		if a==self or a.gone or a.dead or a.staged: continue
		if _crossing(a.pos-pos,a.vel-bullet,flight): return false
	return true

func _fighter(d:float,g):
	scan_t-=d
	var contacts:=_screen(g)
	var enemy=contacts[0]
	var center:Vector3=contacts[1]
	var course:Vector3=contacts[2]
	if break_t>0:
		_fly(d,pos+vel*2.0+Vector3(slot*125,96,0),112,0.29)
		return
	if enemy==null:
		if order=="cap" or course.length()<25:
			var phase:=age*0.116+slot*PI*0.5
			status="巡逻"
			_fly(d,center+Vector3(850*sin(phase),310+slot*24,850*cos(phase)-780),100,0.33)
		else:
			status="护航"
			var forward:=course.normalized()
			var point:=center+forward.cross(Vector3.UP)*slot*95+Vector3.UP*44-forward*68
			var close:float=point.distance_to(pos)
			var pace:=clampf(course.length()+clampf((point-pos).dot(forward)*0.19,-24,40),71,143)
			_fly(d,point+forward*minf(195,close*0.42+50),pace,0.41)
		return
	status="截击"
	var distance:float=pos.distance_to(enemy.pos)
	if distance<125:
		break_t=1.8
	var lead:Vector3=enemy.pos
	for i in 3: lead=enemy.pos+enemy.vel*pos.distance_to(lead)/608
	var aim:=lead-pos
	var alignment:=vel.normalized().dot(aim.normalized())
	if distance<795 and distance>100 and fire_t<=0 and alignment>0.97 and _clear_shot(g,aim):
		# Angular error translates to a smaller shot group as range closes.
		var spread:=1.4+distance*0.0075+(1.0-alignment)*65.0
		var miss:=Vector3(randf_range(-1,1),randf_range(-0.7,0.7),randf_range(-1,1))*spread
		var muzzle_offset:Vector3=model.basis*g.war.muzzle(model)
		var bullet=g.war.spawn("escort",pos+muzzle_offset,(aim+miss-muzzle_offset).normalized()*608,1,1.55)
		bullet.wingman=true
		burst=(burst+1)%6
		fire_t=1.05 if burst==0 else 0.13
	# Steer to a cut-off point on a crossing pass. Use the shorter gun lead
	# only in firing range and slow down when settling behind the target.
	var pursuit:=maxf(0.0,distance-670.0)
	var desired:Vector3=lead+enemy.vel*minf(4.0,pursuit/220.0)
	desired+=aim.normalized().cross(Vector3.UP)*slot*minf(102.0,pursuit*0.12)
	desired.y=maxf(desired.y,48)
	var pace:=clampf(enemy.vel.length()+(distance-305.0)*0.13,83.0,133.0)
	_fly(d,desired,pace,0.45)

func _strike(d:float,g):
	if target==null or target.sinking or target.gone:
		rtb()
		return
	var cruise:=82.0 if vip else 94.0
	var horizontal:Vector3=target.pos-pos
	horizontal.y=0
	var range_m:=horizontal.length()
	var relative:Vector3=vel-target.vel
	var time:float=range_m/maxf(50,speed-target.vel.dot(horizontal.normalized()))
	var objective:Vector3=target.pos+target.vel*time+target.course.z*slot*target.length*0.115
	var point:=objective
	point.y=184+slot*16
	point.x+=slot*clampf((range_m-900)*0.055,0,72)
	status="投弹航线" if range_m<1750 else "编队"
	# Check both racks separately against the future deck in ship space.
	# Semi-implicit gravity adds half a step to the integrated velocity.
	var release:Vector3=pos+model.basis*Vector3(-2.6 if stores.bomb==2 else 2.6,-0.82,-0.2)
	var dy:float=release.y-target.pos.y-target.height
	var vy:=vel.y-0.5*9.81*d
	var fall:float=(vy+sqrt(maxf(0,vy*vy+19.62*dy)))/9.81
	var error:Vector3=release+relative*fall-target.pos
	var deck:Vector3=target.course.transposed()*error
	var track:=Vector3(relative.x,0,relative.z).normalized()
	var along:float=absf(track.dot(target.course.z))
	var interval:=lerpf(0.09,0.30,along*along)
	var ahead:float=(target.course.z*slot*target.length*0.115-error).dot(track)
	var window:float=interval*0.5*relative.length() if stores.bomb==2 else 0.0
	var ready:bool=dy>0 and relative.dot(horizontal)>0 and ahead<=window+1.0
	ready=ready and absf(deck.x)<target.beam*0.40 and absf(deck.z)<target.length*0.36
	if fire_t<=0 and ready and stores.bomb>0 and run_away<=0:
		var round_=g.war.spawn("bomb",release,vel,1,19)
		round_.wingman=true
		stores.bomb-=1
		dropped=true
		fire_t=interval
		if stores.bomb==0:
			g.ops.radio(label+" · 投弹完毕，脱离目标")
			state="egress"
			status="脱离"
			timer=4.0
			return
	# Make room for a full turn instead of releasing the second rack into
	# the sea after a near miss, damage or an evasive change of course.
	if run_away<=0 and range_m<360 and stores.bomb>0: run_away=14.0
	if run_away>0:
		run_away-=d
		status="重新进场"
		point=pos+vel.normalized()*380
		point.y=200
	_fly(d,point,cruise,0.25)

func _mission(d:float,g):
	if age>(240.0 if bomber else 137.0):
		g.ops.radio(label+" · 油量到限，返航")
		rtb()
		return
	match order:
		"strike": _strike(d,g)
		"scout":
			if g.ops.contact:
				rtb()
				return
			status="搜索"
			var point:Vector3=g.ops.search_point
			point.y=420
			if pos.distance_to(point)<1350: point+=Vector3(sin(age*0.16),0,cos(age*0.16))*1120
			_fly(d,point,123,0.32)
		_: _fighter(d,g)


func _approach(d:float,g,wing):
	# Every returning aircraft turns downwind and lines up aft of a
	# moving ship. Reserve the landing lane for only one plane at a time.
	var relative:Vector3=pos-g.home.pos
	var fix:=Vector3(slot*490,128,1620)
	var clear:bool=wing.final_plane==null and wing.deck_cd<=0 and not wing.deck_reserved() and g.home.usable()
	var gap:=relative.distance_to(fix)
	if gap<355 or (absf(relative.x)<660 and relative.z>1550 and relative.z<2020):
		if clear:
			wing.final_plane=self
			state="base"
			status="转弯进近"
			pattern_time=0
			return
		status="等待"
	_fly(d,g.home.pos+fix,77 if gap<630 else 114,0.46)

func _base(d:float,g,wing):
	var relative:Vector3=pos-g.home.pos
	pattern_time+=d
	if wing.deck_reserved() or not g.home.usable() or pattern_time>37:
		wing.final_plane=null
		state="return"
		status="复飞"
		return
	if absf(relative.x)<160 and relative.z>820 and relative.z<1550 and absf(heading)<0.72:
		entry=relative
		glide_time=clampf((entry.z-95.0)/48.0,15.0,34.0)
		tangent=(vel-g.home.vel).normalized()*minf(260,entry.z*0.22)
		state="final"
		timer=glide_time
		status="进近"
		return
	_fly(d,g.home.pos+Vector3(0,75,905),64,0.46)

func _final(d:float,g,wing):
	if wing.deck_reserved() or not g.home.usable():
		wing.final_plane=null
		state="return"
		status="复飞"
		return
	var u:=clampf(1-timer/glide_time,0,1)
	var deck:=Vector3(0,17.55,92)
	var approach:=deck+Vector3(0,0.078,1)*glide_time*16
	var next:Vector3=g.home.pos+entry.bezier_interpolate(entry+tangent,approach,deck,u)
	vel=(next-pos)/d
	pos=next
	heading=atan2(vel.x,-vel.z)
	bank=move_toward(bank,0,d)
	pitch=asin(clampf(vel.normalized().y,-0.18,0.18))+0.067
	if timer<=0:
		state="wire"
		timer=2.15
		status="挂索"

func step(d:float,g,wing):
	if gone: return
	# Preserve deck spacing even when recovery temporarily blocks the launch queue.
	if staged and (wing.deck_reserved() or wing.final_plane!=null or not g.home.usable()):
		return
	timer-=d
	fire_t-=d
	break_t-=d
	smoke_t-=d
	if staged:
		pos=g.home.pos+Vector3(0,17.55,51)
		if timer>0: return
		staged=false
		model.visible=true
		state="launch"
		speed=31
		vel=g.home.vel+Vector3.FORWARD*speed
		status="起飞"
	age+=d
	if dead:
		var previous:=pos
		vel.y-=11*d
		pos+=vel*d
		pitch-=d*0.6
		bank+=d*slot*2.1
		if g.crash.falling_ai(self,previous,d): return
	else:
		match state:
			"launch":
				speed+=d*6
				vel=g.home.vel+Vector3.FORWARD*speed
				pos+=vel*d
				pitch=0.044
				if pos.z-g.home.pos.z<=-105:
					state="climb"
					timer=4.6
					speed=vel.length()
			"climb":
				_fly(d,pos+Vector3(35*slot,165,-455),90,0.2)
				if timer<=0: state="return" if returning else "mission"
			"mission": _mission(d,g)
			"egress":
				_fly(d,pos+vel*4+Vector3.UP*55,106,0.25)
				if timer<=0:
					state="mission"
					rtb()
			"return": _approach(d,g,wing)
			"base": _base(d,g,wing)
			"final": _final(d,g,wing)
			"wire":
				vel=g.home.vel+Vector3.FORWARD*43.0*maxf(timer,0)/2.15
				pos+=vel*d
				heading=0
				pitch=0.044
				if timer<=0: landed=true
	if dead and smoke_t<=0:
		var nearby:bool=pos.distance_squared_to(g.cam.position)<300.0*300.0
		smoke_t=0.0 if nearby else 0.08
		g.fx.falling_trail(pos,vel,d if nearby else 0.08,nearby)
	elif not dead and (hp.engine<0.75 or hp.fuel<0.59) and smoke_t<=0:
		smoke_t=0.16
		g.fx.smoke(pos,1.45,false)
	model.transform=Transform3D(Basis(Vector3.UP,-heading)*Basis(Vector3.RIGHT,pitch)*Basis(Vector3.BACK,-bank),pos)
	if g.frames%4==0 or state=="launch":
		var gear:=1.0 if state in ["final","launch","wire"] else 0.0
		if state=="climb": gear=clampf((timer-2.6)/2,0,1)
		model.pose(g.t,0.0 if dead else 0.89,gear,1.0 if state in ["wire","final"] else 0.0,gear,bank,pitch,stores,hp)
