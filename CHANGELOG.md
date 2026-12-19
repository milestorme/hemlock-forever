# Hemlock Forever changelog

## 1.2.4 — 20 December 2026

### Fixed

- Retrying a timed-out purchase now orders only the outstanding amount. Manual buttons become usable again after a failed purchase.
- Vendor summaries show missing quantities and estimate costs from items received.
- Flash Powder Auto Buy now respects the gold confirmation limit, even when vendor runs are off. Hemlock rechecks prices and bag counts before completing a confirmed order.
- Crafting now accounts for recipes that produce multiple items and retries only the remaining shortfall after an interruption.
- Craft Only now explains when recipe data is unavailable. Delayed callbacks from an earlier run no longer advance the next one.
- Settings now populate when item names load late. The confirmation checkbox follows the active purchase dialog.

### Performance

- Combined bag updates within the same frame and reused inventory counts between minimap hovers.
- Reduced repeated recipe scans, merchant checks and diagnostic logging. Removed duplicate library loads.

## 1.2.3 — 17 December 2026

### Fixed

- Poison vendor buttons now appear even when merchant stock or item data loads late.
- Fixed the anchor error when right-clicking the minimap icon or a vendor button.
- Closing a merchant window now cancels pending automatic purchases for that visit. Repeated merchant updates no longer trigger duplicate orders.
- Loading buttons no longer resets hidden-button preferences.
- Fixed purchase tracking when supplies arrive in separate bag updates or a purchase cannot start.

### Performance

- Bag updates now check queued reagents instead of scanning the vendor’s entire inventory.

## Earlier releases

**1.2.2** — Fixed: hovering the minimap button could throw a Lua error instead of showing the
tooltip, if you had a threshold set on a plain reagent such as Flash Powder. Reported by
**Milestorme**.

**1.2.1** — Fixed: `/hemlock options` threw a Lua error. It asked the game to open its options
category by name, but this client wants the numeric id it assigned. Also tidied away an addon-wide
global named `frame`.

**1.2.0** — Vendor runs, per-poison craft prompts, a minimap button and a settings window of its
own. Plain reagents such as Flash Powder restocked as part of a run; `/hemlock goldcap` spending
limit.

**1.1.0** — Fixed the right-click amount menu, which could overwrite your amounts.

**1.0.0** — First WoW Forever release. Crafting rebuilt for the unified professions window; the
"scan your poisons" step is gone, since recipe data now loads with the Poisons window. Season of
Discovery–only poisons removed.

## Credits

Hemlock was created by **Antiarc** and maintained by **Grome**. WoW Forever port by **Hexx**, based
on Hemlock for SoD. All credit for the original design goes to the original authors.

---

## Earlier history (Hemlock for SoD)

Kept for the record. These releases were for Season of Discovery and Classic Era, not WoW Forever.

**1.1.9-sod** — Fixed a load error in the Blizzard options panel: `InterfaceOptions_AddCategory` was
removed on newer clients, now registers via the Settings API.

**1.1.8-sod** — Fixed a right-click dropdown error: Blizzard removed `GetMouseFocus()` on newer
clients, so LibDropdown now falls back to `GetMouseFoci()`.

**1.1.7-sod** — Fixed a buy-confirmation error on newer clients: Blizzard's reworked StaticPopup
removed the money frame, so the reagent cost is shown as text with coin icons instead. Removed a
deprecated XML backdrop from `HemlockFrame` that spammed an "Unrecognized XML attribute" warning on
merchant open.

**1.1.6-sod** — Fixed Occult Poison tracking: the button counts both Rank I and Rank II and crafts
the highest rank you know.

**1.1.5-sod** — Interface version for Classic Era 1.15.9. Added Season of Discovery poisons:
Sebacious, Numbing, Atrophic, Occult Poison I. Added a safety check so clicking a poison you have
not learned no longer throws an error.

**Classic update** — Migrated to Ace3 / LibDropdown, support for Classic, confirmation dialog,
alternative icons.
