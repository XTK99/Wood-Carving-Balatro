extends Node
## GameManager
## Autoload singleton. Owns the whole run: money, level/quota progression,
## the deck/hand/discard piles of tool cards, relics, and the powerup
## inventory. Main.gd owns the moment-to-moment carving (quality, the actual
## WoodBlock/ShapeTarget) and asks this singleton for what a stroke should
## cost and what happens when a level ends.

signal money_changed(new_money: int)
signal relics_changed
signal powerups_changed
signal hand_changed
signal level_started(config: Dictionary)
signal level_ended(passed: bool, final_score: float, reward: int)
signal run_ended(cleared_levels: int, final_money: int)
signal powerup_used(effect_id: String)
signal cuts_changed(used: int, max_cuts: int)
signal hands_changed(remaining: int, max_hands: int)
signal shop_opened

const BASE_HANDS: int = 4
const BASE_MAX_CUTS: int = 22
const KNOT_QUALITY_PENALTY: float = 18.0
const HAND_SIZE: int = 5

var level: int = 1
var money: int = 10
var quota: float = 0.0
var current_level_config: Dictionary = {}

var relics: Array[String] = []
## Each entry: {"id","name","desc","count"}
var powerups: Array[Dictionary] = []
## Owned tool cards for the whole run: {"instance_id","template_id"}
var deck: Array[Dictionary] = []

var draw_pile: Array[Dictionary] = []
var hand: Array[Dictionary] = []
var discard_pile: Array[Dictionary] = []
var active_card_id: int = -1

var hands_max: int = BASE_HANDS
var hands_remaining: int = BASE_HANDS
var max_cuts: int = BASE_MAX_CUTS
var cuts_used: int = 0

var shop_tool_offers: Array[Dictionary] = []
var shop_relic_offers: Array[Dictionary] = []
var shop_powerup_offers: Array[Dictionary] = []
var reroll_cost: int = 2

var _next_instance_id: int = 0
var _cleared_levels: int = 0

func _next_id() -> int:
	_next_instance_id += 1
	return _next_instance_id

func start_run() -> void:
	level = 1
	money = 10
	relics.clear()
	powerups.clear()
	deck.clear()
	_cleared_levels = 0
	reroll_cost = 2
	for i in range(5):
		deck.append({"instance_id": _next_id(), "template_id": "knife"})
	_recalc_relic_bonuses()
	start_level()

## --- Level generation -------------------------------------------------

func generate_level_config(for_level: int) -> Dictionary:
	var shapes: Array[Dictionary] = [
		{"shape_type": "circle"},
		{"shape_type": "polygon", "sides": 3},
		{"shape_type": "star", "spikes": 5},
		{"shape_type": "polygon", "sides": 4},
		{"shape_type": "star", "spikes": 6},
		{"shape_type": "polygon", "sides": 6},
		{"shape_type": "heart"},
		{"shape_type": "star", "spikes": 8},
	]
	var shape: Dictionary = shapes[(for_level - 1) % shapes.size()].duplicate()
	var outer := 118.0
	var inner_ratio: float = clamp(0.52 - float(for_level) * 0.014, 0.3, 0.52)
	var wood_ratio: float = clamp(1.55 - float(for_level) * 0.018, 1.2, 1.55)

	shape["outer_radius"] = outer
	shape["inner_radius"] = outer * inner_ratio
	shape["wood_radius"] = outer * wood_ratio

	var knot_count: int = clamp(1 + int(for_level / 2), 1, 7)
	var level_quota: float = clamp(38.0 + float(for_level) * 4.0, 38.0, 92.0)

	return {
		"shape_type": shape.get("shape_type", "star"),
		"sides": shape.get("sides", 3),
		"spikes": shape.get("spikes", 5),
		"outer_radius": shape["outer_radius"],
		"inner_radius": shape["inner_radius"],
		"wood_radius": shape["wood_radius"],
		"knot_count": knot_count,
		"quota": level_quota,
		"grain_strength": 1.0 * (0.5 if relics.has("fine_grit") else 1.0),
		"toughness": 1.0,
	}

func start_level() -> void:
	current_level_config = generate_level_config(level)
	quota = current_level_config["quota"]
	cuts_used = 0
	max_cuts = BASE_MAX_CUTS + (6 if relics.has("iron_grip") else 0)
	hands_max = BASE_HANDS + (1 if relics.has("second_growth") else 0)
	hands_remaining = hands_max

	draw_pile.clear()
	hand.clear()
	discard_pile.clear()
	active_card_id = -1

	for card in deck:
		draw_pile.append(_fresh_instance(card["template_id"], card["instance_id"]))
	draw_pile.shuffle()

	level_started.emit(current_level_config)
	cuts_changed.emit(cuts_used, max_cuts)
	new_hand()

func _fresh_instance(template_id: String, instance_id: int) -> Dictionary:
	var bonus := 1 if relics.has("sharpening_stone") else 0
	var inst := CardDatabase.make_card_instance(template_id, instance_id, bonus)
	return inst

## --- Hand management ---------------------------------------------------

## Discards whatever's left in hand, draws a fresh HAND_SIZE from the draw
## pile (reshuffling the discard pile in when it runs dry), and spends one of
## this level's hand charges. Returns false if there were none left to spend.
func new_hand() -> bool:
	for card in hand:
		discard_pile.append(card)
	hand.clear()
	active_card_id = -1

	if hands_remaining <= 0:
		hand_changed.emit()
		hands_changed.emit(hands_remaining, hands_max)
		return false
	hands_remaining -= 1

	for i in range(HAND_SIZE):
		if draw_pile.is_empty():
			if discard_pile.is_empty():
				break
			draw_pile = discard_pile.duplicate()
			discard_pile.clear()
			draw_pile.shuffle()
		hand.append(draw_pile.pop_back())

	hand_changed.emit()
	hands_changed.emit(hands_remaining, hands_max)
	return true

func select_card(instance_id: int) -> Dictionary:
	for card in hand:
		if card["instance_id"] == instance_id:
			active_card_id = instance_id
			return card
	return {}

func get_active_card() -> Dictionary:
	for card in hand:
		if card["instance_id"] == active_card_id:
			return card
	return {}

func has_moves_left() -> bool:
	if cuts_used >= max_cuts:
		return false
	if not hand.is_empty():
		return true
	# Cards left in the draw/discard piles don't matter on their own -- the
	# only way to reach them is a New Hand, which costs a hand charge.
	return hands_remaining > 0

## Called by Main after a stroke that actually touched the wood. Spends one
## use from the active card, discarding it once it's worn out.
func register_stroke() -> void:
	cuts_used += 1
	cuts_changed.emit(cuts_used, max_cuts)
	for i in range(hand.size()):
		if hand[i]["instance_id"] == active_card_id:
			hand[i]["uses_left"] -= 1
			if hand[i]["uses_left"] <= 0:
				discard_pile.append(hand[i])
				hand.remove_at(i)
				active_card_id = -1
			hand_changed.emit()
			return

## --- Scoring modifiers ---------------------------------------------------

func mistake_penalty_multiplier() -> float:
	return 0.8 if relics.has("steady_hands") else 1.0

func knot_penalty_amount() -> float:
	return KNOT_QUALITY_PENALTY * (0.5 if relics.has("lucky_grain") else 1.0)

## --- Level resolution ----------------------------------------------------

func finish_level(final_score: float) -> void:
	var passed: bool = final_score >= quota
	var reward := 0
	if passed:
		reward = 4 + level + int(max(0.0, final_score - quota) / 4.0)
		if relics.has("merchants_eye"):
			reward += 3
		money += reward
		money_changed.emit(money)
		_cleared_levels += 1
		level += 1
	level_ended.emit(passed, final_score, reward)
	if passed:
		_open_shop()
	else:
		run_ended.emit(_cleared_levels, money)

func _recalc_relic_bonuses() -> void:
	hands_max = BASE_HANDS + (1 if relics.has("second_growth") else 0)
	max_cuts = BASE_MAX_CUTS + (6 if relics.has("iron_grip") else 0)

## --- Shop -----------------------------------------------------------------

func _open_shop() -> void:
	shop_tool_offers = CardDatabase.roll_tool_offers(3)
	shop_relic_offers = CardDatabase.roll_relic_offers(2, relics)
	shop_powerup_offers = CardDatabase.roll_powerup_offers(2)
	reroll_cost = 2
	shop_opened.emit()

func reroll_shop() -> bool:
	if money < reroll_cost:
		return false
	money -= reroll_cost
	money_changed.emit(money)
	reroll_cost += 1
	shop_tool_offers = CardDatabase.roll_tool_offers(3)
	shop_relic_offers = CardDatabase.roll_relic_offers(2, relics)
	shop_powerup_offers = CardDatabase.roll_powerup_offers(2)
	shop_opened.emit()
	return true

func buy_tool(offer: Dictionary) -> bool:
	var cost: int = offer.get("cost", 0)
	if money < cost:
		return false
	money -= cost
	money_changed.emit(money)
	deck.append({"instance_id": _next_id(), "template_id": offer["id"]})
	return true

func buy_relic(offer: Dictionary) -> bool:
	var cost: int = offer.get("cost", 0)
	if money < cost or relics.has(offer["id"]):
		return false
	money -= cost
	money_changed.emit(money)
	relics.append(offer["id"])
	_recalc_relic_bonuses()
	relics_changed.emit()
	return true

func buy_powerup(offer: Dictionary) -> bool:
	var cost: int = offer.get("cost", 0)
	if money < cost:
		return false
	money -= cost
	money_changed.emit(money)
	for p in powerups:
		if p["id"] == offer["id"]:
			p["count"] += 1
			powerups_changed.emit()
			return true
	powerups.append({"id": offer["id"], "name": offer["name"], "desc": offer["desc"], "count": 1})
	powerups_changed.emit()
	return true

func continue_from_shop() -> void:
	start_level()

## --- Powerup use (during a level) -----------------------------------------

## Applies the powerup's run-state effect (hands/cuts/steady-grip) and always
## emits powerup_used so Main.gd can react to effects it alone owns, like
## quality_patch (Main holds the live Quality value, not this singleton).
func use_powerup(id: String) -> bool:
	var index := -1
	for i in range(powerups.size()):
		if powerups[i]["id"] == id:
			index = i
			break
	if index == -1:
		return false

	match id:
		"second_wind":
			hands_remaining += 1
			hands_changed.emit(hands_remaining, hands_max)
		"extra_cuts":
			max_cuts += 5
			cuts_changed.emit(cuts_used, max_cuts)
		_:
			pass # "steady_grip"/"quality_patch" are applied by Main.gd

	powerups[index]["count"] -= 1
	if powerups[index]["count"] <= 0:
		powerups.remove_at(index)
	powerups_changed.emit()
	powerup_used.emit(id)
	return true
