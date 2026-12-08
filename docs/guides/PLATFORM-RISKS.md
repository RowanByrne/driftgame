# Platform risks

Read this at the pitch, when writing a feature spec, before building anything for sale, and before every publish.

These are the big ways a game gets into trouble with Roblox. Breaking them can cost the game its audience, its listing or its revenue, and can put the owner's account at risk.

Roblox changes these rules often, and what an AI agent remembers lags behind them. Treat everything here as a prompt to check Roblox's current docs (listed at the end), not as the rule itself. When something is unclear or close to a line, flag it to the user: how much risk to take is their call, recorded in `docs/game/DECISIONS.md`.

## Content maturity

- Roblox rates every game from a maturity questionnaire in the game's settings on the Creator Dashboard. The label decides which accounts can see the game.
- **Answer for the most mature thing a player can run into,** not the typical session. It covers areas such as violence, blood, fear, crude humour, paid random items, social features and free-form creation.
- **What tends to raise the label:** realistic blood or strong violence, strong language, alcohol, romantic themes, social hangouts, and free-form drawing or writing by players. Playable gambling isn't allowed at all.
- **Take it again whenever content changes** what an answer would be, before the publish that ships it.
- **Never leave a game unrated.** An unrated game can't be played by the public.
- Note the label and the answers that could change in `docs/game/PROJECT.md`.

## Audience

- Roblox sorts accounts into age groups, and younger groups see fewer games and have chat limited or off. Design the first-time experience, text and social features for the youngest group the label lets in.
- **Reaching younger players can take extra steps** by the owner, such as identity verification or a review. Check the audience settings early in Launch.
- **Voice chat and camera features:** review them against the audience before turning them on.
- **Romance and dating features** are against Roblox's rules.

## Paid random items

A paid random item is anything bought with Robux, or with a currency Robux can buy, that gives a random result: crates, capsules and gacha pulls, upgrade rolls that can fail, combining items into a random result, and anything paid that changes the odds (luck boosts, pity).

- **Show the odds before every purchase,** as percentages that add up to exactly 100%, for every outcome, for the player's current state.
- **Respect regional rules.** Where a player's policy restricts paid random items (`PolicyService`), they can't buy them. Offer a guaranteed purchase or another way to play instead.
- **Trading:** players whose policy doesn't allow paid item trading can't trade the results.
- **The questionnaire says yes** to paid random items for as long as the game has any.
- **Grey areas,** such as a paid item that changes drop odds without being a roll: write the game's position in `docs/game/MONETIZATION.md`, and consider showing the odds anyway.

## Purchases

- **Grant every purchase exactly once,** and only after it's saved (`CODING.md` "Server rules").
- **Show prices from `MarketplaceService`,** never a number in code: Roblox can set a different price per region.
- **Never send players off Roblox to buy,** and never sell Robux or anything redeemable outside the game.
- **Be honest about what's sold:** the name, description and image match what the player gets, and nothing is sold that's been retired.
- **No purchase prompt appears on its own** at moments `MONETIZATION.md` rules out, such as the first minutes or straight after a loss.
- **Subscriptions:** the same benefits on every device, honoured for the whole term, with no extra tasks to unlock them. Roblox limits how often their price may change.
- **Rewarded ads:** only for games and players that meet Roblox's requirements. The reward is never Robux and never random, and progress never depends on watching one.
- **Trading and gifting bought items** has extra rules where regional prices differ. Check before building it.
- **How Roblox pays creators** (payouts for engagement, subscriptions, ads) changes often. Read the current docs before designing the game around a payout.
- The agent never spends Robux. The user sets every price.

## Copyright and trademarks

- **No one else's names, characters, music or logos:** not in the game, its name, description, icon or thumbnails. "Inspired by <another game>" on the game page is a risk too.
- **Original art only.** References guide the style; never copy them. Never ask an image tool for a protected character, brand or logo.
- **Outside assets:** only ones whose license allows use in a commercial game. Many free sound and music libraries exclude games or commercial use, so read the license page before the first use. Record each one's source and license in `docs/game/ART-DIRECTION.md` or `docs/game/AUDIO.md`, and show any credit it requires in the game.
- **Takedowns:** a rights holder can have an asset removed, which breaks whatever uses it, and repeat infringement counts against the owner's account. If one arrives, replace the asset and tell the user.

## Moderation

- **Every upload is moderated:** images, audio, meshes, text. A rejected upload can bring a warning or a ban on the uploading account, and a banned owner account takes its games with it.
- **Check every image before upload:** no realistic gore, no real people, no text naming other games or sites, nothing that reads as a brand. The user picks every image that goes into the game.
- **Group ownership limits the damage:** with the game owned by a group, one member's moderation doesn't take the game down.
- **Banning players:** use Roblox's own bans (`Players:BanAsync`, or the Creator Dashboard), not a list of your own. They cover the whole game and can catch alternate accounts. Who gets banned is the user's call.
- **Never misleading:** thumbnails, titles and in-game prompts never promise what the game doesn't have.
- **Rewards for likes, favourites or joining a group** are common, but check the current rules before building one, and record the decision.

## Text, chat and links

- **Filter all player-written text** before anyone else sees it: names, signs, pet names, anything typed. Use Roblox's text filter, and show nothing if the filter fails.
- **All chat goes through `TextChatService`,** including custom messaging, party and trade chat. Not every player is allowed to chat, or to chat with every other player: ask Roblox's API before connecting players, never assume.
- **No off-platform links inside the game:** no links, invite codes or "join our server" names. In-game text may only point to "links on our game page". Social links go on the game page and group.
- **No personal information** in analytics or anything the game keeps: no usernames, chat, or anything players write.

## When to check

- **Pitch:** does the idea lean on another company's game or characters, random paid rewards, or content only older players should see?
- **Every feature spec** (`docs/game/features/<name>.md`): a line saying which areas above it touches.
- **Before building anything for sale:** "Paid random items" and "Purchases", in full.
- **Before every publish:** the questionnaire's answers are still true (`RELEASING.md`).

## Sources

Check Roblox's current docs before deciding. On the Creator Hub (create.roblox.com/docs), search for: content maturity, experience guidelines, paid random items, PolicyService, TextChatService, text filtering, monetization, subscriptions, regional pricing, data stores. Roblox's Terms of Use and Community Standards are on its help site.
