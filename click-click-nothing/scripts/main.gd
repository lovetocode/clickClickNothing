extends Control

const RATE := 22050

const CHECK_OK := {
	"battery": "Terminals are clean. Voltmeter reads 12.6V.",
	"fuel": "You sniff the tank. Smells like normal gas.",
	"spark": "You pull a plug. Clean and tan. Looks good.",
	"filter": "The air filter is dusty but clear."
}
const CHECK_BAD := {
	"battery": "Terminals are crusty and green. Voltmeter reads 2V. Dead.",
	"fuel": "The gas smells like old varnish. Yikes.",
	"spark": "You pull a plug. Black, oily, and fouled.",
	"filter": "You open the airbox. A mouse nest! The mouse is not home."
}
const FIX_MSG := {
	"battery": "You hook up the jump pack. The dash lights flicker on!",
	"fuel": "You drain the old gas and pour in fresh stuff.",
	"spark": "You swap in the new plugs. Snug.",
	"filter": "You clear out the nest and wipe the airbox. Sorry, mouse."
}
const NO_TOOL := {
	"battery": "You already used your jump pack.",
	"fuel": "You already used your gas can.",
	"spark": "You already used your spare plugs."
}

var parts := {}   # true = working
var tools := {}   # true = still have the tool
var car := ""
var tries := 0
var won := false
var busy := false

var log_label: RichTextLabel
var player: AudioStreamPlayer
var buttons: Array[Button] = []
var snd := {}
var layout: BoxContainer
var speak_on := true
var voice_id := ""
var power := 100
var over := false
var power_bar: ProgressBar


func _ready() -> void:
	randomize()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_build_sounds()
	_build_weather()
	if DisplayServer.has_feature(DisplayServer.FEATURE_TEXT_TO_SPEECH):
		var voices := DisplayServer.tts_get_voices_for_language("en")
		if voices.size() > 0:
			voice_id = voices[0]
	_new_game()


# ---------------- UI ----------------

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.08, 0.1)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)

	var hb := BoxContainer.new()
	layout = hb
	hb.add_theme_constant_override("separation", 16)
	margin.add_child(hb)

	# Left side: story log
	log_label = RichTextLabel.new()
	log_label.bbcode_enabled = true
	log_label.scroll_following = true
	log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_label.size_flags_stretch_ratio = 1.4
	log_label.add_theme_font_size_override("normal_font_size", 28)
	log_label.add_theme_font_size_override("bold_font_size", 28)
	hb.add_child(log_label)

	# Right side: buttons
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 1.0
	right.add_theme_constant_override("separation", 10)
	hb.add_child(right)
	
	power_bar = ProgressBar.new()
	power_bar.max_value = 100
	power_bar.value = 100
	power_bar.custom_minimum_size = Vector2(0, 44)
	right.add_child(power_bar)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	right.add_child(grid)

	for p in ["battery", "fuel", "spark", "filter"]:
		var part: String = p
		_add_btn(grid, "Check " + part.capitalize(), func(): _check(part))
	for p in ["battery", "fuel", "spark", "filter"]:
		var part: String = p
		_add_btn(grid, "Fix " + part.capitalize(), func(): _fix(part))

	var start_btn := _add_btn(right, "TURN THE KEY", func(): _try_start())
	start_btn.custom_minimum_size = Vector2(0, 110)
	start_btn.add_theme_font_size_override("font_size", 36)

	var new_btn := Button.new()
	new_btn.text = "New Vehicle"
	new_btn.custom_minimum_size = Vector2(0, 70)
	new_btn.add_theme_font_size_override("font_size", 26)
	new_btn.pressed.connect(func(): if not busy: _new_game())
	right.add_child(new_btn)
	
	var tts_btn := CheckButton.new()
	tts_btn.text = "Read aloud"
	tts_btn.button_pressed = true
	tts_btn.add_theme_font_size_override("font_size", 26)
	tts_btn.toggled.connect(func(on: bool):
		speak_on = on
		if not on:
			DisplayServer.tts_stop())
	right.add_child(tts_btn)

	player = AudioStreamPlayer.new()
	add_child(player)
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()

func _add_btn(parent: Node, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 80)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 26)
	b.pressed.connect(cb)
	parent.add_child(b)
	buttons.append(b)
	return b


func _set_buttons(on: bool) -> void:
	for b in buttons:
		b.disabled = not on


func _plain(text: String) -> String:
	var re := RegEx.new()
	re.compile("\\[[^\\]]*\\]")
	return re.sub(text, "", true)



# ---------------- Game ----------------

func _all_good() -> bool:
	return parts.values().all(func(v): return v)


func _new_game() -> void:
	DisplayServer.tts_stop()
	var v: Dictionary = Vehicles.LIST.pick_random()
	car = v["name"]
	player.pitch_scale = v["pitch"]
	
	var story: Dictionary = STORIES.pick_random()
	parts[story["bad"]] = false
	while true:
		for p in ["battery", "fuel", "spark", "filter"]:
			parts[p] = randi() % 2 == 0
		if not _all_good():
			break
	tools = {"battery": true, "fuel": true, "spark": true, "filter": true}
	tries = 0
	won = false
	busy = false
	_set_buttons(true)
	log_label.clear()
	power = 100
	over = false
	power_bar.value = power
	_say("[b]=== WILL IT START? ===[/b]")
	_say("In front of you sits a [b]%s[/b]." % car)
	_say(story["text"])
	_say("Your bag: jump pack, gas can, spare spark plugs. Check the parts, fix what's broken, then turn the key.")
	_new_weather()


func _check(part: String) -> void:
	if busy or won:
		return
	_play(snd.click)
	_say(CHECK_OK[part] if parts[part] else CHECK_BAD[part])


func _fix(part: String) -> void:
	if busy or won:
		return
	if parts[part]:
		_say("The %s is fine already." % part)
		return
	if not tools[part]:
		_say(NO_TOOL[part])
		return
	_play(snd.ratchet)
	parts[part] = true
	if part != "filter":
		tools[part] = false
	_say(FIX_MSG[part])


func _try_start() -> void:
	if busy or won or over:
		return
	busy = true
	_set_buttons(false)
	tries += 1

	var cost := 5 if not parts["battery"] else randi_range(12, 20)
	power = maxi(0, power - cost)
	power_bar.value = power
	_say("You climb in and turn the key...")

	if not parts["battery"]:
		_say("...click. click. click. Not even a dash light.")
		await _play_wait(snd.dead)
	else:
		await _play_wait(snd.crank)
		if not parts["spark"]:
			_say("[b]BANG![/b] A backfire. It won't catch.")
			await _play_wait(snd.backfire)
		elif not parts["fuel"]:
			_say("It sputters... coughs out stinky smoke... and quits.")
			await _play_wait(snd.sputter)
		elif not parts["filter"]:
			_say("It catches! Runs rough... chokes... dies. Something is blocking the air.")
			await _play_wait(snd.choke)
		else:
			_say("[b]VROOOOOM!!! IT STARTS![/b]")
			won = true
			await _play_wait(snd.vroom)
			_say("The %s lives after %d attempt(s). Subscribe!" % [car, tries])
			
	if won:
		if tries == 1:
			_call("FIRST TRY! Somebody check this mechanic for witchcraft!")
		else:
			_call(CALL_WIN.pick_random())
	elif power > 0:
		_commentate()

	if not won and power <= 0:
		over = true
		_say("[b]The battery is completely dead. Game over.[/b] You call a tow truck. Tap New Vehicle to try again.")

	busy = false
	_set_buttons(not won and not over)


# ---------------- Sound ----------------

func _play(stream: AudioStream) -> void:
	player.stream = stream
	player.play()


func _play_wait(stream: AudioStreamWAV) -> void:
	_play(stream)
	await get_tree().create_timer(stream.get_length()).timeout


func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.stereo = false
	w.data = bytes
	return w


func _cat(arrs: Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for a in arrs:
		out.append_array(a)
	return out


func _silence(dur: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(int(dur * RATE))
	return out


func _click() -> PackedFloat32Array:
	var n := int(0.06 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = (randf() * 2.0 - 1.0) * exp(-t * 70.0) * 0.6 \
			+ sin(TAU * 900.0 * t) * exp(-t * 90.0) * 0.5
	return out


func _boom() -> PackedFloat32Array:
	var n := int(0.4 * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var t := float(i) / RATE
		out[i] = (randf() * 2.0 - 1.0) * exp(-t * 12.0) * 0.8 \
			+ sin(TAU * 70.0 * t) * exp(-t * 9.0) * 0.8
	return out


# Chopped sawtooth = engine-ish. chop = how choppy, chop_hz = firing rate.
func _engine(dur: float, f0: float, f1: float, chop: float, chop_hz: float, vol := 0.6) -> PackedFloat32Array:
	var n := int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase := 0.0
	var prev := 0.0
	for i in n:
		var t := float(i) / RATE
		var f := lerpf(f0, f1, float(i) / n)
		phase = fmod(phase + f / RATE, 1.0)
		var raw := (phase * 2.0 - 1.0) + 0.5 * sin(phase * TAU * 2.0)
		var amp := 1.0 - chop * (0.5 + 0.5 * sin(TAU * chop_hz * t))
		var env := minf(1.0, t * 20.0) * minf(1.0, (dur - t) * 6.0)
		prev = prev * 0.65 + raw * 0.35
		out[i] = prev * amp * env * vol
	return out


func _build_sounds() -> void:
	snd.click = _make_wav(_click())
	snd.ratchet = _make_wav(_cat([_click(), _silence(0.07), _click(), _silence(0.07), _click(), _silence(0.07), _click()]))
	snd.dead = _make_wav(_cat([_click(), _silence(0.3), _click(), _silence(0.3), _click()]))
	snd.crank = _make_wav(_engine(1.6, 55.0, 75.0, 0.85, 8.0, 0.5))
	snd.backfire = _make_wav(_cat([_silence(0.1), _boom()]))

	var sputter: Array = []
	for gap in [0.12, 0.2, 0.3, 0.45]:
		sputter.append(_engine(0.1, 80.0, 60.0, 0.2, 30.0, 0.6))
		sputter.append(_silence(gap))
	snd.sputter = _make_wav(_cat(sputter))

	snd.choke = _make_wav(_cat([
		_engine(0.5, 70.0, 100.0, 0.6, 18.0),
		_engine(0.8, 100.0, 30.0, 0.9, 14.0)
	]))
	snd.vroom = _make_wav(_cat([
		_engine(0.4, 70.0, 140.0, 0.4, 22.0, 0.7),
		_engine(1.8, 140.0, 75.0, 0.25, 26.0, 0.7)
	]))
	
func _on_resize() -> void:
	var s := get_viewport_rect().size
	layout.vertical = s.y > s.x
	
# ---------------- Play-by-play ----------------

const CALL_CLOSE := [
	"OH! So close! One problem left, folks!",
	"She almost had it! Just one thing standing in the way!",
	"The crowd is on its feet! One more fix!"
]
const CALL_MID := [
	"Not yet! There's still work to do under that hood.",
	"A brave effort. A bad result.",
	"I've seen worse. Not often, but I've seen it."
]
const CALL_BAD := [
	"Oh, that's ugly. That is UGLY.",
	"Somebody call this thing's family.",
	"The vehicle is winning, and it isn't even trying."
]
const CALL_WIN := [
	"UNBELIEVABLE! IT LIVES!",
	"Listen to that engine! Grown men are weeping!"
]
const WEIRD := [
	"A chicken walks out from under the hood, judges you, and leaves.",
	"The radio turns on by itself. It's only playing polka.",
	"The glovebox pops open. It's full of ketchup packets.",
	"The owner yells, \"Did you try wiggling it?\"",
	"A raccoon in the back seat slow claps."
]

func _say(text: String, pitch := 1.0, rate := 1.0) -> void:
	log_label.append_text(text + "\n\n")
	if speak_on and voice_id != "":
		DisplayServer.tts_speak(_plain(text), voice_id, 50, pitch, rate)


func _call(line: String) -> void:
	_say("[color=yellow]ANNOUNCER: %s[/color]" % line, 1.4, 1.2)


func _commentate() -> void:
	var broken := parts.values().count(false)
	if broken == 1:
		_call(CALL_CLOSE.pick_random())
	elif broken == 2:
		_call(CALL_MID.pick_random())
	else:
		_call(CALL_BAD.pick_random())
	if power <= 30:
		_call("That battery gauge is looking grim!")
	if randf() < 0.3:
		_say(WEIRD.pick_random())

# ---------------- Backstories ----------------

const STORIES := [
	{"text": "It's been sitting in the woods for 20 years. A tree is trying to adopt it.", "bad": "filter"},
	{"text": "The owner swears it ran when parked. He can't remember when that was.", "bad": "battery"},
	{"text": "It suddenly quit one day, and the owner walked home and never spoke of it again.", "bad": "spark"},
	{"text": "It was stored in a barn with half a tank of gas since the last century.", "bad": "fuel"},
	{"text": "Someone left the headlights on. In 2009.", "bad": "battery"},
	{"text": "It lost a bet with a mud puddle and has been pouting ever since.", "bad": "spark"},
	{"text": "A family of mice has been paying rent on it for years.", "bad": "filter"}
]

# ---------------- Weather ----------------

var weather_player: AudioStreamPlayer
var weather_snd := {}

const WEATHER_TEXT := {
	"windy": "The wind is howling through the cracks.",
	"rainy": "Rain is pouring down.",
	"snowy": "Snow is falling. Everything is hushed."
}


func _build_weather() -> void:
	weather_player = AudioStreamPlayer.new()
	weather_player.volume_db = -24.0
	add_child(weather_player)
	weather_snd["windy"] = _ambience(0.04, 2.5, 0.7, 0.0)
	weather_snd["rainy"] = _ambience(0.5, 0.5, 0.1, 0.002)
	weather_snd["snowy"] = _ambience(0.015, 1.5, 0.4, 0.0)


# smooth: lower = more muffled. swell: gusts. drops: raindrop chance.
func _ambience(smooth: float, vol: float, swell: float, drops: float) -> AudioStreamWAV:
	var n := RATE * 6
	var fade := RATE / 2
	var raw := PackedFloat32Array()
	raw.resize(n + fade)
	var low := 0.0
	var drop := 0.0
	for i in n + fade:
		low = lerpf(low, randf() * 2.0 - 1.0, smooth)
		if randf() < drops:
			drop = 0.5
		drop *= 0.97
		var gust := 1.0 - swell * (0.5 + 0.5 * sin(TAU * 2.0 * i / n))
		raw[i] = low * vol * gust + (randf() * 2.0 - 1.0) * drop
	# blend the tail into the start so the loop is smooth
	for i in fade:
		raw[i] = lerpf(raw[n + i], raw[i], float(i) / fade)
	raw.resize(n)
	var w := _make_wav(raw)
	w.loop_mode = AudioStreamWAV.LOOP_FORWARD
	w.loop_end = n
	return w


func _new_weather() -> void:
	var kind: String = WEATHER_TEXT.keys().pick_random()
	weather_player.stream = weather_snd[kind]
	weather_player.play()
	_say(WEATHER_TEXT[kind])
