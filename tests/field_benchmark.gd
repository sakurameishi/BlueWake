extends SceneTree
## Exercise the live settings, battle and report paths without a renderer.
## The injected clock tests sampling arithmetic, not the host's frame rate.
const Game=preload("res://game.gd")
const Hangar=preload("res://hangar.gd")
const Bench=preload("res://field_benchmark.gd")
var failures:=0
var checks:=0
var g
var bench
var now:=1000000

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failures+=1
		print("FAIL ",label)

func key(code:Key):
	var ev:=InputEventKey.new()
	ev.keycode=code
	ev.pressed=true
	g.sim_only=false
	g._input(ev)
	g.sim_only=true

func paint():
	g.ui.queue_redraw()
	await process_frame
	await process_frame

func advance(us:int):
	now+=us
	bench.step(now)

func sample_scene(i:int):
	# Choose intervals exactly representable in binary and distinct per scene.
	var us:=15625<<i
	var frames:=ceili(Bench.DURATION*1000000/us)
	var before:Vector3=g.cam.position
	advance(9000000)
	check(is_equal_approx(bench.time,-Bench.WARM),"no loading interval in stage "+str(i))
	advance(roundi(Bench.WARM*1000000)+1000)
	advance(0)
	check(bench.time>=0. and bench.samples.is_empty(),"exclude warmup and duplicate timestamps")
	for j in frames:
		if j%4==0:bench.tick(1./60.)
		advance(us)
		if j==frames/2:check(before.distance_to(g.cam.position)>1.,"camera travels "+str(i))
	check(bench.phase==i+1 and bench.samples.is_empty(),"clear samples after stage "+str(i))
	check(bench.results.size()==i+1,"one row per completed scene")
	if bench.results.size()<=i:return
	var row:Array=bench.results[i]
	check(is_equal_approx(row[0],1000000./us) and is_equal_approx(row[1],us*.001)
		and row[2]==frames,"frame rate, P95 and count for "+str(i))

func run():
	var times:=[100.,20.]
	for i in 18:times.append(10.)
	var r:=Bench.summary(times)
	check(Bench.summary([])==[0.,0.,0],"empty sample")
	check(is_equal_approx(r[0],20000./300.) and r[1]==20. and r[2]==20,"weighted FPS and nearest-rank P95")
	check(times[0]==100.,"summary leaves source order intact")
	g=Game.new()
	g.sim_only=true
	root.add_child(g)
	bench=g.benchmark
	g.japanese=true
	g.sound.muted=false
	g.hints.played=4
	g.hints.pending=true
	g.set_quality(2,false)
	g.hangar.activate(Hangar.SETTINGS)
	await paint()
	var rect:Rect2=g.ui.button_rect(Hangar.BENCH)
	check(Hangar.BENCH in g.hangar.slots() and rect.has_area()
		and g.ui.button_at(rect.get_center())==Hangar.BENCH,"settings exposes active benchmark target")
	g.hangar.activate(Hangar.BENCH)
	check(g.mode=="benchmark" and bench.active and g.ops.id=="berlin" and g.combat,"start live Berlin battle")
	if not bench.active:
		quit(1)
		return
	check(g.sound.muted and not g.japanese and bench.previous_side and not bench.muted,"temporary observer preferences")
	check(bench.quality==g.quality_name() and g.high_spec,"quality label matches user selection")
	check(g.hints.played==4 and g.hints.pending,"benchmark consumes neither sortie nor rebind hint")
	await paint()
	bench.tick(.02)
	check(g.frames==1 and is_equal_approx(g.t,.02) and g.land.clock>0.,"simulation tick advances real battle")
	advance(1)
	g._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	bench.tick(.1)
	advance(9000000)
	check(g.frames==1 and bench.previous==0 and bench.time==-Bench.WARM,"pause simulation and timer out of focus")
	g._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	for i in 3:
		sample_scene(i)
		await paint()
	check(bench.strikes>0 and bench.strikes<=6,"last scene triggers bombardment")
	var frames:int=g.frames
	advance(9000000)
	bench.tick(.02)
	check(g.frames==frames and bench.phase==3 and bench.results.size()==3,"report remains stable")
	key(KEY_ENTER)
	check(bench.active and bench.phase==0 and bench.results.is_empty() and bench.samples.is_empty()
		and bench.strikes==0 and g.frames==0,"restart clears results and loads a fresh battle")
	key(KEY_ESCAPE)
	check(not bench.active and g.mode=="hangar" and g.land==null,"exit releases battle")
	check(g.hangar.page==Hangar.SETTINGS and g.pilot.cursor==Hangar.BENCH,"return to settings with focus")
	check(g.japanese and not g.sound.muted and g.high_spec,"restore original side, sound and quality after rerun")
	check(g.hints.played==4 and g.hints.pending,"rerun and exit preserve progression")
	g.queue_free()
	await process_frame
	print("FIELD BENCHMARK ",checks-failures," / ",checks)
	quit(int(failures>0))
