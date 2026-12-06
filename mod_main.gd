extends Node

# Tab Manager for Brotato (1.2.0.4 – 1.2.0.6)
# Base mod for extra tabs in the stats panel (ui/menus/shop/stats_container.gd:
# shop, level-up screen, pause menu, end of run). Other mods register their tabs
# here; the stats_container extension draws them.
#
# This node is the registry. ModLoader names every mod_main after the mod ID and
# adds it as a child of the ModLoader autoload, so it is always at
#   /root/ModLoader/GriEd-TabManager
# Dependent mods register from their mod_main's _ready() (not _init(): a
# mod_main is created with new() before it is added to the tree). ModLoader
# loads required and optional dependencies first, so this node exists by then.
#
#   var tab_manager = get_node_or_null("/root/ModLoader/GriEd-TabManager")
#   if tab_manager != null:
#       tab_manager.register_tab({ id = "GriEd-MyMod", label = "My Tab",
#           icon = load("res://mods-unpacked/GriEd-MyMod/icon.png"),
#           build = funcref(self, "_build") })
#
# See README.md for every field.

const LOG_NAME := "TabManager"
const API_VERSION := 1

# Solo: tab button. Co-op: a carousel page in each player's panel (that player's data).
const SCOPE_PLAYER := 0
# Solo: not shown. Co-op: a carousel page in each player's panel (team data);
# co-op screens with tab buttons instead of a carousel (pause menu): a tab button.
const SCOPE_COOP_PAGE := 1

const DOT_DEFAULT_COLOR := Color(0.92, 0.2, 0.2)
const MAX_PLAYERS := 4

signal tab_registered(id)
signal tab_unregistered(id)
signal dot_changed(id, player_index)
signal refresh_requested(id, player_index)  # player_index -1 = all players

var mod_dir_path := ""

# Registered tabs, sorted by order (then id). Each entry is the dict given to
# register_tab() with defaults filled in.
var _tabs := []
# id -> [bool x MAX_PLAYERS]
var _dots := {}


func _init() -> void:
	mod_dir_path = get_script().resource_path.get_base_dir()
	var ext_dir := mod_dir_path.plus_file("extensions")
	ModLoaderMod.install_script_extension(ext_dir.plus_file("ui/menus/shop/stats_container.gd"))
	ModLoaderLog.info("Installed script extensions", LOG_NAME)


# --- Registration ------------------------------------------------------------

# Adds a tab (or replaces the one with the same id). Returns true on success.
# Open stats panels rebuild their extra tabs on the next frame.
func register_tab(definition: Dictionary) -> bool:
	var id := str(definition.get("id", ""))
	if id == "":
		ModLoaderLog.error("register_tab: 'id' is missing", LOG_NAME)
		return false
	var build = definition.get("build")
	if not (build is FuncRef) or not build.is_valid():
		ModLoaderLog.error("register_tab(%s): 'build' must be a valid FuncRef" % id, LOG_NAME)
		return false

	var tab := {
		id = id,
		label = str(definition.get("label", id)),
		title = str(definition.get("title", "")),
		icon = definition.get("icon"),
		icon_region = definition.get("icon_region", Rect2()),
		scope = int(definition.get("scope", SCOPE_PLAYER)),
		order = int(definition.get("order", 100)),
		build = build,
		refresh = definition.get("refresh"),
		is_available = definition.get("is_available"),
		dot = definition.get("dot"),
		on_seen = definition.get("on_seen"),
	}
	if tab.title == "":
		tab.title = tab.label
	tab.icon = _as_texture(tab.icon)
	if typeof(tab.dot) == TYPE_BOOL:
		# `dot = true` = default dot, `dot = false` = no dot
		if tab.dot:
			tab.dot = {}
		else:
			tab.dot = null
	elif tab.dot != null and not (tab.dot is Dictionary):
		tab.dot = null
	if tab.dot != null:
		tab.dot = tab.dot.duplicate()
		tab.dot.texture = _as_texture(tab.dot.get("texture"))
	if tab.scope != SCOPE_PLAYER and tab.scope != SCOPE_COOP_PAGE:
		ModLoaderLog.warning("register_tab(%s): unknown scope %d, using SCOPE_PLAYER" % [id, tab.scope], LOG_NAME)
		tab.scope = SCOPE_PLAYER

	_remove(id)
	_tabs.append(tab)
	_tabs.sort_custom(self, "_sort_tabs")
	if not _dots.has(id):
		_dots[id] = _empty_dots()

	ModLoaderLog.info("Registered tab '%s'" % id, LOG_NAME)
	emit_signal("tab_registered", id)
	return true


func unregister_tab(id: String) -> void:
	if _remove(id):
		_dots.erase(id)
		emit_signal("tab_unregistered", id)


func has_tab(id: String) -> bool:
	return get_tab(id) != null


func get_tab(id: String):
	for tab in _tabs:
		if tab.id == id:
			return tab
	return null


# Tabs whose is_available() is true (or that have none), in display order.
func get_available_tabs() -> Array:
	var result := []
	for tab in _tabs:
		var check = tab.is_available
		if check is FuncRef and check.is_valid() and not check.call_func():
			continue
		result.append(tab)
	return result


# --- Notification dots -------------------------------------------------------

# Shows or hides the "new" dot of a tab for one player. Ignored for tabs that
# were registered without `dot`.
func set_dot(id: String, player_index: int, value: bool) -> void:
	var tab = get_tab(id)
	if tab == null or tab.dot == null:
		return
	if player_index < 0 or player_index >= MAX_PLAYERS:
		return
	if _dots[id][player_index] == value:
		return
	_dots[id][player_index] = value
	emit_signal("dot_changed", id, player_index)


func get_dot(id: String, player_index: int) -> bool:
	if not _dots.has(id) or player_index < 0 or player_index >= MAX_PLAYERS:
		return false
	return _dots[id][player_index]


# --- Content -----------------------------------------------------------------

# Asks open panels to rebuild the tab's content (when it is on screen, otherwise
# the next time it is shown). player_index -1 = every player.
func request_refresh(id: String, player_index: int = -1) -> void:
	emit_signal("refresh_requested", id, player_index)


# --- Internal ----------------------------------------------------------------

func _remove(id: String) -> bool:
	for i in _tabs.size():
		if _tabs[i].id == id:
			_tabs.remove(i)
			return true
	return false


# Texture, resource path or null -> Texture or null.
func _as_texture(value):
	if value is Texture:
		return value
	if typeof(value) == TYPE_STRING and value != "" and ResourceLoader.exists(value):
		var res = load(value)
		if res is Texture:
			return res
	return null


func _empty_dots() -> Array:
	var dots := []
	for _i in MAX_PLAYERS:
		dots.append(false)
	return dots


func _sort_tabs(a: Dictionary, b: Dictionary) -> bool:
	if a.order != b.order:
		return a.order < b.order
	return a.id < b.id
