extends SceneTree
const Game=preload("res://game.gd")
const East=preload("res://east_layout.gd")
const Theatre=preload("res://theatre.gd")
const Ground=preload("res://sandbox_ground.gd")
const Replica=preload("res://sandbox_ground_view.gd")
const Plan=preload("res://sandbox_plan.gd")
const COVER:=["sandbags","trench","wall","masonry","barricade","revetment","wreck"]
var checks:=0
var failures:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,note:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",note)

func pieces():
	var field:=Ground.Works.new()
	var base:=Vector3(Ground.Works.SPACE,0,Ground.Works.SPACE)
	field.place("trench",base,0.)
	check(field.sites.size()==11,"ten independent banks plus overhead cover")
	check(field.blast_sites(base,23).size()==11,"a cell seam cannot double blast damage")
	var eye:=base+Vector3.UP*.81
	var first:=field.first(eye,eye+Vector3.FORWARD*6)
	check(not first.is_empty(),"front parapet stops rounds")
	# Check the clear central span between the overlapping zigzag banks.
	check(field.first(eye-Vector3.RIGHT*1.50,eye+Vector3.RIGHT*1.50).is_empty(),"parapets leave trench interior open")
	check(not field.first(eye,eye+Vector3.UP*4).is_empty(),"overhead timber")
	if not first.is_empty():
		first[1].health=0
		check(field.first(eye,eye+Vector3.FORWARD*6).is_empty(),"destroyed section passable")
		check(not field.first(eye,eye+Vector3.BACK*6).is_empty(),"other bank remains")
	var at:=base+Vector3.BACK*55
	var middle:=field.place("sandbags",at,PI*.5)
	var face:=at+Vector3.UP*.74
	check(not field.first(face-Vector3.RIGHT*3,face+Vector3.RIGHT*3).is_empty(),"rotated sandbag bay")
	middle.health=0
	check(field.first(face-Vector3.RIGHT*3,face+Vector3.RIGHT*3).is_empty(),"middle bay breached")
	face+=Vector3.BACK*3
	check(not field.first(face-Vector3.RIGHT*3,face+Vector3.RIGHT*3).is_empty(),"flank intact")

# Road proximity is a layout measure, not a substitute for real LOS.
func survey(code:String,roads:Array,points:Array):
	var close:=0
	var total:=0
	for path:PackedVector2Array in roads:
		for i in range(1,path.size()):
			var a:=path[i-1]
			var b:=path[i]
			var n:=ceili(a.distance_to(b)/24.)
			for j in n:
				var probe:=a.lerp(b,float(j)/n)
				total+=1
				for pos:Vector2 in points:
					if pos.distance_squared_to(probe)<900:
						close+=1
						break
	print(code," cover ",points.size()," route samples within 30 m ",close," / ",total)
	check(total>100 and close>total*.55,code+" fieldworks along the approaches")

func islands(g,code:String):
	var plan:=Plan.defaults()
	plan.map=code
	var game:=Replica.new(g,plan)
	var server:=Ground.new(plan)
	var pts:=[]
	var counts:={"sandbags":0,"trench":0,"wall":0}
	var missing:=0
	var transparent:=0
	for s in game.forts.sites:
		var p:Vector3=s.pos
		if s.kind in COVER:pts.append(Vector2(p.x,p.z))
		if not counts.has(s.kind):continue
		counts[s.kind]+=1
		# Six two-metre panels meet at the original wall centre.
		if s.kind=="wall":p+=s.frame.basis.x
		var found:=false
		for shape in server.forts.at(p):
			if shape.kind!=s.kind:continue
			var gap:Vector3=p-shape.pos
			if Vector2(gap.x,gap.z).length()<.04 and shape.frame.basis.z.dot(s.frame.basis.z)>.999:
				found=true
				break
		if not found:missing+=1
		var a:Vector3=s.frame*Vector3(0,.63,-5)
		var b:Vector3=s.frame*Vector3(0,.63,4)
		if game.forts.trace(a,b).is_empty() or server.forts.first(a,b).is_empty():transparent+=1
	print(code," mismatched positions ",missing," clear lines through cover ",transparent)
	check(missing==0,code+" geometry matches the server")
	check(transparent==0,code+" shell collision on both sides")
	check(counts.sandbags>200 and counts.trench>130,code+" field positions")
	survey(code,Theatre.lines(code),pts)
	var strip:Dictionary=server.fields[0]
	var basis:Basis=strip.inv.transposed()
	var p:Vector3=strip.center+basis.z*115
	game.forts.place("wall",p,-strip.heading)
	server.forts.place("wall",p,-strip.heading)
	var a:=p+basis.x+Vector3.UP*.85-basis.z*4
	var b:=a+basis.z*8
	check(not game.forts.trace(a,b).is_empty(),"replica wall before strike")
	var shell:={"team":0,"k":"gun","vehicle":"sherman","ammo_type":"he","caliber":75.}
	check(server.impact(shell,a,b,null) and not server._events.is_empty(),"server breach event")
	if not server._events.is_empty():game._blast(server._events.back())
	check(server.forts.first(a,b).is_empty() and game.forts.trace(a,b).is_empty(),"aligned breach")
	var dx:=basis.x*2
	check(not server.forts.first(a+dx,b+dx).is_empty() and not game.forts.trace(a+dx,b+dx).is_empty(),"neighbour still protects")
	game.forts.queue_free()
	game.terrain.queue_free()

func run():
	pieces()
	var g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	for code in ["iwo","okinawa"]:
		islands(g,code)
		await process_frame
	for code in ["seelow","berlin"]:
		var pts:=[]
		for row in East.fortifications(code):
			if row[0] in COVER:pts.append(row[1])
		survey(code,East.lines(code),pts)
	g.queue_free()
	await process_frame
	print("COVER LAYOUT ",checks-failures," / ",checks)
	quit(int(failures>0))
