extends RefCounted
# One contested strip shared by the two teams. It is separate from the
# carrier so that deck traffic, missions and the pilot keep their identities.
const Flight=preload("res://flight.gd")
var fixed_base:=false
var index:int
var heading:float
var basis:Basis
var half_length:float
var half_width:float
var hangars:Array[Vector2]
const CONSOLIDATE:=12.0
const CLEARANCE:=4200.0
var g
var center:Vector3
var pos:Vector3
var vel:=Vector3.ZERO
var sinking:=false
var label:String
var us:=false
var secure:=0.0
var repairs:=0.0
var damage:=""
var departures:=0
var recoveries:=0
var traffic
var stage:=""
var _lane_time:=0.0
var _lane_friend:=false
var _plane
var _strip:=AiStrip.new()
var _duration:=0.0
var _entry:=Vector3.ZERO
var _tangent:=Vector3.ZERO
var _touch:=Vector3.ZERO
var _lane_cd:=0.0

func world(q:Vector3)->Vector3:
	return center+basis*q

func local(p:Vector3)->Vector3:
	return basis.transposed()*(p-center)

func _init(game,spec:Dictionary):
	g=game
	index=spec.index
	center=g.land.center+spec.center
	heading=spec.heading
	basis=Basis(Vector3.UP,-heading)
	half_length=spec.half_length
	half_width=spec.half_width
	hangars=spec.hangars
	pos=center-Vector3.UP*Flight.DECK_Y
	_strip.pos=pos
	fixed_base=spec.has("base_label")
	label=spec.base_label if fixed_base else g.land.SECTORS[g.land.code][index]
	us=g.land.owners[index]
	secure=CONSOLIDATE

func operational()->bool:
	return secure>=CONSOLIDATE and repairs<=0 and g.land.owners[index]==us

func usable()->bool:
	return us!=g.japanese and operational()

func status()->String:
	var owner:="美军" if us else "日军"
	if fixed_base:owner="苏军" if us else "德军"
	if repairs>0:return "%s · %s抢修 %ds"%[owner,damage,ceili(repairs)]
	if secure<CONSOLIDATE:
		return owner+(" · 接管 %ds"%ceili(CONSOLIDATE-secure) if secure>0 else " · 争夺中")
	return owner+(" · 可补给" if usable() else " · 敌机起降")

func impact(p:Vector3,kind:String):
	if fixed_base:return
	if kind not in ["bomb","raid","shell","impact","rocket","fuel","tank"]:return
	var q:=local(p)
	if q.y>23 or absf(q.z)>half_length+20 or absf(q.x)>200:return
	var crater:=float({"tank":3,"rocket":5,"shell":11,"fuel":8}.get(kind,15))
	var runway:=absf(q.x)<=half_width+crater and absf(q.z)<=half_length+crater
	var hangar:=false
	for site in hangars:
		if absf(q.x-site.x)<18+crater and absf(q.z-site.y)<18+crater:
			hangar=true
			break
	if not runway and not hangar:return
	var delay:=62.0 if runway else 44.0
	if kind=="rocket":delay*=0.6
	elif kind=="tank":delay=12
	if delay<=repairs:return
	damage="跑道" if runway else "机库"
	if repairs<=0:g.ops.radio(label+"  /  "+damage+"中弹，暂停起降。")
	repairs=delay

func step(d:float):
	if traffic!=null and (traffic.dead or traffic.gone):_release()
	_lane_cd=maxf(0,_lane_cd-d)
	if fixed_base:return
	if g.land.owners[index]!=us:
		us=g.land.owners[index]
		secure=0.0
		g.ops.radio(label+"  /  "+("我军接管，检查跑道。" if us!=g.japanese else "机场易手，改回母舰补给。"))
	var control:float=g.land.control[index]
	if (us and control<0.72) or (not us and control>0.28):secure=0
	elif secure<CONSOLIDATE:
		secure=minf(CONSOLIDATE,secure+d)
		if secure>=CONSOLIDATE and usable():g.ops.radio(label+"  /  跑道开放，可落地补给。")
	if repairs>0:
		repairs=maxf(0,repairs-d)
		if repairs<=0:
			g.land.terrain.repair_strip(index)
			g.ops.radio(label+"  /  抢修完成。")
	var f=g.f
	if g.field!=self or not f.runway or f.state in ["dead","air"]:return
	# A hit or change of hands during the one-second blackout must never
	# teleport an aircraft to the carrier or grant supplies from the enemy.
	if not usable() and f.state in ["service","parked"]:
		f.state="deck"
		f.timer=0
		f.brakes=true
		f.notify("整备中断  /  "+status(),4)
	if f.state=="deck" and repairs>0:
		f.brakes=true
		if f.message_time<=0:f.notify(status(),1.1)

func occupied_by_player()->bool:
	var f=g.f
	if f.state in ["dead","ground"] or us==g.japanese:return false
	if f.state!="air":return f.runway and g.field==self
	var q:=local(f.p)
	return absf(q.x)<270 and q.z> -half_length-100 and q.z<half_length+1790 and q.y<236 and (f.gear_cmd>0 or g.guidance or g.approach.armed)

func cleared(friendly:bool)->bool:
	return operational() and (us!=g.japanese)==friendly and traffic==null and _lane_cd<=0 and not occupied_by_player()

func _release():
	traffic=null
	_plane=null
	stage=""
	_lane_cd=3.0

func depart(a,friendly:bool)->bool:
	if not cleared(friendly):return false
	traffic=a
	_lane_friend=friendly
	_lane_time=0
	stage="depart"
	a.airbase=g.fields.find(self)
	a.model.visible=true
	_plane=Flight.new()
	_plane.runway=true
	_plane.respot(self)
	_plane.power=1
	_plane.brakes=false
	_plane.ammo.bomb=2 if a.bomber else 0
	_sync(a)
	return true

func _sync(a):
	a.pos=_plane.p
	a.vel=_plane.vel
	a.heading=_plane.heading
	a.pitch=_plane.pitch
	a.bank=_plane.bank
	a.model.transform=Transform3D(_plane.body,a.pos)
	a.model.set_undercarriage(_plane)
	a.model.pose(g.t,_plane.rpm,_plane.gear,0,_plane.flaps,0,_plane.pitch_cmd,a.stores if _lane_friend else a.stores(),a.hp)
	if _lane_friend:a.speed=_plane.speed

func _leave(a,climb:bool):
	a.airbase=-1
	if _lane_friend:
		a.state="waveoff" if climb else "return"
		a.status="复飞" if fixed_base else "转回母舰"
		a.timer=5
	else:
		a.returning=true
		a.launched=false
	if _plane!=null:
		_plane.gear=0
		a.model.set_undercarriage(_plane)
	_release()

func _depart_step(a,d:float):
	# Cancel the ground roll if a raid has cut the runway. An aircraft
	# already in the air continues its climb instead of popping offscreen.
	if _plane.state=="deck" and (not operational() or (us!=g.japanese)!=_lane_friend):
		_plane.power=0
		_plane.brakes=true
		_plane.step(d,self,0,0,0,0,false,true)
		_sync(a)
		if _plane.ground_v<0.05:
			if _lane_friend and us!=g.japanese:
				g.wing._recover(a,true)
			else:
				a.gone=true
				a.model.visible=false
			_release()
		return
	if _plane.state=="air":
		_plane.gear_cmd=0
		if _plane.speed>61:_plane.flap_cmd=0
		_plane.target_p=0.17
	_plane.step(d,self,0,0,0,1 if _plane.state=="deck" else 0,false,false)
	_sync(a)
	if _plane.state=="dead":
		a.dead=true
		_release()
	elif _plane.state=="air" and a.pos.y>pos.y+78:
		departures+=1
		a.age=0.0
		if _lane_friend:
			a.state="return" if a.returning else "mission"
			a.status="返航" if a.returning else "出击"
		_release()

func _arrive(a,friendly:bool):
	traffic=a
	_lane_friend=friendly
	_lane_time=0
	stage="base"
	_plane=Flight.new()
	_plane.runway=true
	_plane.respot(self)
	_plane.gear=0
	_plane.strut=Vector3.ZERO
	_plane.state="air"
	_plane.brakes=false
	_plane.p=a.pos
	_plane.vel=a.vel
	_plane.speed=a.vel.length()
	_plane.heading=a.heading
	_plane.pitch=a.pitch
	_plane.bank=a.bank
	_plane.rpm=0.65
	_plane.attitude()
	if friendly:a.status="机场进近"


# AI aircraft join from a live position, bank through the traffic pattern
# and hand off to Flight for tyre contact, wheel rotation and braking.
class AiStrip:
	var pos:Vector3
	var vel:=Vector3.ZERO
	var sinking:=false
	func usable()->bool:return true

func _pattern(a,d:float):
	var fix:=pos+basis*Vector3(320*a.slot,170,half_length+1400)
	var q:Vector3=fix-_plane.p
	var speed:=move_toward(_plane.speed,73,5*d)
	var turn:=wrapf(atan2(q.x,-q.z)-_plane.heading,-PI,PI)
	_plane.heading+=clampf(turn,-0.43*d,0.43*d)
	_plane.bank=move_toward(_plane.bank,clampf(turn*2,-0.86,0.86),d*1.45)
	var target:=clampf(atan2(q.y,maxf(90,Vector2(q.x,q.z).length())),-0.28,0.34)
	target=maxf(target,g.land.avoid(_plane.p,_plane.heading,speed))
	_plane.pitch=move_toward(_plane.pitch,target,0.43*d)
	_plane.vel=_plane.forward()*speed
	_plane.p+=_plane.vel*d
	_plane.speed=speed
	_plane.attitude()
	_sync(a)
	if q.length()<260:
		stage="final"
		_lane_time=0
		_entry=_plane.p
		_tangent=_plane.vel*4.0
		_touch=pos+basis*Vector3(0,Flight.HEIGHT,half_length-205)
		_duration=clampf(basis.z.dot(_entry-_touch)/54.0,23.0,36.0)
		if _lane_friend:a.status="机场下滑"
	elif _lane_time>138:_leave(a,true)

func _glide(a,d:float):
	var progress:=minf(1,_lane_time/_duration)
	var end:=_touch+basis*Vector3(0,0.075,1)*(_duration*17)
	var next:=_entry.bezier_interpolate(_entry+_tangent,end,_touch,progress)
	_plane.vel=(next-_plane.p)/d
	_plane.speed=_plane.vel.length()
	_plane.p=next
	_plane.gear=move_toward(_plane.gear,1,d*0.5)
	_plane.heading=atan2(_plane.vel.x,-_plane.vel.z)
	_plane.pitch=asin(clampf(_plane.vel.normalized().y,-0.4,0.4))
	_plane.bank=move_toward(_plane.bank,0,d)
	_plane.attitude()
	_sync(a)
	if basis.z.dot(_plane.p-_touch)<32:
		stage="brake"
		_plane.target_h=heading
		_plane.target_p=-0.075
		_plane.power=0.12

func _stop(a,d:float):
	var airborne:bool=_plane.state=="air"
	if not airborne:_plane.power=0
	_plane.step(d,_strip,0,0,0,0,false,not airborne,true)
	_sync(a)
	if airborne and _plane.state=="rollout":
		g.sound.at("touch",a.pos,0.65)
		if _lane_friend:
			a.state="rollout"
			a.status="机场刹车"
	if _plane.state=="parked":
		recoveries+=1
		if _lane_friend:a.landed=true
		else:
			a.gone=true
			a.model.visible=false
		_release()
	elif _plane.state=="dead":
		a.dead=true
		_release()

func cycle(a,d:float,friendly:bool)->bool:
	if a.dead or a.gone:return false
	if a!=traffic:
		if not a.returning or a.airbase<0:return false
		if not cleared(friendly):
			a.airbase=-1
			return false
		_arrive(a,friendly)
	_lane_time+=d
	if stage=="depart":_depart_step(a,d)
	elif not (operational() and (us!=g.japanese)==friendly) or occupied_by_player():
		if _plane.state=="air":
			_leave(a,true)
			return false
		_stop(a,d)
	elif stage=="base":_pattern(a,d)
	elif stage=="final":_glide(a,d)
	elif stage=="brake":_stop(a,d)
	return true
