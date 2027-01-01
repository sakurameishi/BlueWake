extends SceneTree
# Real localhost peer links. Match frames only at identical server ticks.
const Link=preload("res://net_link.gd")
const Plan=preload("res://sandbox_plan.gd")
var checks:=0
var fails:=0

func check(value:bool,why:String):
	checks+=1
	if value:return
	print("FAIL ",why)
	fails+=1

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy" or OS.get_environment("BLUEWAKE_PASSWORD").is_empty():
		quit(2)
		return
	Engine.max_fps=60
	call_deferred("run")

func run():
	var addr:="127.0.0.1:"+OS.get_environment("BLUEWAKE_PORT")
	var key:=OS.get_environment("BLUEWAKE_PASSWORD")
	var links:=[Link.new(),Link.new()]
	links[0].open(addr,key,"sandbox",0,Plan.pack(Plan.defaults()))
	var invited:=false
	var samples:=[{},{}]
	var reports:=[false,false]
	var matched:=0
	var split:=false
	var identical:=true
	var valid:=true
	var foot_fire:=0
	var until:=Time.get_ticks_msec()+149000
	var last:=0
	while Time.get_ticks_msec()<until:
		await process_frame
		for side in 2:
			var peer=links[side]
			peer.poll()
			if not peer.reason.is_empty():
				print("FAIL peer ",side," ",peer.reason)
				quit(1)
				return
			if peer.frames.is_empty():continue
			if not invited:
				invited=true
				links[1].open(addr,key,"sandbox",1)
			var f:Dictionary=peer.frames.pop_back()
			var seat:Dictionary=f.planes[peer.slot-1]
			# Hold one newly joined player silent beyond the ordinary 9s
			# timeout to exercise a slow initial island scene build.
			if side!=0 or int(f.time)>=10700:peer.send([0,0,seat.gen,-1])
			peer.events.clear()
			var tick:=int(f.tick)
			last=int(f.time)
			if not f.has("contacts"):valid=false
			var mask:=int(f.get("contacts",0))
			if mask!=0:reports[side]=true
			foot_fire=maxi(foot_fire,int(f.ground[5]))
			if samples[1-side].has(tick):
				var other:Dictionary=samples[1-side][tick]
				matched+=1
				if f.ground!=other.ground or f.events!=other.events:identical=false
				if int(other.get("contacts",0))!=mask:split=true
				samples[1-side].erase(tick)
			else:
				samples[side][tick]=f
				if samples[side].size()>24:samples[side].erase(samples[side].keys()[0])
		if last>=120000 or (foot_fire>12 and split and reports[0] and reports[1] and matched>=100):break
	print("CONTACT FRAMES ",matched," last_ms=",last," shots=",foot_fire," active=",reports," separate=",split)
	check(links[0].slot==1 and links[1].slot==5 and links[0].last_input>0,"two opposing seats after a slow island load")
	check(matched>=100 and identical,"ground coordinates, shots, damage and events match")
	check(valid and reports[0] and reports[1],"contact reports on both sides")
	check(split,"reports individualized by team")
	check(foot_fire>0,"real infantry exchange after disembarking")
	for link in links:link.close()
	print("NET CONTACTS ",checks-fails," / ",checks)
	quit(int(fails>0))
