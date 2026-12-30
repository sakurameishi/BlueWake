extends SceneTree
const Game=preload("res://game.gd")
var g
func _initialize():
	if DisplayServer.get_name()!="headless":
		quit(2)
		return
	call_deferred("run")
func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	var us:bool=await sortie(false)
	var jp:bool=await sortie(true)
	g.queue_free()
	await process_frame
	quit(0 if us and jp else 1)

func sortie(japanese:bool)->bool:
	g.japanese=japanese
	seed(27)
	g.restart(false)
	# Isolate the final attack and voluntary carrier recovery. The long
	# battle, reinforcements and counterstrikes run in sea_campaign.gd.
	g.ops.stage=g.ops.STAGES
	var f=g.f
	# Use the in-game fighter escort along the exposed return leg.
	g.open_chart()
	if not g.order("escort"): return false
	g.close_chart()
	f.operate(KEY_B,g.home)
	f.power=1
	g.war.weapon="bomb"
	var stage=0
	for i in range(16600):
		var home:Vector3=f.p-g.home.pos
		var goal:Vector3=g.flagship.pos+g.flagship.vel*5
		var tg:Vector3=goal-f.p
		var alt:float=175
		var brake=false
		if f.state=="air":
			match stage:
				0:
					f.operate(KEY_G,g.home)
					f.operate(KEY_F,g.home)
					stage=1
				1:
					if tg.z< -400: f.target_h=atan2(tg.x,-tg.z)
					var q:Vector3=g.war.impact(16)-goal
					if q.z<34 and f.ammo.bomb>0:
						var count=f.ammo.bomb
						g.war.drop()
						if f.ammo.bomb!=count:print("Drop ",q)
					if tg.z>85: stage=2
				2:
					f.target_h=PI-0.02
					if home.z>550: stage=3
				3:
					f.target_h=atan2(-home.x,home.z-2280)
					if f.target_h<0 and home.x>300: f.target_h+=TAU
					# Finish crossing the base leg before turning onto final.
					if home.z>1580 and absf(home.x)<475: stage=4
				4:
					alt=156
					brake=f.speed>81 and absf(f.heading)<0.7
					f.target_h=0
					if absf(f.heading)<0.55 and f.speed<85:
						f.operate(KEY_G,g.home)
						f.operate(KEY_F,g.home)
						f.operate(KEY_H,g.home)
						stage=5
				5:
					alt=17.55+(home.z-98)*0.079
					f.target_h=clampf(-home.x/580.,-0.6,0.6)
					brake=f.speed>72
					if home.z>275 and absf(f.heading)<0.39 and absf(home.x)<165:
						if not g.approach.armed:g.toggle_ils()
						if g.guidance:stage=6
			# Allow for battle damage instead of assuming full thrust on
			# the base leg. Stay above the loaded stall speed until lined up.
			if stage>=3 and stage<6:
				var reference:float=80.0 if stage==3 else (73.0 if stage==4 else f.approach_speed()+10)
				var feed:float=0.48 if stage<5 else 0.39
				f.power=clampf((feed+(reference-f.speed)*0.065)/maxf(0.23,0.23+0.77*f.hp.engine),0,1)
			if stage<6: f.target_p=clampf((alt-f.p.y)/(f.speed*2.9),-0.17,0.19)
		# Pull as we cross the same deck station on each seeded sortie.
		var pull:=0.8 if f.state=="deck" and home.z-f.ground_v/60.0 < -82.0 else 0.0
		g.simulate(1.0/60,0,0,0,pull,false,brake)
		if g.mode=="victory": g.choose(1)
		if i%20==0:
			g.look(0.016)
			await process_frame
		if i%300==0:
			print("%3d"%[i/60]," ",stage,"  ",f.state,"  ",Vector3i(home)," ",roundi(f.speed)," h=",roundi(rad_to_deg(f.heading)),"  deck ",roundi(g.home.parts.deck*100),"  CV ",roundi(g.flagship.parts.deck*100), " ",g.flagship.sinking,"  flood ",snappedf(g.flagship.flood,0.1))
		if g.mode!="flying": break
	print("FINAL ",g.mode," ",f.state," ",f.reason," ",f.hp," ",g.home.parts," enemy ",g.flagship.parts)
	var victory=g.mode=="clear" and f.state=="parked" and f.recoveries==1 and g.flagship.sinking and f.ammo.bomb==0 and g.war.sinks>=1
	print(g.carrier_name()," SORTIE ", "PASS" if victory else "FAIL","  /  ",snappedf(g.seconds,0.1)," s, wire ",f.cable+1)
	return victory
