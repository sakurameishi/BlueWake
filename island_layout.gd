extends RefCounted
# Local metre coordinates. A private seed keeps art variations independent
# of the streams used for the battle, shell dispersion and air patrols.
const SIDES:=[-1.0,1.0]
var _land
var _rng:=RandomNumberGenerator.new()
var _okinawa:=false

func build(land):
	_land=land
	_okinawa=land.code=="okinawa"
	_rng.seed=19450417 if _okinawa else 19450227
	for i in land.zones.size():
		var zone:Vector3=land.zones[i]-land.center
		var kind:="tower" if i==4 else "bunker"
		if _okinawa and i in [0,5]:kind="house"
		land.objectives.append(land.forts.place(kind,land.zones[i],PI))
		if i==4:_airfield()
		else:_strongpoint(i,zone.x,zone.z)
	_beaches()
	_outposts()
	_land.terrain.dress_battlefield(land.zones,land.forts.sites)

func _place(kind:String,x:float,z:float,yaw:=0.0):
	# Both threshold approaches remain free of structures and vegetation.
	if absf(x-320)<94 and absf(z)<2060:return
	var ground:Vector3=_land.point(x,z)
	if ground.y<0.83:return
	_land.forts.place(kind,ground,yaw)

func _airfield():
	# A gated command compound behind the tower leaves the taxiways open.
	for side:float in SIDES:
		_place("house",527,side*36,PI/2)
		_place("house",625,side*55,PI/2)
		_place("stores",625,side*39,PI/2)
		_place("revetment",584,side*91,PI*0.5*side)
		for k in 5:
			_place("wall",578,side*(15+k*12),PI/2)
			_place("sandbags",640,side*(21+k*7.4),PI/2)
		var x:=320+side*163
		for z:float in [-480,-310,-150,150,310,480]:
			_place("hangar",x,z,side*PI/2)
			_place("airframe",320+side*119,z+9,side*1.34)
			_place("airframe",320+side*119,z-10,side*1.34)
			for k in 3:
				_place("wall",x+side*23,z+(k-1)*12,PI/2)
			_place("stores",x,z+26)
			_place("stores",x+side*8,z+26)
		for sign_z:float in SIDES:
			_place("fuel",x+side*54,sign_z*392)
			_place("house",x+side*34,sign_z*212)
			_place("bunker",x+side*43,sign_z*571,PI if sign_z>0 else 0.0)
			_place("revetment",x+side*8,sign_z*596,PI if sign_z>0 else 0.0)
			_place("sandbags",x,sign_z*64,0)
			# The maintenance line runs outwards from the taxi lanes to
			# arched stores, fuel revetments and a staggered supply camp.
			for j in 3:
				_place("shed",320+side*(137+j*15),sign_z*398,0)
				_place("wall",320+side*(193+j*12),sign_z*370,0)
				_place("shed",320+side*232,sign_z*(437+j*34))
				_place("house",320+side*256,sign_z*(420+j*29),PI*0.5)
			for j in 4:
				_place("airframe",320+side*(117+j*20),sign_z*259,side*0.48)
				_place("post",320+side*(266+_rng.randf_range(-3,3)),sign_z*(209+j*23),0.07)
				_place("stores",320+side*225,sign_z*(220+j*13))
				_place("sandbags",320+side*(224+j*7),sign_z*200)
			for j in 11:
				_place("tree",320+side*(299+_rng.randf_range(-5,5)),sign_z*(218+j*24),_rng.randf_range(0,TAU))
			for j in 5:
				_place("revetment",320+side*(153+22*j),sign_z*647,PI if sign_z>0 else 0.0)
			for j in 3:_place("trench",320+side*(116+35*j),sign_z*696,0.15*side)
		_place("bunker",x+side*112,0,PI)
		for k in 6:
			_place("tree",x+side*130,260+k*17,_rng.randf_range(0,TAU))

func _strongpoint(i:int,x:float,z:float):
	# Keep corridors at ±42 and ±88 m on both sides of every
	# objective. They serve as tank routes and AA deployment sites.
	var village:=_okinawa and i in [0,3,5]
	var depot:=(_okinawa and i==2) or (not _okinawa and i==5)
	for side:float in SIDES:
		_place("bunker",x+side*133,z-42,PI+side*0.23)
		# A web of forward fire trenches, perpendicular communication
		# trenches and rear bivouacs leaves a vehicle lane on each flank.
		_place("trench",x+side*63,z-16,0.14*side)
		_place("trench",x+side*62,z+92,-0.1*side)
		_place("trench",x+side*20,z+60,PI*0.5+0.08*side)
		_place("trench",x+side*19,z+98,-0.11*side)
		_place("trench",x+side*115,z-71,PI*0.5+0.06*side)
		_place("trench",x+side*16,z-119,0.15*side)
		_place("trench",x+side*62,z-127,-0.14*side)
		_place("trench",x+side*117,z+11,PI*0.5+0.12*side)
		_place("post",x+side*15,z-157,side*0.05)
		_place("post",x+side*122,z-150,side*0.06)
		_place("post",x+side*122,z-183,side*0.06)
		_place("shed",x+side*155,z-201,PI/2)
		for count in 4:
			_place("tree",x+side*(24+_rng.randf_range(-5,5)),z-123-count*15,_rng.randf_range(0,TAU))
			_place("stores",x+side*(119+count*9),z-132)
		for count in 3:
			_place("post",x+side*(217+count*39),z+_rng.randf_range(37,48),_rng.randf_range(-0.15,0.15))
			_place("post",x+side*(217+count*39),z+_rng.randf_range(64,71),_rng.randf_range(-0.15,0.15))
			_place("tree",x+side*(214+count*39),z+16,_rng.randf_range(0,TAU))
			_place("tree",x+side*(215+count*39),z+103,_rng.randf_range(0,TAU))
		_place("revetment",x+side*65,z+47,PI-side*0.24)
		_place("revetment",x+side*128,z-109,side*0.3)
		for k in 3:
			_place("sandbags",x+side*(9+7.44*k),z+19+3.2*k,side*0.47)
			_place("wall",x+side*64,z-42-k*12,PI/2)
			_place("stores",x+side*18,z-55-k*10,_rng.randf_range(-0.15,0.15))
		for k in 4:
			_place("wall",x+side*(113+k*12),z+27,0)
			if _okinawa or i<6:
				_place("house",x+side*162,z-50-k*24,_rng.randf_range(-0.15,0.15))
		if village:
			# Staggered farm courtyards, garden walls and a back lane.
			for j in 7:
				_place("house",x+side*(138.0+14*(j%2)),z+69+j*22,_rng.randf_range(-0.24,0.24))
				_place("wall",x+side*114,z+63+j*12,PI/2)
				_place("tree",x+side*(184+_rng.randf_range(-7,7)),z+59+j*23,_rng.randf_range(0,TAU))
		elif depot:
			for j in 3:
				_place("fuel",x+side*214,z-22-j*34)
				for k in 3:
					_place("stores",x+side*(200+10*k),z+5+j*10,_rng.randf_range(-0.19,0.19))
				_place("revetment",x+side*222,z+132+j*23,PI*0.5*side)
		else:
			# Staggered firing bays on the approaches to the ridges.
			var stagger:=float(i%3)*7
			for k in 4:
				var px:=x+side*(123+k*15)
				var pz:=z+90+stagger+sin(k*1.2)*17
				_place("revetment",px,pz,PI-side*(k-2)*0.18)
				_place("sandbags",px,pz+15,-side*0.25)
		if _okinawa:
			for j in 8:
				_place("tree",x+side*_rng.randf_range(174,192),z-44-j*18,_rng.randf_range(0,TAU))
		elif i>=6:
			for j in 4:
				_place("bunker",x+side*(154+31*j),z-174-12*j,PI+side*0.3)
				_place("stores",x+side*(154+31*j),z-191-12*j)
	_place("fuel",x+189,z-178)
	_place("bunker",x-62,z-194)

func _beaches():
	for x:float in [-910,165,1360]:
		for j in range(-9,10):
			if absi(j)<2:continue
			var u:=x+j*21
			var z:=3300.0
			while z>1450 and _land.point(u,z).y<1.1:z-=18
			_place("obstacle",u,z-22,_rng.randf_range(-1,1))
			if j%2==0:_place("obstacle",u+7,z-37,_rng.randf_range(-1,1))
			if absi(j)==6:_place("bunker",u,z-120,PI)

func _outposts():
	# The approaches between objectives are also physically defensible.
	# Use a light screen on the two flanks and a deeper line before the ridge.
	for column in 3:
		for row in 2:
			var origin:Vector3=_land.zones[row*3+column]-_land.center
			var next:Vector3=_land.zones[(row+1)*3+column]-_land.center
			for k in 2:
				var post:=origin.lerp(next,0.36+k*0.28)
				var side:=1.0 if (k+column)%2==0 else -1.0
				var x:=post.x+side*154
				var z:=post.z
				if column==1 and row==0:x=320+side*296
				_place("bunker",x,z,PI+side*0.36)
				_place("stores",x+25,z-28)
				_place("stores",x+14,z-26)
				_place("house",x-26,z-31,0.21*side)
				for j in 4:
					_place("wall",x-26+j*12,z+22,0.0)
				if row>0:
					_place("revetment",x+33,z+51,PI)
					_place("revetment",x-51,z+37,PI-0.5)
				for j in (13 if _okinawa else 3):
					_place("tree",x-60+_rng.randf_range(-14,14),z-139+j*10,_rng.randf_range(0,TAU))
	# Both maps retain secondary strongpoints away from the central road.
	# Okinawa has denser orchards and hamlets. On Iwo the perimeter is
	# broken up by cliff casemates and paths in the volcanic scree.
	for j in 6:
		var angle:=j*PI/3.0+0.52
		var x:=sin(angle)*2240
		var z:=cos(angle)*2800-760
		for side:float in SIDES:
			_place("bunker",x+side*36,z,angle+PI)
			for k in 3:
				if _okinawa:_place("house",x+side*49,z+40+k*22,side*0.25)
				else:_place("revetment",x+side*49,z+40+k*22,angle+PI)
			for k in (9 if _okinawa else 3):
				_place("tree",x+side*(52+_rng.randf_range(7,24)),z+12*k,_rng.randf_range(0,TAU))
