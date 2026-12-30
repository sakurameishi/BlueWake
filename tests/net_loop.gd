extends SceneTree
# Run with a separate dedicated.gd on the loopback interface.
const Link=preload("res://net_link.gd")
var links:=[]
var failures:=0
var checks:=0
var addr:="127.0.0.1:"+OS.get_environment("BLUEWAKE_PORT")
var secret:=OS.get_environment("BLUEWAKE_PASSWORD")

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy" or secret.is_empty():
		quit(2)
		return
	Engine.max_fps=100
	call_deferred("run")

func check(ok:bool,msg:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",msg)

func run():
	for i in 5:
		var link=Link.new()
		links.append(link)
		link.open(addr,secret if i!=4 else secret+"bad","fleet" if i<2 else "air",0)
	var snapshots:={}
	var started:=Time.get_ticks_msec()
	var reports:={}
	var observed:={}
	while Time.get_ticks_msec()-started<14500:
		for i in 5:
			var link=links[i]
			link.poll()
			if link.frames.is_empty(): continue
			var state=link.frames.pop_back()
			snapshots[i]=state
			link.events.clear()
			if i==4: continue
			var a=state.planes[link.slot-1]
			var airborne:bool=a.s=="air"
			var pull:=0.8 if a.s=="deck" and a.spd>=5000 else 0.0
			var c:=[0,0,a.gen,0.0,0.14 if airborne else 0.0,1.0,0,0,pull,1,0,0 if airborne else 1,0 if airborne else 1,0,0,0,1,0,1 if i>=2 else 0,1,0]
			# One extended controller and one classic 21-field controller
			# share each arena. Check the other client's view of the roll.
			if i%2==0:
				c.append(int(airborne))
				if airborne: c[6]=0.45
			elif links[i-1].slot>0:
				var other=state.planes[links[i-1].slot-1]
				if other.manual and other.has("q") and other.cmd[0]>0 and other.rates[0]>0:
					observed[i]=true
			link.send(c)
			if airborne and a.a[0]<(720 if i>=2 else 480): reports[i]=true
		if reports.size()==4 and observed.size()==2 and links[4].reason!="": break
		await process_frame
	print("LOOP ",reports," rejection ",links[4].reason)
	check(links[4].reason.contains("口令") and not snapshots.has(4),"bad password denied before world data")
	check(observed.has(1) and observed.has(3),"both observers receive manual flight controls and attitude")
	for i in 4:
		var link=links[i]
		var state=snapshots.get(i,{})
		print("Client ",i," slot ",link.slot," tick ",link.last_tick," reason ",link.reason)
		check(link.reason.is_empty() and link.last_tick>60,"live sockets and snapshots")
		if state.is_empty(): continue
		var humans:int=state.planes.filter(func(a):return not a.bot).size()
		check(humans==2 and state.planes.size()==8 and state.ships.size()==(8 if i<2 else 2),"isolated 4v4 room and AI fill")
		check(reports.has(i),"real takeoff, server ammunition and gun")
		check((link.slot<=4)!=(links[i^1].slot<=4),"team balance")
	for link in links: link.close()
	print("NET LOOP ",checks-failures," / ",checks)
	quit(int(failures>0))
