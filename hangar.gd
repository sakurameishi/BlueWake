extends RefCounted
# The hangar is a single input context. A mission slot is a stable command,
# independent of which list (if any) happens to be visible.
const HOME := -1
const DEPLOY := 20
const TRAIN := 21
const SETTINGS := 22
const SEA := 23
const ISLANDS := 24
const EAST := 32
const BENCH := 33
const SOUND := 25
const QUALITY := 26
const BACK := 27
const START := 28
const QUIT := 29
const BRIEF := 30
const SANDBOX := 31
const MISSIONS := [0,1,2,3,4,9,10]
const PAGES := {
	HOME:[DEPLOY,TRAIN,SETTINGS,6],
	DEPLOY:[SEA,ISLANDS,EAST,11,SANDBOX,BACK],
	TRAIN:[5,12,BACK],
	SETTINGS:[8,SOUND,QUALITY,BENCH,BACK],
	SEA:[0,1,2,3,4,BACK],
	ISLANDS:[9,10,BACK],
	EAST:[13,14,BACK],
	BRIEF:[START,7,BACK],
	6:[BACK,QUIT]
}
const PARENTS := {DEPLOY:HOME,TRAIN:HOME,SETTINGS:HOME,6:HOME,SEA:DEPLOY,ISLANDS:DEPLOY,EAST:DEPLOY}
var g
var page := HOME
var selected := -1
var display
var _before_brief := HOME
var notice := ""
var notice_until := 0.0

func _init(game):
	g=game
	display=preload("res://hangar_display.gd").new(game)

func notify(value:String):
	notice=value
	notice_until=g.menu_time+1.8

func slots()->Array:
	return PAGES[page]

func show_page(id:int,focus:=-1):
	page=id
	notice_until=0.0
	g.pilot.cursor=focus if focus in slots() else slots()[0]
	# A stationary pointer must not steal focus on a newly opened page.
	g.pilot.menu_active=true

func reset():
	selected=-1
	_before_brief=HOME
	show_page(HOME)

func toggle_side():
	# Rebuilding the models uses restart(), which also resets all menu state.
	var previous:=page
	var old_selection:=selected
	var source:=_before_brief
	var focus:int=g.pilot.cursor
	g.japanese=not g.japanese
	g.restart(false,true)
	selected=old_selection
	_before_brief=source
	show_page(previous,focus)
	if page==EAST:notify("德军  /  防御" if g.japanese else "苏军  /  进攻")
	elif page!=BRIEF:notify(("日军  /  " if g.japanese else "美军  /  ")+g.carrier_name())

func back():
	if page==BRIEF:
		show_page(_before_brief,selected)
	elif PARENTS.has(page):
		show_page(PARENTS[page],page)

func activate(id:int):
	if g.mode!="hangar" or id not in slots():return
	g.pilot.cursor=id
	match id:
		DEPLOY,TRAIN,SETTINGS,SEA,ISLANDS,EAST,6:show_page(id)
		BACK:back()
		SANDBOX:g.editor.open()
		START:g.choose(selected)
		QUIT:g.get_tree().quit()
		7,8,11:g.choose(id)
		SOUND:g.pilot.toggle_sound()
		QUALITY:g.pilot.toggle_quality()
		BENCH:g.benchmark.begin()
		_:
			selected=id
			_before_brief=page
			show_page(BRIEF)

func action(act:String):
	# Require a fresh confirmation before quitting. Other global shortcuts
	# are suspended for the duration of this prompt.
	if page!=6:
		if act.begins_with("mission"):
			var index:=int(act.right(1))-1
			if index>=0 and index<MISSIONS.size():g.choose(MISSIONS[index])
			return
		match act:
			"side":g.flip_side()
			"online":g.choose(11)
			"school":g.choose(12)
			"training":g.choose(5)
			"exit":show_page(6)
	match act:
		"up","down":
			var ids:=slots()
			g.pilot.menu_active=true
			g.pilot.cursor=ids[posmod(ids.find(g.pilot.cursor)+(-1 if act=="up" else 1),ids.size())]
		"accept":activate(g.pilot.cursor)
		"back","resume":back()

func hit(p:Vector2)->int:
	for id in slots():
		if display.rect(id).has_point(p):return id
	return -1

func pointer(p:Vector2):
	var id:=hit(p)
	if id>=0:g.pilot.cursor=id
