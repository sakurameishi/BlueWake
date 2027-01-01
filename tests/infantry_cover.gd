extends SceneTree
# Repeatable blast and exposure lanes. The occupied roster, terrain,
# individual wall pieces and damage code are the same as during play.
const Game=preload("res://game.gd")
const Foot=preload("res://ground_contact.gd")
const Ground=preload("res://sandbox_ground.gd")
const Plan=preload("res://sandbox_plan.gd")
var checks:=0
var failed:=0
var label:String

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,note:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",label," ",note)

func campaign(g,code:String):
	label=code
	g.restart(false,false,code)
	var l=g.land
	for old in l.units:old.dead=true
	l._index_units()
	var field=g.fields[0]
	var p:Vector3=field.world(Vector3(0,0,90))
	var z:Vector3=field.world(Vector3(0,0,91))-p
	var x:=Vector3.UP.cross(z)
	var at:=p+z*4.5
	var u=l.spawn("rifle",false,at,field.heading)
	var exposed=l.spawn("rifle",false,p-z*4.5,field.heading)
	var high:float=u.barrel().y
	var line:=at+Vector3.UP*1.3
	check(u.contact(line-z*3,line+z*3,0.)!=null,"standing silhouette")
	u.encounter.observe(1.,p-z*35+Vector3.UP,false)
	u.encounter.settle(1.,false)
	u.pose(l.terrain,0.)
	check(u.encounter.stance==Foot.KNEEL and u.barrel().y<high-.2,"kneeling muzzle")
	u.encounter.incoming(1.1,1.2)
	u.encounter.settle(1.2,false)
	u.pose(l.terrain,0.)
	check(u.encounter.stance==Foot.DOWN and u.barrel().y<high-.78,"prone muzzle")
	check(u.contact(line-z*3,line+z*3,0.)==null,"overhead round misses")
	check(u.contact(line-z*3-Vector3.UP,line+z*3-Vector3.UP,0.)!=null,"low round hits")
	check(Foot.blast_scale(l.terrain,l.forts,p,at,Foot.DOWN,false)<.2,"prone fragment reduction")
	check(Foot.blast_scale(l.terrain,l.forts,p,p+z*.6,Foot.DOWN,false)>.99,"point blank blast")
	u.encounter.settle(4.,true)
	check(u.encounter.stance==Foot.UP and not u.encounter.pinned(4.),"recover and move")
	var wall:=p+z*2
	l.forts.place("wall",wall,-field.heading)
	check(Foot.blast_scale(l.terrain,l.forts,p,at,Foot.UP,false)<.05,"solid screen")
	var claims:=Foot.Shelters.new()
	var target:=p+z*3.5
	var threat:=p-z*38+Vector3.UP
	var first:=claims.find(1.,2,at+x*5,threat,target,l.forts.sites,l.front._shelter,true)
	check(first!=Vector3.INF and (first-wall).dot(z)>0,"occupy lee side")
	var second:=claims.find(1.,7,at+x*5,threat,target,l.forts.sites,l.front._shelter,true)
	check(second!=first,"avoid stacking")
	l.hit([p],"tank",0)
	check(not u.dead and exposed.dead,"same blast, only exposed casualty")
	l.forts.blast(wall+Vector3.UP,15.,6.)
	check(Foot.blast_scale(l.terrain,l.forts,p,at,Foot.UP,false)>.95,"breach restores exposure")
	u.encounter.stance=Foot.DOWN
	l.hit([u.aim_point(),u],"tank",0)
	check(u.dead,"direct hit remains lethal")

func sandbox(code:String,mode:String):
	label=code+" "+mode
	var plan:=Plan.defaults()
	plan.map=code
	plan.mode=mode
	var sim:=Ground.new(plan)
	var field:Dictionary=sim.fields[0]
	var p:Vector3=field.center
	var z:Vector3=field.inv.transposed().z
	sim.units.clear()
	sim.forts=Ground.Works.new()
	sim.forts.place("wall",p+z*2,-field.heading)
	for step in [4.5,-4.5,45.]:
		var u:=Ground.Unit.new()
		u.team=1
		u.index=sim.units.size()
		u.pos=p+z*step
		sim.units.append(u)
	sim._index()
	var protected_unit=sim.units[0]
	var open_unit=sim.units[1]
	sim.units[2].encounter.stance=Foot.KNEEL
	var shell:={"team":0,"k":"gun","vehicle":"sherman","ammo_type":"he","caliber":75.}
	check(sim.impact(shell,p+Vector3.UP*6,p-Vector3.UP,null),"HE ground impact")
	check(protected_unit.hp>0 and open_unit.hp<=0,"cover and exposed blast")
	check(protected_unit.encounter.pinned(sim.elapsed),"survivor suppressed")
	protected_unit.encounter.settle(sim.elapsed,false)
	check(sim._eye(protected_unit).y-p.y<.6,"prone eye height")
	sim.snapshot()
	check(sim.stances=="201","prone, casualty and kneeling wire slots")
	var dirt:=p+z*75
	var shot:={"team":0,"k":"gun","vehicle":"sherman","owner":1,"ammo_type":"mg","caliber":7.62}
	check(sim.impact(shot,dirt+Vector3.UP*3,dirt-Vector3.UP,null),"gun strikes dirt")
	check(sim.dust.size()==1 and sim.dust[0].distance_to(dirt)<.4,"short-lived ground impact retained")
	sim.terrain.crater(p+z*110,6.,3.)
	var pit:=p+z*110
	pit.y=sim.terrain.height_at(pit)
	check(Foot.blast_scale(sim.terrain,sim.forts,p+z*98,pit,Foot.DOWN,true)<.04,"crater rim shields fragments")

func run():
	var g=Game.new()
	g.sim_only=true
	root.add_child(g)
	g.low_spec=true
	for code in ["iwo","okinawa"]:
		campaign(g,code)
		await process_frame
		for mode in ["landing","fields","free"]:
			sandbox(code,mode)
	g.queue_free()
	await process_frame
	print("INFANTRY COVER ",checks-failed," / ",checks)
	quit(int(failed>0))
