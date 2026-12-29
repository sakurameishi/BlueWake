extends SceneTree
# Exercise the real settings screens and mapped input without touching user data.
const Controls=preload("res://controls.gd")
const Bindings=preload("res://bindings.gd")
class SettingsCanvas:
	extends "res://panel.gd"
	func _draw():
		draws+=1
		g.controls.draw(self)

var headless:=true
var hints
var drive
var f
var school
var keys
var controls
var editor
var canvas
var closed:=false
var checks:=0
var failed:=0

func _initialize():
	if DisplayServer.get_name()!="headless" or AudioServer.get_driver_name()!="Dummy":
		quit(2)
		return
	call_deferred("run")

func close_controls():
	closed=true

func check(ok:bool,label:String):
	checks+=1
	if not ok:
		failed+=1
		print("FAIL ",label)

func click(point:Vector2,button:=MOUSE_BUTTON_LEFT):
	var ev:=InputEventMouseButton.new()
	ev.position=point
	ev.button_index=button
	ev.pressed=true
	controls.handle(ev)
	ev.pressed=false
	controls.handle(ev)

func key(code:Key):
	var ev:=InputEventKey.new()
	ev.pressed=true
	ev.keycode=code
	controls.handle(ev)
	ev.pressed=false
	controls.handle(ev)

func pad(code:JoyButton):
	var ev:=InputEventJoypadButton.new()
	ev.button_index=code
	ev.pressed=true
	controls.handle(ev)
	ev.pressed=false
	controls.handle(ev)

func draw():
	var last:int=canvas.draws
	canvas.queue_redraw()
	await process_frame
	await process_frame
	check(canvas.draws>last,"settings screen rendered")

func run():
	keys=Bindings.new(self)
	controls=Controls.new(self)
	editor=controls.editor
	canvas=SettingsCanvas.new()
	canvas.g=self
	root.add_child(canvas)
	await draw()
	key(KEY_K)
	check(editor.active and editor.group==0,"keyboard opens editor")
	await draw()
	key(KEY_ESCAPE)
	check(not editor.active and not closed,"return to sensitivity")
	pad(JOY_BUTTON_X)
	check(editor.active,"pad opens editor")
	pad(JOY_BUTTON_B)
	check(not editor.active,"pad exits editor")
	click(controls.REBIND.get_center())
	check(editor.active,"mouse opens editor")
	var primary:Vector2=editor.cell_rect(0,0).get_center()
	var secondary:Vector2=editor.cell_rect(0,1).get_center()
	var gamepad:Vector2=editor.cell_rect(0,2).get_center()
	click(primary)
	check(editor.modal=="capture","capture starts")
	await draw()
	pad(JOY_BUTTON_X)
	check(editor.modal=="capture" and not editor.prompt.is_empty(),"reject mismatched device")
	click(Vector2(700,430),MOUSE_BUTTON_WHEEL_DOWN)
	check(editor.modal=="capture","no wheel for held command")
	click(editor.ABORT.get_center())
	check(editor.modal=="" and keys.slot("pitch_up",0)==KEY_W,"cancel capture")
	click(primary)
	key(KEY_DELETE)
	check(keys.slot("pitch_up",0)==KEY_DELETE and editor.modal=="","Delete can bind")
	click(secondary)
	click(Vector2(720,387),MOUSE_BUTTON_XBUTTON1)
	check(keys.slot("pitch_up",1)==-MOUSE_BUTTON_XBUTTON1,"auxiliary mouse button")
	click(primary)
	key(KEY_ESCAPE)
	check(editor.modal=="conflict" and editor.active,"Esc is a bindable key")
	await draw()
	key(KEY_ESCAPE)
	check(keys.slot("pitch_up",0)==KEY_DELETE,"cancel conflict")
	click(primary)
	key(KEY_S)
	click(editor.OKAY.get_center())
	check(keys.slot("pitch_up",0)==KEY_S and keys.slot("pitch_down",0)==0,"conflict transfers exactly one key")
	click(editor.clear_rect(0,0).get_center())
	check(keys.slot("pitch_up",0)==0 and keys.slot("pitch_up",1)!=0,"clear only primary")
	click(editor.clear_rect(0,1).get_center())
	click(editor.clear_rect(0,2).get_center())
	check(keys.label("pitch_up")=="未绑定" and keys.slot("pitch_up",2)==0,"clear all slots")
	click(gamepad)
	var axis:=InputEventJoypadMotion.new()
	axis.axis=JOY_AXIS_LEFT_Y
	axis.axis_value=-0.18
	controls.handle(axis)
	check(editor.modal=="capture","ignore joystick drift")
	axis.axis_value=-0.91
	controls.handle(axis)
	check(keys.slot("pitch_up",2)==-202 and editor.modal=="","capture axis direction")
	click(gamepad)
	pad(JOY_BUTTON_X)
	check(editor.modal=="conflict","pad conflict")
	pad(JOY_BUTTON_DPAD_RIGHT)
	pad(JOY_BUTTON_A)
	check(keys.slot("pitch_up",2)==-102 and keys.slot("gear",2)==0,"pad confirms transfer")
	for i in keys.groups.size():
		click(editor.group_rect(i).get_center())
		check(editor.group==i and editor.page==0,"open group "+str(i))
		for page in editor._pages():
			check(editor.page==page,"page navigation")
			await draw()
			click(editor.NEXT.get_center())
	click(editor.group_rect(0).get_center())
	click(editor.NEXT.get_center())
	check(editor.page==1,"page two")
	var level_index:int=keys.rows(0).find("level")-editor.ROWS
	check(level_index>=0 and level_index<editor._count(),"automatic leveling is reachable")
	for i in 3:click(editor.clear_rect(level_index,i).get_center())
	check(keys.hint("level")=="未绑定","automatic leveling disabled on both devices")
	click(editor.cell_rect(level_index,1).get_center())
	key(KEY_PAGEUP)
	check(keys.hint("level")==keys.text(KEY_PAGEUP),"alternate takes over after main binding cleared")
	click(editor.cell_rect(level_index,0).get_center())
	key(KEY_PAGEUP)
	check(editor.modal=="conflict","conflict between primary and alternate")
	click(editor.OKAY.get_center())
	check(keys.slot("level",0)==KEY_PAGEUP and keys.slot("level",1)==0,"transfer within one row")
	click(editor.PREV.get_center())
	check(editor.page==0,"back a page")
	key(KEY_TAB)
	key(KEY_DOWN)
	key(KEY_ENTER)
	check(editor.group==1 and editor.area=="grid","keyboard group navigation")
	click(editor.CLASSIC.get_center())
	check(editor.modal=="preset" and not keys.classic,"no silent overwrite")
	await draw()
	click(editor.OKAY.get_center())
	check(keys.classic and keys.slot("pitch_up",0)==KEY_UP and not keys.custom,"classic layout")
	click(editor.DEFAULT.get_center())
	click(editor.CANCEL.get_center())
	check(keys.classic,"cancel default preset")
	click(editor.RETURN.get_center())
	keys.bind("edit_keys",0,-MOUSE_BUTTON_LEFT)
	key(KEY_K)
	check(not editor.active,"old shortcut no longer works")
	click(Vector2(707,112))
	check(editor.active,"custom primary mouse button in settings")
	# Disable both navigation and the entrance to settings, recover with the mouse.
	for id in ["settings","edit_keys","up","down","tab","accept","back","reset"]:
		for i in 3:keys.bind(id,i,0)
	key(KEY_ESCAPE)
	check(editor.active,"unbinding back is respected")
	click(editor.RETURN.get_center())
	key(KEY_K)
	check(not editor.active,"unbinding editor entrance is respected")
	click(controls.REBIND.get_center())
	click(editor.DEFAULT.get_center())
	click(editor.OKAY.get_center())
	check(not keys.classic and keys.slot("pitch_up",0)==KEY_W and not keys.custom,"mouse restores default")
	click(editor.RETURN.get_center())
	click(controls.CLOSE.get_center())
	check(closed,"mouse exits settings")
	canvas.queue_free()
	await process_frame
	print("BINDING EDITOR ",checks-failed," / ",checks)
	quit(int(failed>0))
