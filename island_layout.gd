extends RefCounted
# The terrain, flight deck, ground commander and map all share this survey.
const T=preload("res://theatre.gd")
const S=preload("res://iwo_survey.gd")
const RAD:={"bunker":8.6,"cave":10.0,"wall":6.1,"tree":3.0,"post":13.3,"obstacle":2.5,
	"hangar":21.0,"airframe":8.0,"fuel":10.0,"house":8.1,"tower":6.5,"shed":8.0,
	"sandbags":4.0,"stores":4.4,"trench":15.6,"revetment":9.2}
var _land
var _rng:=RandomNumberGenerator.new()
var _oki:=false
var _sites:={}
var _fields:Array
var _taxi:=[]
var _lanes:=[]
var _guns:=[]
var _roads:=[]
var _reserved:=[]
var _posts:Array

func build(land):
	_land=land
	_oki=land.code=="okinawa"
	_rng.seed=19450401 if _oki else 19450219
	_posts=T.posts(land.code)
	_fields=T.fields(land.code)
	_roads=T.lines(land.code)
	_guns=T.batteries(land.code)
	for f in _fields:
		var n:=Vector2.UP.rotated(f.heading)
		var p:=Vector2(f.center.x,f.center.z)
		_lanes.append([p,n,f.half_length])
	if not _oki:
		for key in S.AIRSTRIPS:
			if not key.ends_with("_main"):_taxi.append(S.path(S.AIRSTRIPS[key],1.0))
	for b in T.beaches(land.code):
		_roads.append(PackedVector2Array([b[0],b[0]+b[1]*108,_posts[b[2]]]))
	for path in _roads:
		for j in range(1,path.size()):
			var a:Vector2=path[j-1]
			var b:Vector2=path[j]
			_reserved.append([Rect2(a,Vector2.ZERO).expand(b).grow(46.0),a,b])
	# The capture position is an actual observation post at the side of
	# the approach. Movement lanes do not pass through its footprint.
	for i in _posts.size():
		var site:Dictionary={}
		var target:Vector2=_posts[1] if i!=1 else T.beaches(land.code)[1][0]
		var kind:="tower" if i in [2,4] else ("house" if _oki and i in [0,5] else "bunker")
		for j in 110:
			var p:Vector2=_posts[i]+Vector2.RIGHT.rotated(i*1.7+j*2.4)*(15+0.92*j)
			site=_place(kind,p,p.direction_to(target))
			if not site.is_empty():break
		if site.is_empty():
			for k in 84:
				var alt:Vector2=_posts[i]+Vector2.RIGHT.rotated(k*2.4)*(26+k)
				site=_place("sandbags",alt,alt.direction_to(target))
				if not site.is_empty():break
		assert(not site.is_empty(),"Unavailable observation site "+str(i))
		land.objectives.append(site)
	for f in _fields:_field(f)
	if _oki:_okinawa()
	else:_iwo()
	_littoral()
	for gun in _guns:
		var pos:Vector2=gun[0]
		var facing:=pos.direction_to(_posts[1])
		_place("revetment",pos-facing*17,-facing)
		_place("stores",pos+facing.orthogonal()*15.5,facing)
		_place("sandbags",pos+facing*14.2,facing)
	_approaches()
	_land.terrain.dress_battlefield(land.zones,land.forts.sites)

# Scatter short mutually supporting bays on alternate sides of the routes
# actually used by the two armies. Keep the through lane clear. A fresh
# random stream ensures that the original island landmarks never move.
func _approaches():
	var rng:=RandomNumberGenerator.new()
	rng.seed=56041 if _oki else 56042
	var excluded:=_posts.duplicate()
	for beach in T.beaches(_land.code):
		for offset in [0,56,244]:excluded.append(beach[0]+beach[1]*offset)
	for road:PackedVector2Array in _roads:
		var dist:=rng.randf_range(30,56)
		var bank:=1.0 if rng.randf()<.5 else -1.0
		for i in range(1,road.size()):
			var length:=road[i-1].distance_to(road[i])
			var axis:=road[i-1].direction_to(road[i])
			while dist<length:
				var at:=road[i-1]+axis*dist
				var gap:=rng.randf_range(46,78)
				dist+=gap
				bank=-bank
				var outward:=axis.orthogonal()*bank
				var face:=axis.rotated(rng.randf_range(-.52,.52))*(-1 if rng.randf()<.55 else 1)
				var choice:=rng.randf()
				# Sea-facing ash and the volcanic ridges use fieldworks;
				# only the Okinawa village roads have stone boundaries.
				var kind:="trench" if choice<.19 else ("wall" if choice<.44 and _oki else "sandbags")
				for attempt in 4:
					var trial:=kind if attempt==0 else "sandbags"
					var r:float=RAD[trial]
					var shoulder:=outward if attempt<2 else -outward
					var pos:=at+shoulder*(r+rng.randf_range(9.7,15.5))+axis*rng.randf_range(-7,7)
					if not _open_bay(pos,face,r,excluded):continue
					if _place(trial,pos,face).is_empty():continue
					# Return wall, offset so there is an exit on both sides.
					if trial!="trench" and rng.randf()<.47:
						var flank:=face.orthogonal()
						if flank.dot(shoulder)<0:flank=-flank
						var wing:=pos+flank*(r+3)-face*6.5
						if _open_bay(wing,-flank,4,excluded):_place("sandbags",wing,-flank)
					break
			dist-=length

func _open_bay(p:Vector2,face:Vector2,r:float,excluded:Array)->bool:
	for q:Vector2 in excluded:
		if p.distance_squared_to(q)<(r+19)*(r+19):return false
	var y:=_height(p)
	if y<1.2:return false
	var edge:=face.orthogonal()*r*.91
	for ledge:Vector2 in [edge,-edge,face*2.7,-face*2.7]:
		var h:=_height(p+ledge)
		if h<.56 or absf(h-y)>(.54 if r<7 else .85):return false
	return true

func _height(p:Vector2)->float:
	return _land.point(p.x,p.y).y

func _free(p:Vector2,r:float,furniture:bool)->bool:
	for line in _lanes:
		var d:Vector2=p-line[0]
		var along:=absf(d.dot(line[1]))
		if along<line[2]+1030 and absf(d.cross(line[1]))<r+(68.0 if along<line[2]+95 else 85.0):return false
	for line in _taxi:
		if p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,line[0],line[1]))<pow(29+r,2):return false
	if not furniture:
		for segment in _reserved:
			if not segment[0].has_point(p):continue
			if p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,segment[1],segment[2]))<pow(r+9,2):return false
		for gun in _guns:
			if p.distance_squared_to(gun[0])<pow(r+6,2):return false
	var cell:=Vector2i((p/56).floor())
	for a in range(cell.x-1,cell.x+2):
		for b in range(cell.y-1,cell.y+2):
			for item in _sites.get(Vector2i(a,b),[]):
				if p.distance_squared_to(item[0])<pow(r+item[1],2):return false
	return true

func _place(kind:String,p:Vector2,facing:Vector2,furniture:=false)->Dictionary:
	var r:float=RAD[kind]
	var h:=_height(p)
	if h<0.68 or not _free(p,r,furniture):return {}
	var lateral:=facing.orthogonal()*r*0.85
	var depth:=facing*minf(r,5)
	var tilt:=absf(_height(p+lateral)-_height(p-lateral))
	var fall:=absf(_height(p+depth)-_height(p-depth))
	if kind not in ["tree","cave","obstacle"]:
		if tilt>maxf(1.6,r*0.23) or fall>2.45:return {}
	var cell:=Vector2i((p/56).floor())
	if not _sites.has(cell):_sites[cell]=[]
	_sites[cell].append([p,r])
	var at:Vector3=_land.center+Vector3(p.x,h,p.y)
	return _land.forts.place(kind,at,atan2(-facing.x,-facing.y))

func _field(f:Dictionary):
	var centre:=Vector2(f.center.x,f.center.z)
	var along:=Vector2.UP.rotated(f.heading)
	var right:=Vector2.RIGHT.rotated(f.heading)
	for pos in f.hangars:
		var p:Vector2=centre+right*pos.x-along*pos.y
		var out:Vector2=right*signf(pos.x)
		_place("hangar",p,-out,true)
		for side in [-1.0,1.0]:
			_place("airframe",p-out*45+along*side*11,-out.rotated(side*0.17),true)
			_place("wall",p+out*26+along*side*8,-out,true)
			_place("stores",p+along*side*32,along,true)
		_place("shed",p+out*30+along*39,-out)
		_place("revetment",p-out*19-along*45,out)
		_place("post",p+out*61-along*31,-out)
		_place("fuel",p+out*76+along*14,-out)
	for side in [-1.0,1.0]:
		for j in 13:
			var at:Vector2=centre+along*(-590+j*98)+right*side*_rng.randf_range(246,307)
			_place("trench" if j%3==0 else "revetment",at,right*side)
			_place("sandbags",at+along*19,right*side)
			if j%4==1:_place("bunker",at+along*33,right*side)

# Choose traversable shelves along a real crest. The embrasure looks
# downhill towards the approach. Reserve the reverse slope for stores.
func _line(path:PackedVector2Array,approach:Vector2,depth:int,interval:=42.0):
	var travel:=0.0
	var serial:=0
	for j in range(1,path.size()):
		var a:=path[j-1]
		var b:=path[j]
		var dir:=a.direction_to(b)
		var length:=a.distance_to(b)
		while travel<length:
			var anchor:=a+dir*travel
			var front:=dir.orthogonal()
			if front.dot(approach-anchor)<0:front=-front
			var high:=-INF
			var p:=anchor
			for step in range(-3,4):
				var sample:=anchor+front*step*10.5
				var h:=_height(sample)
				var slope:=absf(_height(sample+dir*11)-_height(sample-dir*11))
				var score:=h-0.7*slope-absf(step)*0.26
				if score>high and slope<3.2:
					p=sample
					high=score
			if high>1:
				var aim:=front.rotated(_rng.randf_range(-0.12,0.12))
				var strong:=serial%5==1
				_place("bunker" if strong else "trench",p,aim)
				if strong:
					_place("revetment",p+dir*22-front*14,front)
					_place("stores",p-front*21,front)
				if serial%3!=0:_place("sandbags",p+front*18,front)
				if depth>1:
					var back:=p-front*_rng.randf_range(49.0,79.0)
					_place("trench" if serial%4 else "post",back,-dir if serial%3 else aim)
					if serial%3==1:_place("stores",back-dir*19,front)
					if serial%7==1:_place("shed",back-front*21,front)
					if serial%4==1:_place("revetment",back-front*38,front)
			serial+=1
			travel+=interval*_rng.randf_range(0.83,1.19)
		travel-=length

func _caves(anchor:Vector2,span:float):
	for i in 24:
		var p:=anchor+Vector2.RIGHT.rotated(2.4*i)*span*sqrt(float(i+1)/24.0)
		var slope:=Vector2(_height(p-Vector2(13,0))-_height(p+Vector2(13,0)),
			_height(p-Vector2(0,13))-_height(p+Vector2(0,13)))
		if slope.length()<3.1 or _height(p)<12:continue
		if not _oki and p.distance_to(S.local(S.PLACES.suribachi_crater,1.0))<165:continue
		var down:=slope.normalized()
		if _place("cave",p,down).is_empty():continue
		_place("sandbags",p+down*13,down)
		_place("stores",p+down.orthogonal()*16,down)

func _village(street:PackedVector2Array,palms:bool):
	for j in range(1,street.size()):
		var from:=street[j-1]
		var to:=street[j]
		var road:=from.direction_to(to)
		var n:=road.orthogonal()
		var t:=0.0
		while t<from.distance_to(to):
			var sign_side:float=-1 if _rng.randf()<0.5 else 1
			var side:=n*sign_side
			var at:=from+road*t+side*_rng.randf_range(20,51)
			var face:=-side.rotated(_rng.randf_range(-0.21,0.21))
			if not _place("house" if _rng.randf()>0.17 else "shed",at,face).is_empty():
				_place("wall",at+face*16,face)
				_place("stores",at-road*14,face)
				if palms:
					_place("tree",at+side*12,face)
					_place("tree",at+side*14+road*9,face)
					_place("wall",at+road*13,road)
			t+=_rng.randf_range(22,38) if palms else _rng.randf_range(48,77)

func _iwo():
	# Emplacements follow the two defense belts and the separate volcanic
	# stronghold, with no huts or palm plantations on the ash beaches.
	var sea:=Vector2(1010,2040)
	_line(S.path(S.PRIMARY,1.0),sea,2,40)
	_line(S.path(S.SECONDARY,1.0),Vector2(-273,197),2,51)
	_line(S.path(S.SURIBACHI,1.0),_posts[1],2,35)
	_line(S.path([Vector2(94,900),Vector2(146,832),Vector2(165,727),Vector2(194,689)],1.0),_posts[1],1)
	_line(S.path([Vector2(406,662),Vector2(465,641),Vector2(493,648),Vector2(539,662)],1.0),sea,2,33)
	_line(S.path([Vector2(335,252),Vector2(414,283),Vector2(505,246),Vector2(583,283),Vector2(657,304)],1.0),_posts[4],1)
	_line(S.path([Vector2(505,189),Vector2(539,195),Vector2(605,161)],1.0),_posts[7],2)
	for key in ["hill382","hill362A","hill362B","hill362C","suribachi_crater","quarry"]:
		_caves(S.local(S.PLACES[key],1.0),334 if key=="suribachi_crater" else 219)
	for key in ["kita","nishi","minami","motoyama","higashi"]:
		var p:=S.local(S.PLACES[key],1.0)
		_village(PackedVector2Array([p+Vector2(-136,105),p,p+Vector2(175,-58)]),false)

func _okinawa():
	# Villages follow the road and river. The southern lines face north,
	# curving east to anchor the flank on Conical Hill.
	for i in [0,1,3,6,8,11]:_village(_roads[i],true)
	_village(PackedVector2Array([Vector2(-2500,2230),Vector2(-2120,2050),Vector2(-1750,2025),_posts[8]]),true)
	_line(PackedVector2Array([Vector2(-1790,-2390),Vector2(-1380,-2360),Vector2(-815,-2420)]),_posts[1],1)
	_line(PackedVector2Array([Vector2(-1375,-985),Vector2(-1080,-870),Vector2(-730,-741),Vector2(-315,-761)]),_posts[4],1)
	_line(PackedVector2Array([Vector2(-1650,244),Vector2(-1293,139),_posts[6],Vector2(-318,313),Vector2(247,538)]),_posts[5],2,34)
	_line(PackedVector2Array([Vector2(-1873,1096),_posts[7],Vector2(-721,816),Vector2(-637,904)]),_posts[6],2,33)
	_line(PackedVector2Array([Vector2(-2269,1876),_posts[8],Vector2(-994,1720),Vector2(-588,1644),Vector2(310,1430),Vector2(684,1182)]),_posts[7],2,36)
	for p in [_posts[6],_posts[7],_posts[8],Vector2(310,1430)]:_caves(p,341)
	for k in 5:
		var p:=Vector2(-1650+k*371,435+k*259)
		for j in 38:_place("tree",p+Vector2(_rng.randf_range(-247,247),_rng.randf_range(-76,76)),Vector2.UP)

func _littoral():
	var strips:=[]
	if _oki:
		for b in T.beaches("okinawa"):strips.append([b[0],b[1],158])
	else:
		for pair in S.LANDING.values():
			var ends:=S.path(pair,1)
			strips.append([ends[0].lerp(ends[1],0.5),ends[0].direction_to(ends[1]).orthogonal(),ends[0].distance_to(ends[1])*0.48])
	for segment in strips:
		var inward:Vector2=segment[1]
		if not _oki and inward.y>0:inward=-inward
		var across:=inward.orthogonal()
		for j in range(-9,10):
			var p:Vector2=segment[0]+across*(segment[2]*j/9)
			if abs(j)>1 and j%2==0:_place("obstacle",p+inward*_rng.randf_range(28,54),across)
			if j in [-7,6]:
				var at:=p+inward*_rng.randf_range(102,155)
				var face:=(across*signi(-j)-inward*0.65).normalized()
				_place("bunker",at,face)
				_place("trench",at+inward*25,-inward)
				_place("sandbags",at-inward*12,face)
