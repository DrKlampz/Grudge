local ADDON_NAME, N = ...
-- Window customization (see Look.lua). Opens from the minimap button (Alt-click) or the window's Options button.
if not N.WinLook then return end
local function Options()
    local L = N.WinLook
    local db = function() return N.db end
    local function ui() if N.UI then N.UI.Refresh() end end
    local mmdb = function() return N.db.minimap end
    return { sections = {
        { id = "alert", title = "Alerts", open = true, rows = {
            L.Kon("Warn me when a hit-list player comes into view", db, "alerts"),
            L.Kon("Show a banner on screen", db, "alertBanner"),
            L.Kon("Play a sound", db, "alertSound"),
            L.Koff("Only play the sound for High priority players", db, "soundHighOnly"),
            L.Kon("Print a line in chat", db, "alertChat"),
            L.Choice("Warn about the same player again after", db, "alertCooldown", { { 30, "30 seconds" }, { 90, "90 seconds" }, { 180, "3 minutes" }, { 600, "10 minutes" } }),
            L.Koff("Also warn inside battlegrounds and arenas", db, "alertInPvP"),
            L.Choice("Banner stays for", db, "bannerSeconds", { { 3, "3 seconds" }, { 5, "5 seconds" }, { 8, "8 seconds" }, { 12, "12 seconds" } }),
            L.Koff("Lock the banner in place", db, "bannerLock"),
            L.Button("Test alert", function() if N.Alert then N.Alert.Test() end end, 120),
            L.Note("Wrath watches your target, mouseover, focus and the enemy nameplates, so it sees whatever you can see. Turn on nameplates for enemies (default key V) for the widest view. Drag the banner to move it; right-click it to dismiss."),
        } },
        { id = "track", title = "Kills and deaths", open = true, rows = {
            L.Kon("Record the players you kill", db, "trackKills"),
            L.Kon("Record the players who kill you", db, "trackDeaths"),
            L.Kon("Count deaths where the game did not name the killer, but one enemy was clearly on you", db, "countLikely", ui),
            L.Choice("Put a player on the hit list after they have killed me", db, "autoAddDeaths", { { 0, "Never" }, { 1, "1 time" }, { 2, "2 times" }, { 3, "3 times" }, { 5, "5 times" } }),
            L.Kon("Say so when I kill someone who killed me before", db, "revengeMsg"),
            L.Choice("Events kept in the log", db, "keepLog", { { 50, "50" }, { 100, "100" }, { 250, "250" }, { 500, "500" } }),
            L.Note("The game hides some combat details from add-ons, so Wrath uses the combat log, the honorable-kill messages and what it can see. When it cannot be sure who killed you, the log marks that death as \"likely\"."),
        } },
        { id = "extra", title = "More alerts and tools", rows = {
            L.Kon("Warn when a hit-list player starts hitting me", db, "attackAlert"),
            L.Choice("Warn when this many enemy players are in view", db, "crowdAlert", { { 0, "Never" }, { 2, "2" }, { 3, "3" }, { 4, "4" }, { 5, "5" } }),
            L.Kon("Warn about players from enemy guilds on my list", db, "guildAlert"),
            L.Button("Add my target's guild", function() N.Extra.AddTargetGuild() end, 170),
            L.Button("Show the guild list", function() N.Extra.ShowGuilds() end, 170),
            L.Button("Clear the guild list", function() N.Extra.ClearGuilds() end, 170),
            L.Choice("Put a guild on the enemy list after its players have killed me", db, "autoAddGuild", { { 0, "Never" }, { 3, "3 times" }, { 5, "5 times" }, { 10, "10 times" } }),
            L.Button("Share my hit list with my guild", function() N.Extra.ShareList() end, 200),
            L.Button("Bounty board", function() N.Bounty.Toggle() end, 200),
            L.Kon("Hide bounties from players who have been reported for not paying", db, "bountyHideBad"),
            L.Button("See guildmates' hit lists", function() N.Extra.OpenView() end, 200),
            L.Kon("Let guildmates who run Wrath see my hit list and totals", db, "shareView"),
            L.Button("Add shared players", function() N.Extra.AcceptShared() end, 200),
            L.Kon("After I die, say which players hurt me most", db, "deathRecap"),
            L.Choice("Say my kills in chat", db, "announce", { { "OFF", "Off" }, { "SAY", "Say" }, { "PARTY", "Party" }, { "GUILD", "Guild" } }),
            L.Koff("Put a skull on hit-list players when I target them", db, "markListed"),
            L.Button("Tell my guild where my target is", function() N.Extra.ReportTarget() end, 220),
            L.Note("There is also a key binding for telling your guild (Esc > Key Bindings > AddOns > Wrath). Most of these warnings stay quiet inside battlegrounds and arenas unless you turn on warnings there."),
        } },
        { id = "pvp", title = "PvP: battlegrounds, honor, duels", rows = {
            L.Kon("Keep battleground, arena, duel and honor records", db, "pvpTrack", ui),
            L.Kon("Announce double kills, triple kills and longer chains", db, "multiKill"),
            L.Kon("Play a sound for them", db, "multiKillSound"),
            L.Choice("A chain keeps going if the next kill comes within", db, "multiWindow", { { 8, "8 seconds" }, { 15, "15 seconds" }, { 30, "30 seconds" }, { 60, "1 minute" } }),
            L.Note("Wrath notes every battleground and arena you finish (won, lost, your kills and deaths in it, honor and flags), your honor by day, and your duels. See the PvP part of the Stats tab."),
        } },
        { id = "display", title = "Display", rows = {
            L.Koff("Show the minimap button", mmdb, "show", function() if N.UI and N.UI.UpdateMinimap then N.UI.UpdateMinimap() end end),
            L.Kon("Add a Wrath section to the tooltip of players on your list", db, "tooltip"),
        } },
        { id = "data", title = "This character's records", rows = {
            L.Button("Reset kills and deaths", function() StaticPopup_Show("WRATH_RESET_STATS") end, 170),
            L.Button("Clear everything", function() StaticPopup_Show("WRATH_RESET_ALL") end, 170),
            L.Note("Records are kept for each character separately. Resetting here only affects the character you are logged in as."),
        } },
    } }
end

StaticPopupDialogs["WRATH_RESET_STATS"] = {
    text = "Reset every kill and death count for this character? The hit list stays.",
    button1 = YES, button2 = NO, timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function() if N.ClearStats then N.ClearStats() end N.Print("Kills and deaths reset.") end,
}
StaticPopupDialogs["WRATH_RESET_ALL"] = {
    text = "Clear this character's hit list, kills, deaths and log?",
    button1 = YES, button2 = NO, timeout = 0, whileDead = true, hideOnEscape = true,
    OnAccept = function() if N.ClearAll then N.ClearAll() end N.Print("Everything cleared for this character.") end,
}

N.WinLook.Setup({
    options = Options,
    title = "Wrath",
    media = "Interface\\AddOns\\Wrath\\Media\\",
    db = function() return WrathDB end,
    windows = {
        { id = "main", name = "Main window", global = "WrathFrame", strip = "backdrop", hide = { "bar" }, defaultOn = true, title = function(f) return f.title end, close = function(f) return f.closeBtn end },
        { id = "bounty", name = "Bounty board", global = "WrathBountyFrame", strip = "backdrop", hide = { "bar" }, defaultOn = true, title = function(f) return f.title end, close = function(f) return f.closeBtn end },
        { id = "guildlists", name = "Guild hit lists", global = "WrathGuildFrame", strip = "backdrop", hide = { "bar" }, defaultOn = true, title = function(f) return f.title end, close = function(f) return f.closeBtn end },
        { id = "banner", name = "Alert banner", global = "WrathBanner", strip = "backdrop", noScale = true },
    },
})
