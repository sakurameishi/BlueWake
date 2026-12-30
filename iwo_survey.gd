extends RefCounted
## Hand-read geography in the units of USMC Iwo Jima: Amphibious Epic,
## map II. North is up. The coastline is concave around the volcano and
## East Boat Basin. Retain every edge, including the ones facing inland.
## The defense belts are approximations registered from the sector diagram,
## not surveyed positions of individual structures.
# https://www.ibiblio.org/hyperwar/USMC/USMC-M-IwoJima/maps/USMC-M-IwoJima-II.jpg
# https://www.ibiblio.org/hyperwar/USMC/USMC-M-IwoJima/maps/USMC-M-IwoJima-III.jpg
# https://www.ibiblio.org/hyperwar/USMC/USMC-M-IwoJima/maps/USMC-M-IwoJima-1.jpg
# https://www.ibiblio.org/hyperwar/USMC/USMC-M-IwoJima/maps/USMC-M-IwoJima-IV.jpg

const ORIGIN:=Vector2(400,560)
const METRES_PER_UNIT:=914.4/123.0
const COAST:=[
	Vector2(504,103),Vector2(524,102),Vector2(535,108),Vector2(547,104),Vector2(573,123),
	Vector2(589,110),Vector2(618,128),Vector2(621,162),Vector2(653,190),Vector2(683,218),
	Vector2(687,232),Vector2(707,256),Vector2(716,274),Vector2(735,300),Vector2(756,354),
	Vector2(773,376),Vector2(774,385),Vector2(762,411),Vector2(776,460),Vector2(771,477),
	Vector2(786,552),Vector2(790,571),Vector2(761,590),Vector2(755,618),Vector2(723,635),
	Vector2(700,654),Vector2(686,675),Vector2(660,680),Vector2(631,695),Vector2(582,677),
	Vector2(553,678),Vector2(529,691),Vector2(484,691),Vector2(420,748),Vector2(365,787),
	Vector2(310,831),Vector2(249,877),Vector2(213,898),Vector2(179,919),Vector2(141,940),
	Vector2(124,955),Vector2(122,984),Vector2(92,1010),Vector2(61,1040),Vector2(41,1044),
	Vector2(28,1032),Vector2(31,1008),Vector2(23,975),Vector2(24,933),Vector2(38,903),
	Vector2(82,880),Vector2(91,860),Vector2(98,807),Vector2(107,784),Vector2(109,758),
	Vector2(132,705),Vector2(145,648),Vector2(156,560),Vector2(153,486),Vector2(167,452),
	Vector2(174,431),Vector2(213,387),Vector2(243,376),Vector2(296,338),Vector2(300,315),
	Vector2(309,293),Vector2(318,291),Vector2(335,259),Vector2(361,222),Vector2(380,218),
	Vector2(399,196),Vector2(449,186),Vector2(466,175),Vector2(491,166),Vector2(507,148),
	Vector2(495,140)
]
const PLACES:={
	"suribachi":Vector2(65,970),
	"suribachi_crater":Vector2(67,978),
	"tobiishi_point":Vector2(42,1044),
	"hot_rocks":Vector2(79,982),
	"kitano_point":Vector2(552,115),
	"tachiiwa_point":Vector2(790,571),
	"quarry":Vector2(491,658),
	"futatsu_rock":Vector2(272,900),
	"motoyama":Vector2(545,438),
	"hill382":Vector2(547,524),
	"minami":Vector2(556,583),
	"higashi":Vector2(694,553),
	"nishi":Vector2(343,328),
	"kita":Vector2(488,262),
	"hill362A":Vector2(391,405),
	"hill362B":Vector2(561,299),
	"hill362C":Vector2(664,407),
	"hill199O":Vector2(403,463),
	"hill_peter":Vector2(405,503),
	"east_boat_basin":Vector2(487,690),
	"sulphur_mine":Vector2(502,438),
	"weather_station":Vector2(486,518),
	"RJ338":Vector2(484,393),
	"kangoku_rock":Vector2(42,206),
	"kama_rock":Vector2(31,449)
}
const AIRSTRIPS:={
	"AF1_main":[Vector2(206,801),Vector2(354,683)],
	"AF1_auxiliary":[Vector2(246,800),Vector2(264,651)],
	"AF1_cross":[Vector2(243,675),Vector2(299,747)],
	"AF2_main":[Vector2(333,579),Vector2(492,488)],
	"AF2_cross":[Vector2(347,543),Vector2(499,540)],
	"AF3_incomplete":[Vector2(485,376),Vector2(581,374)],
	"AF3_incomplete_cross":[Vector2(530,352),Vector2(577,391)]
}
const LANDING:={
	"Green":[Vector2(145,938),Vector2(199,907)],
	"Red 1":[Vector2(199,907),Vector2(251,875)],
	"Red 2":[Vector2(251,875),Vector2(299,839)],
	"Yellow 1":[Vector2(299,839),Vector2(349,800)],
	"Yellow 2":[Vector2(349,800),Vector2(395,765)],
	"Blue 1":[Vector2(395,765),Vector2(441,729)],
	"Blue 2":[Vector2(441,729),Vector2(491,690)]
}
const TAXIWAY:=[
	Vector2(265,644),Vector2(277,640),Vector2(303,608),Vector2(328,578)
]
const PRIMARY:=[
	Vector2(292,334),Vector2(291,409),Vector2(285,472),Vector2(298,535),Vector2(319,575),
	Vector2(355,595),Vector2(407,607),Vector2(504,625),Vector2(577,651),Vector2(627,680)
]
const SECONDARY:=[
	Vector2(378,211),Vector2(424,233),Vector2(482,261),Vector2(539,302),Vector2(579,360),
	Vector2(606,441),Vector2(677,510),Vector2(747,601)
]
const SURIBACHI:=[
	Vector2(67,893),Vector2(82,852),Vector2(107,827),Vector2(139,849),Vector2(158,877),
	Vector2(154,918),Vector2(126,941)
]

static func local(p:Vector2,ratio:float)->Vector2:
	return (p-ORIGIN)*(METRES_PER_UNIT*ratio)

static func path(points:Array,ratio:float)->PackedVector2Array:
	var result:=PackedVector2Array()
	for p:Vector2 in points:result.append(local(p,ratio))
	return result

static func heading(strip:String)->float:
	var pair:Array=AIRSTRIPS[strip]
	var along:Vector2=pair[1]-pair[0]
	return atan2(along.x,-along.y)

# Build the signed distance to the shore once per terrain grid. Rasterize the
# beach band edge by edge, then fill the interior between scanline crossings.
# This works for bays, peninsulas, and multiple intersections on the same row.
static func shore(width:int,height:int,corner:Vector2,spacing:float,ratio:float,band:float,coast:=PackedVector2Array())->PackedFloat32Array:
	var coastline:=path(COAST,ratio) if coast.is_empty() else coast
	var dist:=PackedFloat32Array()
	dist.resize(width*height)
	dist.fill(band*band)
	var rows:=[]
	for z in height:rows.append(PackedFloat32Array())
	var a:=coastline[-1]
	for b in coastline:
		var start:=(a.min(b)-corner-Vector2.ONE*band)/spacing
		var end:=(a.max(b)-corner+Vector2.ONE*band)/spacing
		var delta:=b-a
		var inv:=1.0/maxf(delta.length_squared(),0.0001)
		for z in range(maxi(0,ceili(start.y)),mini(height,floori(end.y)+1)):
			var y:=corner.y+z*spacing
			if (a.y>y)!=(b.y>y):
				rows[z].append(a.x+(y-a.y)*delta.x/delta.y)
			for x in range(maxi(0,ceili(start.x)),mini(width,floori(end.x)+1)):
				var p:=Vector2(corner.x+x*spacing,y)-a
				var u:=clampf(delta.dot(p)*inv,0,1)
				var i:=x+z*width
				dist[i]=minf(dist[i],(p-delta*u).length_squared())
		a=b
	for z in height:
		var cuts:PackedFloat32Array=rows[z]
		cuts.sort()
		var n:=0
		for x in width:
			while n<cuts.size() and cuts[n]<=corner.x+spacing*x:n+=1
			var i:=z*width+x
			dist[i]=sqrt(dist[i])*(1.0 if n%2 else -1.0)
	return dist
