# Experience settings

Everything that exists only on the Creator Dashboard, written down so nobody has to go looking. The user changes the dashboard, or asks the agent to in the browser; whoever makes a change records it here, with the date. Configs are in `CONFIGS.md`, and the game page and events in `GAME-PAGE.md` and `CALENDAR.md`. Replace each prompt with the answer.

## Experience

| | |
|---|---|
| Experience (universe) id | (also in `docs/game/PROJECT.md`) |
| Owner | > The user's account or a group, and since when |
| Dashboard | > The link to the experience's Creator Dashboard |
| Collaborators | > Who else can edit, and their role |

## Places

> Every place in the experience: the start place, and any others players teleport to.

| Place | Id | What it is |
|---|---|---|
| | | |

## Passes and products

> Every game pass and developer product: what the code calls it, its id and price, whether it's on sale. The design behind each is in `docs/game/MONETIZATION.md`.

| Offer | Pass or product | Id | Price (Robux) | Image | On sale |
|---|---|---|---|---|---|
| | | | | | |

## Badges

| Badge | Id | Awarded for |
|---|---|---|
| | | |

## Settings

> The dashboard settings that matter to the game, and why each is set that way.

| Setting | Value | Why |
|---|---|---|
| Audience (who can play) | | |
| Voice chat and camera | | |
| Allow HTTP requests | | |
| Studio access to API services | | Tests stay in memory mode either way (docs/old/workflow/LAUNCH.md "Player data") |
| Genre and subgenre | | |

## Multiplayer

> How players share servers: the settings that decide it, and the design reason for each. What players do together is in `docs/game/GDD.md` "Social".

| | Setting | Why |
|---|---|---|
| Players per server | | |
| Server fill | > Roblox optimized, maximum, or customized with slots kept for friends | |
| Playing alone | > How a session works with nobody else around | |
| Joining friends | > Following friends in, and invite prompts | |
| Private servers | > Free, a price in Robux, or off | |
| Other places and teleports | > Places players move between, reserved servers, matchmaking | |
| Across servers | > Anything shared between servers: global leaderboards, cross-server messages, shared events | |

## Questionnaire

> When the maturity and compliance questionnaire was last submitted, the resulting label, and the answers that need re-checking after content changes (such as paid random items).

## Platform risks

> This game's position on each area in docs/old/workflow/PLATFORM-RISKS.md, and when it was last checked against Roblox's current rules. Grey areas name the decision in `docs/game/DECISIONS.md`.

| Area | Our position | Last checked |
|---|---|---|
| Maturity label and audience | | |
| Paid random items and trading | | |
| Copyright and trademarks | | |
| Uploads and account moderation | | |
| Text, chat and links | | |
| Engagement incentives | | |
| Player data | | |

## Data deletion

> The right-to-be-forgotten deletion templates, one per data store in `docs/game/CONTRACTS.md` "Stores".

| Data store | Kind | Key pattern | Template created |
|---|---|---|---|
| | | | |

## Configs

> Every Roblox config key the game reads (docs/old/workflow/CONFIGS.md): its default in code, its live value, and when it last changed. The full history of changes is on the Configs page's History.

| Key | Type | Default in code | Live value | Controls | Applies | Changed |
|---|---|---|---|---|---|---|
| | | | | | At once / next round / next join | |

## Custom dashboards

> The analytics dashboards made for this game (docs/old/workflow/DASHBOARDS.md "Custom dashboards").

| Dashboard | What it shows | Pinned |
|---|---|---|
| | | |

## Alerts

> The alerts set up for this game (docs/old/workflow/DASHBOARDS.md "Alerts").

| Alert | Trigger | Sends to |
|---|---|---|
| | | |

## Asset permissions

> The last permissions check of every asset the game uses (docs/old/workflow/ART-PIPELINE.md "Ownership and permissions"): when, how many passed, and any grants that were needed.
