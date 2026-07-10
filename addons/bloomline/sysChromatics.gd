@tool
extends RichTextEffect
class_name SystemColor

var bbcode : String = "system_color"

func _process_custom_fx(charFX : CharFXTransform):
	var sysChromatics = charFX.env.get("color")

	if !sysChromatics:
		return false

	if !sysChromatics in BloomLine:
		return false

	# Convert string to const value
	sysChromatics = BloomLine.get_script().get_script_constant_map()[sysChromatics]

	var color : Color = BloomLine.color_dictionary[sysChromatics]

	if ProjectSettings.has_setting(sysChromatics):
		color = ProjectSettings.get_setting(sysChromatics)

	if !color:
		return false

	charFX.color = color

	return true
