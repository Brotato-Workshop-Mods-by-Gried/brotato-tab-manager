# Changelog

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
