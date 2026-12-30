extends RefCounted
# All measures are metres east and south of the mission origin. Airstrip
# furniture alone uses runway-local coordinates, right and aft of centre.
const S=preload("res://iwo_survey.gd")

static func _strip(idx:int,p:Vector3,angle:float,length:float,local_sites:Array)->Dictionary:
	var hangars:Array[Vector2]=[]
	for at:Vector2 in local_sites:hangars.append(at)
	return {"index":idx,"center":p,"heading":angle,"half_length":length,"half_width":36.0,"hangars":hangars}

static func _historic(idx:int,key:String,alt:float,sites:Array)->Dictionary:
	var p:=S.path(S.AIRSTRIPS[key],1.0)
	var c:=p[0].lerp(p[1],0.5)
	return _strip(idx,Vector3(c.x,alt,c.y),S.heading(key),p[0].distance_to(p[1])*0.5,sites)

static func fields(code:String)->Array[Dictionary]:
	if code=="iwo":
		return [
			_historic(2,"AF1_main",38,[Vector2(163,-480),Vector2(163,-310),Vector2(163,310),Vector2(-163,480),Vector2(-163,-480),Vector2(-163,-310)]),
			_historic(4,"AF2_main",87,[Vector2(163,310),Vector2(163,480),Vector2(-163,-480),Vector2(-163,-310),Vector2(163,150)])]
	return [
		_strip(2,Vector3(-1050,42,-3410),deg_to_rad(40),630,[Vector2(163,-480),Vector2(163,-310),Vector2(163,150),Vector2(-163,-150),Vector2(-163,-310),Vector2(-163,480)]),
		_strip(4,Vector3(-630,35,-1690),deg_to_rad(67),630,[Vector2(163,-310),Vector2(163,-150),Vector2(163,310),Vector2(-163,-310),Vector2(-163,150),Vector2(-163,480)])]

static func posts(code:String)->Array[Vector2]:
	if code=="iwo":
		return [Vector2(-2095,2480),Vector2(-1060,1850),Vector2(-674,1332),
			S.local(S.PLACES.quarry,1),Vector2(-8,-153),S.local(S.PLACES.hill382,1),
			S.local(S.PLACES.hill362A,1),Vector2(750,-1535),Vector2(1080,-2950)]
	return [Vector2(-1670,-3580),Vector2(-1795,-2725),Vector2(-1270,-3380),
		Vector2(-1510,-2490),Vector2(-915,-1720),Vector2(-670,-360),
		Vector2(-780,360),Vector2(-1110,980),Vector2(-1350,1970)]

static func routes(code:String)->Array:
	if code=="iwo":
		return [
			[1,0,Vector2(-1340,2030),Vector2(-1775,2195),Vector2(-1855,2385)],
			[1,2,Vector2(-895,1630)], [1,3,Vector2(-380,1485),Vector2(102,1075),Vector2(445,905)],
			[2,3,Vector2(-262,1016),Vector2(168,874)],
			[2,4,Vector2(-306,964),Vector2(-169,729),Vector2(-300,383),Vector2(-183,50)],
			[3,5,Vector2(804,507),Vector2(1157,169),Vector2(1262,-34)],
			[4,5,Vector2(252,-21),Vector2(609,-83),Vector2(860,-195)],
			[4,6,Vector2(-257,10),Vector2(-533,209),Vector2(-671,44),Vector2(-714,-556),Vector2(-276,-746)],
			[5,7,Vector2(902,-594),Vector2(652,-916),Vector2(541,-1241)],
			[6,7,Vector2(179,-1070),Vector2(505,-1113),Vector2(566,-1399)],
			[7,8,Vector2(653,-1910),Vector2(656,-2205),Vector2(921,-2563)],
			[6,8,Vector2(-452,-1619),Vector2(-345,-2052),Vector2(162,-2443),Vector2(663,-2582)]]
	return [
		[1,0,Vector2(-1755,-3137)], [0,2,Vector2(-1470,-3535)],
		[1,2,Vector2(-1598,-2938),Vector2(-1537,-3153)], [1,3,Vector2(-1610,-2685)],
		[2,3,Vector2(-1566,-3124),Vector2(-1621,-2874)],
		[3,4,Vector2(-1445,-2190),Vector2(-1140,-2083)],
		[4,5,Vector2(-1347,-1479),Vector2(-1418,-1234),Vector2(-1110,-920),Vector2(-992,-658)],
		[5,6,Vector2(-552,-84),Vector2(-671,186)],
		[5,7,Vector2(-1053,-194),Vector2(-1355,112),Vector2(-1458,477),Vector2(-1360,760)],
		[6,7,Vector2(-1043,526),Vector2(-1002,824)],
		[6,8,Vector2(-275,736),Vector2(135,1035),Vector2(310,1430),Vector2(-125,1545),Vector2(-451,1767),Vector2(-979,1715)],
		[7,8,Vector2(-1361,1132),Vector2(-1450,1480),Vector2(-1287,1704)]]

static func lines(code:String)->Array:
	var points:=posts(code)
	var list:=[]
	for edge in routes(code):
		var line:=PackedVector2Array([points[edge[0]]])
		for i in range(2,edge.size()):line.append(edge[i])
		line.append(points[edge[1]])
		list.append(line)
	return list

static func beaches(code:String)->Array:
	if code=="iwo":
		return [[Vector2(-1301,2462),Vector2(-0.54,-0.842),1],
			[Vector2(-566,1933),Vector2(-0.615,-0.788),1],
			[Vector2(491,1115),Vector2(-0.615,-0.788),3]]
	return [[Vector2(-2110,-3070),Vector2(0.993,-0.119),2],
		[Vector2(-2010,-2560),Vector2(0.98,-0.20),1],[Vector2(-1870,-2040),Vector2(0.988,-0.156),3]]

static func cruiser(code:String)->Vector2:
	return Vector2(2760,2900) if code=="iwo" else Vector2(-3420,-1130)

static func batteries(code:String)->Array:
	if code=="iwo":
		return [[Vector2(-2440,2895),0],[Vector2(-1988,2360),0],[Vector2(-1621,1637),1],
			[Vector2(-1498,1020),2],[Vector2(-902,1655),2],[Vector2(-412,670),2],
			[Vector2(439,595),3],[Vector2(1047,684),3],[Vector2(-352,-323),4],
			[Vector2(426,108),4],[Vector2(356,-748),4],[Vector2(1200,-498),5],
			[Vector2(1713,-93),5],[Vector2(-410,-1285),6],[Vector2(-152,-787),6],
			[Vector2(1247,-1106),7],[Vector2(1527,-1723),7],[Vector2(929,-2562),8]]
	return [[Vector2(-1535,-3930),0],[Vector2(-1820,-3394),0],[Vector2(-1671,-2865),1],
		[Vector2(-969,-3077),2],[Vector2(-677,-3406),2],[Vector2(-1140,-3731),2],
		[Vector2(-1340,-2630),3],[Vector2(-1172,-2322),3],[Vector2(-930,-1950),4],
		[Vector2(-443,-1450),4],[Vector2(-231,-2170),4],[Vector2(-910,-555),5],
		[Vector2(-325,-251),5],[Vector2(-516,384),6],[Vector2(-746,633),6],
		[Vector2(-1266,761),7],[Vector2(-1554,1870),8],[Vector2(196,1264),8]]
