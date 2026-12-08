# UI

Read this before building or changing any screen, HUD element or menu.

Readability on every screen size comes first. A beautiful screen that's hard to read or use on a phone is unfinished. When goals compete: working behaviour, readability and input access first; then hierarchy and consistency; then decoration.

## The look first, then components, then screens

A game's finished UI is made in this order. Each step is the user's to approve before the next.

1. **A concept sheet sets the look.** One picture of the game's whole UI style, side by side: its buttons in each variant and state, a panel and a popup, tabs, a currency counter, a bar, a toggle, a row of icons, the text styles, the colours. Show the user a few that really differ, made with the image maker, never drawn by hand. The one they pick is the look: record it in `docs/game/ART-DIRECTION.md` under "UI" (colours with their names, shapes, outlines, type, what they like and don't), with the picture as the approved reference.
2. **The sheet gives the component list.** List the components the game needs in `docs/game/UI-INVENTORY.md` under "Components": few, with variants, small enough to cover the whole game. Keep it current: a screen that needs a new component adds it there first.
3. **Components are built once.** Each component on the list, with its variants and states and its art, before any finished screen. Every screen is made of them.
4. **Then screens,** one at a time, out of those components, each on every supported layout.

- **If those two docs already hold a look and a list, follow them.** The parts marked `ui-lab` were settled by the user in Rocco's UI Lab: don't redo them, and keep them current when your work changes them.
- **Before the look is set, UI is plain:** flat panels, plain buttons, native text, colours and fonts from one theme module. In a prototype its job is to work out what each screen shows and where things go, which is cheap to change while there's no art.
- **A restyle never changes what a screen does:** same data, remotes, inputs, and the instance names and attributes other code relies on.
- **The rules below apply at every stage.**

## Building screens

- **Build UI in code:** one ScreenGui per feature, `ResetOnSpawn = false`, `IgnoreGuiInset = true`, `ZIndexBehavior = Sibling`.
- **Split the view from the logic.** A view builds the screen and draws it from a plain table of data. It never touches remotes or saved data, and its buttons only fire signals. Its controller feeds it data and acts on the signals. Then any state can be shown with sample data, without playing to it.
- **Few components, with variants.** One button with sizes and styles (primary, secondary, destructive), not eight buttons. Add a variant before adding a component. Fix a recurring problem in the shared component, not screen by screen.
- **Colours come from named tokens** (`Text.Primary`, `Surface.Primary`, `Action.Primary`, `Error`, `Disabled`), never raw values in a screen.
- **Each component shows its state as an attribute** (`State = "Pending"`), so tests read it instead of guessing from colours.
- **A button that waits on the server shows it** and ignores input meanwhile. Make it wide enough for its longest caption, so a state change never reflows its row.
- **Layering:** one module holds the order every ScreenGui takes its `DisplayOrder` from: HUD, menus, dialog backdrops, dialogs, tooltips, loading screen. Decoration never takes input (`Active = false`). A hidden screen leaves no invisible blocker or live handler behind.
- **Motion:** transitions of about 160 ms that can be interrupted. Rapid clicks always end in the same state.

## A layout per device

Each device gets a layout that suits it, never a scaled copy of another. A phone HUD and a PC HUD can differ completely in what shows and where.

- **Decide the supported layouts with the first screens:** PC, tablet, phone landscape, and phone portrait and console if the game supports them. Record them in `UI-INVENTORY.md`.
- **Build each screen in every supported layout from its first version** and show the user each one. Never "PC now, phone later".
- **Choose the layout from the input type and the measured screen,** not a guess at the device, and switch live when the screen rotates or resizes.
- **Same components and data in every layout.** Only position, size, grouping and visibility change. Keep a screen's per-layout placement together in one place in its code.
- **Reflow, don't shrink.** Reflow columns, drop secondary detail, scroll long content. Never scale the PC screen down for phones.
- **Phones get a minimal HUD.** Decide what shows in each gameplay state, and cover as little as possible. As a start: under 15% of the screen while playing, 25% while a temporary card shows.

## Safe areas and touch controls

- **Measure the space first:** what's left after device safe areas (notches, rounded corners, the home bar), Roblox's top bar, and the on-screen controls.
- **Keep essential content and every button inside the safe area.** Backgrounds may run to the screen edge.
- **Keep Roblox's touch controls clear.** The thumbstick zone is roughly the left 40% of the bottom two-thirds in landscape (the bottom 40% in portrait), and the jump button sits near the bottom-right corner. Nothing tappable goes there: a tap moves the character instead. If a moment needs the space, hide them with `GuiService.TouchControlsEnabled` and put them back however the moment ends.
- **Console:** keep content inside the TV-safe area, and size for viewing from across a room.

## Text

- **Sizes:** body and button text around 18 to 20 px, secondary text around 16. Essential text is never below 16 px on screen in the smallest layout, after any scaling. 14 px only for text a player can do without.
- **Never shrink text to make it fit.** Wrap, widen, reflow or scroll. Never cut off a cost, quantity, action, error or objective.
- **`TextScaled` only with a `UITextSizeConstraint`,** never across the board.
- **Contrast:** at least 4.5:1 for text and 3:1 for meaningful outlines and icons, measured on the real background. Large text (24 px and up, or 19 px and up in bold) needs 3:1. A disabled control may be fainter, as long as it's plainly disabled.
- **Text over moving gameplay** gets a backing solid enough to read on bright, dark and busy scenes. An outline alone isn't enough.
- **Text stays native.** Changing text and numbers are never baked into images.
- **Leave room.** Translated text runs 30 to 50% longer, and players can raise their text size in Roblox's settings.
- **Build sentences from one whole string with placeholders,** never glued from pieces.

## Touch targets and input

- **Targets:** at least 44 x 44 px on screen, 48 x 48 for touch. Small art can sit inside a bigger target.
- **Hover is never required.** Everything works with touch, keyboard and mouse, and gamepad.
- **Gamepad focus** is obvious, moves logically, and returns somewhere sensible when a dialog closes.
- **Always a visible way to close or go back.** Long lists and dialogs scroll with their main actions still reachable.
- **Input hints follow the input the player is using** (`UserInputService.PreferredInput`) and change when they switch.
- **States show in more than colour:** hover, focus, selection, error and disabled each get a border, mark, icon or label too.
- **Respect the player's Roblox settings:** reduced motion (`GuiService.ReducedMotionEnabled`: drop tweens, shake and flashes) and preferred transparency. They can change mid-session.

## Images

- **Don't stretch art out of shape.** Resizing may change an image's aspect by at most 20%. Past that, make an image for the new shape.
- **Stay away from 9-slice.** A painted button or panel is one whole image made in its own shape, or better, drawn by Roblox itself (a fill, rounded corners, an outline, a gradient). Slice an image (`ScaleType.Slice`) only when the user asks for it, or when the look keeps its detail in the corners with plain sides between them: sliced images rarely join neatly.
- **Icons** read at their real size, usually 24 to 36 px, with `ScaleType.Fit`, and share one style and line weight.
- **Keep the area under text calm.** Detail goes at the edges.
- **Show a plain fill until an image has loaded.**

## Measure, don't eyeball

A screen is proved by numbers at real sizes, then a few screenshots (`TESTING.md`).

| Layout | Check at | Risks |
|---|---|---|
| Phone landscape | 640 x 360, 844 x 390 | Short height, notches, touch controls, tiny text |
| Phone portrait, if supported | 360 x 640, 390 x 844 | Column reflow, scrolling |
| Tablet | 1024 x 768 | In-between layouts, stretching |
| PC | 1280 x 720, 1920 x 1080 | Density, spacing |
| Ultrawide | 2560 x 1080 | Stretched panels, actions far apart |
| Console, if supported | Its resolution and TV-safe area | Distance, focus |

- **Use Studio's device emulator at actual resolution,** and record the viewport it really gave: a phone's usable screen is smaller than its advertised size. A preview shrunk to fit proves nothing about real-size readability.
- **Measure in a playtest, at each size:** every visible label's text fits (`TextFits`) and its size on screen; every button's `AbsoluteSize` against the target minimum; every piece inside the safe area; no overlaps between pieces or with the touch control zones.
- **Stress the content:** long names, large numbers, empty and full lists, loading, errors, unavailable actions.
- **Lifecycle:** open and close it ten times quickly (exactly one of everything afterwards), rotate and resize it while open, respawn.
- **Screenshots last,** over bright, dark and busy scenes. Numbers passing isn't the same as looking right, and a screenshot isn't proof it works: check both.
- **If a supported size fails, fix the layout.** Don't quietly drop the device.
- **Say what couldn't be checked:** usually real phones and controllers, real notches, and speed on low-end devices.
