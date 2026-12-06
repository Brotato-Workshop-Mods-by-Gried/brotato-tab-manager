extends "res://ui/menus/shop/stats_container.gd"

# Draws the tabs registered with Tab Manager (mod_main.gd) in the stats panel.
# StatsContainer is shared by the shop, the level-up screen, the pause menu and
# the end-of-run screen, so the tabs show up on all of them.
#
# Solo: one tab button per SCOPE_PLAYER tab after PRIMARY / SECONDARY.
# Co-op: the screens hide the tab buttons and show Primary / Secondary as two
# carousel pages. The Secondary container then adds one page per tab after its
# own page (SCOPE_PLAYER and SCOPE_COOP_PAGE). Each page holds another
# StatsContainer ("page panel") that shows only that tab.

const TM_REGISTRY_PATH := "/root/ModLoader/GriEd-TabManager"
# Tab numbers handed to update_tab() for the extra tabs. Far above the game's
# Tab enum (0, 1), so they don't collide with tabs other mods add on their own.
const TM_FIRST_TAB := 100
const TM_TAB_BUTTON_WIDTH := 52      # icon tab buttons
const TM_ROW_ARROW_WIDTH := 26       # px, < > arrows of the tab row
const TM_ROW_ARROW_LEFT := "res://ui/menus/global/arrow_left.png"    # the carousel's arrows
const TM_ROW_ARROW_RIGHT := "res://ui/menus/global/arrow_right.png"
const TM_ROW_ARROW_DISABLED_ALPHA := 0.3
const TM_TAB_ICON_PADDING := 3       # px between the icon and the button's edge
const TM_TAB_MIN_FONT_SIZE := 16     # Primary / Secondary never shrink below this when auto-fitting
const TM_DOT_SIZE := 18              # px, "new" dot
const TM_DOT_BORDER_INSET := 4       # px, text tabs: dot center this far in from the corner, on the rounded border
const TM_STICK_SCROLL_SPEED := 900.0
const TM_MOUSE_SCROLL_STEP := 70.0   # px per wheel notch, same as the game's item descriptions
const TM_STATS_SCENE := "res://ui/menus/shop/stats_container.tscn"
const TM_PAGE_COPY_PROPS := [
	"anchor_left", "anchor_top", "anchor_right", "anchor_bottom",
	"margin_left", "margin_top", "margin_right", "margin_bottom",
	"rect_min_size", "size_flags_horizontal", "size_flags_vertical", "mouse_filter",
]
const TM_PAGE_META := "tm_page_tab_id"   # set on page panels before they enter the tree

var _tm_registry = null
# One dict per extra tab of this panel:
# { tab, index, button, dot, panel, list, built, dirty }
var _tm_entries := []
var _tm_player_index := 0
var _tm_scroll_remainder := Vector2.ZERO
var _tm_fit_width := -1.0
var _tm_fit_base_font: Font = null
var _tm_row_prepared := false   # Primary / Secondary are sized by _tm_fit_tab_labels()
# Tab row with < > arrows: TMTabRow [ arrow | TMTabScroll [ _buttons_container ] | arrow ]
var _tm_tab_row: HBoxContainer = null
var _tm_tab_scroll: ScrollContainer = null
var _tm_row_arrows := {}   # "left" / "right" -> TextureButton
var _tm_row_dots := {}     # "left" / "right" -> TMDot (new tab scrolled out of view)
var _tm_arrows_on := false
# Co-op, on the Secondary container: the carousel and the pages it added.
var _tm_carousel = null
var _tm_pages := []   # { id, page, panel }
var _tm_arrow_dots := {}   # "left" / "right" -> TMDot


func _ready() -> void:
	# The base _ready() has already run (Godot 3 calls _ready base-first).
	set_process(false)
	_tm_registry = get_node_or_null(TM_REGISTRY_PATH)
	if _tm_registry == null:
		return

	if has_meta(TM_PAGE_META):
		# Page panel (co-op): shows only its one tab, no buttons.
		var tab = _tm_registry.get_tab(str(get_meta(TM_PAGE_META)))
		if tab != null:
			_tm_add_entry(tab, TM_FIRST_TAB, false)
			focused_tab = TM_FIRST_TAB
	elif show_buttons:
		_tm_add_button_entries()

	var _e1 = _tm_registry.connect("dot_changed", self, "_tm_on_dot_changed")
	var _e2 = _tm_registry.connect("refresh_requested", self, "_tm_on_refresh_requested")
	var _e3 = _tm_registry.connect("tab_registered", self, "_tm_schedule_rebuild")
	var _e4 = _tm_registry.connect("tab_unregistered", self, "_tm_schedule_rebuild")

	# Re-apply in case the scene asked for a tab before we existed.
	update_tab(focused_tab)

	# Deferred: the carousel's own _ready() runs after its children's.
	if not show_buttons and not has_meta(TM_PAGE_META) and focused_tab == Tab.SECONDARY:
		call_deferred("_tm_attach_to_carousel")


# --- Entries -----------------------------------------------------------------

# Panel with tab buttons: one button per available SCOPE_PLAYER tab. Co-op
# screens that show tab buttons instead of a carousel (the pause menu) also get
# the SCOPE_COOP_PAGE tabs.
func _tm_add_button_entries() -> void:
	var index := TM_FIRST_TAB
	for tab in _tm_registry.get_available_tabs():
		if tab.scope == _tm_registry.SCOPE_PLAYER or (tab.scope == _tm_registry.SCOPE_COOP_PAGE and RunData.is_coop_run):
			_tm_add_entry(tab, index, true)
			index += 1
	# Untouched while a panel never had extra tabs. Once it had some, keep fitting
	# Primary / Secondary ourselves (the game's fixed widths can clip them).
	if _tm_button_count() > 0 or _tm_row_prepared:
		_tm_prepare_tab_row()


func _tm_remove_entries() -> void:
	for entry in _tm_entries:
		for node in [entry.button, entry.panel]:
			if node != null and is_instance_valid(node):
				node.get_parent().remove_child(node)
				node.queue_free()
	_tm_entries.clear()
	set_process(false)


# --- Rebuild when tabs are registered / removed while the panel is open -------

var _tm_rebuild_pending := false


func _tm_schedule_rebuild(_id: String) -> void:
	if _tm_rebuild_pending:
		return
	_tm_rebuild_pending = true
	call_deferred("_tm_rebuild")   # once per frame, however many tabs changed


func _tm_rebuild() -> void:
	_tm_rebuild_pending = false
	if _tm_registry == null or has_meta(TM_PAGE_META):
		return   # page panels are rebuilt by the container that owns the pages

	if show_buttons:
		# Keep the same tab selected if it still exists.
		var shown = _tm_entry_for_index(focused_tab)
		var shown_id: String = shown.tab.id if shown != null else ""
		if shown != null:
			update_tab(Tab.PRIMARY)
		_tm_remove_entries()
		_tm_add_button_entries()
		var target: int = focused_tab
		for entry in _tm_entries:
			if entry.tab.id == shown_id:
				target = entry.index
		update_tab(target)
	elif focused_tab == Tab.SECONDARY:
		_tm_remove_pages()
		_tm_attach_to_carousel()

func _tm_add_entry(tab: Dictionary, index: int, with_button: bool) -> void:
	var entry := {
		tab = tab, index = index, button = null, dot = null,
		panel = null, list = null, built = false, dirty = true,
	}

	var panel := ScrollContainer.new()
	panel.name = "TMPanel_" + _tm_node_safe(tab.id)
	# Horizontal scrolling on, so the stats panel keeps the game's width: with it
	# off, a ScrollContainer takes its content's full width as minimum width, and
	# content wider than the panel would widen the whole stats panel (squeezing
	# the shop, and jumping whenever the tab is switched). Content that fits fills
	# the width as before; wider content gets a horizontal scroll bar.
	panel.scroll_horizontal_enabled = true
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	panel.size_flags_vertical = SIZE_EXPAND_FILL
	# Same height as the general + primary stats, so switching tabs doesn't resize the panel.
	var height: float = _general_stats.rect_size.y + _primary_stats.rect_size.y + 15
	panel.rect_min_size.y = height if height > 200 else 560.0
	panel.hide()

	var list := VBoxContainer.new()
	list.name = "List"
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_constant_override("separation", 10)
	panel.add_child(list)
	_primary_stats.get_parent().add_child(panel)
	entry.panel = panel
	entry.list = list

	if with_button:
		entry.button = _tm_make_tab_button(tab, index)
		if tab.dot != null:
			if entry.button.has_node("TMTabIcon"):
				entry.dot = _tm_make_dot(tab.dot, "corner")
			else:
				# Text tab: inside the corner it would cover the last letters, so it
				# sits on the border's top-right corner (see TMDot.follow).
				entry.dot = _tm_make_dot(tab.dot, "border")
			entry.button.add_child(entry.dot)
			if entry.dot.follow == null and not entry.button.has_node("TMTabIcon"):
				entry.dot.set_follow(entry.button, _tm_tab_scroll)

	_tm_entries.append(entry)


func _tm_entry_for_index(tab_index: int):
	for entry in _tm_entries:
		if entry.index == tab_index:
			return entry
	return null


func _tm_shown_entry():
	var entry = _tm_entry_for_index(focused_tab)
	if entry != null and entry.panel.visible:
		return entry
	return null


func _tm_button_count() -> int:
	var count := 0
	for entry in _tm_entries:
		if entry.button != null:
			count += 1
	return count


# Builds the tab's content the first time, refreshes it when it's dirty.
func _tm_ensure_content(entry: Dictionary) -> void:
	var tab: Dictionary = entry.tab
	if entry.built and not entry.dirty:
		return
	var refresh = tab.refresh
	if entry.built and refresh is FuncRef and refresh.is_valid():
		entry.dirty = false
		refresh.call_func(entry.list, _tm_player_index)
		return
	_tm_clear(entry.list)
	entry.built = true
	entry.dirty = false
	if tab.build is FuncRef and tab.build.is_valid():
		tab.build.call_func(entry.list, _tm_player_index)


func _tm_clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _tm_node_safe(text: String) -> String:
	for c in [".", ":", "@", "/", "\"", "%"]:
		text = text.replace(c, "_")
	return text


# --- Tab buttons -------------------------------------------------------------

func _tm_make_tab_button(tab: Dictionary, index: int) -> Button:
	# Copy the Secondary button so it keeps the game's button script, theme and
	# sounds; leave out signal connections (flag 1) so it doesn't switch to Secondary.
	var button: Button = _secondary_tab.duplicate(DUPLICATE_GROUPS | DUPLICATE_SCRIPTS)
	button.name = "TMTab_" + _tm_node_safe(tab.id)
	if "unique_name_in_owner" in button:
		button.unique_name_in_owner = false
	if button.has_meta("original_flat"):
		button.remove_meta("original_flat")
	button.icon = null
	button.hint_tooltip = ""   # engine tooltips use Godot's default theme (big, wrong font)

	var texture: Texture = tab.icon
	if texture != null:
		button.text = ""
		var region: Rect2 = tab.icon_region
		if region.has_no_area() == false:
			var atlas := AtlasTexture.new()
			atlas.atlas = texture
			atlas.region = region
			texture = atlas
		# Drawn as a child filling the button instead of Button.icon, which Godot
		# shrinks to fit inside the button's padding.
		var icon_rect := TextureRect.new()
		icon_rect.name = "TMTabIcon"
		icon_rect.texture = texture
		icon_rect.expand = true
		icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_rect.mouse_filter = MOUSE_FILTER_IGNORE
		icon_rect.anchor_right = 1.0
		icon_rect.anchor_bottom = 1.0
		icon_rect.margin_left = TM_TAB_ICON_PADDING
		icon_rect.margin_top = TM_TAB_ICON_PADDING
		icon_rect.margin_right = -TM_TAB_ICON_PADDING
		icon_rect.margin_bottom = -TM_TAB_ICON_PADDING
		button.add_child(icon_rect)
		button.rect_min_size = Vector2(TM_TAB_BUTTON_WIDTH, 0)
		button.size_flags_horizontal = SIZE_FILL   # fixed width, never stretched
		button.clip_text = false
	else:
		# No icon: a text tab, sized and fitted like Primary / Secondary by
		# _tm_fit_tab_labels(). (The copied Secondary button may already have a
		# fitted width / clip_text from an earlier fit.)
		button.text = tab.label
		button.rect_min_size = Vector2(0, 0)
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.clip_text = true

	_buttons_container.add_child(button)
	var _err = button.connect("pressed", self, "update_tab", [index])
	if texture != null:
		_tm_add_tooltip(button, tab.label)
	return button


# The game's tab row has fixed 150px / 180px buttons. Drop those fixed widths;
# _tm_fit_tab_labels() sizes them to their text once the row is laid out.
# clip_text: without it a Button never gets narrower than its text.
func _tm_prepare_tab_row() -> void:
	_tm_row_prepared = true
	if _tm_tab_row == null:
		_tm_build_tab_row()
	for entry in _tm_entries:   # text-tab dots hide outside the scrolling row
		if entry.dot != null and entry.dot.follow != null:
			entry.dot.clip = _tm_tab_scroll
	for button in [_primary_tab, _secondary_tab]:
		button.rect_min_size.x = 0
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.clip_text = true
	_tm_fit_width = -1.0   # number of tabs changed: fit again
	call_deferred("_tm_fit_tab_labels")


# Moves the game's tab row (HBoxContainer with Primary / Secondary) into a
# ScrollContainer between two arrows. The scroll bar is invisible; the arrows,
# the mouse wheel and focus (follow_focus) move the row.
func _tm_build_tab_row() -> void:
	var parent: Node = _buttons_container.get_parent()
	var index: int = _buttons_container.get_index()
	# remove_child() clears the owner, which also unregisters %Primary / %Secondary:
	# remember the owners and set them again after the move.
	var owners := {}
	for node in [_buttons_container] + _tm_descendants(_buttons_container):
		owners[node] = node.owner
	# Screens link focus to the tab buttons by node path (e.g. the level-up screen:
	# ".../VBoxContainer2/HBoxContainer/Primary"); those paths change with the move.
	var focus_links := _tm_find_focus_links(_buttons_container.get_children())
	parent.remove_child(_buttons_container)

	_tm_tab_row = HBoxContainer.new()
	_tm_tab_row.name = "TMTabRow"
	_tm_tab_row.size_flags_horizontal = SIZE_EXPAND_FILL
	_tm_tab_row.add_constant_override("separation", 2)

	_tm_tab_scroll = ScrollContainer.new()
	_tm_tab_scroll.name = "TMTabScroll"
	_tm_tab_scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	_tm_tab_scroll.scroll_vertical_enabled = false
	_tm_tab_scroll.set("follow_focus", true)
	_tm_tab_scroll.add_stylebox_override("bg", StyleBoxEmpty.new())
	var bar: ScrollBar = _tm_tab_scroll.get_h_scrollbar()
	for style_name in ["scroll", "scroll_focus", "grabber", "grabber_highlight", "grabber_pressed"]:
		bar.add_stylebox_override(style_name, StyleBoxEmpty.new())
	bar.modulate.a = 0.0
	var _e1 = bar.connect("value_changed", self, "_tm_on_tab_row_scrolled")

	for side in ["left", "right"]:
		var arrow := TextureButton.new()
		arrow.name = "TMRowArrow_" + side
		arrow.texture_normal = load(TM_ROW_ARROW_LEFT if side == "left" else TM_ROW_ARROW_RIGHT)
		arrow.expand = true
		arrow.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		arrow.rect_min_size = Vector2(TM_ROW_ARROW_WIDTH, 0)
		arrow.focus_mode = FOCUS_NONE   # L1/R1 and focus already scroll the row
		arrow.visible = false
		var _e2 = arrow.connect("pressed", self, "_tm_scroll_tabs", [-1 if side == "left" else 1])
		var dot = _tm_make_dot({})
		arrow.add_child(dot)
		_tm_row_arrows[side] = arrow
		_tm_row_dots[side] = dot

	_tm_tab_row.add_child(_tm_row_arrows.left)
	_tm_tab_row.add_child(_tm_tab_scroll)
	_tm_tab_row.add_child(_tm_row_arrows.right)
	parent.add_child(_tm_tab_row)
	parent.move_child(_tm_tab_row, index)
	_tm_tab_scroll.add_child(_buttons_container)
	_buttons_container.size_flags_horizontal = SIZE_EXPAND_FILL   # fills the row when everything fits

	for node in owners:
		if is_instance_valid(node) and owners[node] != null:
			node.owner = owners[node]
	for link in focus_links:
		var control: Control = link[0]
		if is_instance_valid(control) and is_instance_valid(link[2]):
			control.set_focus_neighbour(link[1], control.get_path_to(link[2]))
	var _e3 = _tm_tab_row.connect("resized", self, "_tm_fit_tab_labels")


# Every focus neighbour in the scene tree that points at one of `targets`:
# [[control, margin, target], ...]. Runs once per panel, when its row is built.
func _tm_find_focus_links(targets: Array) -> Array:
	var links := []
	var stack := [get_tree().root]
	while not stack.empty():
		var node: Node = stack.pop_back()
		if node is Control:
			for margin in [MARGIN_LEFT, MARGIN_TOP, MARGIN_RIGHT, MARGIN_BOTTOM]:
				var path: NodePath = node.get_focus_neighbour(margin)
				if path == NodePath(""):
					continue
				var target = node.get_node_or_null(path)
				if target != null and targets.has(target):
					links.append([node, margin, target])
		for child in node.get_children():
			stack.push_back(child)
	return links


func _tm_descendants(node: Node) -> Array:
	var result := []
	for child in node.get_children():
		result.append(child)
		result += _tm_descendants(child)
	return result


# Tab buttons in row order (Primary, Secondary, extra tabs).
func _tm_row_buttons() -> Array:
	var result := []
	for child in _buttons_container.get_children():
		if child is Button and child.visible:
			result.append(child)
	return result


# One arrow press: scroll so the next hidden tab on that side is fully visible.
func _tm_scroll_tabs(direction: int) -> void:
	if _tm_tab_scroll == null or not _tm_arrows_on:
		return
	var x: float = _tm_tab_scroll.scroll_horizontal
	var view: float = _tm_tab_scroll.rect_size.x
	var target: float = x
	var buttons := _tm_row_buttons()
	if direction > 0:
		for button in buttons:
			var right: float = button.rect_position.x + button.rect_size.x
			if right > x + view + 1.0:
				target = right - view
				break
	else:
		for i in range(buttons.size() - 1, -1, -1):
			var left: float = buttons[i].rect_position.x
			if left < x - 1.0:
				target = left
				break
	_tm_tab_scroll.scroll_horizontal = int(round(target))
	_tm_update_row_arrows()


# Keeps the selected tab in view (after L1/R1, a click, or a refit).
func _tm_scroll_to_selected() -> void:
	if _tm_tab_scroll == null or not is_instance_valid(_tm_tab_scroll):
		return
	if not _tm_arrows_on:
		_tm_tab_scroll.scroll_horizontal = 0
		return
	var button: Control = _primary_tab
	if focused_tab == Tab.SECONDARY:
		button = _secondary_tab
	else:
		var entry = _tm_entry_for_index(focused_tab)
		if entry != null and entry.button != null:
			button = entry.button
	var x: float = _tm_tab_scroll.scroll_horizontal
	var view: float = _tm_tab_scroll.rect_size.x
	var left: float = button.rect_position.x
	var right: float = left + button.rect_size.x
	if left < x:
		x = left
	elif right > x + view:
		x = right - view
	_tm_tab_scroll.scroll_horizontal = int(round(x))
	_tm_update_row_arrows()


func _tm_on_tab_row_scrolled(_value: float) -> void:
	_tm_update_row_arrows()


# Arrows only while the row doesn't fit; dimmed at the end they can't go past.
func _tm_update_row_arrows() -> void:
	if _tm_tab_scroll == null or not is_instance_valid(_tm_tab_scroll):
		return
	var x: float = _tm_tab_scroll.scroll_horizontal
	var max_x: float = max(0.0, _buttons_container.rect_size.x - _tm_tab_scroll.rect_size.x)
	var can_scroll := { left = x > 0.5, right = x < max_x - 0.5 }
	for side in ["left", "right"]:
		var arrow: TextureButton = _tm_row_arrows[side]
		arrow.visible = _tm_arrows_on
		arrow.disabled = not can_scroll[side]
		arrow.modulate.a = 1.0 if can_scroll[side] else TM_ROW_ARROW_DISABLED_ALPHA
	_tm_update_dots()


# --- Hover label of icon tabs ------------------------------------------------

func _tm_add_tooltip(button: Button, text: String) -> void:
	var tooltip := PanelContainer.new()
	tooltip.name = "TMTabTooltip"
	tooltip.mouse_filter = MOUSE_FILTER_IGNORE
	var style: StyleBox = _secondary_tab.get_stylebox("normal")
	if style != null:
		tooltip.add_stylebox_override("panel", style.duplicate())
	var label := Label.new()
	label.name = "Label"
	label.text = text
	label.mouse_filter = MOUSE_FILTER_IGNORE
	tooltip.add_child(label)
	tooltip.visible = false
	button.add_child(tooltip)
	tooltip.set_as_toplevel(true)   # not clipped by the scrolling tab row

	for signal_name in ["mouse_entered", "focus_entered"]:
		var _err = button.connect(signal_name, self, "_tm_show_tooltip", [button])
	for signal_name in ["mouse_exited", "focus_exited", "pressed", "hide"]:
		var _err = button.connect(signal_name, self, "_tm_hide_tooltip", [button])


func _tm_show_tooltip(button: Button) -> void:
	if not is_instance_valid(button):
		return
	var tooltip = button.get_node_or_null("TMTabTooltip")
	if tooltip == null:
		return
	var label: Label = tooltip.get_node("Label")
	# Same font and color as the Secondary button right now (incl. auto-fit).
	label.add_font_override("font", _secondary_tab.get_font("font"))
	label.add_color_override("font_color", _secondary_tab.get_color("font_color"))
	tooltip.visible = true
	tooltip.rect_size = tooltip.get_combined_minimum_size()
	# Below the tab, right-aligned with it, kept inside the stats panel.
	var pos: Vector2 = button.rect_global_position + Vector2(button.rect_size.x - tooltip.rect_size.x, button.rect_size.y + 6)
	pos.x = max(pos.x, rect_global_position.x)
	tooltip.rect_global_position = pos
	# Draw above the list that follows the tab row.
	VisualServer.canvas_item_set_z_index(tooltip.get_canvas_item(), 10)


func _tm_hide_tooltip(button: Button) -> void:
	if not is_instance_valid(button):
		return
	var tooltip = button.get_node_or_null("TMTabTooltip")
	if tooltip != null:
		tooltip.visible = false


# --- Auto-fit of the Primary / Secondary labels ------------------------------

# Fits the tab row into the panel:
# 1. Primary / Secondary keep the game's font if everything fits;
# 2. otherwise their font shrinks one point at a time, down to TM_TAB_MIN_FONT_SIZE;
# 3. if it still doesn't fit, the < > arrows appear and the row scrolls
#    (labels stay at that size, never clipped).
func _tm_fit_tab_labels() -> void:
	if not _tm_row_prepared or _tm_tab_row == null or not is_instance_valid(_tm_tab_row):
		return
	var width: float = _tm_tab_row.rect_size.x   # whole row, arrows included: doesn't change with them
	if width <= 0.0 or is_equal_approx(width, _tm_fit_width):
		return  # hidden / not laid out yet, or already fitted for this width
	_tm_fit_width = width

	# Text buttons (Primary, Secondary, text tabs) share one font; icon tabs are fixed.
	var buttons := [_primary_tab, _secondary_tab]
	var separation: float = _buttons_container.get_constant("separation")
	var fixed_width: float = separation   # gap between Primary and Secondary
	for entry in _tm_entries:
		if entry.button == null:
			continue
		fixed_width += separation
		if entry.button.has_node("TMTabIcon"):
			fixed_width += TM_TAB_BUTTON_WIDTH
		else:
			buttons.append(entry.button)
	var available: float = width - fixed_width

	if _tm_fit_base_font == null:
		_tm_fit_base_font = _primary_tab.get_font("font")
	var font: Font = _tm_fit_base_font
	if font == null:
		return

	if _tm_tab_labels_width(buttons, font) > available and font is DynamicFont:
		var scaled: DynamicFont = font.duplicate()
		while scaled.size > TM_TAB_MIN_FONT_SIZE and _tm_tab_labels_width(buttons, scaled) > available:
			scaled.size -= 1
		font = scaled

	for button in buttons:
		button.add_font_override("font", font)
		button.rect_min_size.x = _tm_tab_label_width(button, font)

	_tm_arrows_on = _tm_tab_labels_width(buttons, font) > available
	_tm_update_row_arrows()
	call_deferred("_tm_scroll_to_selected")   # after the row has been laid out again


func _tm_tab_labels_width(buttons: Array, font: Font) -> float:
	var total := 0.0
	for button in buttons:
		total += _tm_tab_label_width(button, font)
	return total


func _tm_tab_label_width(button: Button, font: Font) -> float:
	var padding: float = 0.0
	var style: StyleBox = button.get_stylebox("normal")
	if style != null:
		padding = style.get_minimum_size().x
	return ceil(font.get_string_size(tr(button.text)).x + padding + 2.0)


# --- Tabs --------------------------------------------------------------------

func update_tab(tab: int) -> void:
	var entry = _tm_entry_for_index(tab)
	_tm_rescue_focus(_tm_button_for_index(tab))
	if entry == null:
		_tm_hide_panels()
		.update_tab(tab)
		_tm_sync_seen()
		call_deferred("_tm_scroll_to_selected")
		return

	# Put the game (and any other mod extending this panel) into a known state
	# first, so their own content is hidden when ours is shown.
	.update_tab(Tab.PRIMARY)

	var focus_owner = get_focus_owner()
	if entry.button != null and focus_owner != null and focus_owner.get_parent() == _primary_stats:
		entry.button.grab_focus()

	focused_tab = tab
	_set_flat(_primary_tab, false)
	_set_flat(_secondary_tab, false)
	_general_stats.hide()
	_primary_stats.hide()
	_secondary_stats.hide()
	for other in _tm_entries:
		if other.button != null:
			_set_flat(other.button, other == entry)
		other.panel.visible = other == entry
	set_process(true)

	_tm_ensure_content(entry)
	set_focus_neighbours()
	_tm_sync_seen()
	call_deferred("_tm_scroll_to_selected")


# Solo screens use Godot's own focus. A focused control (e.g. a focusable row
# of a tab) whose panel gets hidden loses the focus and nothing has it any
# more: the d-pad then does nothing until the menu is closed and reopened.
# Move the focus to the tab button first, like the game does for its Primary
# stats (stats_container.gd › update_tab). Co-op moves focus with the
# FocusEmulator and is not affected.
func _tm_rescue_focus(button: Control) -> void:
	var focus_owner = get_focus_owner()
	if focus_owner == null or button == null or not button.is_visible_in_tree():
		return
	for entry in _tm_entries:
		if entry.panel.is_a_parent_of(focus_owner) and not entry.panel.is_a_parent_of(button):
			button.grab_focus()
			return


# Tab button of a tab index (PRIMARY, SECONDARY or one of ours), or null.
func _tm_button_for_index(tab: int) -> Control:
	if tab == Tab.PRIMARY:
		return _primary_tab
	if tab == Tab.SECONDARY:
		return _secondary_tab
	var entry = _tm_entry_for_index(tab)
	if entry == null:
		return null
	return entry.button


func _tm_hide_panels() -> void:
	for entry in _tm_entries:
		entry.panel.hide()
		if entry.button != null:
			_set_flat(entry.button, false)
	set_process(false)


func _input(event: InputEvent) -> void:
	# Tab order (left to right): PRIMARY, SECONDARY, then the extra tabs.
	# rtrigger moves right, ltrigger moves left, both wrap around.
	#
	# The base _input() runs right after this one (Godot 3 calls every script
	# level) and always does PRIMARY -> SECONDARY, anything else -> PRIMARY.
	# It can't be suppressed, so when its result differs from the tab we want,
	# we correct it with a deferred update_tab() once it has run.
	if event is InputEventMouseButton:
		_tm_handle_mouse_wheel(event)
		return
	if not show_buttons or _tm_button_count() == 0:
		return
	if not event is InputEventJoypadButton:
		return

	var step := 0
	if event.is_action_pressed("rtrigger"):
		step = 1
	elif event.is_action_pressed("ltrigger"):
		step = -1
	if step == 0:
		return

	var order := [Tab.PRIMARY, Tab.SECONDARY]
	for entry in _tm_entries:
		if entry.button != null:
			order.append(entry.index)
	var index: int = order.find(focused_tab)
	if index == -1:
		index = 0
	var target: int = order[(index + step + order.size()) % order.size()]
	var base_result: int = Tab.SECONDARY if focused_tab == Tab.PRIMARY else Tab.PRIMARY

	# The base _input() below switches to PRIMARY right away and hides our
	# panel: move the focus out of it first, onto the target's tab button.
	_tm_rescue_focus(_tm_button_for_index(target))

	if target != base_result:
		call_deferred("update_tab", target)


# Mouse wheel over the shown tab scrolls it (Shift + wheel: sideways).
# Done here instead of relying on the ScrollContainer's own GUI input: the
# co-op shop lays an empty full-size MarginContainer over each player's column
# (coop_shop_player_container.tscn › MarginContainer2), which takes every mouse
# event there, so the wheel never reaches the tab. The game scrolls its item
# descriptions from _input() for the same reason (item_description.gd).
# Handled only when the tab actually moved, so a tab already at its end lets
# the wheel through to whatever else wants it.
func _tm_handle_mouse_wheel(event: InputEventMouseButton) -> void:
	if not event.pressed:
		return
	var direction := 0
	if event.button_index == BUTTON_WHEEL_UP:
		direction = -1
	elif event.button_index == BUTTON_WHEEL_DOWN:
		direction = 1
	else:
		return

	var entry = _tm_shown_entry()
	if entry == null or not entry.panel.is_visible_in_tree():
		return
	var panel: ScrollContainer = entry.panel
	if not panel.get_global_rect().has_point(panel.get_global_mouse_position()):
		return

	var step := int(direction * TM_MOUSE_SCROLL_STEP)
	var moved := false
	if event.shift:
		var before_x: int = panel.scroll_horizontal
		panel.scroll_horizontal += step
		moved = panel.scroll_horizontal != before_x
	else:
		var before_y: int = panel.scroll_vertical
		panel.scroll_vertical += step
		moved = panel.scroll_vertical != before_y
	if moved:
		get_tree().set_input_as_handled()


func _process(delta: float) -> void:
	# Right stick scrolls the shown tab for gamepad players: up / down, and left /
	# right when the content is wider than the panel. The game's helper reads the
	# "rjoy_*" actions, applies the dead zone and handles the remapped device ids
	# (per player in co-op); polling a raw device/axis does not work.
	var entry = _tm_shown_entry()
	if entry == null or not entry.panel.is_visible_in_tree():
		return
	var stick: Vector2 = Utils.get_player_rjoy_vector(_tm_player_index)
	if stick == Vector2.ZERO:
		_tm_scroll_remainder = Vector2.ZERO
		return
	# scroll_vertical / scroll_horizontal are ints: keep the fractional part so
	# slow tilts still move. The container clamps both to the content.
	_tm_scroll_remainder += stick * TM_STICK_SCROLL_SPEED * delta
	var step_x := int(_tm_scroll_remainder.x)
	var step_y := int(_tm_scroll_remainder.y)
	if step_x != 0:
		entry.panel.scroll_horizontal += step_x
		_tm_scroll_remainder.x -= step_x
	if step_y != 0:
		entry.panel.scroll_vertical += step_y
		_tm_scroll_remainder.y -= step_y


func set_focus_neighbours() -> void:
	.set_focus_neighbours()
	if _tm_button_count() == 0:
		return
	var right = _secondary_tab.focus_neighbour_right
	var top = _secondary_tab.focus_neighbour_top
	var previous: Control = _secondary_tab
	for entry in _tm_entries:
		var button = entry.button
		if button == null:
			continue
		button.focus_neighbour_right = NodePath("")
		previous.focus_neighbour_right = previous.get_path_to(button)
		button.focus_neighbour_left = button.get_path_to(previous)
		button.focus_neighbour_top = top   # siblings of Secondary: same relative path
		previous = button
	if right != NodePath(""):
		previous.focus_neighbour_right = previous.get_path_to(_secondary_tab.get_node(right))


func update_player_stats(player_index: int) -> void:
	.update_player_stats(player_index)
	for page in _tm_pages:
		if is_instance_valid(page.panel):
			page.panel.update_player_stats(player_index)

	var player_changed: bool = player_index != _tm_player_index
	_tm_player_index = player_index
	if _tm_entries.empty():
		if player_changed:
			_tm_update_dots()
		return

	for entry in _tm_entries:
		entry.dirty = true
		if player_changed:
			entry.built = false   # rebuild from scratch for the other player
	var shown = _tm_shown_entry()
	if shown != null:
		_tm_ensure_content(shown)
	_tm_update_dots()
	_tm_sync_seen()


func _tm_on_refresh_requested(id: String, player_index: int) -> void:
	if player_index >= 0 and player_index != _tm_player_index:
		return
	for entry in _tm_entries:
		if entry.tab.id != id:
			continue
		entry.dirty = true
		if entry.panel.is_visible_in_tree():
			_tm_ensure_content(entry)


func _notification(what: int) -> void:
	# Also runs when a parent (screen, carousel page) is shown or hidden.
	if what == NOTIFICATION_VISIBILITY_CHANGED and _tm_registry != null:
		call_deferred("_tm_on_visibility_changed")


func _tm_on_visibility_changed() -> void:
	if not is_instance_valid(self) or not is_inside_tree():
		return
	var shown = _tm_shown_entry()
	if shown != null and shown.panel.is_visible_in_tree():
		_tm_ensure_content(shown)   # catches refreshes requested while hidden
	_tm_sync_seen()


# --- "New" dots --------------------------------------------------------------

# A tab counts as seen whenever its content is actually on screen: the owning
# mod's on_seen(player_index) is called (it then clears the dot with set_dot);
# tabs without on_seen get their dot cleared here.
func _tm_sync_seen() -> void:
	if _tm_registry == null or not is_instance_valid(self) or not is_inside_tree():
		return
	for entry in _tm_entries:
		var tab: Dictionary = entry.tab
		if tab.dot == null or not entry.panel.is_visible_in_tree():
			continue
		if not _tm_registry.get_dot(tab.id, _tm_player_index):
			continue
		var on_seen = tab.on_seen
		if on_seen is FuncRef and on_seen.is_valid():
			on_seen.call_func(_tm_player_index)
		else:
			_tm_registry.set_dot(tab.id, _tm_player_index, false)
	_tm_update_dots()


func _tm_on_dot_changed(_id: String, player_index: int) -> void:
	if player_index != _tm_player_index:
		return
	_tm_update_dots()
	call_deferred("_tm_sync_seen")


func _tm_update_dots() -> void:
	if _tm_registry == null:
		return
	for entry in _tm_entries:
		if entry.dot == null or not is_instance_valid(entry.dot):
			continue
		var unseen: bool = _tm_registry.get_dot(entry.tab.id, _tm_player_index)
		entry.dot_wanted = unseen and show_buttons and not entry.panel.is_visible_in_tree()
		if entry.dot.follow != null:
			entry.dot.wanted = entry.dot_wanted   # follow mode: its _process decides visible
		else:
			entry.dot.visible = entry.dot_wanted
	_tm_update_row_dots()

	# Co-op: dot on the carousel arrow that leads to a page with something new.
	if _tm_carousel == null or not is_instance_valid(_tm_carousel):
		return
	var current: int = _tm_carousel.index
	var pending := { left = null, right = null }
	for page in _tm_pages:
		if not is_instance_valid(page.page):
			continue
		var tab = _tm_registry.get_tab(page.id)
		if tab == null or tab.dot == null or not _tm_registry.get_dot(page.id, _tm_player_index):
			continue
		var page_index: int = page.page.get_index()
		if page_index > current and pending.right == null:
			pending.right = tab
		elif page_index < current and pending.left == null:
			pending.left = tab
	for side in ["left", "right"]:
		var dot = _tm_arrow_dots.get(side)
		if dot == null or not is_instance_valid(dot):
			continue
		dot.visible = pending[side] != null
		if pending[side] != null:
			dot.set_style(pending[side].dot, _tm_registry.DOT_DEFAULT_COLOR)


# Solo, scrolling row: a tab with a dot that is scrolled out of view lights up
# the arrow on its side.
func _tm_update_row_dots() -> void:
	if _tm_row_dots.empty():
		return
	var pending := { left = null, right = null }
	if _tm_arrows_on and _tm_tab_scroll != null and is_instance_valid(_tm_tab_scroll):
		var x: float = _tm_tab_scroll.scroll_horizontal
		var view: float = _tm_tab_scroll.rect_size.x
		# A tab counts as out of view as soon as part of it is hidden (its dot sits
		# in the top-right corner, often the hidden part). Each arrow shows the
		# nearest such tab on its side.
		for entry in _tm_entries:
			if entry.dot == null or not entry.get("dot_wanted", false):
				continue
			var button: Control = entry.button
			var left: float = button.rect_position.x
			var right: float = left + button.rect_size.x
			if left < x - 1.0:
				pending.left = entry.tab   # later = nearer: keep overwriting
			elif right > x + view + 1.0 and pending.right == null:
				pending.right = entry.tab
	for side in ["left", "right"]:
		var dot = _tm_row_dots[side]
		if not is_instance_valid(dot):
			continue
		dot.visible = pending[side] != null
		if pending[side] != null:
			dot.set_style(pending[side].dot, _tm_registry.DOT_DEFAULT_COLOR)


# placement:
#   "outside": on the parent's top-right corner, sticking out a little (carousel / row arrows)
#   "corner":  inside the top-right corner (icon tabs: the scrolling row clips anything outside)
#   "border":  on the button border's top-right corner (text tabs); set_follow() makes it top-level
#              so the scrolling row doesn't clip the half that sticks out
func _tm_make_dot(style: Dictionary, placement: String = "outside") -> Control:
	var dot = TMDot.new()
	dot.name = "TMDot"
	dot.mouse_filter = MOUSE_FILTER_IGNORE
	dot.anchor_left = 1.0
	dot.anchor_right = 1.0
	dot.anchor_top = 0.0
	dot.anchor_bottom = 0.0
	if placement == "corner":
		dot.margin_left = -TM_DOT_SIZE - 2
		dot.margin_right = -2
		dot.margin_top = 2
		dot.margin_bottom = TM_DOT_SIZE + 2
	elif placement == "border":
		dot.anchor_left = 0.0   # positioned by TMDot.set_follow() / _process()
		dot.anchor_right = 0.0
		dot.rect_size = Vector2(TM_DOT_SIZE, TM_DOT_SIZE)
	else:
		dot.margin_left = -TM_DOT_SIZE * 0.75
		dot.margin_right = TM_DOT_SIZE * 0.25
		dot.margin_top = -TM_DOT_SIZE * 0.25
		dot.margin_bottom = TM_DOT_SIZE * 0.75
	dot.set_style(style, _tm_registry.DOT_DEFAULT_COLOR)
	dot.visible = false
	return dot


# Round dot in the tab's color, or the tab's own texture.
class TMDot extends Control:
	var color := Color.red
	var texture: Texture = null
	# Follow mode (text tabs): top-level, kept on `follow`'s top-right border
	# corner every frame and hidden while that corner is outside `clip` (the
	# scrolling tab row). `wanted` replaces `visible` as the on/off switch.
	var follow: Control = null
	var clip: Control = null
	var wanted := false

	func set_follow(button: Control, clip_control: Control) -> void:
		follow = button
		clip = clip_control
		set_as_toplevel(true)
		rect_size = Vector2(TM_DOT_SIZE, TM_DOT_SIZE)
		set_process(true)

	func _process(_delta: float) -> void:
		if follow == null:
			set_process(false)
			return
		if not is_instance_valid(follow):
			visible = false
			return
		var corner: Vector2 = follow.rect_global_position + Vector2(follow.rect_size.x - TM_DOT_BORDER_INSET, TM_DOT_BORDER_INSET)
		rect_global_position = corner - rect_size / 2.0
		var on_screen := follow.is_visible_in_tree()
		if clip != null and is_instance_valid(clip):
			var left: float = clip.rect_global_position.x
			on_screen = on_screen and corner.x >= left and corner.x <= left + clip.rect_size.x
		visible = wanted and on_screen
		if visible:
			VisualServer.canvas_item_set_z_index(get_canvas_item(), 10)

	func set_style(style: Dictionary, default_color: Color) -> void:
		var c = style.get("color", default_color)
		color = Color(c) if typeof(c) == TYPE_STRING else c
		texture = style.get("texture")
		update()

	func _draw() -> void:
		if texture != null:
			draw_texture_rect(texture, Rect2(Vector2.ZERO, rect_size), false)
			return
		var center: Vector2 = rect_size / 2.0
		var radius: float = min(rect_size.x, rect_size.y) / 2.0
		draw_circle(center, radius, Color(0, 0, 0, 0.6))   # dark rim, readable on any background
		draw_circle(center, radius - 2.0, color)


# --- Co-op carousel pages ----------------------------------------------------

func _tm_find_carousel():
	var node = get_parent()
	while node != null:
		if node is Carousel:
			return node
		node = node.get_parent()
	return null


func _tm_attach_to_carousel() -> void:
	if _tm_registry == null:
		return
	var tabs := []
	for tab in _tm_registry.get_available_tabs():
		if tab.scope == _tm_registry.SCOPE_PLAYER or (tab.scope == _tm_registry.SCOPE_COOP_PAGE and RunData.is_coop_run):
			tabs.append(tab)
	if tabs.empty():
		return

	var carousel = _tm_find_carousel()
	if carousel == null or carousel.has_meta("tm_pages_added"):
		return
	var content: Node = carousel.get("_content")
	var headings: Node = carousel.get("_headings")
	if content == null or headings == null:
		return

	# The carousel page (direct child of Content) that holds this container.
	var my_page: Control = null
	for child in content.get_children():
		if child == self or child.is_a_parent_of(self):
			my_page = child
			break
	if my_page == null:
		return
	var page_index := my_page.get_index()
	if page_index >= headings.get_child_count():
		return
	carousel.set_meta("tm_pages_added", true)

	var insert_at := page_index + 1
	var uses_dots := false
	for tab in tabs:
		# Heading: copy of this page's heading label ("STATS").
		var heading: Control = headings.get_child(page_index).duplicate(DUPLICATE_GROUPS | DUPLICATE_SCRIPTS)
		heading.name = "TMHeading_" + _tm_node_safe(tab.id)
		if "unique_name_in_owner" in heading:
			heading.unique_name_in_owner = false
		heading.visible = false
		headings.add_child(heading)
		headings.move_child(heading, insert_at)

		# Page: same layout as this page, holding a StatsContainer that shows only this tab.
		var page := CenterContainer.new()
		page.name = "TMPage_" + _tm_node_safe(tab.id)
		for prop in TM_PAGE_COPY_PROPS:
			page.set(prop, my_page.get(prop))
		page.visible = false

		var panel = load(TM_STATS_SCENE).instance()
		panel.name = "TMStatsContainer"
		panel.set_meta(TM_PAGE_META, tab.id)
		panel.show_buttons = false
		panel.focused_tab = TM_FIRST_TAB
		panel.title = tab.title
		panel.min_height = min_height
		panel.rect_min_size = rect_min_size
		panel.theme = theme
		panel.self_modulate = self_modulate
		page.add_child(panel)

		content.add_child(page)
		content.move_child(page, insert_at)
		panel.update_player_stats(_tm_player_index)

		_tm_pages.append({ id = tab.id, page = page, panel = panel, heading = heading })
		if tab.dot != null:
			uses_dots = true
		insert_at += 1

	_tm_carousel = carousel
	if uses_dots:
		for side in ["left", "right"]:
			var dot := _tm_make_dot({})
			carousel.get("arrow_" + side).add_child(dot)
			_tm_arrow_dots[side] = dot
	if not carousel.is_connected("index_changed", self, "_tm_on_carousel_index_changed"):
		var _err = carousel.connect("index_changed", self, "_tm_on_carousel_index_changed")

	# Re-run the carousel's index setter: hides the new pages, updates the arrows.
	carousel.index = carousel.index
	_tm_update_dots()


func _tm_remove_pages() -> void:
	for page in _tm_pages:
		for node in [page.page, page.heading]:
			if node != null and is_instance_valid(node):
				node.get_parent().remove_child(node)
				node.queue_free()
	_tm_pages.clear()
	for side in _tm_arrow_dots:
		var dot = _tm_arrow_dots[side]
		if dot != null and is_instance_valid(dot):
			dot.get_parent().remove_child(dot)
			dot.queue_free()
	_tm_arrow_dots.clear()
	if _tm_carousel != null and is_instance_valid(_tm_carousel):
		_tm_carousel.remove_meta("tm_pages_added")
		_tm_carousel.index = _tm_carousel.index   # clamp to the remaining pages
	_tm_carousel = null


func _tm_on_carousel_index_changed(_index: int) -> void:
	for page in _tm_pages:
		if is_instance_valid(page.panel):
			page.panel.call_deferred("_tm_on_visibility_changed")
	call_deferred("_tm_update_dots")
