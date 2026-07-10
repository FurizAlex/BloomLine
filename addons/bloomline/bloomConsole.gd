extends Node

const CONSOLE_THEME : String = &"console/theme"
const CONSOLE_SCALE : String = &"console/scale"
const CONSOLE_HEIGHT : String = &"console/height"
const CONSOLE_COLOR_WARNING : String = &"console/color_warning"
const CONSOLE_COLOR_ERROR : String = &"console/color_error"
const CONSOLE_COLOR_INFO : String = &"console/color_info"
const CONSOLE_COLOR_LITERAL : String = &"console/color_literal"
const CONSOLE_TABSTOP : String = &"console/tabstop"

const CVAR_NONE : int = 0
const CVAR_CHEAT : int = 1
const CVAR_ARCHIVE : int = 2

const color_dictionary : Dictionary[String, Color] = {
	CONSOLE_COLOR_ERROR: Color.LIGHT_CORAL,
	CONSOLE_COLOR_INFO: Color.LIGHT_BLUE,
	CONSOLE_COLOR_LITERAL: Color.PALE_GREEN,
	CONSOLE_COLOR_WARNING: Color.LIGHT_GOLDENROD
}

var style_panel_bg      : Color = Color(0.151, 0.076, 0.318, 0.88)
var style_input_bg      : Color = Color(0.068, 0.091, 0.216, 0.95)
var style_border_color  : Color = Color(0.35, 0.55, 1.0, 0.6)
var style_border_width  : int   = 1
var style_corner_radius : int   = 0
var style_text_color    : Color = Color(0.714, 0.851, 0.851, 1.0)
var style_font          : Font  = preload("res://addons/bloomline/font/Mechanical.otf")
var style_font_size     : int   = 15

var enabled : bool = true
var enableOnReleaseBuild : bool = false : set = setEnableOnReleaseBuild
var pauseEnabled : bool = false
var fontSize : int : set = _set_fontSize

## What visual scale should the console be
var consoleScale : float : set = set_consoleScale

## Is the console in full screen or part screen mode
var console_full_screen : bool = false

var consoleTweenTime : float = 5

var backgroundRect : TextureRect = TextureRect.new()
var logoRect : TextureRect = TextureRect.new()

signal consoleOpened
signal consoleClosed
signal console_unknown_command

class ConsoleCommand:
	var function : Callable
	var arguments : PackedStringArray
	var required : int
	var description : String
	var hidden : bool
	func _init(in_function : Callable, in_arguments : PackedStringArray, in_required : int = 0, in_description : String = ""):
		function = in_function
		arguments = in_arguments
		required = in_required
		description = in_description
		
class ConVar:
	var value : String
	var default_value : String
	var flags : int
	var description : String
	func _init(v: String, def: String, f: int, d: String):
		value = v
		default_value = def
		flags = f
		description = d

var theme : Theme
var canvas_layer : CanvasLayer = CanvasLayer.new()
var vBoxContainer : VBoxContainer = VBoxContainer.new()

# If you want to customize the way the console looks, you can direcly modify
# the properties of the rich text and line edit here:
var richLabel : RichTextLabel = RichTextLabel.new()
var panel : Panel = Panel.new()
var lineEdit : LineEdit = LineEdit.new()
var suggestionList : ItemList = ItemList.new()
var ghostLabel : Label = Label.new()
var currentSuggestions : PackedStringArray = []

var consoleCommands : Dictionary[String, ConsoleCommand] = {}
var consoleVars : Dictionary[String, ConVar] = {}
var commandParameters : Dictionary[String, PackedStringArray] = {}
var consoleHistory : Array[String] = []
var consoleHistory_index : int = 0
var wasPausedAlready : bool = false

var keyBinds : Dictionary[String, String] = {}
var _pendingCVarValues : Dictionary[String, String] = {}

var tab_string : String = "    "
var text_block_cache : Array[String]

func _apply_style() -> void:
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = style_panel_bg
	panel_style.set_corner_radius_all(style_corner_radius)
	panel_style.set_border_width_all(style_border_width)
	panel_style.border_color = style_border_color
	panel.add_theme_stylebox_override("panel", panel_style)

	var input_style := StyleBoxFlat.new()
	input_style.bg_color = style_input_bg
	input_style.set_corner_radius_all(style_corner_radius)
	input_style.content_margin_left = 8
	input_style.content_margin_top = 4
	input_style.content_margin_bottom = 4
	lineEdit.add_theme_stylebox_override("normal", input_style)
	lineEdit.add_theme_stylebox_override("focus", input_style)
	lineEdit.add_theme_color_override("font_color", style_text_color)

	richLabel.add_theme_color_override("default_color", style_text_color)

	if style_font:
		richLabel.add_theme_font_override("normal_font", style_font)
		richLabel.add_theme_font_override("mono_font", style_font)
		lineEdit.add_theme_font_override("font", style_font)
	if style_font_size > 0:
		fontSize = style_font_size

## Usage: Console.add_command("command_name", <function to call>, <number of arguments or array of argument names>, <required number of arguments>, "Help description")
func add_command(command_name : String, function : Callable, arguments = [], required: int = 0, description : String = "") -> void:
	if (arguments is int):
		# Legacy call using an argument number
		var param_array : PackedStringArray
		for i in range(arguments):
			param_array.append("arg_" + str(i + 1))
		consoleCommands[command_name] = ConsoleCommand.new(function, param_array, required, description)
	elif (arguments is Array):
		# New array argument system
		var str_args : PackedStringArray
		for argument in arguments:
			str_args.append(str(argument))
		consoleCommands[command_name] = ConsoleCommand.new(function, str_args, required, description)


## Adds a secret command that will not show up in the help or auto-complete.
func add_hidden_command(command_name : String, function : Callable, arguments = [], required : int = 0) -> void:
	add_command(command_name, function, arguments, required)
	consoleCommands[command_name].hidden = true


## Removes a command from the console.  This should be called on a script's _exit_tree()
## if you have console commands for things that are unloaded before the project closes.
func remove_command(command_name : String) -> void:
	consoleCommands.erase(command_name)
	commandParameters.erase(command_name)


## Useful if you have a list of possible parameters (ex: level names).
func add_command_autocomplete_list(command_name : String, param_list : PackedStringArray):
	commandParameters[command_name] = param_list

## Use CVAR_CHEATS to essentially be a sv_cheats sudo-replacement ig
func add_cvar(name: String, default_value, flags: int = CVAR_NONE, description: String = "") -> void:
	var def_str = str(default_value)
	var initial_str = def_str
	if _pendingCVarValues.has(name):
		initial_str = _pendingCVarValues[name]
		_pendingCVarValues.erase(name)
	consoleVars[name] = ConVar.new(initial_str, def_str, flags, description)

func remove_cvar(name: String) -> void:
	consoleVars.erase(name)
	
func get_cvar(name: String) -> String:
	if consoleVars.has(name):
		return consoleVars[name].value
	return ""
	
func get_cvar_bool(name: String) -> bool:
	var v = get_cvar(name)
	return v == "1" or v.to_lower() == "true"

func get_cvar_int(name: String) -> int:
	return int(get_cvar(name))

func get_cvar_float(name: String) -> float:
	return float(get_cvar(name))
	
func set_cvar(name: String, value: String, force: bool = false) -> bool:
	if not consoleVars.has(name):
		return false
	var cvar: ConVar = consoleVars[name]
	if (cvar.flags & CVAR_CHEAT) and not force and get_cvar("sv_cheats") != "1":
		print_error("\"%s is not allowed unless sv_cheats is 1." % name)
		return false
	cvar.value = value
	return true

func _enter_tree() -> void:
	var consoleHistory_file := FileAccess.open("user://consoleHistory.txt", FileAccess.READ)
	if (consoleHistory_file):
		while (!consoleHistory_file.eof_reached()):
			var line := consoleHistory_file.get_line()
			if (line.length()):
				add_input_history(line)

	# Load saved keybinds
	var binds_file := FileAccess.open("user://binds.cfg", FileAccess.READ)
	if (binds_file):
		while (!binds_file.eof_reached()):
			var line := binds_file.get_line()
			if ("=" in line):
				var parts := line.split("=", true, 1)
				keyBinds[parts[0]] = parts[1]

	# Load archived ConVar values into a pending buffer; add_cvar() applies
	# them the moment each cvar is actually registered.
	var cvar_file := FileAccess.open("user://cvars.cfg", FileAccess.READ)
	if (cvar_file):
		while (!cvar_file.eof_reached()):
			var line := cvar_file.get_line()
			if ("=" in line):
				var parts := line.split("=", true, 1)
				_pendingCVarValues[parts[0]] = parts[1]

	if ProjectSettings.has_setting(CONSOLE_THEME):
		theme = load(ProjectSettings.get_setting(CONSOLE_THEME))
		if theme:
			vBoxContainer.theme = theme
			suggestionList.theme = theme

	if ProjectSettings.has_setting(CONSOLE_TABSTOP):
		tab_string = ""
		for i in range(ProjectSettings.get_setting(CONSOLE_TABSTOP)):
			tab_string += " "

	canvas_layer.layer = 3
	add_child(canvas_layer)
	consoleScale = _get_consoleScale_setting()
	vBoxContainer.offset_bottom = 0
	vBoxContainer.offset_left = 0
	vBoxContainer.offset_right = 0
	vBoxContainer.offset_top = 0
	canvas_layer.add_child(vBoxContainer)
	panel.size_flags_vertical = Control.SIZE_FILL ^ Control.SIZE_EXPAND
	vBoxContainer.add_child(panel)
	richLabel.selection_enabled = true
	richLabel.context_menu_enabled = true
	richLabel.bbcode_enabled = true
	richLabel.scroll_following = true
	richLabel.anchor_right = 1.0
	richLabel.anchor_bottom = 1.0
	panel.add_child(richLabel)
	richLabel.append_text("BloomLine.\n")
	lineEdit.anchor_right = 1.0
	lineEdit.placeholder_text = "Enter \"help\" for instructions"
	if fontSize > 0:
		lineEdit.add_theme_font_size_override("fontSize", fontSize)
	vBoxContainer.add_child(lineEdit)
	lineEdit.text_submitted.connect(_on_text_entered)
	lineEdit.text_changed.connect(_update_suggestions)
	_apply_style()
	vBoxContainer.visible = false
	process_mode = PROCESS_MODE_ALWAYS

	suggestionList.top_level = true
	suggestionList.visible = false
	suggestionList.focus_mode = Control.FOCUS_NONE
	suggestionList.custom_minimum_size = Vector2(300, 0)
	suggestionList.same_column_width = true
	suggestionList.item_activated.connect(_on_suggestion_activated)
	canvas_layer.add_child(suggestionList)

	ghostLabel.top_level = true
	ghostLabel.visible = false
	ghostLabel.modulate = Color(1, 1, 1, 0.35)
	ghostLabel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas_layer.add_child(ghostLabel)
	
	backgroundRect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	backgroundRect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backgroundRect.modulate = Color(1, 1, 1, 0.12)
	backgroundRect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.add_child(backgroundRect)
	panel.move_child(backgroundRect, 0)

	logoRect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	logoRect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logoRect.custom_minimum_size = Vector2(32, 32)
	logoRect.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	logoRect.position -= Vector2(40, -8)
	panel.add_child(logoRect)

## Get the scale of the console from the settings -- if this is not in the system settings return a default value
func _get_consoleScale_setting() -> float:
	if ProjectSettings.has_setting(CONSOLE_SCALE):
		return float(ProjectSettings.get_setting(CONSOLE_SCALE))

	return 1.0


## Set the console scale
func set_consoleScale(scale : float):
	consoleScale = scale
	vBoxContainer.scale = Vector2(consoleScale, consoleScale)
	vBoxContainer.anchor_right = _get_console_width()
	vBoxContainer.anchor_bottom = _get_console_height()


## Get the height of the console - this is related to the scaling of the console
func _get_console_height() -> float:
	if console_full_screen:
		return 1.0 / consoleScale

	if ProjectSettings.has_setting(CONSOLE_HEIGHT):
		return ProjectSettings.get_setting(CONSOLE_HEIGHT) / consoleScale

	return 0.5 / consoleScale

func _get_console_width() -> float:
	return 1.0 / consoleScale


func _set_fontSize(value: int) -> void:
	fontSize = value
	if value > 0:
		lineEdit.add_theme_font_size_override("fontSize", fontSize)
		richLabel.add_theme_font_size_override("normal_fontSize", fontSize)
		richLabel.add_theme_font_size_override("bold_fontSize", fontSize)
		richLabel.add_theme_font_size_override("bold_italics_fontSize", fontSize)
		richLabel.add_theme_font_size_override("italics_fontSize", fontSize)
		richLabel.add_theme_font_size_override("mono_fontSize", fontSize)
	else:
		lineEdit.remove_theme_font_size_override("fontSize")
		richLabel.remove_theme_font_size_override("normal_fontSize")
		richLabel.remove_theme_font_size_override("bold_fontSize")
		richLabel.remove_theme_font_size_override("bold_italics_fontSize")
		richLabel.remove_theme_font_size_override("italics_fontSize")
		richLabel.remove_theme_font_size_override("mono_fontSize")


func _exit_tree() -> void:
	var consoleHistory_file := FileAccess.open("user://consoleHistory.txt", FileAccess.WRITE)
	if (consoleHistory_file):
		var write_index := 0
		var start_write_index := consoleHistory.size() - 100 # Max lines to write
		for line in consoleHistory:
			if (write_index >= start_write_index):
				consoleHistory_file.store_line(line)
			write_index += 1

	var binds_file := FileAccess.open("user://binds.cfg", FileAccess.WRITE)
	if (binds_file):
		for key_name in keyBinds:
			binds_file.store_line("%s=%s" % [key_name, keyBinds[key_name]])

	var cvar_file := FileAccess.open("user://cvars.cfg", FileAccess.WRITE)
	if (cvar_file):
		for name in consoleVars:
			var cvar : ConVar = consoleVars[name]
			if (cvar.flags & CVAR_ARCHIVE):
				cvar_file.store_line("%s=%s" % [name, cvar.value])

func _ready() -> void:
	vBoxContainer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST # For that retro look.
	add_command("quit", quit, 0, 0, "Quits the game.")
	add_command("exit", quit, 0, 0, "Quits the game.")
	add_command("clear", clear, 0, 0, "Clears the text on the console.")
	add_command("delete_history", delete_history, 0, 0, "Deletes the history of previously entered commands.")
	add_command("help", help, 0, 0, "Displays instructions on how to use the console.")
	add_command("commands_list", commands_list, 0, 0, "Lists all commands and their descriptions.")
	add_command("commands", commands, 0, 0, "Lists commands with no descriptions.")
	add_command("calc", calculate, ["mathematical expression to evaluate"], 0, "Evaluates the math passed in for quick arithmetic.")
	add_command("echo", print_line, ["string"], 1, "Prints given string to the console.")
	add_command("echo_warning", print_warning, ["string"], 1, "Prints given string as warning to the console.")
	add_command("echo_info", print_info, ["string"], 1, "Prints given string as info to the console.")
	add_command("echo_error", print_error, ["string"], 1, "Prints given string as an error to the console.")
	add_command("pause", pause, 0, 0, "Pauses node processing.")
	add_command("unpause", unpause, 0, 0, "Unpauses node processing.")
	add_command("exec", exec, 1, 1, "Execute a script.")
	add_command("fps", cmd_fps, 0, 0, "Prints current FPS and frame time.")
	add_command("stats", cmd_stats, 0, 0, "Prints object/node/draw call counts.")
	add_command("mem", cmd_mem, 0, 0, "Prints current memory usage.")

func _input(event : InputEvent) -> void:
	if (event is InputEventKey):
		if (event.get_physical_keycode_with_modifiers() == KEY_QUOTELEFT): # ~ key.
			if (event.pressed):
				toggle_console()
			get_tree().get_root().set_input_as_handled()
		elif (event.physical_keycode == KEY_QUOTELEFT and event.is_command_or_control_pressed()): # Toggles console size or opens big console.
			if (event.pressed):
				if (vBoxContainer.visible):
					toggle_size()
				else:
					toggle_console()
					toggle_size()
			get_tree().get_root().set_input_as_handled()
		elif (event.get_physical_keycode_with_modifiers() == KEY_ESCAPE && vBoxContainer.visible): # Disable console on ESC
			if (event.pressed):
				toggle_console()
				get_tree().get_root().set_input_as_handled()
		if (vBoxContainer.visible and event.pressed):
			if (event.get_physical_keycode_with_modifiers() == KEY_UP):
				get_tree().get_root().set_input_as_handled()
				if (consoleHistory_index > 0):
					consoleHistory_index -= 1
					if (consoleHistory_index >= 0):
						lineEdit.text = consoleHistory[consoleHistory_index]
						lineEdit.caret_column = lineEdit.text.length()
						reset_autocomplete()
			if (event.get_physical_keycode_with_modifiers() == KEY_DOWN):
				get_tree().get_root().set_input_as_handled()
				if (consoleHistory_index < consoleHistory.size()):
					consoleHistory_index += 1
					if (consoleHistory_index < consoleHistory.size()):
						lineEdit.text = consoleHistory[consoleHistory_index]
						lineEdit.caret_column = lineEdit.text.length()
						reset_autocomplete()
					else:
						lineEdit.text = ""
						reset_autocomplete()
			if (event.get_physical_keycode_with_modifiers() == KEY_PAGEUP):
				var scroll := richLabel.get_v_scroll_bar()
				var tween := create_tween()
				tween.tween_property(scroll, "value",  scroll.value - (scroll.page - scroll.page * 0.1), 0.1)
				get_tree().get_root().set_input_as_handled()
			if (event.get_physical_keycode_with_modifiers() == KEY_PAGEDOWN):
				var scroll := richLabel.get_v_scroll_bar()
				var tween := create_tween()
				tween.tween_property(scroll, "value",  scroll.value + (scroll.page - scroll.page * 0.1), 0.1)
				get_tree().get_root().set_input_as_handled()
			if (event.get_physical_keycode_with_modifiers() == KEY_TAB):
				autocomplete()
				get_tree().get_root().set_input_as_handled()

	elif event is InputEventMouseButton:
		if (vBoxContainer.visible):
			if (event.is_command_or_control_pressed()):
				if event.button_index == MOUSE_BUTTON_WHEEL_UP: # Increase font size with ctrl+mouse wheel up
					fontSize = min(128, fontSize + 2) # Limit to max of 128
					get_tree().get_root().set_input_as_handled()
				elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN: # Decrease font size with ctrl+mouse wheel down
					fontSize = max(8, fontSize - 2) # Limit to minimum of 8
					get_tree().get_root().set_input_as_handled()


var suggestions := []
var current_suggest := 0
var suggesting := false

func autocomplete() -> void:
	if (suggesting):
		for i in range(suggestions.size()):
			if (current_suggest == i):
				lineEdit.text = str(suggestions[i])
				lineEdit.caret_column = lineEdit.text.length()
				if (current_suggest == suggestions.size() - 1):
					current_suggest = 0
				else:
					current_suggest += 1
				return
	else:
		suggesting = true

		if (" " in lineEdit.text): # We're searching for a parameter to autocomplete
			var split_text := parse_line_input(lineEdit.text)
			if (split_text.size() > 1):
				var command := split_text[0]
				var param_input := split_text[1]
				if (commandParameters.has(command)):
					for param in commandParameters[command]:
						if (param_input in param):
							suggestions.append(str(command, " ", param))
		else:
			var sorted_commands := []
			for command in consoleCommands:
				if (!consoleCommands[command].hidden):
					sorted_commands.append(str(command))
			sorted_commands.sort()
			sorted_commands.reverse()

			var prev_index := 0
			for command in sorted_commands:
				if (!lineEdit.text || command.contains(lineEdit.text)):
					var index : int = command.find(lineEdit.text)
					if (index <= prev_index):
						suggestions.push_front(command)
					else:
						suggestions.push_back(command)
					prev_index = index
		autocomplete()


func reset_autocomplete() -> void:
	suggestionList.visible = false
	suggestionList.clear()
	ghostLabel.visible = false
	currentSuggestions.clear()

func toggle_size() -> void:
	console_full_screen = !console_full_screen
	vBoxContainer.anchor_bottom = _get_console_height()


func disable():
	enabled = false
	toggle_console() # Ensure hidden if opened


func enable():
	enabled = true


func toggle_console() -> void:
	if (enabled):
		vBoxContainer.visible = !vBoxContainer.visible
	else:
		vBoxContainer.visible = false

	if (vBoxContainer.visible):
		wasPausedAlready = get_tree().paused
		get_tree().paused = wasPausedAlready || pauseEnabled
		lineEdit.grab_focus()
		consoleOpened.emit()
	else:
		scroll_to_bottom()
		reset_autocomplete()
		if (pauseEnabled && !wasPausedAlready):
			get_tree().paused = false
		consoleClosed.emit()


func is_visible():
	return vBoxContainer.visible


func scroll_to_bottom() -> void:
	var scroll: ScrollBar = richLabel.get_v_scroll_bar()
	scroll.value = scroll.max_value - scroll.page


func _tag(color_key: String) -> String:
	var c : Color = color_dictionary.get(color_key, Color.WHITE)
	return "[color=#%s]" % c.to_html(false)

func print_error(text : Variant, print_godot := false) -> void:
	if not text is String:
		text = str(text)
	print_line("%s%sERROR:[/color] %s" % [tab_string, _tag(CONSOLE_COLOR_ERROR), text], print_godot)

func print_info(text : Variant, print_godot := false) -> void:
	if not text is String:
		text = str(text)
	print_line("%s%sINFO:[/color] %s" % [tab_string, _tag(CONSOLE_COLOR_INFO), text], print_godot)

func print_warning(text : Variant, print_godot := false) -> void:
	if not text is String:
		text = str(text)
	print_line("%s%sWARNING:[/color] %s" % [tab_string, _tag(CONSOLE_COLOR_WARNING), text], print_godot)

func print_line(text : Variant, print_godot := false) -> void:
	if not text is String:
		text = str(text)
	if (!richLabel): # Tried to print something before the console was loaded.
		call_deferred("print_line", text)
	else:
		richLabel.append_text(text)
		richLabel.append_text("\n")
		if (print_godot):
			print_rich(text.dedent())


func parse_line_input(text : String) -> PackedStringArray:
	var out_array : PackedStringArray
	var first_char := true
	var in_quotes := false
	var escaped := false
	var token : String
	for c in text:
		if (c == '\\'):
			escaped = true
			continue
		elif (escaped):
			if (c == 'n'):
				c = '\n'
			elif (c == 't'):
				c = '\t'
			elif (c == 'r'):
				c = '\r'
			elif (c == 'a'):
				c = '\a'
			elif (c == 'b'):
				c = '\b'
			elif (c == 'f'):
				c = '\f'
			escaped = false
		elif (c == '\"'):
			in_quotes = !in_quotes
			continue
		elif (c == ' ' || c == '\t'):
			if (!in_quotes):
				out_array.push_back(token)
				token = ""
				continue
		token += c
	out_array.push_back(token)
	return out_array

func run_line(text: String, echo: bool = true) -> void:
	if (text.strip_edges().is_empty()):
		return
 
	if (echo):
		print_line("[i]> " + text + "[/i]")
 
	var text_split := parse_line_input(text)
	var text_command := text_split[0]
	var arguments := text_split.slice(1)
 
	if (text_command == "bind"):
		if (text_split.size() < 3):
			print_error("Usage: bind <key> <command>")
		else:
			var key_name : String = text_split[1].to_lower()
			var cmd_str := " ".join(Array(text_split.slice(2)))
			keyBinds[key_name] = cmd_str
			print_line("Bound '%s' to '%s'" % [key_name, cmd_str])
		return

	if (text_command == "calc"):
		var expression := ""
		for word in arguments:
			expression += word
		calculate(expression)
		return
 
	if (consoleVars.has(text_command)):
		if (arguments.size() == 0):
			var cvar : ConVar = consoleVars[text_command]
			print_line("\"%s\" = \"%s\"  ( def. \"%s\" )  %s" % [text_command, cvar.value, cvar.default_value, cvar.description])
		else:
			var new_value := " ".join(Array(arguments))
			set_cvar(text_command, new_value)
		return
 
	if (consoleCommands.has(text_command)):
		var console_command : ConsoleCommand = consoleCommands[text_command]
 
		if (arguments.size() < console_command.required):
			print_error("Too few arguments! Required < %d >" % console_command.required)
			return
		elif (arguments.size() > console_command.arguments.size()):
			arguments.resize(console_command.arguments.size())
 
		while (arguments.size() < console_command.arguments.size()):
			arguments.append("")
 
		console_command.function.callv(arguments)
	else:
		console_unknown_command.emit(text_command)
		print_error("Command not found.")


func _on_text_entered(new_text : String) -> void:
	scroll_to_bottom()
	reset_autocomplete()
	lineEdit.clear()
	if (lineEdit.has_method(&"edit")):
		lineEdit.call_deferred(&"edit")

	if not new_text.strip_edges().is_empty():
		add_input_history(new_text)
		run_line(new_text, true)

func _update_suggestions(new_text: String) -> void:
	currentSuggestions.clear()
	ghostLabel.visible = false
	if new_text == "":
		suggestionList.visible = false
		suggestionList.clear()
		return
	if " " in new_text:
		var parts = new_text.split(" ", false)
		var command_name: String = parts[0] if parts.size() > 0 else ""
		var argument_query: String = parts[1] if parts.size() > 1 else ""
		if commandParameters.has(command_name):
			for param in commandParameters[command_name]:
				if String(param).to_lower().begins_with(argument_query.to_lower()):
					currentSuggestions.append("%s %s" % [command_name, param])
	else:
		var all_names: Array[String] = []
		for name in consoleCommands.keys():
			if !consoleCommands[name].hidden:
				all_names.append(name)
		for name in consoleVars.keys():
			all_names.append(name)
		all_names.sort()
		for name in all_names:
			if name.to_lower().begins_with(new_text.to_lower()):
				currentSuggestions.append(name)
	if currentSuggestions.is_empty():
		suggestionList.visible = false
		suggestionList.clear()
		return
	suggestionList.clear()
	for s in currentSuggestions:
		suggestionList.add_item(s)
	suggestionList.select(0)
	_position_suggestion_ui()
	suggestionList.visible = true
	_update_ghost_label(new_text)

func _move_suggestion_selection(direction: int) -> void:
	if currentSuggestions.is_empty():
		return
	var selected = suggestionList.get_selected_items()
	var cur: int = selected[0] if selected.size() > 0 else 0
	cur = (cur + direction + currentSuggestions.size()) % currentSuggestions.size()
	suggestionList.select(cur)
	suggestionList.ensure_current_is_visible()
	
func _update_ghost_label(typed_text: String) -> void:
	if currentSuggestions.is_empty():
		ghostLabel.visible = false
		return
	var top: String = currentSuggestions[0]
	if !top.to_lower().begins_with(typed_text.to_lower()):
		ghostLabel.visible = false
		return
	var remaining = top.substr(typed_text.length())
	if remaining == "":
		ghostLabel.visible = false
		return
	var font = lineEdit.get_theme_font("font")
	var font_size = lineEdit.get_theme_font_size("font_size")
	if font == null || font_size <= 0:
		ghostLabel.visible = false
		return
	ghostLabel.add_theme_font_override("font", font)
	ghostLabel.add_theme_font_size_override("font_size", font_size)
	ghostLabel.text = remaining
	
	var typedWidth = font.get_string_size(typed_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var left_margin = 4.0
	var style = lineEdit.get_theme_stylebox("normal")
	if style:
		left_margin = style.content_margin_left
	var lineRect = lineEdit.get_global_rect()
	ghostLabel.position = Vector2(
		lineRect.position.x + left_margin + typedWidth,
		lineRect.position.y +  (lineRect.size.y - fontSize) / 2.0 - 2
	)
	ghostLabel.visible = true

func _position_suggestion_ui() -> void:
	var lineRect = lineEdit.get_global_rect()
	var itemHeight = 20
	var height: float = min(currentSuggestions.size(), 8) * itemHeight + 8
	suggestionList.size = Vector2(lineRect.size.x, height)
	suggestionList.position = Vector2(lineRect.position.x, lineRect.position.y - height)

func _on_suggestion_activated(index: int) -> void:
	_accept_suggestion(index)

func _accept_suggestion(index: int) -> void:
	if index < 0 || index >= currentSuggestions.size():
		return
	lineEdit.text = currentSuggestions[index] + " "
	lineEdit.caret_column = lineEdit.text.length()
	reset_autocomplete()
	lineEdit.grab_focus()

func _on_lineEdit_text_changed(new_text : String) -> void:
	reset_autocomplete()


func quit() -> void:
	get_tree().quit()


func clear() -> void:
	richLabel.clear()


func delete_history() -> void:
	consoleHistory.clear()
	consoleHistory_index = 0
	DirAccess.remove_absolute("user://consoleHistory.txt")


func help() -> void:
	richLabel.append_text("	Built in commands:
		[system_color color=CONSOLE_COLOR_LITERAL]calc[/system_color]: Calculates a given expresion
		[system_color color=CONSOLE_COLOR_LITERAL]clear[/system_color]: Clears the registry view
		[system_color color=CONSOLE_COLOR_LITERAL]commands[/system_color]: Shows a reduced list of all the currently registered commands
		[system_color color=CONSOLE_COLOR_LITERAL]commands_list[/system_color]: Shows a detailed list of all the currently registered commands
		[system_color color=CONSOLE_COLOR_LITERAL]delete_history[/system_color]: Deletes the commands history
		[system_color color=CONSOLE_COLOR_LITERAL]echo[/system_color]: Prints a given string to the console
		[system_color color=CONSOLE_COLOR_LITERAL]echo_error[/system_color]: Prints a given string as an error to the console
		[system_color color=CONSOLE_COLOR_LITERAL]echo_info[/system_color]: Prints a given string as info to the console
		[system_color color=CONSOLE_COLOR_LITERAL]echo_warning[/system_color]: Prints a given string as warning to the console
		[system_color color=CONSOLE_COLOR_LITERAL]pause[/system_color]: Pauses node processing
		[system_color color=CONSOLE_COLOR_LITERAL]unpause[/system_color]: Unpauses node processing
		[system_color color=CONSOLE_COLOR_LITERAL]quit[/system_color]: Quits the game
	Controls:
		[system_color color=CONSOLE_COLOR_INFO]Up[/system_color] and [system_color color=CONSOLE_COLOR_INFO]Down[/system_color] arrow keys to navigate commands history
		[system_color color=CONSOLE_COLOR_INFO]PageUp[/system_color] and [system_color color=CONSOLE_COLOR_INFO]PageDown[/system_color] to scroll registry
		[[system_color color=CONSOLE_COLOR_INFO]Ctrl[/system_color] + [system_color color=CONSOLE_COLOR_INFO]~[/system_color]] to change console size between half screen and full screen
		[[system_color color=CONSOLE_COLOR_INFO]Ctrl[/system_color] + [system_color color=CONSOLE_COLOR_INFO]Mouse Wheel[/system_color]] up/down to change console font size
		[system_color color=CONSOLE_COLOR_INFO]~[/system_color] or [system_color color=CONSOLE_COLOR_INFO]Esc[/system_color] key to close the console
		[system_color color=CONSOLE_COLOR_INFO]Tab[/system_color] key to autocomplete, [system_color system_color=CONSOLE_COLOR_INFO]Tab[/system_color] again to cycle between matching suggestions\n\n")

func cmd_fps() -> void:
	print_line("FPS: %d (%.2f ms/frame)" % [Engine.get_frames_per_second(), 1000.0 / max(Engine.get_frames_per_second(), 1)])

func cmd_stats() -> void:
	print_line("Nodes: %d" % get_tree().get_node_count())
	print_line("Objects: %d" % Performance.get_monitor(Performance.OBJECT_COUNT))
	print_line("Draw calls: %d" % Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	print_line("Orphan nodes: %d" % Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))

func cmd_mem() -> void:
	print_line("Static memory: %.2f MB" % (Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0))

func calculate(command : String) -> void:
	var expression := Expression.new()
	var error = expression.parse(command)
	if error:
		print_error("%s" % expression.get_error_text())
		return
	var result = expression.execute()
	if not expression.has_execute_failed():
		print_line(str(result))
	else:
		print_error("%s" % expression.get_error_text())


func commands() -> void:
	var commands := []
	for command in consoleCommands:
		if (!consoleCommands[command].hidden):
			commands.append(str(command))
	commands.sort()
	richLabel.append_text("	")
	richLabel.append_text(str(commands) + "\n\n")


func commands_list() -> void:
	var commands := []
	for command in consoleCommands:
		if (!consoleCommands[command].hidden):
			commands.append(str(command))
	commands.sort()

	for command in commands:
		var arguments_string := ""
		var description : String = consoleCommands[command].description
		for i in range(consoleCommands[command].arguments.size()):
			if i < consoleCommands[command].required:
				arguments_string += "  [system_color color=CONSOLE_COLOR_ERROR]<" + consoleCommands[command].arguments[i] + ">[/system_color]"
			else:
				arguments_string += "  [system_color color=CONSOLE_COLOR_INFO]<" + consoleCommands[command].arguments[i] + ">[/system_color]"
		richLabel.append_text("	[system_color color=CONSOLE_COLOR_LITERAL]%s[/system_color]%s:   %s\n" % [command, arguments_string, description])
	richLabel.append_text("\n")


func add_input_history(text : String) -> void:
	if (!consoleHistory.size() || text != consoleHistory.back()): # Don't add consecutive duplicates
		consoleHistory.append(text)
	consoleHistory_index = consoleHistory.size()


func setEnableOnReleaseBuild(enable : bool):
	enableOnReleaseBuild = enable
	if (!enableOnReleaseBuild):
		if (!OS.is_debug_build()):
			disable()


func pause() -> void:
	get_tree().paused = true


func unpause() -> void:
	get_tree().paused = false


func exec(filename : String) -> void:
	var path := "user://%s.txt" % [filename]
	var script := FileAccess.open(path, FileAccess.READ)
	if (script):
		while (!script.eof_reached()):
			_on_text_entered(script.get_line())
	else:
		print_error("File %s not found." % [path])
