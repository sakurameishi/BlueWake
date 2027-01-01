extends Node3D
## One set of physical waypoints per local driver. Anchors, not visible
## props, determine the service radius and are identical on the server.
const Armor=preload("res://armor.gd")
const Workshop=preload("res://depot_model.gd")
const ACTIVE:=Color("67e4b2")
const PAUSED:=Color("f5ad5c")
const INACTIVE:=Color("98a5ac")
var points:=[]
var nearest:=-1
var here:=-1
var _g
var _clock:=0
var _mask:=-1

func setup(v):
	_g=v.g
	var centers:Array=v.l.zones.duplicate()
	centers.append(v._base)
	for i in centers.size():
		var at:Vector3=centers[i]
		var stand:=_stand(v.l,at,i)
		var node=Workshop.new()
		add_child(node)
		node.position=stand
		node.rotation.y=atan2(stand.x-at.x,stand.z-at.z)
		node.set_status(4)
		points.append({"id":i,"center":at,"node":node,"status":4,"base":i==Armor.BASE_ID,
			"radius":Armor.BASE_RADIUS if i==Armor.BASE_ID else Armor.POST_RADIUS})
	update(v)

func _process(_delta:float):
	if _g.armor==null or _g.armor.depots!=self:queue_free()

func _stand(l,p:Vector3,id:int)->Vector3:
	# Leave the control point, spawn lane, runway and through roads open.
	# The depot can sit beside the perimeter of a runway or a large ruin.
	var best:=p
	var score:=INF
	for j in 48:
		var angle:float=id*2.10+j*2.39996
		var r:=14.+float(j%6)*1.6 if id==Armor.BASE_ID else 22.+float(j%12)*3.8
		var q:=p+Vector3(cos(angle),0,sin(angle))*r
		q.y=l.terrain.height_at(q)
		if q.y<=.5 or l.terrain.blocked(q) or l.forts.obstructed(q,4.3):continue
		var local:Vector3=q-l.terrain.position
		if l.terrain._near_strip(Vector2(local.x,local.z),42):continue
		var roll:=0.
		for corner:Vector3 in [Vector3(4,0,4),Vector3(-4,0,4),Vector3(4,0,-4),Vector3(-4,0,-4)]:
			roll=maxf(roll,absf(l.terrain.height_at(q+corner)-q.y))
		if roll<score:
			score=roll
			best=q
		if roll<.26:break
	best.y=l.terrain.height_at(best)
	return best

func update(v):
	var now:=Time.get_ticks_msec()
	var key:int=(v.posts<<14)|(v.unsafe<<3)|v.in_service
	if key==_mask and now<_clock:return
	_clock=now+180
	_mask=key
	var closest:=INF
	nearest=-1
	here=-1
	for site in points:
		var bit:int=1<<int(site.id)
		var online:bool=site.base or (v.posts&bit)!=0
		var state:=4
		if online:state=2 if (v.unsafe&bit)!=0 else 1
		var dist:float=Vector2(v.u.pos.x-site.center.x,v.u.pos.z-site.center.z).length()
		if dist<=site.radius:
			if here<0 or site.base:here=site.id
			if v.in_service==2 and online:state=2
		if state!=site.status:
			site.node.set_status(state)
			site.status=state
		if dist<160:
			site.node.position.y=v.l.terrain.height_at(site.node.position)
		if state==1 and (dist<closest or (site.base and dist<=site.radius)):
			closest=dist
			nearest=site.id
	if here>=0 and points[here].status==1:nearest=here

func location(id:int)->String:
	return "后方基地" if id==Armor.BASE_ID else "%02d 号站"%(id+1)

func description(v)->String:
	if nearest<0:return "暂无安全整备站"
	var delta:Vector3=points[nearest].center-v.u.pos
	var distance:=Vector2(delta.x,delta.z).length()
	if distance<=points[nearest].radius:return location(nearest)+"   ·   已进站"
	var bearing:=posmod(roundi(rad_to_deg(atan2(delta.x,-delta.z))),360)
	return "%s   %03d°   %d m"%[location(nearest),bearing,ceili(distance)]

func symbol(ui,at:Vector2,id:int,size:=8.0):
	var c:=ACTIVE if points[id].status==1 else (PAUSED if points[id].status==2 else INACTIVE)
	ui.draw_circle(at,size+1.0,Color("091a21ed"))
	ui.ring(at,size,c,1.55)
	var d:=Vector2(.707,-.707)
	var tip:=at+d*size*.35
	ui.draw_line(at-d*size*.66,tip,c,2.1,true)
	for s in [-1.,1.]:ui.draw_line(tip,tip+d.orthogonal()*size*.32*s+d*size*.16,c,2.1,true)
	if points[id].status!=1:ui.draw_line(at-Vector2.ONE*.64*size,at+Vector2.ONE*.64*size,c,1.8,true)
