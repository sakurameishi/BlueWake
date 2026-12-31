extends RefCounted
# Chart coordinates are surveyed metres, centred on the same origin as the
# simulation. The plate is cached by island, orders remain live.
const Theatre=preload("res://theatre.gd")
const Terrain=preload("res://sandbox_terrain.gd")
const Plan=preload("res://sandbox_plan.gd")
const SECTORS=preload("res://island_ops.gd").SECTORS
const AREA:=Rect2(620,120,766,526)
const INK:=Color("081d25")
const PAPER:=Color("e1e8d9")
const GOLD:=Color("f2c47d")
const TEAM:=[Color("88d7ef"),Color("ff9980")]
const NAV:=Color("aacdd1")
const LAT:=Color("9bccd325")
const MERIDIAN:={"iwo":"IWO JIMA","okinawa":"OKINAWA","sea":"WESTERN PACIFIC"}
const BEACHES:={"iwo":["南段","中段","北段"],"okinawa":["北段","中段","南段"]}
var _maps:={}
var _coasts:={}
var _targets:=[]
var _origin:=Vector2.ZERO
var _scale:float

func _build(code:String):
	if _maps.has(code):return
	var t=Terrain.survey(code)
	var img:=Image.create(t.PITCH,t.NZ+1,false,Image.FORMAT_RGBA8)
	var earth:=Color("918265") if code=="iwo" else Color("657f64")
	var soil:=Color("cabb92")
	var grid:PackedFloat32Array=t._grid
	for y in range(1,t.NZ):
		for x in range(1,t.NX):
			var i:int=t.PITCH*y+x
			var h:=grid[i]
			if h<=0.0:continue
			var gradient:=2*h-grid[i-1]-grid[i-t.PITCH]
			var slope:=clampf(gradient*0.021,-0.45,0.4)
			var c:=earth.lerp(soil,clampf(h/170.0,0,1))
			if h<4:c=soil
			c=c.lightened(slope) if slope>0 else c.darkened(-slope)
			if floori(h/18)!=floori(grid[i-1]/18) or floori(h/18)!=floori(grid[i-t.PITCH]/18):c=c.darkened(0.22)
			img.set_pixel(x,y,c)
	_maps[code]=ImageTexture.create_from_image(img)
	_coasts[code]=t._shoreline.duplicate()
	_coasts[code].append(_coasts[code][0])

func _point(q:Vector2)->Vector2:
	return _origin+q*_scale

func _ship(plan:Dictionary,t:int,i:int)->Vector2:
	var v:=Plan.center(plan,t,i)
	return _point(Vector2(v.x,v.z))

func _plot(code:String):
	_origin=AREA.get_center()+Vector2(0,8)
	_scale=0.106
	if code=="iwo":_scale=0.059
	if code=="okinawa":
		_scale=0.0465
		_origin.y+=27

func _grid(u):
	u.draw_rect(AREA,Color("102d3a"))
	for k in range(-10,11):
		var x:=_origin.x+1000*k*_scale
		var y:=_origin.y+1000*k*_scale
		if x>AREA.position.x and x<AREA.end.x:u.line(x,AREA.position.y,x,AREA.end.y,LAT)
		if y>AREA.position.y and y<AREA.end.y:u.line(AREA.position.x,y,AREA.end.x,y,LAT)
	u.draw_rect(AREA,Color("83a9b066"),false,1.2)
	for i in 4:
		var d:=Vector2(1 if i%2==0 else -1,1 if i<2 else -1)
		var p:=AREA.get_center()-AREA.size*d*0.5
		u.draw_line(p,p+Vector2(16*d.x,0),NAV,2)
		u.draw_line(p,p+Vector2(0,16*d.y),NAV,2)

func _relief(u,code:String):
	_build(code)
	var offset:=Terrain.CORNER-Vector2.ONE*Terrain.CELL*0.5
	var sz:=Vector2(Terrain.PITCH,Terrain.NZ+1)*Terrain.CELL*_scale
	var line:=PackedVector2Array()
	for pt:Vector2 in _coasts[code]:line.append(_point(pt))
	u.draw_polyline(line,Color("69b5c71f"),17,true)
	u.draw_polyline(line,Color("87d1ca36"),7,true)
	u.draw_texture_rect(_maps[code],Rect2(_point(offset),sz),false)
	u.draw_polyline(line,Color("d7c997"),1,true)
	for route in Theatre.lines(code):
		var path:=PackedVector2Array()
		for v in route:path.append(_point(v))
		u.draw_polyline(path,Color("e9dfc3bd"),1.2,true)
	for field in Theatre.fields(code):
		var p:=_point(Vector2(field.center.x,field.center.z))
		var r:Vector2=Vector2.UP.rotated(field.heading)*field.half_length*_scale
		u.draw_line(p-r,p+r,INK,5.8,true)
		u.draw_line(p-r,p+r,PAPER,1.6,true)

func _arrow(u,a:Vector2,b:Vector2,c:Color):
	u.draw_line(a,b,c,2.0,true)
	var end:=b.direction_to(a)
	for d in [-0.57,0.57]:u.draw_line(b,b+8.0*end.rotated(d),c,2.0,true)

func _fleet_marker(u,p:Vector2,t:int,n:int,active:bool,hot:bool):
	var c:Color=TEAM[t]
	if active:
		u.draw_circle(p,19,INK,true,-1,true)
		u.ring(p,18,c,2)
		u.draw_colored_polygon(PackedVector2Array([p+Vector2(-11,1),p+Vector2(11,1),p+Vector2(6,6),p+Vector2(-7,6)]),c)
		u.box(p.x-6,p.y-4,12,4,c)
		u.box(p.x-3,p.y-8,4,4,c)
	else:
		u.draw_circle(p,13,INK)
		u.ring(p,13,Color(c,0.78),1.2)
		u.txt(p.x,p.y+5,["甲","乙","丙"][n],14,c,u.bold,1)
	if hot:u.ring(p,23,GOLD,1.6)

func _stations(u,e,all_positions:bool):
	for t in 2:
		var team:Dictionary=e.plan.teams[t]
		var selected:int=team.station
		for i in 3:
			if not all_positions and i!=selected:continue
			var p:=_ship(e.plan,t,i)
			var r:=Rect2(p-Vector2.ONE*22,Vector2.ONE*44)
			var active:=i==selected
			var hot:bool=r.has_point(e._mouse_pos) or (active and all_positions and e.side==t)
			_fleet_marker(u,p,t,i,active,hot)
			_targets.append([r,["station",i,t]])
			if active:
				var left:bool=p.x<_origin.x
				var align:=2 if left else 0
				if minf(p.x-AREA.position.x,AREA.end.x-p.x)<103:align=2-align
				var x:float=p.x+(-27 if align==2 else 27)
				var count:int=team.carrier+team.battleship+team.cruiser+team.destroyer
				u.txt(x,p.y-2,e.SIDES[t]+" · "+e.STATIONS[i],16,TEAM[t],u.bold,align,true)
				u.txt(x,p.y+18,"%d 艘"%count,15,NAV,u.regular,align,true)

func _airbase(u,p:Vector2,selected:bool):
	u.draw_circle(p,10,INK,true,-1,true)
	u.ring(p,10,GOLD if selected else PAPER,1.3)
	u.line(p.x-6,p.y,p.x+6,p.y,PAPER,2)
	u.line(p.x,p.y-6,p.x,p.y+6,PAPER,2)
	u.line(p.x-2,p.y+5,p.x+2,p.y+5,PAPER,1.7)

func _posts(u,e,labels:bool):
	var code:String=e.plan.map
	var order:Dictionary=e.plan.teams[e.side]
	var selected:int=e.post if e.layer=="post" else order.route
	var banks:=[[],[]]
	var positions:=Theatre.posts(code)
	var user:Color=TEAM[e.side]
	for j in 9:
		var point:=_point(positions[j])
		var field:=j in [2,4]
		var active:bool=selected==j and labels
		if field:_airbase(u,point,active)
		else:
			u.draw_circle(point,6.5,INK,true,-1,true)
			u.draw_circle(point,3.7,GOLD if active else PAPER,true,-1,true)
		if active:u.ring(point,15,GOLD,2)
		var side:=int(j in ([3,5,7,8] if code=="iwo" else [2,4,5,6]))
		banks[side].append(Vector2(point.y,j))
		var r:=Rect2(point-Vector2.ONE*11,Vector2.ONE*22)
		_targets.append([r,["post",j]])
		if not labels and field:
			var left:bool=code=="iwo" and j==4
			var x:=point.x+(-15 if left else 15)
			u.txt(x,point.y+6,SECTORS[code][j],15,PAPER,u.bold,2 if left else 0,true)
	if not labels:return
	for bank in 2:
		banks[bank].sort()
		var count:int=banks[bank].size()
		var next:=194.0
		for k in count:
			var j:=int(banks[bank][k].y)
			var point:=_point(positions[j])
			var x:=637.0 if bank==0 else 1205.0
			var y:=clampf(point.y-18,next,598.0-(count-k)*56)
			next=y+56
			var box:=Rect2(x,y,164,39)
			var joint:=Vector2(box.end.x if bank==0 else x,y+19)
			var hot:bool=j==selected or box.has_point(e._mouse_pos)
			var c:Color=GOLD if hot else PAPER
			u.draw_line(point+point.direction_to(joint)*11,joint,Color(c,0.82 if hot else 0.38),1.15,true)
			u.draw_rect(box,Color("0b212ced"))
			u.draw_rect(box,Color(c,0.85 if hot else 0.22),false,1.3)
			u.txt(x+10,y+25,"%02d"%(j+1),15,user,u.digits)
			u.txt(x+36,y+25,SECTORS[code][j],16,c,u.bold)
			for n in 3:u.box(x+134+n*7,y+14,4,12,user if order.garrison[j]>n else Color("35505b"))
			_targets.append([box,["post",j]])

func _beaches(u,e,preview:bool):
	var code:String=e.plan.map
	var beaches:=Theatre.beaches(code)
	var selected:int=e.plan.teams[0].beach
	for i in range(3):
		var active:=selected==i
		if not active and not preview:continue
		var edge:=_point(beaches[i][0])
		var dir:Vector2=beaches[i][1]
		var mark:=edge-dir*(60 if preview else 33)
		var pos:=mark-dir*10
		var box:=Rect2(pos-Vector2.ONE*16,Vector2.ONE*32)
		var tone:Color=GOLD if active else TEAM[0]
		_arrow(u,mark+dir*8,edge,tone)
		u.draw_circle(pos,14,INK,true,-1,true)
		u.ring(pos,16 if box.has_point(e._mouse_pos) else 14,tone,1.7)
		u.txt(pos.x,pos.y+5,["A","B","C"][i],15,tone,u.digits,1)
		_targets.append([box,["beach",i]])
		if preview:
			var x:float=pos.x+(-23 if code=="okinawa" else 23)
			u.txt(x,pos.y+5,BEACHES[code][i]+"滩头",16,tone,u.bold,2 if code=="okinawa" else 0,true)

func _compass(u):
	var p:=Vector2(1346,175)
	u.ring(p,16,Color(NAV,0.56),1.2)
	u.txt(p.x,p.y-22,"N",15,NAV,u.digits,1)
	u.draw_colored_polygon(PackedVector2Array([p+Vector2.UP*17,p+Vector2(6,10),p+Vector2(0,6),p+Vector2(-6,10)]),PAPER)
	var width:=1000*_scale
	u.line(650,616,650+width,616,PAPER,2)
	for i in 3:u.line(650+width*i/2,611,650+width*i/2,617,PAPER,1.6)
	u.txt(661+width,620,"1 km",14,PAPER,u.digits)

func _ocean(u,e):
	var a:=_ship(e.plan,0,e.plan.teams[0].station)
	var b:=_ship(e.plan,1,e.plan.teams[1].station)
	var centre:=a.lerp(b,0.5)
	var radius:=minf(132,minf(centre.y-AREA.position.y,AREA.end.y-centre.y)-8)
	for n in range(1,4):
		var r:=n*radius/3
		u.ring(centre,r,Color("8fc9d342"),1.2)
		for i in 16:
			var dir:=Vector2.UP.rotated(i*PI/8.0)
			u.draw_line(centre+dir*(r-4),centre+dir*r,Color("8fc9d34f"),1.2)
	var v:=a.direction_to(b)
	for hand in [-1,1]:
		var delta:Vector2=v*hand
		var start:=a if hand==1 else b
		var end:=centre-delta*22
		var c:Color=TEAM[0 if hand==1 else 1]
		u.draw_dashed_line(start+delta*24,end,Color(c,0.66),1.5,9.0)
		u.draw_line(end,end-delta.rotated(0.48)*11,c,2)
		u.draw_line(end,end-delta.rotated(-0.48)*11,c,2)
	u.txt(centre.x,centre.y+31,"%.1f km"%(a.distance_to(b)/_scale*0.001),17,PAPER,u.digits,1,true)

func draw(u,e):
	var code:String=e.plan.map
	_targets.clear()
	_plot(code)
	_grid(u)
	var detail:bool=e.page==2
	var stations:bool=detail and e.layer=="station"
	if code!="sea":
		_relief(u,code)
		var beaches:bool=detail and e.layer=="beach"
		_posts(u,e,detail and not (stations or beaches))
		if not detail or beaches:_beaches(u,e,beaches)
	else:_ocean(u,e)
	if not detail or stations or code=="sea":_stations(u,e,stations)
	u.txt(645,161,e.MAP_NAMES[code],24,PAPER,u.bold)
	u.txt(645,183,MERIDIAN[code],14,NAV,u.digits)
	_compass(u)
	var title:String=e.MODE_NAMES[e.MODES.find(e.plan.mode)]
	if detail:
		title={"station":"选择舰队集结区","beach":"选择登陆点","route":"选择主攻目标","post":"选择驻防据点"}.get(e.layer,title)
	u.txt(1359,622,title,16,GOLD,u.bold,2,true)

func pick(_e,p:Vector2)->Array:
	for item in _targets:
		if item[0].has_point(p):return item[1]
	return []
