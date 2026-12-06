# Changelog

## [1.0.4] - 2026-12-06 – Fix: Controller focus lost when switching tabs

### Fixed
- Solo: with a focusable row of a mod tab selected (d-pad), switching tabs
  with R1 / L1 lost the focus and the menu no longer reacted to the
  controller until it was closed and reopened. The focus now moves to the new
  tab's button, like the game does for its Primary stats.

### Changed
- `register_tab`: `dot = true / false` handled without a ternary (no
  `warning-ignore` needed).

## [1.0.3] - 2026-12-06 – Fix: Mouse wheel in the co-op shop, game 1.2.0.6

### Changed
- Checked against game 1.2.0.6 and supports it.
- `compatible_game_version`: added 1.2.0.5 and 1.2.0.6.

### Fixed
- Co-op shop: the mouse wheel didn't scroll a tab's carousel page
  (Shift + wheel: sideways).

## [1.0.2] - 2026-11-28 – Fix: Co-op tabs in the pause menu

### Fixed
- `SCOPE_COOP_PAGE` tabs were missing from the co-op pause menu: it shows the
  stats with tab buttons (and a player selector) instead of a carousel, and
  tab buttons were only made for `SCOPE_PLAYER` tabs. In co-op they now get a
  tab button there too.

## [1.0.1] - 2026-11-27 – Fix: Stats panel keeps its width

### Changed
- Tab content wider than the stats panel no longer widens the panel. Before,
  such a tab made the whole panel grow while it was shown (squeezing the shop
  next to it, and the tab row's `<` `>` arrows came and went when switching
  tabs). The panel now keeps the game's width; wider content gets a
  horizontal scroll bar instead.
- Right stick scrolls left / right too (only does something when the content
  is wider than the panel). Shift + mouse wheel scrolls sideways.
- README: new "Content width" section for tab authors.

## [1.0.0] - 2026-11-24 – First release
- Registry in `mod_main.gd` (`/root/ModLoader/GriEd-TabManager`):
  `register_tab`, `unregister_tab`, `set_dot`, `get_dot`, `request_refresh`.
- Solo: tab buttons after Primary / Secondary (icon or text), hover label,
  auto-fit of the Primary / Secondary labels, L1/R1 cycling, right-stick scrolling.
- Co-op: one carousel page per tab after Secondary in every player's panel;
  `SCOPE_COOP_PAGE` tabs only in co-op.
- Optional "new" dot per tab and player (custom color or texture), also on the
  carousel arrows in co-op.
- Open panels rebuild their extra tabs when a tab is registered or removed.
- Tab row never gets wider than the panel: smaller Primary / Secondary font
  first, then `<` `>` scroll arrows (selected tab always in view; dots of tabs
  scrolled out of view show on the arrows).
