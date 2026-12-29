extends SceneTree
# Move the hulls but isolate the deck from enemy fire to account for every
# aircraft in the launch, recovery, servicing and ready queues.
const Game=preload("res://game.gd")
const DT=1.0/60.0
var g
var checks:=0
var failed:=0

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

func setup(mission:String):
	g.restart(false,false,mission)
	g.combat=true
	g.f.state="air"
	g.f.p=Vector3(0,200,3000)
	g.f.vel=Vector3.FORWARD*95
	g.f.launches=1
	g.f.since_launch=50
	for p in g.planes: p.gone=true
	g.launch_support()
	g.wing.enable_rotation()

func tick():
	g.frames+=1
	g.seconds+=DT
	g.t+=DT
	for s in g.ships:
		s.pos+=s.vel*DT
		s.model.position=s.pos
	g.wing.step(DT)
	g.war.step(DT)

func circuit():
	setup("strike")
	var w=g.wing
	var hook_seen:=false
	var unloading:=false
	var waveoff:=false
	var single_lane:=true
	var hook_ok:=true
	var reused:=false
	var service_delay:=false
	var first_arrival:=-1.0
	var peak:=0
	var old_frames:={}
	var secondary:=true
	var stock_ok:=true
	var clean_exit:=true
	var checked_exit:=false
	for k in 60*330:
		var actor=w.final_plane
		if actor!=null and actor.state=="final" and not waveoff:
			g.f.p=g.home.pos+Vector3(0,100,800)
			tick()
			check(w.final_plane==null and actor.state=="waveoff" and actor.vel.length()>0,"player approach forces a go-around")
			waveoff=true
			g.f.p=g.home.pos+Vector3(760,200,2880)
		tick()
		var occupied:=0
		var active_fighters:=0
		var active_bombers:=0
		peak=maxi(peak,w.active_count())
		for a in g.allies:
			if a.gone and a.ready:
				old_frames[a.model]=a.serial
			elif not a.gone:
				if old_frames.has(a.model) and old_frames[a.model]!=a.serial: reused=true
				if a.state=="climb":
					var rel:Vector3=a.pos-g.home.pos
					checked_exit=true
					clean_exit=clean_exit and absf(a.bank)<=0.351 and a.contact.hook==0
					if rel.z> -127:
						clean_exit=clean_exit and absf(a.bank)<0.075 and a.contact.gear>0.94
				if a.bomber:
					active_bombers+=1
					if a.automatic and a.target==g.flagship: secondary=false
				else: active_fighters+=1
				if a.state in ["launch","final","wire","rollout","secure","tow"]: occupied+=1
		for entry in w.servicing:
			if entry.plane.bomber: active_bombers+=1
			else: active_fighters+=1
			if not entry.plane.ready and entry.time>0: service_delay=true
		stock_ok=stock_ok and active_fighters+w.fighters==10 and active_bombers+w.bombers==6
		single_lane=single_lane and occupied<=1
		if w.wire_index()>=0:
			hook_seen=true
			hook_ok=hook_ok and w.wire_lift()>0.99 and absf(w.wire_tip().y-g.home.pos.y-16.12)<0.02
			if w.wire_pull()>0 and w.wire_pull()<0.99: unloading=true
		if w.recoveries>0 and first_arrival<0: first_arrival=g.seconds
		if k%120==0: await process_frame
		if k%1800==0:
			var log:=[]
			for a in g.allies: log.append(str(a.serial,"/",a.state))
			print("DECK ",roundi(g.seconds)," ",log)
		if reused and w.recoveries>=3 and w.launches>=10: break
	print("SUMMARY launches=",w.launches," recoveries=",w.recoveries," peak=",peak," first=",first_arrival," pool=",g.allies.size())
	check(single_lane,"one aircraft on the runway")
	check(checked_exit and clean_exit,"wings clear the bow before banking and gear retraction")
	check(peak>=8 and peak<=10 and w.launches>=10,"continuous batches with bounded active count")
	check(waveoff and w.go_arounds>=1,"missed approach is recorded")
	check(w.recoveries>=3 and first_arrival>0 and first_arrival<180,"staggered recoveries on a moving carrier")
	check(hook_seen and hook_ok and unloading,"deck sweep engages, brakes and pays cable back at the hook")
	check(service_delay and reused and g.allies.size()<=16,"service before reuse and bounded airframe pool")
	check(stock_ok and w.losses==0,"reserves include staged and servicing aircraft exactly once")
	check(secondary and w.bombs>=4 and w.bombers>=2 and w.bombs<12,"automatic strike preserves flagship, attack pair and ordnance")

func priorities():
	g.low_spec=true
	setup("recon")
	var w=g.wing
	var clean:=true
	for k in 60*61:
		tick()
		clean=clean and w.active_count()<=6 and w.bombs==12
		if k%120==0: await process_frame
	check(clean and not g.ops.contact,"no blind strike and light complement")
	g.ops.contact=true
	g.selected=g.flagship
	g.open_chart()
	check(g.order("strike") and w.active_count()<=6,"scout leaves room for a manual attack pair in light mode")
	check(g.order("recall"),"manual recall after automatic launch")
	g.close_chart()
	var serial:int=w.serial
	for k in 60*60:
		tick()
		if k%120==0: await process_frame
	check(w.serial==serial and w.next_wave>0,"at least one minute without automatic dispatch")
	g.home.parts.bridge=0
	for k in 60*8: tick()
	check(w.serial==serial,"disabled bridge blocks rotation")
	g.low_spec=false

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	await circuit()
	await priorities()
	print("DECK CYCLE ",checks-failed," / ",checks)
	g.queue_free()
	await process_frame
	await process_frame
	quit(int(failed>0))
