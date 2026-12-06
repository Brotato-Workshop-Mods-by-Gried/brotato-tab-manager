# Tab Manager (GriEd-TabManager)

Base mod for extra tabs in Brotato's stats panel (shop, level-up screen, pause
menu, end of run). It adds nothing visible on its own: other mods register
their tabs through it, so several mods can add tabs without fighting over the
stats panel.

- Game 1.2.0.4 – 1.2.0.6, ModLoader 6.3.0
- Solo: one tab button per tab after **Primary / Secondary**, with icon,
  hover label, auto-fitted Primary/Secondary labels, L1/R1 cycling and
  right-stick scrolling.
- Co-op: the game shows Primary / Secondary as carousel pages; each tab becomes
  an extra page after Secondary, in every player's panel.
- Optional "new" dot per tab and player (on the tab button, and on the
  carousel arrow in co-op).

## Using it from another mod

In `manifest.json`, list `GriEd-TabManager` under `dependencies` (tab is
required) or under `extra.godot.optional_dependencies` (tab is extra).
ModLoader then loads Tab Manager first.

Register from your `mod_main.gd`'s **`_ready()`**, not `_init()`: ModLoader
creates a `mod_main` with `new()` before adding it to the tree, so
`get_node` doesn't work in `_init()` yet.

```gdscript
func _ready() -> void:
	var tab_manager = get_node_or_null("/root/ModLoader/GriEd-TabManager")
	if tab_manager == null:
		return  # optional dependency not installed

	tab_manager.register_tab({
		id = "GriEd-MyMod",                    # unique; use your mod ID
		label = "My Tab",                      # hover label / text tab (translation key allowed)
		title = "MY TAB",                      # optional, page title in co-op (default: label)
		icon = load("res://mods-unpacked/GriEd-MyMod/icon.png"),  # optional; Texture or path
		icon_region = Rect2(),                 # optional atlas crop of the icon
		scope = tab_manager.SCOPE_PLAYER,      # see Scopes
		order = 20,                            # lower = further left
		build = funcref(self, "_build"),       # required
		refresh = funcref(self, "_refresh"),   # optional
		is_available = funcref(self, "_is_available"),  # optional
		dot = { color = Color("39c25b") },     # optional; leave out = no dot
		on_seen = funcref(self, "_on_seen"),   # optional
	})


# container: empty VBoxContainer inside a ScrollContainer (right stick scrolls it).
# Keep the content within the panel's width (wrap text, see "Content width").
func _build(container: VBoxContainer, player_index: int) -> void:
	var label := Label.new()
	label.text = "Hello player %d" % (player_index + 1)
	container.add_child(label)
```

| Field | Meaning |
|---|---|
| `build(container, player_index)` | Fills the tab. Called the first time the tab is shown, and again (after the container is emptied) when the panel switches to another player. |
| `refresh(container, player_index)` | Called instead of `build` when the content is out of date (the game updated the stats, or you called `request_refresh`). Without `refresh`, the container is emptied and `build` runs again. Only runs while the tab is on screen; otherwise it waits until it is shown. |
| `is_available()` → bool | Checked when a panel is created, e.g. for DLC checks. `false` = no tab in that panel. |
| `icon` | Without an icon the tab is a text button showing `label`. |
| `dot` | `{ color = Color(...) }`, `{ texture = Texture or path }`, `{}` or `true` for the default red dot. |
| `on_seen(player_index)` | Called while the tab is on screen and its dot is set. Clear the dot there (`set_dot(id, player_index, false)`). Without `on_seen`, Tab Manager clears the dot itself. |

### Content width

The stats panel keeps the game's width whatever a tab contains. Content that
fits fills the width; content that is wider gets a horizontal scroll bar
(right stick left / right, Shift + mouse wheel) instead of widening the panel.
Treat that as a safety net, not a layout: lay out your tab for the panel's
width. A `Label` never gets narrower than its text unless `autowrap = true`;
a `RichTextLabel` with `fit_content_height = true` wraps on its own.

### Scopes

| Scope | Solo | Co-op |
|---|---|---|
| `SCOPE_PLAYER` | tab button | page in each player's carousel, with that player's data |
| `SCOPE_COOP_PAGE` | not shown | page in each player's carousel, for team values (`player_index` is the carousel's player). Co-op screens that show tab buttons instead of a carousel (the pause menu) get a tab button (`player_index` = the player shown there) |

### Other calls

```gdscript
tab_manager.set_dot(id, player_index, true)     # ignored for tabs without `dot`
tab_manager.get_dot(id, player_index)
tab_manager.request_refresh(id, player_index)   # player_index -1 = all players
tab_manager.unregister_tab(id)
tab_manager.has_tab(id)
```

Signals: `tab_registered(id)`, `tab_unregistered(id)`, `dot_changed(id, player_index)`,
`refresh_requested(id, player_index)`.

Registering or removing a tab while a stats panel is open rebuilds that
panel's extra tabs (and co-op pages) on the next frame.

The tab row never gets wider than the panel. Primary / Secondary first shrink
their font (down to 16); if the tabs still don't fit, `<` `>` arrows appear and
the row scrolls (arrows, mouse wheel, and it follows focus / L1-R1). A tab with
a "new" dot that is scrolled out of view shows the dot on the arrow instead.
Panels that never get an extra tab keep the game's row untouched.

Tab content may contain focusable controls (e.g. rows a gamepad moves
through). When the tab is switched with R1 / L1 while one of them has the
focus, Tab Manager moves the focus to the new tab's button first, like the
game does for its Primary stats, so the controller keeps working in solo.

## Notes

- Everything the mod adds is prefixed `tm_` / `TM_`.
- Extra tabs use tab numbers from 100 up, far above the game's `Tab` enum
  (0, 1), so they don't collide with tabs other mods may add on their own.
- No save data: tabs are UI only; each mod saves its own state.
- Mods that add their own tab buttons to the stats panel without Tab Manager
  are not supported: both change the RB / LB (R1 / L1) tab cycling.
