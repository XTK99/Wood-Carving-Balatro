extends Node2D
## Main
## Wires the carving mechanics (WoodBlock/ShapeTarget/CarvingTool) to the
## roguelike run state in GameManager, and builds/refreshes every panel of
## the game's UI in code (see _build_ui()). This is the whole game's screen.

@onready var camera: ScreenShake = $Camera2D
@onready var wood_block: WoodBlock = $WoodBlock
@onready var shape_target: ShapeTarget = $ShapeTarget
@onready var carving_tool: CarvingTool = $CarvingTool
@onready var ui_layer: CanvasLayer = $UI

# --- Palette ---------------------------------------------------------------
const COL_BG := Color(0.086, 0.078, 0.09)
const COL_PANEL := Color(0.145, 0.11, 0.09, 0.96)
const COL_PANEL_BORDER := Color(0.5, 0.34, 0.17)
const COL_INNER := Color(0.19, 0.145, 0.11, 0.9)
const COL_TEXT := Color(0.95, 0.9, 0.82)
const COL_DIM := Color(0.75, 0.68, 0.58)
const COL_ACCENT := Color(0.87, 0.57, 0.22)
const COL_GOOD := Color(0.56, 0.82, 0.42)
const COL_BAD := Color(0.88, 0.36, 0.32)
const COL_CARD := Color(0.55, 0.36, 0.19, 0.97)
const COL_CARD_SELECTED := Color(0.87, 0.57, 0.22, 0.98)

const HAND_SLOTS := 5

var quality: float = 100.0
var _level_active: bool = false
var _knot_hit_this_stroke: bool = false
var _grain_splinter_this_stroke: bool = false
## True once the current press-to-release drag has already spent a cut/card
## use. carve_requested fires many times per drag (every ~6px of mouse
## motion -- see CarvingTool.min_stroke_spacing), but a "stroke" should only
## cost one use no matter how far or how many samples the drag covers.
var _stroke_use_spent: bool = false

var _quality_tween: Tween
var _weight_tween: Tween
var _match_tween: Tween

# --- UI node refs, filled in by _build_ui() ---------------------------------
var level_target_value: Label
var current_score_value: Label
var money_value: Label
var accuracy_value: Label

var quality_bar: ProgressBar
var quality_label: Label
var weight_bar: ProgressBar
var weight_label: Label
var match_bar: ProgressBar
var match_label: Label
var wood_title_label: Label

var cuts_label: Label
var hands_label: Label
var new_hand_button: Button
var finish_button: Button
var result_toast: Label

var relics_box: VBoxContainer
var powerups_box: VBoxContainer

var card_slot_buttons: Array[Button] = []
var card_slot_labels: Array[Label] = []

var shop_overlay: Control
var shop_body: VBoxContainer
var shop_money_label: Label

var gameover_overlay: Control
var gameover_label: Label

func _ready() -> void:
	randomize()
	RenderingServer.set_default_clear_color(COL_BG)
	carving_tool.carve_requested.connect(_on_carve_requested)
	carving_tool.stroke_started.connect(_on_stroke_started)
	wood_block.knot_hit.connect(_on_knot_hit)
	wood_block.grain_splinter.connect(_on_grain_splinter)

	GameManager.level_started.connect(_on_level_started)
	GameManager.level_ended.connect(_on_level_ended)
	GameManager.run_ended.connect(_on_run_ended)
	GameManager.hand_changed.connect(_on_hand_changed)
	GameManager.hands_changed.connect(_on_hands_changed)
	GameManager.cuts_changed.connect(_on_cuts_changed)
	GameManager.money_changed.connect(_on_money_changed)
	GameManager.relics_changed.connect(_on_relics_changed)
	GameManager.powerups_changed.connect(_on_powerups_changed)
	GameManager.shop_opened.connect(_on_shop_opened)

	_build_ui()
	GameManager.start_run()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and shop_overlay.visible == false and gameover_overlay.visible == false:
		if _level_active:
			_finish_level()

# =====================================================================
# UI CONSTRUCTION
# =====================================================================

func _panel_style(fill: Color, border: Color, radius: int = 16, border_width: int = 2) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(radius)
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb

func _make_panel(pos: Vector2, size: Vector2, fill: Color = COL_PANEL, border: Color = COL_PANEL_BORDER) -> Panel:
	var p := Panel.new()
	p.position = pos
	p.size = size
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", _panel_style(fill, border))
	return p

func _make_label(text: String, size: int, color: Color = COL_TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

func _style_button(btn: Button, fill: Color, border: Color) -> void:
	btn.add_theme_stylebox_override("normal", _panel_style(fill, border, 10, 2))
	btn.add_theme_stylebox_override("hover", _panel_style(fill.lightened(0.12), border, 10, 2))
	btn.add_theme_stylebox_override("pressed", _panel_style(fill.darkened(0.18), border, 10, 2))
	btn.add_theme_stylebox_override("disabled", _panel_style(fill.darkened(0.35), border.darkened(0.4), 10, 2))
	btn.add_theme_color_override("font_color", COL_TEXT)
	btn.add_theme_color_override("font_color_hover", COL_TEXT)
	btn.add_theme_color_override("font_color_disabled", COL_TEXT.darkened(0.5))
	btn.add_theme_font_size_override("font_size", 15)

func _make_stat_row(parent: Control, pos: Vector2, size: Vector2, title: String) -> Label:
	var row := _make_panel(pos, size, COL_INNER, COL_PANEL_BORDER)
	parent.add_child(row)
	var title_label := _make_label(title, 13, COL_DIM)
	title_label.position = Vector2(16, 6)
	row.add_child(title_label)
	var value_label := _make_label("--", 22, COL_ACCENT)
	value_label.position = Vector2(16, 24)
	row.add_child(value_label)
	return value_label

func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_layer.add_child(root)

	# Big decorative frame around the whole play area, echoing the mockup.
	var frame := _make_panel(Vector2(20, 20), Vector2(1560, 860), Color(0.11, 0.09, 0.08, 0.55), COL_PANEL_BORDER)
	root.add_child(frame)

	var title := _make_label("WOOD CARVING", 26, COL_ACCENT)
	title.position = Vector2(40, 26)
	root.add_child(title)

	_build_stats_panel(root)
	_build_secondary_stats(root)
	_build_wood_panel(root)
	_build_side_panel(root)
	_build_bottom_left(root)
	_build_hand_row(root)
	_build_shop_overlay(root)
	_build_gameover_overlay(root)

func _build_stats_panel(root: Control) -> void:
	var x := 40
	var y := 76
	var w := 300
	var h := 62
	var gap := 10
	level_target_value = _make_stat_row(root, Vector2(x, y), Vector2(w, h), "LEVEL TARGET")
	current_score_value = _make_stat_row(root, Vector2(x, y + (h + gap)), Vector2(w, h), "CURRENT SCORE")
	money_value = _make_stat_row(root, Vector2(x, y + (h + gap) * 2), Vector2(w, h), "MONEY")
	accuracy_value = _make_stat_row(root, Vector2(x, y + (h + gap) * 3), Vector2(w, h), "ACCURACY")

func _build_wood_panel(root: Control) -> void:
	# Kept nearly transparent -- this panel sits on the UI CanvasLayer, which
	# draws above the WoodBlock/ShapeTarget/CarvingTool world layer, so a
	# solid fill here would hide the carving underneath it. The live
	# Quality/Weight/Match readout lives in the left stats column instead
	# (see _build_secondary_stats) so it never overlaps the wood itself.
	var wood_panel := _make_panel(Vector2(380, 76), Vector2(840, 500), Color(0.15, 0.11, 0.09, 0.22), Color(0.5, 0.34, 0.17, 0.8))
	root.add_child(wood_panel)
	wood_title_label = _make_label("Wood", 16, COL_DIM)
	wood_title_label.position = Vector2(16, 8)
	wood_panel.add_child(wood_title_label)

	result_toast = _make_label("", 15, COL_ACCENT)
	result_toast.position = Vector2(380, 46)
	result_toast.size = Vector2(840, 24)
	result_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	root.add_child(result_toast)

func _build_secondary_stats(root: Control) -> void:
	# Quality / Weight / Match, stacked below the four headline stats in the
	# left column -- kept out of the wood panel so the live bars never cover
	# the shape being carved.
	var x := 40
	var y := 76 + (62 + 10) * 4 + 14
	var bar_w := 300

	quality_label = _make_label("Quality: 100.0%", 13, COL_TEXT)
	quality_label.position = Vector2(x, y)
	root.add_child(quality_label)
	quality_bar = ProgressBar.new()
	quality_bar.position = Vector2(x, y + 18)
	quality_bar.size = Vector2(bar_w, 14)
	quality_bar.min_value = 0.0
	quality_bar.max_value = 100.0
	quality_bar.value = 100.0
	quality_bar.show_percentage = false
	quality_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_progress_bar(quality_bar, COL_GOOD)
	root.add_child(quality_bar)

	weight_label = _make_label("Weight: 100.0%", 13, COL_TEXT)
	weight_label.position = Vector2(x, y + 40)
	root.add_child(weight_label)
	weight_bar = ProgressBar.new()
	weight_bar.position = Vector2(x, y + 58)
	weight_bar.size = Vector2(bar_w, 14)
	weight_bar.min_value = 0.0
	weight_bar.max_value = 100.0
	weight_bar.value = 100.0
	weight_bar.show_percentage = false
	weight_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_progress_bar(weight_bar, COL_ACCENT)
	root.add_child(weight_bar)

	match_label = _make_label("Match: 0.0%", 13, COL_TEXT)
	match_label.position = Vector2(x, y + 80)
	root.add_child(match_label)
	match_bar = ProgressBar.new()
	match_bar.position = Vector2(x, y + 98)
	match_bar.size = Vector2(bar_w, 14)
	match_bar.min_value = 0.0
	match_bar.max_value = 100.0
	match_bar.value = 0.0
	match_bar.show_percentage = false
	match_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style_progress_bar(match_bar, Color(0.55, 0.7, 0.9))
	root.add_child(match_bar)

func _style_progress_bar(bar: ProgressBar, fill: Color) -> void:
	bar.add_theme_stylebox_override("background", _panel_style(COL_INNER, COL_PANEL_BORDER, 6, 1))
	bar.add_theme_stylebox_override("fill", _panel_style(fill, fill, 6, 0))

func _build_side_panel(root: Control) -> void:
	var x := 1260
	var relics_panel := _make_panel(Vector2(x, 76), Vector2(300, 260))
	root.add_child(relics_panel)
	var relics_title := _make_label("RELICS", 14, COL_DIM)
	relics_title.position = Vector2(16, 6)
	relics_panel.add_child(relics_title)
	var relics_scroll := ScrollContainer.new()
	relics_scroll.position = Vector2(10, 30)
	relics_scroll.size = Vector2(280, 220)
	relics_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	relics_panel.add_child(relics_scroll)
	relics_box = VBoxContainer.new()
	relics_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	relics_box.add_theme_constant_override("separation", 6)
	relics_scroll.add_child(relics_box)

	var powerups_panel := _make_panel(Vector2(x, 350), Vector2(300, 506))
	root.add_child(powerups_panel)
	var powerups_title := _make_label("POWERUPS  (click to use)", 14, COL_DIM)
	powerups_title.position = Vector2(16, 6)
	powerups_panel.add_child(powerups_title)
	var powerups_scroll := ScrollContainer.new()
	powerups_scroll.position = Vector2(10, 30)
	powerups_scroll.size = Vector2(280, 466)
	powerups_scroll.mouse_filter = Control.MOUSE_FILTER_PASS
	powerups_panel.add_child(powerups_scroll)
	powerups_box = VBoxContainer.new()
	powerups_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	powerups_box.add_theme_constant_override("separation", 6)
	powerups_scroll.add_child(powerups_box)

func _build_bottom_left(root: Control) -> void:
	var x := 40
	var y := 606
	var panel := _make_panel(Vector2(x, y), Vector2(300, 250))
	root.add_child(panel)

	cuts_label = _make_label("Cuts: 0/22", 16, COL_TEXT)
	cuts_label.position = Vector2(16, 10)
	panel.add_child(cuts_label)

	hands_label = _make_label("Hands: 3/4", 16, COL_TEXT)
	hands_label.position = Vector2(16, 38)
	panel.add_child(hands_label)

	new_hand_button = Button.new()
	new_hand_button.text = "New Hand"
	new_hand_button.position = Vector2(16, 76)
	new_hand_button.size = Vector2(268, 42)
	_style_button(new_hand_button, COL_ACCENT.darkened(0.35), COL_ACCENT)
	new_hand_button.pressed.connect(_on_new_hand_pressed)
	panel.add_child(new_hand_button)

	finish_button = Button.new()
	finish_button.text = "Finish Carving"
	finish_button.position = Vector2(16, 128)
	finish_button.size = Vector2(268, 42)
	_style_button(finish_button, Color(0.2, 0.35, 0.22), Color(0.4, 0.7, 0.35))
	finish_button.pressed.connect(_on_finish_pressed)
	panel.add_child(finish_button)

	var hint := _make_label("Drag on the wood with a\nselected card to carve.", 12, COL_DIM)
	hint.position = Vector2(16, 180)
	panel.add_child(hint)

func _build_hand_row(root: Control) -> void:
	var panel := _make_panel(Vector2(380, 606), Vector2(840, 250), Color(0.11, 0.09, 0.08, 0.4), COL_PANEL_BORDER)
	root.add_child(panel)
	var label := _make_label("Hand", 14, COL_DIM)
	label.position = Vector2(16, 6)
	panel.add_child(label)

	var slot_w := 150
	var slot_h := 190
	var gap := 16
	var total_w := slot_w * HAND_SLOTS + gap * (HAND_SLOTS - 1)
	var start_x := 380 + (840 - total_w) / 2
	var start_y := 606 + 40

	for i in range(HAND_SLOTS):
		var btn := Button.new()
		btn.position = Vector2(start_x + i * (slot_w + gap), start_y)
		btn.size = Vector2(slot_w, slot_h)
		btn.text = ""
		btn.clip_text = false
		_style_button(btn, COL_CARD, COL_PANEL_BORDER)
		btn.visible = false
		var idx := i
		btn.pressed.connect(func(): _on_card_button_pressed(idx))
		root.add_child(btn)
		card_slot_buttons.append(btn)

func _build_shop_overlay(root: Control) -> void:
	shop_overlay = Control.new()
	shop_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	shop_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	shop_overlay.visible = false
	root.add_child(shop_overlay)

	var dim := _make_panel(Vector2(0, 0), Vector2(1600, 900), Color(0.02, 0.02, 0.02, 0.78), Color(0, 0, 0, 0))
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	shop_overlay.add_child(dim)

	var card := _make_panel(Vector2(300, 90), Vector2(1000, 720))
	shop_overlay.add_child(card)

	var header := _make_label("SHOP", 24, COL_ACCENT)
	header.position = Vector2(24, 16)
	card.add_child(header)

	shop_money_label = _make_label("Money: $0", 18, COL_TEXT)
	shop_money_label.position = Vector2(820, 20)
	card.add_child(shop_money_label)

	var scroll := ScrollContainer.new()
	scroll.position = Vector2(20, 60)
	scroll.size = Vector2(960, 560)
	card.add_child(scroll)
	shop_body = VBoxContainer.new()
	shop_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	shop_body.add_theme_constant_override("separation", 14)
	scroll.add_child(shop_body)

	var reroll_btn := Button.new()
	reroll_btn.name = "RerollButton"
	reroll_btn.text = "Reroll"
	reroll_btn.position = Vector2(20, 636)
	reroll_btn.size = Vector2(160, 46)
	_style_button(reroll_btn, Color(0.3, 0.28, 0.4), Color(0.55, 0.5, 0.7))
	reroll_btn.pressed.connect(_on_reroll_pressed)
	card.add_child(reroll_btn)

	var continue_btn := Button.new()
	continue_btn.text = "Continue"
	continue_btn.position = Vector2(800, 636)
	continue_btn.size = Vector2(180, 46)
	_style_button(continue_btn, Color(0.2, 0.35, 0.22), Color(0.4, 0.7, 0.35))
	continue_btn.pressed.connect(_on_continue_pressed)
	card.add_child(continue_btn)

func _build_gameover_overlay(root: Control) -> void:
	gameover_overlay = Control.new()
	gameover_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	gameover_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	gameover_overlay.visible = false
	root.add_child(gameover_overlay)

	var dim := _make_panel(Vector2(0, 0), Vector2(1600, 900), Color(0.02, 0.02, 0.02, 0.85), Color(0, 0, 0, 0))
	gameover_overlay.add_child(dim)

	var card := _make_panel(Vector2(520, 300), Vector2(560, 300))
	gameover_overlay.add_child(card)

	gameover_label = _make_label("Run Over", 26, COL_BAD)
	gameover_label.position = Vector2(24, 20)
	gameover_label.size = Vector2(512, 160)
	gameover_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	card.add_child(gameover_label)

	var restart_btn := Button.new()
	restart_btn.text = "Start New Run"
	restart_btn.position = Vector2(24, 220)
	restart_btn.size = Vector2(512, 48)
	_style_button(restart_btn, COL_ACCENT.darkened(0.35), COL_ACCENT)
	restart_btn.pressed.connect(_on_restart_pressed)
	card.add_child(restart_btn)

# =====================================================================
# GAME MANAGER SIGNAL HANDLERS
# =====================================================================

func _on_level_started(config: Dictionary) -> void:
	quality = 100.0
	_level_active = true
	_knot_hit_this_stroke = false
	_grain_splinter_this_stroke = false
	result_toast.text = ""

	wood_block.configure(config)
	shape_target.configure(config)
	wood_block.generate_knots(shape_target, config.get("knot_count", 2))

	carving_tool.strokes_available = false
	carving_tool.queue_redraw()

	wood_title_label.text = "Wood — Level %d" % GameManager.level
	level_target_value.text = "%.0f%%" % GameManager.quota
	shop_overlay.visible = false
	gameover_overlay.visible = false

	# Small settle-in bounce for juice.
	wood_block.scale = Vector2(0.85, 0.85)
	var tw := create_tween()
	tw.tween_property(wood_block, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	_refresh_stats(true)
	_refresh_top_stats()

func _on_level_ended(passed: bool, final_score: float, reward: int) -> void:
	_level_active = false
	carving_tool.strokes_available = false
	if passed:
		result_toast.text = "Level cleared! %.1f%% vs %.0f%% target — +$%d" % [final_score, GameManager.quota, reward]
		result_toast.add_theme_color_override("font_color", COL_GOOD)
	else:
		result_toast.text = "Missed the target: %.1f%% vs %.0f%%" % [final_score, GameManager.quota]
		result_toast.add_theme_color_override("font_color", COL_BAD)

func _on_run_ended(cleared_levels: int, final_money: int) -> void:
	gameover_label.text = "Run Over\n\nLevels cleared: %d\nFinal money: $%d" % [cleared_levels, final_money]
	gameover_overlay.visible = true

func _on_hand_changed() -> void:
	var hand: Array = GameManager.hand
	for i in range(HAND_SLOTS):
		var btn := card_slot_buttons[i]
		if i < hand.size():
			var c: Dictionary = hand[i]
			btn.visible = true
			btn.text = "%s\n\nRadius %.0f\nMistake x%.0f\nUses %d/%d" % [
				c["name"], c["radius"], c["quality_penalty"], c["uses_left"], c["uses_max"],
			]
			btn.disabled = false
			var selected: bool = c["instance_id"] == GameManager.active_card_id
			_style_button(btn, COL_CARD_SELECTED if selected else COL_CARD, COL_ACCENT if selected else COL_PANEL_BORDER)
		else:
			btn.visible = false

	# Keep a card selected automatically so the player isn't stuck with an
	# inert cursor after their active card wears out.
	if GameManager.get_active_card().is_empty() and not hand.is_empty():
		_select_card(hand[0]["instance_id"])
	elif hand.is_empty():
		carving_tool.strokes_available = false
		carving_tool.queue_redraw()

func _on_hands_changed(remaining: int, max_hands: int) -> void:
	hands_label.text = "Hands: %d/%d" % [remaining, max_hands]
	new_hand_button.disabled = remaining <= 0 and GameManager.hand.is_empty()

func _on_cuts_changed(used: int, max_cuts: int) -> void:
	cuts_label.text = "Cuts: %d/%d" % [used, max_cuts]
	cuts_label.add_theme_color_override("font_color", COL_BAD if used >= max_cuts else COL_TEXT)

func _on_money_changed(new_money: int) -> void:
	money_value.text = "$%d" % new_money
	if shop_money_label:
		shop_money_label.text = "Money: $%d" % new_money

func _on_relics_changed() -> void:
	for child in relics_box.get_children():
		child.queue_free()
	if GameManager.relics.is_empty():
		relics_box.add_child(_make_label("None yet.", 13, COL_DIM))
	for id in GameManager.relics:
		var t := CardDatabase.find_relic_template(id)
		var l := _make_label("• %s\n  %s" % [t.get("name", id), t.get("desc", "")], 13, COL_TEXT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD
		l.custom_minimum_size = Vector2(260, 0)
		relics_box.add_child(l)

func _on_powerups_changed() -> void:
	for child in powerups_box.get_children():
		child.queue_free()
	if GameManager.powerups.is_empty():
		powerups_box.add_child(_make_label("None yet.", 13, COL_DIM))
	for p in GameManager.powerups:
		var btn := Button.new()
		btn.text = "%s x%d\n%s" % [p["name"], p["count"], p["desc"]]
		btn.custom_minimum_size = Vector2(260, 54)
		_style_button(btn, Color(0.3, 0.25, 0.4), Color(0.55, 0.45, 0.75))
		var pid: String = p["id"]
		btn.pressed.connect(func(): _on_powerup_pressed(pid))
		powerups_box.add_child(btn)

func _on_shop_opened() -> void:
	_refresh_shop_ui()
	shop_overlay.visible = true

# =====================================================================
# PLAYER ACTIONS
# =====================================================================

func _on_card_button_pressed(slot_index: int) -> void:
	var hand: Array = GameManager.hand
	if slot_index >= hand.size():
		return
	_select_card(hand[slot_index]["instance_id"])

func _select_card(instance_id: int) -> void:
	var card: Dictionary = GameManager.select_card(instance_id)
	if card.is_empty():
		carving_tool.strokes_available = false
		carving_tool.queue_redraw()
		return
	carving_tool.set_active_radius(card["radius"])
	carving_tool.strokes_available = _level_active and GameManager.cuts_used < GameManager.max_cuts
	carving_tool.queue_redraw()
	_on_hand_changed() # refresh highlight state

func _on_new_hand_pressed() -> void:
	GameManager.new_hand()
	if not GameManager.has_moves_left() and _level_active:
		_finish_level()

func _on_finish_pressed() -> void:
	if _level_active:
		_finish_level()

func _on_powerup_pressed(id: String) -> void:
	if not _level_active:
		return
	match id:
		"quality_patch":
			quality = min(100.0, quality + 15.0)
			_refresh_stats()
		"steady_grip":
			wood_block.grain_strength_mult = 0.0
	GameManager.use_powerup(id)

func _on_reroll_pressed() -> void:
	GameManager.reroll_shop()

func _on_continue_pressed() -> void:
	shop_overlay.visible = false
	GameManager.continue_from_shop()

func _on_restart_pressed() -> void:
	gameover_overlay.visible = false
	GameManager.start_run()

# =====================================================================
# CARVING
# =====================================================================

func _on_carve_requested(local_pos: Vector2, radius: float, _stroke_dir: Vector2) -> void:
	if not _level_active:
		return
	var card: Dictionary = GameManager.get_active_card()
	if card.is_empty():
		return

	# Card tags bend how hard the grain fights this particular stroke.
	var tags: Array = card.get("tags", [])
	var grain_mult: float = GameManager.current_level_config.get("grain_strength", 1.0)
	if wood_block.grain_strength_mult == 0.0:
		grain_mult = 0.0 # steady_grip powerup used this level
	elif tags.has("precision"):
		grain_mult *= 0.5
	elif tags.has("rough"):
		grain_mult *= 2.0
	wood_block.grain_strength_mult = grain_mult

	_knot_hit_this_stroke = false
	_grain_splinter_this_stroke = false
	var removed_points := wood_block.carve(local_pos, radius, _stroke_dir)
	if removed_points.size() < 3:
		return # missed the wood entirely -- doesn't cost a use

	if not _stroke_use_spent:
		_stroke_use_spent = true
		GameManager.register_stroke()

	var mistake_ratio := 0.0
	var overlap := shape_target.overlap_area(removed_points)
	if overlap > 0.0 and shape_target.area > 0.0:
		var penalty: float = card.get("quality_penalty", 50.0)
		mistake_ratio = overlap / shape_target.area
		quality = max(0.0, quality - mistake_ratio * penalty * GameManager.mistake_penalty_multiplier())

	var trauma := 0.1 + mistake_ratio * 0.6
	if _grain_splinter_this_stroke:
		trauma += 0.2
	if _knot_hit_this_stroke:
		trauma += 0.45
	camera.add_trauma(trauma)

	_refresh_stats()

	if GameManager.get_active_card().is_empty():
		carving_tool.strokes_available = false
		carving_tool.queue_redraw()

	if not GameManager.has_moves_left():
		_finish_level()

func _on_stroke_started() -> void:
	_stroke_use_spent = false # new drag -- it can spend one use once it hits wood

func _on_knot_hit(_knot_radius: float) -> void:
	quality = max(0.0, quality - GameManager.knot_penalty_amount())
	_knot_hit_this_stroke = true

func _on_grain_splinter(_alignment: float) -> void:
	_grain_splinter_this_stroke = true

func _finish_level() -> void:
	if not _level_active:
		return
	_level_active = false
	carving_tool.strokes_available = false
	carving_tool.queue_redraw()
	var match_score := shape_target.score_match(wood_block.polygon)
	var final_score: float = match_score * (quality / 100.0)
	GameManager.finish_level(final_score)

# =====================================================================
# STAT REFRESH
# =====================================================================

func _refresh_top_stats() -> void:
	money_value.text = "$%d" % GameManager.money
	level_target_value.text = "%.0f%%" % GameManager.quota

func _refresh_stats(instant: bool = false) -> void:
	var current_weight := wood_block.remaining_weight_percent()
	var current_match := shape_target.score_match(wood_block.polygon)
	var live_score := current_match * (quality / 100.0)

	quality_label.text = "Quality: %.1f%%" % quality
	weight_label.text = "Weight: %.1f%%" % current_weight
	match_label.text = "Match: %.1f%%" % current_match
	current_score_value.text = "%.1f%%" % live_score
	accuracy_value.text = "%.1f%%" % current_match
	level_target_value.text = "%.0f%%" % GameManager.quota

	if instant:
		quality_bar.value = quality
		weight_bar.value = current_weight
		match_bar.value = current_match
	else:
		_quality_tween = _tween_bar(quality_bar, quality, _quality_tween)
		_weight_tween = _tween_bar(weight_bar, current_weight, _weight_tween)
		_match_tween = _tween_bar(match_bar, current_match, _match_tween)

func _tween_bar(bar: ProgressBar, target_value: float, existing_tween: Tween) -> Tween:
	if existing_tween and existing_tween.is_valid():
		existing_tween.kill()
	var tween := create_tween()
	tween.tween_property(bar, "value", target_value, 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	return tween

# =====================================================================
# SHOP
# =====================================================================

func _refresh_shop_ui() -> void:
	for child in shop_body.get_children():
		child.queue_free()
	shop_money_label.text = "Money: $%d" % GameManager.money

	shop_body.add_child(_make_label("Tools", 16, COL_ACCENT))
	var tool_row := HBoxContainer.new()
	tool_row.add_theme_constant_override("separation", 14)
	shop_body.add_child(tool_row)
	for offer in GameManager.shop_tool_offers:
		tool_row.add_child(_make_shop_offer_button(
			"%s\n$%d\nRadius %.0f  Mistake x%.0f  Uses %d" % [offer["name"], offer["cost"], offer["radius"], offer["quality_penalty"], offer["uses"]],
			offer["cost"],
			func(): _on_buy_tool(offer),
		))

	shop_body.add_child(_make_label("Relics", 16, COL_ACCENT))
	var relic_row := HBoxContainer.new()
	relic_row.add_theme_constant_override("separation", 14)
	shop_body.add_child(relic_row)
	for offer in GameManager.shop_relic_offers:
		relic_row.add_child(_make_shop_offer_button(
			"%s\n$%d\n%s" % [offer["name"], offer["cost"], offer["desc"]],
			offer["cost"],
			func(): _on_buy_relic(offer),
		))

	shop_body.add_child(_make_label("Powerups", 16, COL_ACCENT))
	var powerup_row := HBoxContainer.new()
	powerup_row.add_theme_constant_override("separation", 14)
	shop_body.add_child(powerup_row)
	for offer in GameManager.shop_powerup_offers:
		powerup_row.add_child(_make_shop_offer_button(
			"%s\n$%d\n%s" % [offer["name"], offer["cost"], offer["desc"]],
			offer["cost"],
			func(): _on_buy_powerup(offer),
		))

func _make_shop_offer_button(text: String, cost: int, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(220, 110)
	btn.disabled = GameManager.money < cost
	_style_button(btn, COL_CARD, COL_PANEL_BORDER)
	btn.pressed.connect(func():
		on_press.call()
		_refresh_shop_ui()
	)
	return btn

func _on_buy_tool(offer: Dictionary) -> void:
	if GameManager.buy_tool(offer):
		GameManager.shop_tool_offers.erase(offer)

func _on_buy_relic(offer: Dictionary) -> void:
	if GameManager.buy_relic(offer):
		GameManager.shop_relic_offers.erase(offer)

func _on_buy_powerup(offer: Dictionary) -> void:
	GameManager.buy_powerup(offer)
