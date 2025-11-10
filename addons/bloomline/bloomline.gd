@tool
extends EditorPlugin

const CONSOLE_THEME: String = &"console/theme"
const CONSOLE_SCALE: String = &"console/scale"
const CONSOLE_HEIGHT: String = &"console/height"
const CONSOLE_COLOR_WARNING: String = &"console/color_warning"
const CONSOLE_COLOR_ERROR: String = &"console/color_error"
const CONSOLE_COLOR_INFO: String = &"console/color_info"
const CONSOLE_COLOR_LITERAL: String = &"console/color_literal"
const CONSOLE_TABSTOP: String = &"console/tabstop"

const colorDictionary: Dictionary[String, Color] = {
	CONSOLE_COLOR_ERROR: Color.LIGHT_CORAL,
	CONSOLE_COLOR_INFO: Color.LIGHT_BLUE,
	CONSOLE_COLOR_LITERAL: Color.PALE_TURQUOISE,
	CONSOLE_COLOR_WARNING: Color.LIGHT_GOLDENROD
}

func addSetting(settingName: String, propertyInfo: Dictionary, default: Variant) -> void:
	if !ProjectSettings.has_setting(settingName):
		ProjectSettings.set_setting(settingName, default)
	ProjectSettings.add_property_info(propertyInfo)
	ProjectSettings.set_as_basic(settingName, true)

func setupProjectSettings() -> void:
	addSetting(CONSOLE_THEME, {
		"name": CONSOLE_THEME,
		"type": TYPE_STRING,
		"hint": PROPERTY_HINT_FILE,
		"hint_string": "*.tres",
	}, "")
	addSetting(CONSOLE_SCALE, {
		"name": CONSOLE_SCALE,
		"type": TYPE_FLOAT,
		"hint": PROPERTY_HINT_RANGE,
		"hint_string": "0,10,0.1,or_greater"
	}, "1.0")
	addSetting(CONSOLE_HEIGHT, {
		"name": CONSOLE_HEIGHT,
		"type": TYPE_FLOAT,
		"hint": PROPERTY_HINT_RANGE,
		"hint_string": "0,1,0.1"
	}, 0.5)
	addSetting(CONSOLE_TABSTOP, {
		"name": CONSOLE_TABSTOP,
		"type": TYPE_INT,
		"hint": PROPERTY_HINT_RANGE,
		"hint_string": "0,0,1,or_greater"
	}, 4)
	
	addSetting(CONSOLE_COLOR_ERROR, {
		"name": CONSOLE_COLOR_ERROR,
		"type": TYPE_COLOR,
		"hint": PROPERTY_HINT_COLOR_NO_ALPHA,
	}, colorDictionary[CONSOLE_COLOR_ERROR])
	addSetting(CONSOLE_COLOR_INFO, {
		"name": CONSOLE_COLOR_INFO,
		"type": TYPE_COLOR,
		"hint": PROPERTY_HINT_COLOR_NO_ALPHA,
	}, colorDictionary[CONSOLE_COLOR_INFO])
	addSetting(CONSOLE_COLOR_WARNING, {
		"name": CONSOLE_COLOR_WARNING,
		"type": TYPE_COLOR,
		"hint": PROPERTY_HINT_COLOR_NO_ALPHA,
	}, colorDictionary[CONSOLE_COLOR_WARNING])
	addSetting(CONSOLE_COLOR_LITERAL, {
		"name": CONSOLE_COLOR_LITERAL,
		"type": TYPE_COLOR,
		"hint": PROPERTY_HINT_COLOR_NO_ALPHA
	}, colorDictionary[CONSOLE_COLOR_LITERAL])
	
	ProjectSettings.save()

func _enable_plugin() -> void:
	# Add autoloads here.
	pass


func _disable_plugin() -> void:
	# Remove autoloads here.
	pass


func _enter_tree() -> void:
	add_autoload_singleton("BloomLine", "res://addons/bloomline/bloomConsole.gd")
	setupProjectSettings()
	print("Bloomline activated.")

func _exit_tree() -> void:
	remove_autoload_singleton("BloomLine")
