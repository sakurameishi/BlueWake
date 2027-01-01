extends SceneTree
const Game=preload("res://game.gd")
const Armor=preload("res://armor.gd")
const East=preload("res://east_layout.gd")
var g
var l
var failed:=0
var checks:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,note:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",note)

func deploy():
	var totals:=[[0,0,0],[0,0,0]]
	for u in l.units:
		totals[int(u.us)][["rifle","tank","at"].find(u.kind)]+=1
	check(totals==[[252,12,3],[252,12,3]],"separate rosters "+str(totals))
	check(l.field_guns.size()==6,"all positions commissioned")
	var at:=East.at_sites("berlin")
	for j in l.field_guns.size():
		var u=l.field_guns[j]
		var p:Vector3=l.point(at[j][2].x,at[j][2].y)+Vector3.UP*1.42
		var a:Vector3=u.aim_point()
		var block:Array=l.trace(a,p,0.02,false)
		print("SITE ",j," ",u.label," ",u.pos-l.center," to ",p-l.center," sight ", "open" if block.is_empty() else str(block[0]-l.center)+(" "+str(block[1].kind) if block.size()>1 else ""))
		check(not l.terrain.blocked(u.pos) and l.trace(a,u.barrel(),0.02,false).is_empty(),"gun in open "+str(j))
		check(u.piece.valid_target(u,p) and block.is_empty(),"useful lane "+str(j))
		check(not u.train(a+u.model.basis.x*80,1.0),"cannot swivel carriage")
		check(u.friendly==(u.us!=g.japanese),"side assignment")
		check(not l.front.march.has(u.serial),"no orders for fixed crew")
	l.clock=45
	l.front.regroup()
	check(l.front.pending.is_empty(),"no reserves at full strength")
	for u in l.units:
		if u.piece==null:u.dead=true
	l._count_forces()
	check(l.strength_us.max()==0 and l.strength_jp.max()==0,"guns do not capture")
	for u in l.field_guns:u.dead=true
	l._index_units()

func exercise(us:bool):
	var index:=0 if us else 5
	var u=l.field_guns[index]
	var axis:Vector3=-u.model.basis.z
	u.dead=false
	var spot:Vector3=u.pos+axis*34.0
	spot.y=l.terrain.height_at(spot)
	var target=l.spawn("tank",not us,spot,u.heading+PI/2,false,"pz4" if us else "t3485")
	var rifle=l.spawn("rifle",not us,spot+u.model.basis.x*4,u.heading+PI)
	l._index_units()
	l._scan(u)
	check(u.target==target,"prioritises tank "+u.label)
	u.reload=0
	var before:Vector3=u.pos
	for j in 16:
		l._step_group([u],j,0.1)
		if u.piece.fired>0:break
	check(u.pos==before and u.piece.fired==1,"fixed carriage fires "+u.label)
	if not g.war.shots.is_empty():
		var s:Dictionary=g.war.shots.back()
		check(s.ballistic.source==("zis2" if us else "pak40") and s.ballistic.ammo_type=="ap","correct gun and AP")
		check(s.ballistic.caliber==u.spec.caliber,"caliber")
		check(s.pos.distance_to(u.aim_point())>2.6,"tube origin")
		var result:Dictionary=Armor.new(target.vehicle).strike(Vector3(target.spec.size.x*0.42,1.18,0),Vector3.LEFT,34.0,s.ballistic.source,"ap",0.0)
		check(result.penetrated and result.penetration>90,"AP penetration "+str(result))
		var modules:Dictionary=target.armor.parts.duplicate()
		var crew:Dictionary=target.armor.crew.duplicate()
		for n in 30:g.war.step(1.0/60)
		check(g.war.shots.is_empty(),"real shot resolves")
		check(modules!=target.armor.parts or crew!=target.armor.crew,"live round damages target "+u.label)
	else:check(false,"no live round "+u.label)
	target.dead=true
	l._index_units()
	l._scan(u)
	check(u.target==rifle,"HE target after armour")
	u.reload=0
	for j in 12:
		l._fire(u,0.1)
		if u.piece.fired==2:break
	check(not g.war.shots.is_empty() and g.war.shots.back().ballistic.ammo_type=="he","HE against infantry")
	for n in 30:g.war.step(1.0/60)
	rifle.dead=true
	var frame:Transform3D=u.model.transform*u.mount.transform
	var protected:=frame*Vector3(-0.54,1.05,-0.29)
	var front:Vector3=frame.basis.z
	var mag:Dictionary={"vehicle":"t3485","source":"rifle","ammo_type":"mg","caliber":7.62}
	var shield=u.contact(protected-front*3,protected+front,0.02)
	check(shield!=null,"bullet hits shield")
	if shield!=null:l.hit([shield,u],"gun",0,false,mag)
	check(u.piece.shield==1 and u.piece.operators==[true,true],"small arms stopped")
	for i in 2:
		var h:Vector3=frame*(u.piece.crew_center(u,i)+Vector3.UP)
		var hit=u.contact(h+front*3,h,0.01)
		if hit!=null:l.hit([hit,u],"gun",0,false,mag)
		check(hit!=null and not u.piece.operators[i],"reverse fire on exposed operator "+str(i))
		if i==0:check(not u.dead and u.piece.reload_factor()>1,"one man can service gun more slowly")
	check(u.dead and u.turret<=0,"crew loss silences gun")

func passage():
	# Block the centre of an open square with a temporary wall. AI has to
	# go round its end, then pass through the same debris after demolition.
	var at:Vector3=l.zones[6]
	var wall:Dictionary=l.forts.place("masonry",at,0)
	var start:=at+Vector3.BACK*12
	var goal:=at+Vector3.FORWARD*12
	var actor=l.spawn("tank",true,start,0)
	var clear:=true
	var across:=0.0
	for j in 400:
		l.clock+=0.1
		l._street_probes=0
		l._move_unit(actor,0.1,goal,4.0)
		across=maxf(across,absf(actor.pos.x-at.x))
		if l.forts.obstructed(actor.pos,0.4):clear=false
		if actor.pos.distance_to(goal)<1.2:break
	check(clear and across>2 and actor.pos.distance_to(goal)<1.2,"passed solid obstruction via side "+str(actor.pos-at))
	l.forts.blast(at,11,18)
	check(wall.dead and l.forts.rubble_speed(at)<1,"demolition leaves slow terrain")
	actor.pos=at+Vector3.BACK*0.5
	actor.heading=0.0
	actor.detour_until=-1
	l._move_unit(actor,0.1,goal,4.0)
	check(actor.vel.length()>0.1 and actor.vel.length()<3.95,"crossing rubble at reduced speed")

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=false
	g.restart(false,false,"berlin")
	l=g.land
	g.combat=true
	g.f.p=l.zones[1]
	g.cam.position=g.f.p
	deploy()
	for us in [true,false]:exercise(us)
	var u=l.field_guns[3]
	u.dead=false
	var high:={"vehicle":"is2","source":"is2","ammo_type":"he","caliber":122.0}
	l.hit([u.aim_point(),u],"gun",0,false,high)
	check(u.dead and not u.mount.get_node("Shield").visible,"heavy shell breaks the emplacement")
	passage()
	g.queue_free()
	await process_frame
	print("BERLIN GUNS ",checks-failed," / ",checks)
	quit(int(failed>0))
