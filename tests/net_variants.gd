extends SceneTree
# Two independent ENet pilots in each standard room, never a public server.
const Link=preload("res://net_link.gd")
const Flight=preload("res://flight.gd")
var failures:=0
var checks:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy" or OS.get_environment("BLUEWAKE_BIND")!="127.0.0.1" or OS.get_environment("BLUEWAKE_PASSWORD").is_empty():
		quit(2)
		return
	Engine.max_fps=60
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if ok:return
	failures+=1
	print("FAIL ",label)

func stores(index:int)->Array:
	var kit:=Flight.stores(index%2+1,int(index>=2),false,index>=2)
	return [kit.gun,kit.rocket,kit.bomb,kit.torpedo]

func equipped(payload:Array,index:int)->bool:
	var expected:=stores(index)
	for i in 4:
		if payload[i]!=expected[i]:return false
	return true

func run():
	var links:=[]
	var joined:={}
	var configured:={}
	var released:={}
	var seen:={}
	var airborne:={}
	var observed:={}
	var addr:="127.0.0.1:"+OS.get_environment("BLUEWAKE_PORT")
	var phrase:=OS.get_environment("BLUEWAKE_PASSWORD")
	for i in 4:
		var link:=Link.new()
		link.open(addr,phrase,"fleet" if i<2 else "air",i%2)
		links.append(link)
	var deadline:=Time.get_ticks_msec()+17500
	while Time.get_ticks_msec()<deadline:
		await process_frame
		for i in 4:
			var client=links[i]
			client.poll()
			if client.frames.is_empty():continue
			var data:Dictionary=client.frames.pop_back()
			client.events.clear()
			var local:Dictionary=data.planes[client.slot-1]
			var slot:int=links[i^1].slot
			var model:=i%2+1
			if slot>0:
				var remote:Dictionary=data.planes[slot-1]
				if not remote.bot and slot!=client.slot:joined[i]=true
				observed[i]=[remote.s,remote.variant,remote.a,remote.n,remote.manual]
				if remote.s=="deck" and remote.variant==3-model and equipped(remote.a,i^1):
					configured[i]=true
				if remote.s=="air" and remote.variant==3-model and remote.manual:
					var weapon:=1 if i>=2 else (2 if model==2 else 3)
					var expected:=stores(i^1)
					if remote.a[weapon]<expected[weapon] and remote.a[0]<expected[0]:seen[i]=true
			var air:bool=local.s=="air"
			var hold:=not (configured.has(i) and configured.has(i^1))
			var release:=0 if i>=2 else model
			var cmd:=[0,0,local.gen,0,0.0,1.0,0,0,0.85 if not air and not hold else 0,1,0,
				int(not air),int(not air),0,int(hold),release,int(air),int(air),int(i>=2),1,0,int(air),model]
			if air:
				# Attempt a type and loadout change while flying. The server
				# must still process flight and weapon input for the old model.
				cmd[22]=0
				cmd[18]=2
				airborne[i]=true
				if local.variant!=model:check(false,"airborne model mismatch")
				if local.a[release+1]<stores(i)[release+1] and local.manual:released[i]=true
			client.send(cmd)
		if released.size()==4 and seen.size()==4:break
	for i in 4:
		var c=links[i]
		print("PILOT ",i," mode=",c.kind," slot=",c.slot," tick=",c.last_tick," released=",released.has(i)," seen=",seen.has(i)," remote=",observed.get(i))
		check(c.reason.is_empty() and joined.has(i),"independent pilots %d"%i)
		check(configured.has(i),"opposite pilot confirms model and legal stores %d"%i)
		check(airborne.has(i),"physical launch %d"%i)
		check(released.has(i),"released stores and manual control %d"%i)
		check(seen.has(i),"remote weapons and model remain synchronized %d"%i)
		c.close()
	print("NET VARIANTS ",checks-failures," / ",checks)
	quit(int(failures>0))
