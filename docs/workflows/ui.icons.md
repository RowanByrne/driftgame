---
name: Google icons
topic: ui/icons
version: 2.0.0
author: Byrned_
source: rocco/ui-icons
summary: Every icon from Google's free Material Symbols set, in one style and weight, turned into crisp white PNGs that tint to any colour in Roblox.
when: Adding or changing icons: buttons, menus, the HUD, currencies, settings, inventory slots, map markers
---

# Google icons

This adds to the UI workflow for icon work. Everything there still applies (sizes, contrast, `ScaleType.Fit`, one
style); where the two differ about icons, this one wins.

Icons come from Google's Material Symbols: thousands of clean, matching icons, free for anyone to use in any game,
paid or not (Apache License 2.0). Don't draw icons or make them with an image maker when a Material Symbol fits. Only
an icon that has to be the game's own (its currency, a character, a unique item) is made another way.

## The settings, decided once

Material Symbols come in three styles and several settings. Pick them once for the whole game and write them in
`docs/game/ART-DIRECTION.md` under an `Icons` heading, so every icon matches.

- **Style:** `rounded` (friendly, suits most Roblox games), `outlined` (clean, techy) or `sharp` (hard, serious).
  Start with `rounded` unless the art direction says otherwise.
- **Fill:** `fill1` (solid) reads much better at small sizes on busy game screens. Use solid. Outline-only is for a
  very calm, flat UI.
- **Weight:** `500`. Heavier than the default, so icons hold up on phones. Allowed: 100 to 700, in hundreds.
- **Grade:** the default (0). Leave it.
- **Optical size:** `48px`, the largest, because the PNGs are made big and scaled down.

Show the user three or four icons the game needs in the chosen settings (with `rocco say --image`) before making the
rest, and change the settings if they ask. Record the final choice.

## Finding the right icon

- **Browse and search** at https://fonts.google.com/icons (pick "Material Symbols"). Each icon has a name in
  snake_case: `home`, `shopping_cart`, `settings`, `military_tech`, `bolt`.
- **Every name, as a list:** `MaterialSymbolsRounded[FILL,GRAD,opsz,wght].codepoints` in the `variablefont` folder of
  https://github.com/google/material-design-icons (one name per line, before the space). Search it rather than
  guessing.
- **List every icon the game needs** in `docs/game/UI-INVENTORY.md` first: what it stands for, where it shows, and
  the Material Symbol name chosen. Get them as one batch.

## Downloading

Each icon is an SVG file on GitHub, at this address (one line):

`https://raw.githubusercontent.com/google/material-design-icons/master/symbols/web/<name>/materialsymbols<style>/<name>_<settings>_48px.svg`

- `<style>` is `rounded`, `outlined` or `sharp`.
- `<settings>` is the weight, then the fill, joined: `wght500fill1`. At the default weight (400) leave the weight out:
  `fill1`. With no fill and the default weight there's no settings part at all: `home_48px.svg`.
- Example: `.../symbols/web/home/materialsymbolsrounded/home_wght500fill1_48px.svg`
- A name that doesn't exist answers "404". Check the list rather than guess another.

## Turning them into PNGs

Roblox needs PNG pictures, not SVG. Make every icon **white, on a transparent background, 256 by 256 pixels**. White
matters: Roblox tints an image with `ImageColor3`, which can colour a white icon anything but leaves a black one black.

1. In a working folder outside the repo (the game's `.rocco\media\` folder, from `rocco media`), set up the converter
   once: `npm init -y` then `npm install @resvg/resvg-js`. It installs a package, so the user is asked first.
2. A small Node script there, for each icon: fetch the SVG, add `fill="#FFFFFF"` to its opening `<svg` tag, render it
   with `new Resvg(svg, { fitTo: { mode: 'width', value: 256 } }).render().asPng()`, and save it.
3. Save the PNGs into `assets/icons/` in the repo, named for what they stand for (`settings.png`, `shop.png`,
   `coin-boost.png`), never for the Material name. Keep a line per icon in `UI-INVENTORY.md` with its Material name
   and settings, so any one can be made again.
4. Look at a few of them (`rocco say --image`) before going on.

## Getting them into the game

- **Each picture is uploaded to the user's Roblox account first.** Agents never get the Roblox key: if the Studio MCP
  can upload images in this game, use it; otherwise ask the user (with `rocco ask`) to bulk-import `assets/icons/` in
  Studio's Asset Manager and paste back the list of asset IDs.
- **Keep the IDs in one place:** an `Icons` table in `Shared/Config`, by the same names as the files. Screens ask for
  `Icons.settings`, never a raw `rbxassetid` written into a screen.
- **Colour them in the game:** `ImageColor3` on the `ImageLabel` or `ImageButton`, from the UI palette in
  `ART-DIRECTION.md`. One white file serves every colour and state (normal, hover, disabled).
- **Size them** at 24 to 48 pixels on screen (bigger for touch buttons on phones), with `ScaleType.Fit`.
- **An icon that isn't uploaded yet** shows a plain placeholder of the right size, so screens can be built meanwhile.

## Credit

The licence doesn't require credit inside the game. Keep a line in `docs/game/ART-DIRECTION.md` saying the icons are
Google's Material Symbols under the Apache License 2.0, so anyone working on the game knows where they came from.

## Done when

- Every icon in `UI-INVENTORY.md` is a Material Symbol in the recorded style, fill and weight (or listed as the
  game's own), saved white at 256 px in `assets/icons/`.
- Every icon reads at 24 px over bright, dark and busy backgrounds, tinted with `ImageColor3`.
- No screen holds a raw image ID.
