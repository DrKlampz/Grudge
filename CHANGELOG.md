## v0.2.6

- New: Bounties and Guild lists buttons on the main window, and Ctrl-click on the minimap button opens the bounty board, so neither is buried in the options menu.
- Fixed: the bounty board and the guild hit lists window now use the same shared look (background, borders, fonts, close button) as the main window, and appear in the options list so you can restyle them.

## v0.2.5

- New: put a whole enemy guild on your guild list automatically after its players have killed you 3, 5 or 10 times (option under More alerts and tools).
- New: a Bounty button in the player list: select anyone who killed you (or anyone on your list) and post a bounty on them in one click, in the world or in a battleground.
- New: bounty board (/wrath bounty, or More alerts and tools). Post a gold reward on an enemy player; a guildmate who runs Wrath claims it, Wrath sends you a proof of the kill (who, where, when, killing blow) and you pay them yourself. A hunter who is not paid can report the poster; the report goes to every guildmate running Wrath, and the board warns about posters with reports.
- New: guild hit lists. Open a window (Alt-click the minimap button, More alerts and tools, See guildmates' hit lists, or /wrath guild) to read the hit list, kills and deaths of any guildmate who runs Wrath, live, with nothing to import. You can switch off letting others see yours.
- New: share your hit list with guildmates who run Wrath, and add the lists they share (nothing is added until you press Add shared players).
- New: the player list shows the zone where each player was last seen.
- New: more stats. Kills and deaths against each enemy guild (most killed guild, the guild that kills you most), by race, and split into open world versus battlegrounds and arenas, so the kill/death picture is not skewed by battleground fights. Counting starts from this version.
- Fixed: nothing was recorded (no kills, no deaths, no hit-list changes) when the game did not give a realm name, which it does on some characters and right after login. Wrath now falls back to the other realm call and to the last realm it saw, and keeps its records even when no realm is known.

- New: the player list now shows each player's guild in green next to their level and class (it was only in the tooltip). Names with two words are kept whole.
- Fixed: characters with two-part names (like Dr Flamel) are now handled in the update check, so you are never mistaken for someone else, and the issue report's Discord text shows your whole name.

## v0.2.4

- New: Update check: each addon now tells you in chat, once, when a newer version is out. Players running it share their version with guildmates and group members, and anyone with an older copy is told. Nothing is sent to any website.

## v0.2.3

- New: PvP records. Battlegrounds and arenas you finish are counted as won or lost with your kills, deaths, honor and flag captures in each, honor is kept by day and week, duels are counted (and who you duel most), and chains of kills in a short time show as a double kill, triple kill and up, with a banner and sound. All of it is in the PvP part of the Stats tab, with options under Options and looks.
- New: more alerts and tools. A warning when a hit-list player starts hitting you, when 3 or more enemy players are in view, and for players from enemy guilds you add; a recap of who hurt you most after you die; kills can be said in chat; a key binding to tell your guild where your target is; and an option to put a skull on hit-list players.

## v0.2.2

- New: one welcome window and one What's new window for all of the add-ons (type /myaddons or /whatsnew to open them again), and a one-window health overview in the issue log
- New: every window now wears your faction's look out of the box (red for Horde, blue for Alliance, with the faction crest) with the plain X close button, and window looks are synced between windows by default
- New: much more artwork to pick from under Options and looks > Artwork: crests, dividers, banners and edge borders in fret, cloud, Celtic, scroll, flourish, geometric and circuit-board styles
- New: Options and looks sliders for extra window width and height (windows are a little roomier by default), and for how far the edge ornaments stop short of the corner pieces; they fade out toward their ends
- Fixed: windows no longer show through each other, the divider under the title no longer cuts through the controls below it, long option labels no longer run into the next row, and the docked Options and Look tabs no longer sit on the title banner

## v0.2.1

- Fixed: typing a color code in the color picker's box and pressing Apply gave an error on this client; it now sets the color
- New: 24 more corner pieces to choose from under Options and looks > Artwork > Corner pieces: Chinese fret, cloud and wave, Celtic knots, scrollwork, flourishes and geometric styles

## v0.2.0

- Renamed from Grudge to Wrath (the old name was taken on CurseForge). Slash command is now /wrath, saved data is WrathDB, so records start fresh.

## v0.1.1

- New icon for the minimap button and the add-on list: tally marks in a crosshair

## v0.1.0

- First version: a hit list of enemy-faction players, alerts when one comes into view, archnemesis and prey records, kill and death log, a Stats tab (kills, deaths, streaks, favorite victim, class and zone tallies, damage, healing and healed-by), tooltip line, minimap button and the shared window look.
