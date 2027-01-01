extends RefCounted
## Shared cartography for the command map and the driver's scrolling map.
const East=preload("res://east_layout.gd")
const Berlin=preload("res://berlin_layout.gd")
const WALL:=Color("352f29")
const RAIL:=Color("221e1b")
const QUAY:=Color("c9b187")
const DITCH:=Color("234e61")
const HOUSING:={"farm":Vector2(11,8),"tenement":Vector2(16,13),"ruin":Vector2(16,13),
	"factory":Vector2(22,13),"archway":Vector2(16,13)}
const COVER:={"bunker":Vector2(10,7),"sandbags":Vector2(6,2),"barricade":Vector2(6,1.2),
	"masonry":Vector2(8,0.55),"wreck":Vector2(5.6,2.2)}

static func draw(img:Image,land,offset:Vector2,scale:float):
	var river:=East.river(land.code)
	if not river.is_empty():
		var points:=PackedVector2Array()
		for p in river:points.append(offset+p*scale)
		_polygon(img,points,Color("21465b"))
		var bridge:=offset+East.BRIDGE*scale
		_box(img,bridge,East.BRIDGE_AXIS,Vector2(84,25)*scale,WALL)
		_box(img,bridge,East.BRIDGE_AXIS,Vector2(84,16)*scale,QUAY)
		for line in [Berlin.VIADUCT]+Berlin.RAIL_BEDS:
			var width:=maxf(1.14,scale*(8 if line==Berlin.VIADUCT else 2.5))
			for i in range(1,line.size()):
				var a:Vector2=offset+line[i-1]*scale
				var b:Vector2=offset+line[i]*scale
				var d:=a.distance_to(b)
				_box(img,(a+b)*0.5,a.direction_to(b),Vector2(d,width),RAIL)
				if line==Berlin.VIADUCT:
					var gap:=maxf(4.2,scale*15)
					for j in ceili(d/gap):
						_box(img,a+a.direction_to(b)*(j+0.25)*gap,a.direction_to(b),Vector2(1.2,width+2),RAIL)
	else:
		# Two dark rails and regularly spaced sleepers stay legible at
		# overview scale. The road cutting crosses the track east of town.
		for i in range(1,East.RAIL.size()):
			var a:Vector2=offset+East.RAIL[i-1]*scale
			var b:Vector2=offset+East.RAIL[i]*scale
			var axis:=a.direction_to(b)
			var dist:=a.distance_to(b)
			var thickness:=maxf(1.4,4.5*scale)
			_box(img,(a+b)*0.5,axis,Vector2(dist,thickness),RAIL)
			var gap:=maxf(4.5,scale*17)
			for j in ceili(dist/gap):
				var p:=a+axis*((j+0.3)*gap)
				_box(img,p,axis,Vector2(maxf(1.14,scale*3),thickness+2.3),RAIL)
			if thickness>2.9:
				_box(img,(a+b)*0.5,axis,Vector2(dist,thickness-2.2),QUAY)
	var city:bool=land.code=="berlin"
	for pair in (East.CUTS if city else East.DRAINS):
		var a:Vector2=offset+pair[0]*scale
		var b:Vector2=offset+pair[1]*scale
		var width:=maxf(1.24,scale*(10.2 if city else 5.84))
		var d:=a.distance_to(b)
		var axis:=a.direction_to(b)
		if width>2.0:_box(img,(a+b)*0.5,axis,Vector2(d,width+1.4),WALL)
		_box(img,(a+b)*0.5,axis,Vector2(d,width),DITCH)
	var tile:=Rect2(Vector2.ZERO,img.get_size())
	for site in land.forts.sites:
		if site.dead:continue
		var center:=offset+Vector2(site.pos.x-land.center.x,site.pos.z-land.center.z)*scale
		var landmark:bool=site.kind=="landmark"
		if not tile.grow((135 if landmark else 20)*scale+2).has_point(center):continue
		var axis:=Vector2(site.frame.basis.x.x,site.frame.basis.x.z)
		if landmark:
			var extent:Vector3=site.parts[0].bounds.size
			var size:=Vector2(extent.x,extent.z)*scale
			_box(img,center,axis,size,WALL)
			if minf(size.x,size.y)>5:
				_box(img,center,axis,size-Vector2(2,2),Color("514539"))
		elif HOUSING.has(site.kind):
			var size:Vector2=HOUSING[site.kind]*scale
			var color:=Color("625343") if site.kind=="ruin" else Color("433b32")
			if site.kind=="factory":color=Color("383633")
			_box(img,center,axis,size.max(Vector2(1,1)),color)
			if site.kind=="archway" and scale>0.14:
				_box(img,center,axis,Vector2(5.6*scale,size.y),QUAY)
		elif site.kind=="trench":
			for j in range(-2,3):
				var p:=center+axis*(5.78*j*scale)-axis.orthogonal()*(1.05*scale*signi(j)*(absi(j)%2))
				var size:=Vector2(maxf(1.2,6.4*scale),maxf(1.5,6.2*scale))
				_box(img,p,axis.rotated(-float(j%2)*0.39),size,Color("452f22"))
				if size.y>3.0:_box(img,p,axis.rotated(-float(j%2)*0.39),Vector2(size.x,1.2),QUAY)
		elif COVER.has(site.kind) and (site.kind=="bunker" or scale>0.20):
			_box(img,center,axis,(Vector2(COVER[site.kind])*scale).max(Vector2(1.45,1.45)),WALL)

static func _box(img:Image,c:Vector2,axis:Vector2,size:Vector2,color:Color):
	var x:=axis*size.x*0.5
	var z:=-axis.orthogonal()*size.y*0.5
	_polygon(img,PackedVector2Array([c-x-z,c+x-z,c+x+z,c-x+z]),color)

static func _polygon(img:Image,points:PackedVector2Array,color:Color):
	var lower:=points[0].y
	var upper:=lower
	for p in points:
		lower=minf(lower,p.y)
		upper=maxf(upper,p.y)
	for y in range(maxi(0,floori(lower)),mini(img.get_height(),ceili(upper))):
		var v:=y+0.5
		var row:=PackedFloat32Array()
		for j in points.size():
			var a:=points[j-1]
			var b:=points[j]
			if (a.y<=v)==(b.y<=v):continue
			row.append(lerpf(a.x,b.x,(v-a.y)/(b.y-a.y)))
		row.sort()
		for j in range(1,row.size(),2):
			var left:=maxi(0,floori(row[j-1]))
			var right:=mini(img.get_width(),ceili(row[j]))
			if left<right:img.fill_rect(Rect2i(left,y,right-left,1),color)
