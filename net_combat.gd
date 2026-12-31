extends RefCounted
const Flight=preload("res://flight.gd")
# One authority per online match. No scene nodes or local-camera team flags.
const MAX_VISIBLE:=90
const GRAVITY:=9.81
const WATER:=0.1
const LIFE:={"gun":2.1,"rocket":6.0,"bomb":32.0,"torpedo":121.0}
const COOLDOWN:={"rocket":0.23,"bomb":0.38,"torpedo":1.0}

class Base extends RefCounted:
	# Full length, beam, deck height, effective armour.
	const SPEC:={
		"airfield":[254.0,34.0,16.0,1.0],"carrier":[254.0,34.0,16.0,2.1],
		"battleship":[236.0,33.0,7.8,1.52],"cruiser":[188.0,20.0,6.3,1.1],
		"destroyer":[128.0,12.0,4.2,0.82]}
	var team:int
	var kind:String
	var pos:Vector3
	var vel:=Vector3.ZERO
	var sinking:=false
	var parts:={"bridge":1.0,"aa":1.0,"guns":1.0,"deck":1.0,"bow":1.0,"stern":1.0,"engine":1.0,"magazine":1.0}
	var hp:=1.0
	var length:float
	var beam:float
	var height:float
	var aa_timer:=0.0
	var gun_timer:=0.0
	var target:=Vector3.ZERO
	var owner:=0
	var breaches:=[0.0,0.0,0.0,0.0,0.0]
	var compartments:=[0.0,0.0,0.0,0.0,0.0]
	var hull:=1.0
	var fire:=0.0
	var flood:=0.0

	func _init(side:int,hull_type:String,where:Vector3):
		team=side
		kind=hull_type
		pos=where
		length=SPEC[kind][0]
		beam=SPEC[kind][1]
		height=SPEC[kind][2]
		if kind!="airfield": vel=Vector3.FORWARD*11.0

	func usable()->bool:
		return not sinking

	func location(q:Vector3)->String:
		if kind=="carrier" and q.y>height+0.1: return "bridge"
		if absf(q.x)>beam*0.36 and absf(q.z)<length*0.32 and q.y>height*0.63: return "aa"
		if kind!="carrier" and q.y>height+0.1:
			if absf(q.z)>length*0.14: return "guns"
			return "bridge"
		if q.y>height*0.93: return "deck"
		if absf(q.z)>length*0.3: return "bow" if q.z<0 else "stern"
		return "magazine" if absf(q.z)>length*0.17 else "engine"

	func intersect(a:Vector3,b:Vector3,pad:float):
		if kind=="airfield" or sinking: return null
		a-=pos
		b-=pos
		if minf(a.y,b.y)>height+25 or minf(absf(a.x),absf(b.x))>beam+20 or minf(absf(a.z),absf(b.z))>length*0.5+22: return null
		var size:=Vector3(beam,height+5,length)
		var hull_hit=AABB(Vector3(-beam*0.5,-5,-length*0.5),size).grow(pad).intersects_segment(a,b)
		if maxf(a.y,b.y)<height: return hull_hit
		var superstructure:=AABB(Vector3(12,16,-23.5),Vector3(7.2,15.4,31))
		if kind!="carrier":
			superstructure=AABB(Vector3(-beam*0.27,height,-length*0.27),Vector3(beam*0.54,height*1.35,length*0.54))
		var top=superstructure.grow(pad).intersects_segment(a,b)
		if top!=null and (hull_hit==null or a.distance_squared_to(top)<a.distance_squared_to(hull_hit)): return top
		return hull_hit

	func damage(q:Vector3,k:String,source:int):
		if kind=="airfield" or sinking: return
		var part:=location(q)
		if k=="gun":
			if part in ["aa","bridge","guns"]: parts[part]=maxf(0,parts[part]-0.056)
			return
		var scale:float=1.0/SPEC[kind][3]
		if k=="shell" and kind=="carrier": scale*=0.32
		var force:float={"rocket":0.36,"bomb":1.2,"torpedo":1.85,"shell":0.34}[k]*scale
		var loss:float={"rocket":0.038,"bomb":0.285,"torpedo":0.52,"shell":0.071}[k]*scale
		var index:=clampi(floori(5*(0.5+q.z/length)),0,4)
		var deep:String=["bow","magazine","engine","magazine","stern"][index]
		var magazine:float=parts.magazine
		parts[part]=maxf(0,parts[part]-force)
		if part!=deep: parts[deep]=maxf(0,parts[deep]-force*0.55)
		if part!="deck": parts.deck=maxf(0,parts.deck-force*0.22)
		if magazine>0 and parts.magazine<=0:
			parts.guns=0
			loss+=0.12
			fire+=0.55
		hull=maxf(0,hull-loss)
		var breach:=loss*(1.9 if q.y<1.6 else 0.52)
		compartments[index]=minf(1,compartments[index]+breach)
		breaches[index]=minf(0.055,breaches[index]+breach*0.077)
		fire=minf(1,fire+force*0.37)
		owner=source
		_integrity()

	func _integrity():
		flood=0
		for water in compartments: flood+=water
		hp=maxf(0,hull-flood*0.33)
		if flood>1.92 or (parts.engine<=0 and flood>1.35): hp=0

	func move(d:float):
		if kind=="airfield": return
		if sinking:
			pos.y=maxf(-70.0,pos.y-d*2.7)
			vel=vel.move_toward(Vector3.ZERO,d*1.8)
		else:
			if kind!="carrier" and vel.z!=0: vel.z=-11.0*(0.26+0.74*parts.engine)*(0.76+0.24*parts.stern)
			for i in 5:
				compartments[i]=minf(1,compartments[i]+breaches[i]*d)
				breaches[i]=maxf(0,breaches[i]-0.00029*d*maxf(0.15,parts.engine))
			fire=maxf(0,fire-0.013*d)
			_integrity()
		pos+=vel*d

var ground
var custom:=false
var ships:=[]
var shots:=[]
var events:=[]
var _live:=[]
var _serial:=0
var _rng:=RandomNumberGenerator.new()
var _fleet:=false
var _time:=0.0
var _next_attack:=[0.0,0.0]
var _rotation:=[0,0]

func setup(kind:String):
	_fleet=kind=="fleet"
	_time=0
	_serial=0
	_rng.seed=194505
	ships.clear()
	_live.clear()
	shots.clear()
	events.clear()
	for side in 2:
		_next_attack[side]=0.0
		_rotation[side]=0
		ships.append(Base.new(side,"carrier" if _fleet else "airfield",Vector3(-2400+side*4800,0,0)))
	if _fleet:
		for side in 2:
			for i in 3:
				var station:Vector3=[Vector3(685,0,-410),Vector3(780,0,550),Vector3(1300,0,85)][i]
				station.x*=1-2*side
				var vessel:=Base.new(side,["battleship","cruiser","destroyer"][i],ships[side].pos+station)
				vessel.gun_timer=5.0+2.7*i+side*0.5
				ships.append(vessel)

# A seat can change owners while its last salvo is still in flight. The
# ordnance continues its trajectory but never credits the next occupant.
func clear_owner(id:int,players:Dictionary):
	for s in _live:
		if s.owner==id: s.owner=0
	for base in ships:
		if base.owner==id: base.owner=0
	for peer in players:
		var a=players[peer]
		if a.attacker==id: a.attacker=0

func reset_pilot(a:Dictionary):
	a.gun_cd=0.0
	a.rack_cd=0.0
	a.heat=0.0
	a.overheated=false
	a.burst_index=0
	a.shoot=false
	a.drop=false
	a.attacker=0
	a.bot_aim=0
	a.bot_cd=0.0
	a.bot_turn=0.0
	a.bot_return=false
	a.bot_role="patrol"
	a.select_at=0.0
	a.bot_egress=Vector3.ZERO
	a.bot_burst=0

func _event(kind:String,at:Vector3,source:=0):
	if events.size()>=96: events.pop_front()
	events.append([kind,at,source])

func _spawn(k:String,team:int,source:int,p:Vector3,v:Vector3,ttl:float):
	_serial+=1
	var shot:={"id":_serial,"team":team,"owner":source,"k":k,"pos":p,"v":v,"life":ttl,"travel":0.0,"wet":false}
	_live.append(shot)
	return shot

func _fire(a:Dictionary,d:float):
	var f=a.f
	a.gun_cd=maxf(0,a.gun_cd-d)
	a.rack_cd=maxf(0,a.rack_cd-d)
	a.heat=maxf(0,a.heat-d*0.18)
	if a.heat<0.29: a.overheated=false
	if a.shoot and a.gun_cd<=0.0 and f.ammo.gun>0 and f.hp.guns>0 and not a.overheated:
		var side:=1 if a.burst_index%2==0 else -1
		var i:=floori(a.burst_index*0.5)%3
		var x:float=(2.23+0.31*i) if a.team==1 else (2.44+0.28*i)
		var arm:Vector3=f.body*Vector3(x*side,-0.23,-1.84)
		var aim:Vector3=-f.body.z-arm/420.0
		if a.bot and a.bot_aim!=0:
			var intended:Vector3=a.bot_line
			if aim.normalized().dot(intended)>0.993: aim=intended-arm/420.0
		var scatter:=0.013 if a.bot else 0.003
		aim+=Vector3(_rng.randf_range(-scatter,scatter),_rng.randf_range(-scatter,scatter),_rng.randf_range(-scatter,scatter))
		var bullet=_spawn("gun",a.team,a.id,f.p+arm,aim.normalized()*810+f.vel,2.1)
		if ground!=null:bullet.origin=f.p+arm
		a.gun_cd=(0.12 if a.bot else 0.062)/maxf(f.hp.guns,0.39)
		a.burst_index+=1
		if a.bot:
			a.bot_burst+=1
			if a.bot_burst>=4:
				a.bot_burst=0
				a.gun_cd=1.05
		a.heat+=0.023
		a.overheated=a.heat>1.0
		f.ammo.gun-=1
		_event("gun",f.p+arm,a.id)
	if not a.drop or a.rack_cd>0 or not COOLDOWN.has(a.weapon): return
	var k:String=a.weapon
	if (not _fleet and k!="rocket") or f.ammo[k]<=0: return
	var count:int=f.ammo[k]
	var side:float=-1 if count%2==0 else 1
	var p:Vector3=f.p
	var v:Vector3=f.vel
	match k:
		"rocket":
			p+=f.body*Vector3(side*(3.6+0.44*floorf((8-count)/2.0)),-0.6,-1.7)
			v+=(-f.body.z-f.body.x*side*0.007).normalized()*380.0
		"bomb": p+=f.body*Flight.bomb_port(count)
		"torpedo":
			if p.y<7 or p.y>65 or f.speed>=115 or absf(f.pitch)>=0.24 or absf(f.bank)>=0.39: return
			p+=f.body*Vector3(0,-1.17,-1.25)
	_spawn(k,a.team,a.id,p,v,LIFE[k])
	f.ammo[k]-=1
	a.rack_cd=COOLDOWN[k]
	_event("release",p,a.id)

func _wound(a:Dictionary,point:Vector3,source:int,power:float):
	var f=a.f
	if f.state!="air": return
	var q:Vector3=f.body.transposed()*(point-f.p)
	var part:="engine"
	if absf(q.x)>1.85: part="left" if q.x<0 else "right"
	elif q.z>1.3: part="hook" if f.hook>0.85 and q.z>3 else "tail"
	elif f.gear>0.5 and q.y< -0.5: part="gear"
	elif q.z> -1: part="fuel"
	elif q.x>1: part="guns"
	if f.hp[part]<=0: part="engine" if f.hp.engine>0 else "fuel"
	a.attacker=source
	f.hurt(part,power)
	var total:float=f.hp.engine+f.hp.fuel+f.hp.left+f.hp.right+f.hp.tail
	if total<3.35 or power>=1.5: f.die("被击落")
	_event("hit",point,source)

func _intercept_air(s:Dictionary,start:Vector3,finish:Vector3,players:Dictionary,d:float)->bool:
	var first:=INF
	var victim
	var point:=Vector3.ZERO
	var ext:=Vector3(6.6,2.1,5.4)
	if s.k=="rocket": ext+=Vector3.ONE*0.55
	for id in players:
		var a=players[id]
		var f=a.f
		if a.team==s.team or f.state!="air" or f.p.distance_squared_to(finish)>1600: continue
		# Compare the swept round with the swept fuselage in the same interval.
		var inverse:Basis=f.body.transposed()
		var p:Vector3=(inverse*(start-f.p+f.vel*d))/ext
		var q:Vector3=(inverse*(finish-f.p))/ext
		var delta:=q-p
		var u:=clampf(-p.dot(delta)/maxf(0.000001,delta.length_squared()),0,1)
		if u>=first or (p+delta*u).length_squared()>1.0: continue
		first=u
		victim=a
		point=start.lerp(finish,u)
	if victim==null: return false
	var power:=1.8 if s.k=="rocket" else (0.12 if s.k=="aa" else 0.3)
	if s.has("vehicle"):power=clampf(s.caliber*0.009,0.06,0.91)
	_wound(victim,point,s.owner,power)
	if s.k=="rocket": _event("boom",point,s.owner)
	return true

func _sink(ship:Base):
	if ship.hp<=0 and not ship.sinking:
		ship.sinking=true
		_event("boom",ship.pos+Vector3.UP*ship.height,ship.owner)

func _advance(s:Dictionary,d:float,players:Dictionary)->bool:
	var start:Vector3=s.pos
	s.life-=d
	if s.k!="aa" and not s.wet: s.v.y-=GRAVITY*d
	s.pos+=s.v*d
	var finish:Vector3=s.pos
	if s.wet: s.travel+=start.distance_to(finish)
	if s.k in ["gun","rocket","aa"] and _intercept_air(s,start,finish,players,d): return true
	if s.k=="aa" and s.life<=0:
		if s.get("contact_only",false):return true
		_event("flak",finish)
		for id in players:
			var a=players[id]
			if a.team!=s.team and a.f.state=="air" and a.f.p.distance_squared_to(finish)<22*22:
				_wound(a,finish,0,0.12)
		return true
	if ground!=null and minf(start.y,finish.y)<365 and ground.impact(s,start,finish,self):return true
	if _fleet and minf(start.y,finish.y)<45 and s.k!="aa":
		for ship in ships:
			if s.team==ship.team or ship.sinking: continue
			var q=ship.intersect(start,finish,0.05 if s.k=="gun" else 0.42)
			if q==null: continue
			if s.k=="torpedo" and (not s.wet or s.travel<170.0):
				_event("splash",finish,s.owner)
				return true
			ship.damage(q,s.k,s.owner)
			_event("hit",ship.pos+q,s.owner)
			if s.k!="gun": _event("boom",ship.pos+q,s.owner)
			_sink(ship)
			return true
	if not _fleet and finish.y<16:
		for base in ships:
			if absf(finish.x-base.pos.x)<155 and absf(finish.z-base.pos.z)<645:
				if s.k=="rocket": _event("boom",finish,s.owner)
				return true
	if not s.wet and finish.y<=WATER:
		if s.k!="gun" and s.k!="aa": _event("splash",finish,s.owner)
		if s.k!="torpedo": return true
		s.wet=true
		s.pos.y=-0.57
		s.v.y=0.0
		s.v=s.v.normalized()*26
		s.life=55.0
		return false
	return s.life<=0

func _battery(ship:Base,d:float,players:Dictionary):
	ship.aa_timer-=d
	ship.gun_timer-=d
	if ship.parts.aa>0 and ship.aa_timer<=0:
		ship.aa_timer=0.18
		var distance:=1470.0 if ship.kind=="airfield" else 1320.0
		var nearest
		for id in players:
			var a=players[id]
			if ship.team==a.team or a.f.state!="air": continue
			var r:float=a.f.p.distance_to(ship.pos)
			if r<distance:
				distance=r
				nearest=a.f
		if nearest!=null:
			var side:=1 if nearest.p.x>ship.pos.x else -1
			var point:=ship.pos+Vector3(side*ship.beam*0.44,ship.height+1.6,-ship.length*0.22)
			if ship.kind=="airfield": point=ship.pos+Vector3(side*90,19,180 if nearest.p.z>ship.pos.z else -180)
			var lead:Vector3=nearest.p
			for i in 3: lead=nearest.p+nearest.vel*point.distance_to(lead)/475.0
			var spread:=21.0+distance*0.018
			if ship.parts.bridge<=0: spread*=1.6
			lead+=Vector3(_rng.randf_range(-1,1),_rng.randf_range(-1,1),_rng.randf_range(-1,1))*spread
			var t:=maxf(0.12,point.distance_to(lead)/475.0)
			_spawn("aa",ship.team,0,point,(lead-point)/t,t)
			ship.aa_timer=(0.8 if ship.kind in ["carrier","airfield"] else 1.65)/maxf(0.35,ship.parts.aa)
	if ship.kind in ["carrier","airfield"] or ship.parts.guns<=0 or ship.gun_timer>0: return
	var target
	var score:=INF
	for other in ships:
		if ship.team==other.team or other.sinking: continue
		var v:float=ship.pos.distance_to(other.pos)
		if other.kind=="carrier": v+=2000
		if other.kind==ship.kind: v-=1400
		if v<score:
			target=other
			score=v
	if target==null: return
	ship.target=target.pos
	var size:int={"battleship":3,"cruiser":2,"destroyer":1}[ship.kind]
	ship.gun_timer=(13.0+size*2.7)/maxf(0.48,ship.parts.guns)
	if ship.parts.bridge<=0: ship.gun_timer*=1.7
	for i in size:
		var source:=ship.pos+Vector3(0,ship.height+4,ship.length*(0.24 if i%2 else -0.24))
		var t:float=ship.pos.distance_to(target.pos)/445.0
		var goal:Vector3=target.pos+target.vel*t
		goal+=Vector3(_rng.randf_range(-50,50),2.5,_rng.randf_range(-128,128))
		var launch:Vector3=(goal-source)/t+Vector3.UP*0.5*GRAVITY*(t+d)
		_spawn("shell",ship.team,0,source,launch,t+3.0)
		if i==0: _event("heavy",source)

func _dispatch(side:int,players:Dictionary):
	if not _fleet or _time<_next_attack[side] or ships[1-side].sinking: return
	var pick
	var rank:=5
	for id in players:
		var a=players[id]
		if not a.bot or a.team!=side or a.f.state!="air": continue
		if a.bot_role=="strike": return
		if a.bot_role!="patrol" or a.f.ammo.bomb<=0: continue
		var distance:=posmod(a.slot-_rotation[side],4)
		if distance<rank:
			rank=distance
			pick=a
	_next_attack[side]=_time+1.0
	if pick!=null:
		pick.bot_role="strike"
		pick.bot_turn=0.0
		pick.bot_aim=0
		_rotation[side]=posmod(pick.slot+1,4)
		_next_attack[side]=_time+25.0

func _strike(a:Dictionary)->Vector3:
	var f=a.f
	if ground!=null:
		if f.ammo.bomb<=0:
			a.bot_role="return"
			return ships[a.team].pos+Vector3.UP*210
		if a.bot_turn>0:return f.p+a.bot_egress
		if a.get("select_at",0.0)<=_time:
			var lead_t:=sqrt(2.0*maxf(0,f.p.y-ground.height(f.p))/GRAVITY)
			a.cas_target=ground.target(a.team,a.id,lead_t)
			a.select_at=_time+0.60
		var aim:Vector3=a.cas_target
		var port:Vector3=f.p+f.body*Flight.bomb_port(f.ammo.bomb)
		var fall_t:float=(f.vel.y+sqrt(f.vel.y*f.vel.y+2*GRAVITY*maxf(0,port.y-aim.y)))/GRAVITY
		var miss:Vector3=port+f.vel*fall_t-aim
		if Vector2(miss.x,miss.z).length()<16 and a.rack_cd<=0 and ground.bombing_clear(a.team,a.id,aim):
			a.drop=true
			a.weapon="bomb"
			a.bot_turn=9
			a.bot_egress=f.vel.normalized()*710+Vector3.UP*73
		elif Vector2(f.p.x-aim.x,f.p.z-aim.z).length()<210:
			a.bot_turn=11
			a.bot_egress=f.vel.normalized()*785+Vector3.UP*78
		return aim+Vector3.UP*215
	var cv:Base=ships[1-a.team]
	if custom and cv.sinking:
		for s in ships:
			if s.kind=="carrier" and s.team!=a.team and not s.sinking:
				cv=s
				break
	if f.ammo.bomb<=0 or cv.sinking:
		a.bot_role="return"
		a.bot_turn=0.0
		return ships[a.team].pos+Vector3.UP*225
	if a.bot_turn>0: return f.p+a.bot_egress
	var eta:float=f.p.distance_to(cv.pos)/maxf(70,f.speed)
	var goal:Vector3=cv.pos+cv.vel*eta+Vector3.UP*192
	var origin:Vector3=f.p+f.body*Flight.bomb_port(f.ammo.bomb)
	var fall:float=(f.vel.y+sqrt(f.vel.y*f.vel.y+2*GRAVITY*maxf(0,origin.y-cv.height)))/GRAVITY
	var impact:Vector3=origin+(f.vel-cv.vel)*fall-cv.pos
	if absf(impact.x)<9 and absf(impact.z)<95 and fall>0.4 and a.rack_cd<=0.0:
		a.drop=true
		a.weapon="bomb"
		a.bot_turn=9.0
		a.bot_egress=f.vel.normalized()*670+Vector3.UP*37
	elif eta<2.8:
		# Reposition for another run rather than dropping in a tight turn.
		a.bot_turn=12.0
		a.bot_egress=f.vel.normalized()*670+Vector3.UP*75
	return goal

func _dogfight(a:Dictionary,players:Dictionary)->Vector3:
	var f=a.f
	if a.bot_cd<=0 or (a.bot_aim!=0 and (not players.has(a.bot_aim) or players[a.bot_aim].f.state!="air")):
		var score:=INF
		var best:=0
		for id in players:
			var other=players[id]
			if other.team==a.team or other.f.state!="air": continue
			var distance:float=f.p.distance_to(other.f.p)
			if id==a.bot_aim: distance*=0.78
			if other.get("bot_role","")=="strike":
				distance*=0.78
				if ground!=null and ground.threatens_column(a.team,other.f.p):distance*=0.55
			for wing_id in players:
				var wing=players[wing_id]
				if wing.id!=a.id and wing.team==a.team and wing.bot and wing.bot_aim==id and wing.f.state=="air": distance+=415
			if distance<score:
				score=distance
				best=id
		a.bot_aim=best
		a.bot_cd=0.62+0.07*a.slot
	if a.bot_turn>0: return f.p+a.bot_egress
	if not players.has(a.bot_aim) or players[a.bot_aim].f.state!="air":
		var phase:float=_time*0.134+a.slot*PI*0.5
		if ground!=null:
			return ground.cover(a.team,phase,a.slot)
		return (ships[0].pos+ships[1].pos)*0.5+Vector3(cos(phase)*770,320+a.slot*42,sin(phase)*770)
	var enemy=players[a.bot_aim].f
	var dist:float=f.p.distance_to(enemy.p)
	var diff:Vector3=enemy.p-f.p
	var v:Vector3=enemy.vel-f.vel
	var t:=dist/810.0
	for i in 2: t=(diff+v*t).length()/810.0
	var lead:Vector3=diff+v*t+Vector3.UP*(GRAVITY*0.5*t*t)
	a.bot_line=lead.normalized()
	if dist<116:
		a.bot_turn=3.0
		a.bot_egress=f.forward()*510+Vector3(120 if a.slot%2 else -120,145,0)
		return f.p+a.bot_egress
	a.shoot=dist<740 and (-f.body.z).dot(a.bot_line)>0.993
	var desired:Vector3=enemy.p+enemy.vel*minf(1.7,t)
	desired.y+=clampf((dist-750)*0.08,-7,122)
	return desired

func _bot(a:Dictionary,d:float,players:Dictionary):
	var f=a.f
	a.shoot=false
	a.drop=false
	a.bot_cd-=d
	a.bot_turn-=d
	if custom and a.climb>0:
		a.climb=maxf(0,a.climb-d)
		f.gear_cmd=0
		if f.speed>61:f.flap_cmd=0
		f.target_p=0.19
		# After liftoff use flight dynamics until gear has retracted.
		f.step(d,ships[a.team],0,0,0,0,false,false)
		if a.climb==0:f.use_strip()
		return
	var goal:Vector3
	var speed:=111.0
	if f.ammo.gun<=0 and a.bot_role=="patrol": a.bot_role="return"
	match a.bot_role:
		"return":
			var base:Base=ships[a.team]
			goal=base.pos+Vector3(470 if a.team==1 else -470,230,0)
			if not base.sinking and f.p.distance_to(goal)<242: a.bot_return=true
			speed=118
		"strike":
			goal=_strike(a)
			speed=103
		_: goal=_dogfight(a,players)
	var delta:Vector3=goal-f.p
	var yaw:=wrapf(atan2(delta.x,-delta.z)-f.heading,-PI,PI)
	var limit:float=(0.315 if a.bot_role=="patrol" else 0.258)*(0.4+0.6*minf(f.hp.left,f.hp.right))
	var rate:=clampf(yaw/d,-limit,limit)
	f.heading=wrapf(f.heading+d*rate,-PI,PI)
	f.bank=move_toward(f.bank,clampf(atan(rate*f.speed/9.81),-1.11,1.11),d*1.6)
	var pitch:=clampf(atan2(delta.y,maxf(90,Vector2(delta.x,delta.z).length())),-0.40,0.42)
	if f.p.y<85: pitch=maxf(pitch,0.3)
	if ground!=null:
		var ahead:Vector3=f.p+f.forward()*285
		if f.p.y<maxf(ground.height(ahead),ground.height(f.p))+84:pitch=maxf(pitch,0.32)
	f.pitch=move_toward(f.pitch,pitch,d*0.42*f.hp.tail)
	f.speed=move_toward(f.speed,speed*(0.62+0.38*f.hp.engine),d*5.9)
	if f.hp.engine<=0: f.pitch=-0.16
	f.vel=f.forward()*f.speed
	f.p+=f.vel*d
	f.since_launch+=d
	f.power=0.87
	f.rpm=f.power*f.hp.engine
	f.gear=0
	f.gear_cmd=0
	f.hook=0
	f.hook_cmd=0
	f.flaps=0
	f.flap_cmd=0
	f.target_h=f.heading
	f.target_p=f.pitch
	f.attitude()

func step(d:float,players:Dictionary):
	_time+=d
	for id in players:
		var a=players[id]
		if not a.has("burst_index"):
			var shoot:bool=a.shoot
			var drop:bool=a.drop
			reset_pilot(a)
			a.shoot=shoot
			a.drop=drop
	for ship in ships:
		ship.move(d)
		_sink(ship)
		if not ship.sinking: _battery(ship,d,players)
	if not custom:
		for side in 2: _dispatch(side,players)
	for id in players:
		var a=players[id]
		if a.f.state!="air": continue
		if a.bot: _bot(a,d,players)
		if ground!=null and a.f.p.y<365:
			var floor_y:float=ground.height(a.f.p)
			if floor_y>0.2 and a.f.p.y<=floor_y+1.2:
				a.f.die("撞击地面")
				continue
		_fire(a,d)
		if _fleet and a.f.p.y<44:
			for ship in ships:
				if ship==ships[a.get("base",a.team)] or ship.sinking: continue
				if ship.intersect(a.f.p-a.f.vel*d,a.f.p,1.3)!=null:
					a.f.die("撞击舰体")
					_event("boom",a.f.p,a.id)
					break
	for i in range(_live.size()-1,-1,-1):
		if _advance(_live[i],d,players): _live.remove_at(i)
	# Suppress excess render-only tracers, never unprocessed damage.
	shots.clear()
	for k in 2:
		for i in range(_live.size()-1,-1,-1):
			var s=_live[i]
			if (k==1)!=(s.k=="gun"): continue
			shots.append(s)
			if shots.size()>=MAX_VISIBLE: return
