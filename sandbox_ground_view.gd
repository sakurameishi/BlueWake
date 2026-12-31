extends RefCounted
## Render replica only. The host owns movement, fire, captures and casualties.
const Terrain=preload("res://island.gd")
const Ground=preload("res://sandbox_ground.gd")
const Theatre=preload("res://theatre.gd")
const Layout=preload("res://island_layout.gd")
const Works=preload("res://fortifications.gd")
const Unit=preload("res://ground_unit.gd")
const Models=preload("res://ground_models.gd")

var g
var code:String
var center:=Vector3.ZERO
var terrain
var forts
var zones:=[]
var objectives:=[]
var owners:=[1,1,1,1,1,1,1,1,1]
var control:=[0,0,0,0,0,0,0,0,0]
var strength:=[[0,0,0],[0,0,0]]
var repairs:=[0,0]
var units:=[]
var models=Models.new()
var _boats:=[]
var _boat_yaw:=0.0
var _event_id:=0
var _shot_id:=0
var _targets:=[]
var _last:=[]
var _trails:=[]
var _new:=true

func _init(game,plan:Dictionary):
	g=game
	code=plan.map
	if code=="sea":return
	terrain=Terrain.new()
	terrain.old_impacts=false
	g.world.add_child(terrain)
	terrain.build(code,Vector3.ZERO)
	forts=Works.new()
	g.world.add_child(forts)
	forts.setup(g,terrain)
	for v:Vector2 in Theatre.posts(code):zones.append(point(v.x,v.y))
	Layout.new().build(self)
	var dir:Vector2=Theatre.beaches(code)[plan.teams[0].beach][1]
	_boat_yaw=atan2(-dir.x,-dir.y)

func point(x:float,z:float)->Vector3:
	var p:=Vector3(x,0,z)
	p.y=maxf(0,terrain.height_at(p))
	return p

func apply(data:Array):
	if data.is_empty() or terrain==null:return
	for i in 9:
		owners[i]=int(data[0][i])>>7
		control[i]=int(data[0][i])&127
	repairs=data[7]
	var logs:Array=data[4]
	for i in range(maxi(0,_event_id-int(data[3])+logs.size()),logs.size()):_blast(int(logs[i]))
	_event_id=int(data[3])
	if _last!=data[1]:
		_update_units(data[1])
		_last=data[1]
	_update_boats(data[2])
	var shots:Array=data[6]
	if not _new:
		for i in range(maxi(0,_shot_id-int(data[5])+shots.size()),shots.size()):
			_tracer(int(shots[i])&255,int(shots[i])>>8)
	_shot_id=int(data[5])
	_new=false

func _blast(encoded:int):
	var k:=(encoded>>32)&7
	if k>=6:
		terrain.repair_strip(k*2-10)
		return
	var p:=Ground._point(encoded)
	p.y=((encoded>>35)&2047)*0.125
	var broken:int=forts.blast(p,Ground.BLAST[k],Ground.FORCE[k])
	if (encoded>>46)&1:
		var pit:Vector2=Ground.PIT[k]
		terrain.crater(p,pit.x,pit.y)
	if not _new and g.fx!=null:
		g.fx.earth_hit(p,Ground.BLAST[k]*0.48,code=="iwo")
		if broken>0:g.fx.smoke(p,4.2,true)

func _update_units(rows:Array):
	strength=[[0,0,0],[0,0,0]]
	while units.size()>rows.size():
		units.pop_back().model.queue_free()
		_targets.pop_back()
	for i in rows.size():
		var bits:=int(rows[i])
		var team:=(bits>>32)&1
		var kind:=(bits>>33)&3
		var dead:=bool((bits>>35)&1)
		var mg:=bool((bits>>48)&1)
		var aboard:=bool((bits>>49)&1)
		var p:=Ground._point(bits)
		p.y=0.31 if aboard else maxf(0,terrain.height_at(p))
		var yaw:=((bits>>36)&63)*TAU/64.0
		var aim:=((bits>>42)&63)*TAU/64.0
		var high:=bool((bits>>51)&1)
		var k:String=Ground.KINDS[kind]
		if not dead:strength[team][kind]+=1
		var u=units[i] if i<units.size() else null
		if u!=null and ((u.dead and not dead) or u.kind!=k or u.us!=(team==0)):
			u.model.queue_free()
			u=null
		if u==null:
			u=Unit.new()
			u.setup(g.world,models,k,team==0,(team==1)==g.japanese,p,yaw,i,mg)
			if i==units.size():
				units.append(u)
				_targets.append({})
			else:units[i]=u
		if u.pos.distance_squared_to(p)>100:u.pos=p
		if dead:
			if not u.dead:
				u.pos=p
				u.pose(terrain,0)
				u.hurt(2,p,models)
				if k!="rifle" and not _new and g.fx!=null:g.fx.explode(p,4.8,false,true)
			continue
		var flash:=bool((bits>>50)&1)
		_targets[i]={"p":p,"yaw":aim if flash and k=="rifle" else yaw,"aim":aim,
			"pitch":0.64 if high else 0.095,"aboard":aboard}
		if (k=="aa" or mg) and flash and not _new and g.fx!=null:g.fx.flash(u.barrel(),1.0)

func _update_boats(rows:Array):
	while _boats.size()>rows.size():_boats.pop_back().model.queue_free()
	for i in rows.size():
		var bits:=int(rows[i])
		var p:=Ground._point(bits)
		if i>=_boats.size():
			var boat:Node3D=models.build("landing",true)
			g.world.add_child(boat)
			boat.rotation.y=_boat_yaw
			boat.position=p
			_boats.append({"model":boat,"p":p})
		_boats[i].p=p
		_boats[i].model.get_node("Ramp").rotation.x=-float(bits>>32)*0.102

func _tracer(a:int,b:int):
	if g.fx==null or a>=units.size() or b>=units.size() or _trails.size()>=48:return
	var u=units[a]
	var start:Vector3=u.barrel()
	var dir:Vector3=units[b].aim_point()-start
	if dir.length()<1.0 or dir.length()>560:return
	var tank:bool=u.kind=="tank"
	var node:Node3D=g.fx.tracer(u.kind)
	node.position=start
	node.basis=Basis.looking_at(dir,Vector3.UP if absf(dir.normalized().y)<0.99 else Vector3.RIGHT)
	var speed:=310.0 if tank else 530.0
	_trails.append({"node":node,"t":dir.length()/speed,"v":dir.normalized()*speed,"tank":tank})
	g.fx.flash(start,2.8 if tank else 0.58)
	if g.sound!=null:g.sound.at("light" if tank else "aa",start,0.62 if tank else 0.23)

func step(d:float):
	if terrain==null:return
	forts.step(d)
	forts.secondary.clear()
	for b in _boats:
		b.model.position=b.model.position.move_toward(b.p,7.15*d)
	for i in units.size():
		var u=units[i]
		if u.dead:
			if u.burn_time>0:
				u.burn_time-=d
				u.smoke_time-=d
				if u.smoke_time<0 and g.fx!=null:
					u.smoke_time=0.26
					g.fx.smoke(u.pos+Vector3.UP,1.8,true)
			continue
		var to:Dictionary=_targets[i]
		u.heading=rotate_toward(u.heading,to.yaw,d*4.8)
		var before:Vector3=u.pos
		u.pos=u.pos.move_toward(to.p,d*(7.2 if to.aboard else (11.2 if u.kind=="tank" else 5.6)))
		u.vel=(u.pos-before)/maxf(d,0.0001)
		if to.aboard:u.model.transform=Transform3D(Basis(Vector3.UP,-u.heading),u.pos)
		else:u.pose(terrain,d)
		if u.mount!=null:
			u.mount.rotation.y=rotate_toward(u.mount.rotation.y,u.heading-to.aim,d*2.4)
			u.gun.rotation.x=move_toward(u.gun.rotation.x,to.pitch,d*1.4)
	for i in range(_trails.size()-1,-1,-1):
		var t:Dictionary=_trails[i]
		t.node.position+=t.v*minf(d,t.t)
		t.t-=d
		if t.t<=0:
			if t.tank:g.fx.earth_hit(t.node.position,1.7,code=="iwo")
			t.node.queue_free()
			_trails.remove_at(i)
