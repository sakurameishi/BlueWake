extends RefCounted
# Dedicated surface action. Positions and delays use the same SI clock as the aircraft.
const HULLS := ["battleship","cruiser","cruiser","destroyer","destroyer","destroyer"]
const SCREEN := [Vector2(710,-790),Vector2(-1280,-930),Vector2(1430,-1090),Vector2(-1680,-1550),Vector2(-420,-1380),Vector2(1820,-1620)]
# speed, max turn rate, preferred range, gun range, reload, shell velocity, damage scale
const SHIPS := {
	"carrier":[6.0,0.42,0,0,0,0,0],
	"battleship":[9.2,1.28,2620.0,6700.0,24.0,390.0,0.79],
	"cruiser":[12.0,2.10,1830.0,4700.0,16.0,368.0,0.46],
	"destroyer":[15.4,3.62,1090.0,2900.0,11.5,340.0,0.25]
}
const CUES := {"battleship":"heavy","cruiser":"medium","destroyer":"light"}
const FISH_SPEED := 31.0
var g
var guard
var rng:=RandomNumberGenerator.new()
var scan:=0.0
var warned:=false
var announced:=[false,false]
var torpedo_hits:=[0,0]
var salvos:=[0,0]
var fish:=[0,0]
var hits:=[0,0]
var dodges:=[0,0]

func _init(game):
	g=game
	if g.headless: rng.seed=45450
	else: rng.randomize()

func deploy():
	g.flagship=g.add_ship("carrier",false,Vector3(210,0,-5300),-0.035)
	g.flagship.reserve=2
	g.flagship.launch_clock=86
	for ally in [false,true]:
		for i in HULLS.size():
			var port:Vector2=SCREEN[i]
			var origin:Vector3=(g.home if ally else g.flagship).pos
			var sign_:=1 if ally else -1
			var pos:=origin+Vector3(port.x*sign_,0,port.y*sign_)
			var s=g.add_ship(HULLS[i],ally,pos,0.0 if ally else PI)
			s.surface_slot=i
			s.label+=[""," 1"," 2"," 1"," 2"," 3"][i]
			s.cruise=SHIPS[s.kind][0]
			s.vel=-s.course.z*s.cruise
			s.spreads=2 if s.kind=="destroyer" else (1 if s.kind=="cruiser" else 0)
			s.tubes_cd=rng.randf_range(8,15)
			s.gun_clock=rng.randf_range(3.8,9.3)
			if ally and i==0: guard=s
	g.new_enemy("fighter",Vector3(-1350,500,-3910),PI,1)
	g.new_enemy("fighter",Vector3(1320,690,-4460),PI,-1)
	g.new_enemy("bomber",Vector3(-850,285,-4740),PI,1)
	var raid=g.new_enemy("bomber",Vector3(950,87,-4900),PI,-1)
	raid.torpedo_run=true

func relief(sign_:float):
	# Reinforcements approach from the flank. The destroyers already have
	# their tubes trained across the enemy column, not on the flight deck.
	for ally in [false,true]:
		var limit:=1 if ally else 2
		for i in limit:
			var kind:="destroyer" if i==0 else ("cruiser" if g.ops.stage==2 else "battleship")
			var base:Vector3=g.home.pos if ally else g.flagship.pos
			var delta:=Vector3(sign_*3050,0,2500) if ally else Vector3(-sign_*(1270+i*945),0,710-i*1480)
			var spawn:Vector3=base+delta
			if ally and spawn.distance_to(g.f.p)<2700: spawn.x=-spawn.x
			var vessel=g.add_ship(kind,ally,spawn,-sign_*0.18 if ally else sign_*1.69)
			vessel.surface_slot=HULLS.size()+2*g.ops.stage+i
			vessel.cruise=SHIPS[kind][0]
			vessel.vel=-vessel.course.z*vessel.cruise
			vessel.spreads=2 if kind=="destroyer" else (1 if kind=="cruiser" else 0)
			vessel.tubes_cd=13.0
			vessel.gun_clock=9.0

func afloat(ally:bool)->int:
	var count:=0
	for s in g.ships:
		if s.friendly==ally and not s.sinking and not s.gone: count+=1
	return count

func step(d:float):
	scan-=d
	var decide:=scan<=0
	if decide: scan+=0.55
	for s in g.ships:
		if s==g.home or s.sinking or s.gone: continue
		s.tubes_cd-=d
		s.evasion=maxf(0,s.evasion-d)
		if decide: _plot(s)
		var max_helm:float=deg_to_rad(SHIPS[s.kind][1])*(0.34+0.66*s.parts.stern)*(0.36+0.64*s.parts.bridge)
		if s.parts.engine<=0: max_helm=0.0
		var desired:=clampf(s.rudder_order*0.32,-max_helm,max_helm)
		s.helm=move_toward(s.helm,desired,deg_to_rad(1.25)*d)
		s.course=Basis(Vector3.UP,s.helm*d)*s.course
		if decide: s.course=s.course.orthonormalized()

func _choose(s)->int:
	var best:=-1
	var result:=INF
	for i in g.ships.size():
		var t=g.ships[i]
		if t.friendly==s.friendly or t.gone or t.sinking: continue
		if s.friendly and t==g.flagship and not g.ops.attack_open: continue
		var weight:float=s.pos.distance_to(t.pos)
		# Screen the carrier against the nearest surface threat. Ships with
		# disabled artillery remain attackable but lose their priority.
		if i==s.surface_id: weight*=0.85
		if t.kind=="carrier": weight*=1.18
		elif t.parts.guns<=0: weight*=1.5
		elif t.kind=="battleship" and s.kind=="battleship": weight*=0.63
		if weight<result:
			best=i
			result=weight
	return best

func _plot(s):
	var head:Vector3=-s.course.z
	var desired:Vector3=head
	var order:=1.0
	var flank:=1.0 if s.surface_slot%2==0 else -1.0
	if s.kind=="carrier":
		# A slight zig-zag. Only the player's deck must maintain course 000.
		desired=Vector3(sin(g.t*0.037)*0.18,0,-1).normalized()
	else:
		s.surface_id=_choose(s)
		if s.surface_id>=0:
			var foe=g.ships[s.surface_id]
			var delta:Vector3=foe.pos-s.pos
			var distance:=delta.length()
			delta.y=0
			var line:=delta.normalized()
			var beam:=Vector3(-line.z,0,line.x)*flank
			var range_error:float=distance-SHIPS[s.kind][2]
			# Close on a quarter, then turn across the line to open the aft
			# turrets and deck tubes. Break away to reload at short range.
			var approach:=clampf(range_error/790.0,-0.95,0.95)
			if s.kind=="destroyer" and s.tubes_cd>25 and distance<1550: approach=-0.62
			desired=line*approach+beam*sqrt(1.0-approach*approach)
			if distance>3000 and s.kind!="battleship": desired=line
			s.target=foe.pos+foe.vel*distance/SHIPS[s.kind][5]
			if s.parts.bridge<=0: desired=head.lerp(desired,0.32)
		else: desired=Vector3.FORWARD
	# React to an actual enemy wake only if its projected path crosses this hull.
	if s.evasion<=0 and s.parts.bridge>0:
		for shot in g.war.shots:
			if shot.k!="torpedo" or not shot.wet or (shot.team==2)!=s.friendly: continue
			var offset:Vector3=shot.pos-s.pos
			if offset.length_squared()>860*860: continue
			var closing:Vector3=shot.v-s.vel
			var eta:float=-offset.dot(closing)/maxf(1,closing.length_squared())
			if eta<=0 or eta>27 or (offset+closing*eta).length()>s.length*0.57+28: continue
			var dodge:float=signf(s.course.x.dot(shot.v))
			s.evasion=clampf(eta+2,5,22)
			s.rudder_order=dodge if dodge!=0 else flank
			dodges[int(s.friendly)]+=1
			if s.friendly and not warned:
				warned=true
				g.ops.radio("瞭望哨  /  发现鱼雷航迹，护航舰紧急规避！")
			break
	if s.evasion>0: desired=Basis(Vector3.UP,signf(s.rudder_order)*1.26)*head
	# Predict close approaches between moving ships; keep the landing lane clear.
	for other in g.ships:
		if other==s or other.gone: continue
		var sep:Vector3=other.pos-s.pos
		if sep.length_squared()>700*700: continue
		var rel:Vector3=other.vel-s.vel
		var closest:=sep+rel*clampf(-sep.dot(rel)/maxf(rel.length_squared(),0.01),0,24)
		var guard_radius:float=0.52*(other.length+s.length)+55.0
		if closest.length()>=guard_radius and sep.length()>guard_radius: continue
		desired=(desired-1.9*sep.normalized()-s.course.x*0.65).normalized()
		if sep.dot(head)>0 and sep.length()<guard_radius*1.7: order=0.36
	s.speed_order=move_toward(s.speed_order,order,0.09)
	s.rudder_order=head.signed_angle_to(desired,Vector3.UP)

func fire(s):
	if s.surface_id<0 or s.sinking or s.parts.magazine<=0: return
	var t=g.ships[s.surface_id]
	if t.sinking or t.gone or t.friendly==s.friendly: return
	var distance:float=t.pos.distance_to(s.pos)
	var spec:Array=SHIPS[s.kind]
	if s.gun_clock<=0 and s.parts.guns>0 and distance<spec[3]:
		_salvo(s,t,spec,distance)
	if s.spreads>0 and s.tubes_cd<=0 and s.parts.deck>0.2 and s.parts.bridge>0 and distance>275 and distance<2320:
		_launch(s,t,distance)

func _salvo(s,t,spec:Array,distance:float):
	var eta:float=distance/spec[5]
	var aim:Vector3=t.pos+t.vel*eta
	var muzzles:Array=s.model.salvo_origins(s.local(aim))
	if muzzles.is_empty(): return
	var uncertainty:float=(14.0+distance*0.014)*(1.0 if s.parts.bridge>0 else 3.0)
	var bias:=Vector3(rng.randfn(),0,rng.randfn())*uncertainty
	s.gun_clock=spec[4]*rng.randf_range(0.92,1.12)*(1.0 if s.parts.bridge>0 else 1.9)
	salvos[int(s.friendly)]+=1
	g.sound.at(CUES[s.kind],s.pos)
	for tip in muzzles:
		var start:Vector3=s.model.transform*tip
		var flight:=maxf(start.distance_to(aim)/float(spec[5]),0.35)
		var end:Vector3=t.pos+t.vel*flight+bias+Vector3(rng.randfn()*16,t.height*0.52,rng.randfn()*16)
		var v:Vector3=(end-start)/flight+Vector3.UP*4.905*(flight+1.0/60.0)
		var shot=g.war.spawn("shell",start,v,1 if s.friendly else 2,flight+4.0)
		shot.marine=true
		shot.battery=s.kind
		shot.scale_hit=spec[6]
		g.fx.broadside(start,v.normalized(),s.kind)

func _launch(s,t,distance:float):
	var eta:=distance/FISH_SPEED
	for i in 4: eta=s.pos.distance_to(t.pos+t.vel*eta)/FISH_SPEED
	if eta>84.0: return
	var aim:Vector3=t.pos+t.vel*eta
	var side:float=signf(s.local(aim).x)
	if absf(s.local(aim).normalized().x)<0.48: return
	var start:Vector3=s.model.transform*Vector3(side*s.beam*0.52,0,s.length*0.145)
	start.y=-0.57
	aim.y=start.y
	var course:=start.direction_to(aim)
	for angle in [-0.045,0.0,0.045]:
		var v:=course.rotated(Vector3.UP,angle)*FISH_SPEED
		var shot=g.war.spawn("torpedo",start,v,1 if s.friendly else 2,88.0)
		shot.wet=true
		shot.marine=true
		shot.battery=s.kind
		shot.scale_hit=0.76
	s.tubes_cd=65.0
	s.spreads-=1
	fish[int(s.friendly)]+=3
	g.fx.fish_launch(start,course)
	g.sound.at("launch",start)
	if not announced[int(s.friendly)]:
		announced[int(s.friendly)]=true
		g.ops.radio(("雷击队  /  首轮鱼雷已发射，目标" if s.friendly else "侦察机  /  发现敌舰发射鱼雷，正驶向")+t.label+"。")
