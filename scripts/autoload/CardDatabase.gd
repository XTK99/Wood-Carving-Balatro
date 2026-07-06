extends Node
## CardDatabase
## Autoload singleton. Static definitions for tool cards, relics, and
## powerups, plus small helpers for instancing/copying them and rolling shop
## offers. Nothing here holds run state -- that's GameManager's job.

## Tool cards: the deck the player carves with.
## radius            - carve circle radius in pixels.
## quality_penalty   - how harshly Quality drops (per 1.0 = 100% of the
##                      target's area cut into) when this card removes wood
##                      the target still needed. Bigger = clumsier.
## uses              - number of strokes this card is good for before it's
##                      spent and goes to the discard pile for the level.
## tags              - "precision" halves grain tearout; "rough" doubles it.
var tool_templates: Array[Dictionary] = [
	{"id": "knife", "name": "Whittling Knife", "radius": 9.0, "quality_penalty": 55.0, "uses": 5, "cost": 0, "rarity": "starter", "tags": []},
	{"id": "chisel", "name": "Chisel", "radius": 22.0, "quality_penalty": 95.0, "uses": 3, "cost": 4, "rarity": "common", "tags": ["rough"]},
	{"id": "rasp", "name": "Rasp", "radius": 15.0, "quality_penalty": 38.0, "uses": 4, "cost": 4, "rarity": "common", "tags": []},
	{"id": "hatchet", "name": "Hatchet", "radius": 34.0, "quality_penalty": 150.0, "uses": 2, "cost": 3, "rarity": "common", "tags": ["rough"]},
	{"id": "gouge", "name": "Gouge", "radius": 13.0, "quality_penalty": 42.0, "uses": 4, "cost": 5, "rarity": "uncommon", "tags": ["precision"]},
	{"id": "sandpaper", "name": "Sandpaper", "radius": 6.0, "quality_penalty": 14.0, "uses": 6, "cost": 5, "rarity": "uncommon", "tags": ["precision"]},
	{"id": "draw_knife", "name": "Draw Knife", "radius": 20.0, "quality_penalty": 60.0, "uses": 4, "cost": 6, "rarity": "uncommon", "tags": []},
	{"id": "detail_knife", "name": "Detail Knife", "radius": 5.0, "quality_penalty": 20.0, "uses": 5, "cost": 7, "rarity": "rare", "tags": ["precision"]},
	{"id": "micro_chisel", "name": "Micro Chisel", "radius": 8.0, "quality_penalty": 25.0, "uses": 5, "cost": 8, "rarity": "rare", "tags": ["precision"]},
]

## Relics: passive, permanent for the run once bought. `effect` is a plain
## key GameManager/Main check for -- add new behavior by handling a new key.
var relic_templates: Array[Dictionary] = [
	{"id": "steady_hands", "name": "Steady Hands", "desc": "Mistake penalties are 20% gentler.", "cost": 6, "rarity": "common"},
	{"id": "sharpening_stone", "name": "Sharpening Stone", "desc": "Every card gets +1 use.", "cost": 7, "rarity": "common"},
	{"id": "lucky_grain", "name": "Lucky Grain", "desc": "Knots cost half the Quality when hit.", "cost": 6, "rarity": "common"},
	{"id": "merchants_eye", "name": "Merchant's Eye", "desc": "+3 money whenever you clear a level.", "cost": 8, "rarity": "uncommon"},
	{"id": "second_growth", "name": "Second Growth", "desc": "+1 hand every level.", "cost": 9, "rarity": "uncommon"},
	{"id": "iron_grip", "name": "Iron Grip", "desc": "+6 max cuts every level.", "cost": 8, "rarity": "uncommon"},
	{"id": "fine_grit", "name": "Fine Grit", "desc": "Fighting the grain tears out half as much extra wood.", "cost": 7, "rarity": "uncommon"},
]

## Powerups: consumable, bought in the shop, used with one click during a
## level for an instant one-time effect, then gone.
var powerup_templates: Array[Dictionary] = [
	{"id": "steady_grip", "name": "Steady Grip", "desc": "Ignore grain tearout for the rest of the level.", "cost": 4, "rarity": "common"},
	{"id": "quality_patch", "name": "Quality Patch", "desc": "Instantly restore 15 Quality.", "cost": 4, "rarity": "common"},
	{"id": "second_wind", "name": "Second Wind", "desc": "+1 hand, right now.", "cost": 5, "rarity": "uncommon"},
	{"id": "extra_cuts", "name": "Extra Cuts", "desc": "+5 max cuts, right now.", "cost": 5, "rarity": "uncommon"},
]

func find_tool_template(id: String) -> Dictionary:
	for t in tool_templates:
		if t["id"] == id:
			return t
	return {}

func find_relic_template(id: String) -> Dictionary:
	for r in relic_templates:
		if r["id"] == id:
			return r
	return {}

func find_powerup_template(id: String) -> Dictionary:
	for p in powerup_templates:
		if p["id"] == id:
			return p
	return {}

## Fresh card instance from a template -- used both for the starting deck and
## for shop purchases. `instance_id` is unique per physical card so hand/deck
## logic can tell two copies of the same tool apart.
func make_card_instance(template_id: String, instance_id: int, bonus_uses: int = 0) -> Dictionary:
	var t := find_tool_template(template_id)
	if t.is_empty():
		return {}
	return {
		"instance_id": instance_id,
		"template_id": template_id,
		"name": t["name"],
		"radius": t["radius"],
		"quality_penalty": t["quality_penalty"],
		"uses_max": int(t["uses"]) + bonus_uses,
		"uses_left": int(t["uses"]) + bonus_uses,
		"cost": t["cost"],
		"rarity": t["rarity"],
		"tags": t["tags"].duplicate(),
	}

## Picks `count` distinct random tool templates, weighted toward commons,
## excluding the starter knife (it's not for sale).
func roll_tool_offers(count: int) -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	for t in tool_templates:
		if t["rarity"] != "starter":
			pool.append(t)
	pool.shuffle()
	var result: Array[Dictionary] = []
	for i in range(min(count, pool.size())):
		result.append(pool[i])
	return result

func roll_relic_offers(count: int, owned_ids: Array) -> Array[Dictionary]:
	var pool: Array[Dictionary] = []
	for r in relic_templates:
		if not owned_ids.has(r["id"]):
			pool.append(r)
	pool.shuffle()
	var result: Array[Dictionary] = []
	for i in range(min(count, pool.size())):
		result.append(pool[i])
	return result

func roll_powerup_offers(count: int) -> Array[Dictionary]:
	var pool := powerup_templates.duplicate()
	pool.shuffle()
	var result: Array[Dictionary] = []
	for i in range(min(count, pool.size())):
		result.append(pool[i])
	return result
