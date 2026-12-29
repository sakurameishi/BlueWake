extends SceneTree
const Game=preload("res://game.gd")
const D:=1.0/60.0
var g
var checks:=0
var errors:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func key(code:Key):
	var e:=InputEventKey.new()
	e.keycode=code
	e.pressed=true
	g.sim_only=false
	g._input(e)
	g.sim_only=true

func check(valid:bool,what:String):
	checks+=1
	if not valid:
		errors+=1
		print("FAIL ",what)

func run():
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	for jp in [false,true]:
		g.japanese=jp
		g.mode="hangar"
		key(KEY_9)
		g.controls.key_gain=1.4
		key(KEY_P)
		var demo=g.school.demo
		for task in [1,2,3]:
			key(KEY_1+task-1)
			check(demo.playing and demo.frame==0 and demo.lesson==task,"switch playback")
			check(demo.total==([0,1440,432,402] if jp else [0,1440,462,432])[task],"per-type duration")
			var invert:=false
			for i in demo.total:
				if i==42:
					key(KEY_SPACE)
					var pos:Vector3=g.f.p
					for t in 15:g.pilot.tick(D)
					check(g.f.p==pos and demo.frame==i,"pause freezes physics")
					key(KEY_SPACE)
				if i%120==0:
					g.ui.queue_redraw()
					await process_frame
				g.pilot.tick(D)
				invert=invert or g.f.track.y.y< -0.8
			print("COACH ",jp," ",task," inverted ",invert," complete ",demo.observed," result ",g.school.result)
			check(invert and demo.observed and g.f.track.y.y>0.96,"demonstration flown")
			check(g.f.state=="air" and g.ops.stars==0 and not g.school.passed and g.controls.key_gain==1.4,"no credit or settings change")
			g.ui.queue_redraw()
			await process_frame
			key(KEY_P)
			check(demo.frame==0 and not demo.observed and demo.playing,"replay")
		key(KEY_T)
		check(not demo.playing and g.f.manual_flight and g.school.result.is_empty(),"restore manual practice")
		g.pad_button(JOY_BUTTON_Y)
		g.pad_button(JOY_BUTTON_A)
		check(demo.playing and demo.paused,"controller playback")
		g.pad_button(JOY_BUTTON_BACK)
		check(not demo.playing,"controller retry")
		key(KEY_ESCAPE)
		check(g.mode=="hangar" and not g.school.active,"leave")
	g.restart(false)
	key(KEY_P)
	check(not g.school.demo.playing,"no flight automation in combat")
	g.free()
	print("ACRO DEMO ",checks-errors," / ",checks)
	quit(int(errors>0))
