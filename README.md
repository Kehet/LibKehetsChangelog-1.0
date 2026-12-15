# LibKehetsChangelog-1.0

A library for World of Warcraft addons that shows the player what changed in an addon since the last login.

After login, the library opens one "What's New" window. The window lists each registered addon that has versions the player has not seen. Many addons share the same window, so the player gets one window and not one popup for each addon. The window uses the native portrait frame, inset and scroll bar templates.

The library needs only LibStub, not Ace3.

## Behaviour

- A new install shows nothing. The library records the newest version as seen.
- After an update, the window shows each version that is newer than the last version the player saw.
- When the player closes the window, the versions in it are recorded as seen.
- The window opens 3 seconds after login. If the player is in combat, it opens when combat ends.
- An addon that loads after login (load on demand) can register too. The library then checks again.
- Each addon section has a "Don't show changes to this addon after login" check box. When it is ticked, the window does not open for that addon again. The library still records each new version as seen, so unticking it later does not show old changes. `Show` still opens the changelog, so the player can untick the box there. The setting is saved as `changelogHidden` in the same table as `changelogSeen`.

## Usage

Register the changelog when the addon file loads. Give a function that returns the table where the library saves the last version seen. This is usually a SavedVariables table. The function can return `nil` until the saved variables are loaded.

```lua
LibStub("LibKehetsChangelog-1.0"):Register("Kehets_MyAddon", {
    title = "Kehet's MyAddon",
    icon = "Interface\\Icons\\INV_Misc_GroupNeedMore",
    getSaved = function() return MyAddonDB end,
    entries = {
        {
            version = "1.2.0",
            date = "2026-12-15",
            changes = {
                "Group profiles: each group size can have its own rules.",
                "Fixed the minimap button position after a reload.",
            },
        },
        { version = "1.1.0", changes = { "Added a search box." } },
    },
})
```

The library saves the last version seen in `MyAddonDB.changelogSeen`.

### Adding the library to an addon that already has players

Existing players have no `changelogSeen` yet, so the library would take them for a new install and show nothing. When the saved variables load, set it to the last version that did not use the library, but only if the saved table already has data:

```lua
if MyAddonDB.changelogSeen == nil and next(MyAddonDB) ~= nil then
    MyAddonDB.changelogSeen = "1.7.0"
end
```

To open the changelog from a slash command or a settings button:

```lua
LibStub("LibKehetsChangelog-1.0"):Show("Kehets_MyAddon") -- all versions
LibStub("LibKehetsChangelog-1.0"):Show("Kehets_MyAddon", 3) -- the newest 3 versions
```

## Register fields

| Field | Default | Meaning |
|---|---|---|
| `entries` | Required | The versions. The order does not matter, the library sorts them newest first. |
| `getSaved` | None | Function that returns the table for `changelogSeen`. Without it, the window never opens by itself. |
| `title` | The name | Name shown in the window |
| `icon` | A book | Texture path or file ID of the icon next to the name |
| `showOnFirstRun` | `false` | Show all versions on a new install |

## Entry fields

| Field | Meaning |
|---|---|
| `version` | Required. Numbers separated by dots, for example `"1.10.2"`. The library compares the numbers, so `1.10.0` is newer than `1.9.0`. |
| `date` | Optional text shown after the version |
| `changes` | List of changes, one bullet each. A change is a string, or a table `{ text = "...", flavors = { ... } }` to show it only in some game flavours. Colour codes and texture escapes work. |
| `flavors` | Optional. Show the whole entry only in these game flavours. See Game flavours. |

## Game flavours

An entry or a single change can target game flavours. The player sees only the changes for the client they play. When no change is left in an entry, the entry is not shown. A change without `flavors` shows in every client.

```lua
{
    version = "1.9.0",
    changes = {
        "Works the same in every client.",
        { text = "Fixed the tooltip in WoW: Forever.", flavors = { "forever" } },
        { text = "Weapon skills now count in Classic Era.", flavors = { "classic" } },
    },
},
{ version = "1.8.1", flavors = { "mists" }, changes = { "Mists of Pandaria Classic only." } },
```

| Name | Client |
|---|---|
| `retail` | The current expansion |
| `classic` | Classic Era, Hardcore and Season of Discovery |
| `tbc` | Burning Crusade Classic |
| `wrath` | Wrath of the Lich King Classic |
| `cata` | Cataclysm Classic |
| `mists` | Mists of Pandaria Classic |
| `forever` | WoW: Forever |

The library finds the flavour from `WOW_PROJECT_ID`. An anniversary realm counts as the expansion it is on. An unknown flavour name in `Register` is an error, so a typo does not hide a change. On a client that the library does not know, only the changes without `flavors` show.

A version that is hidden in a flavour still counts as seen when the player closes the window. So the player does not see it later.

## Embedding

Add the library as a packager external and load its XML file after LibStub:

```yaml
externals:
  Libs/LibKehetsChangelog-1.0:
    url: https://github.com/Kehet/LibKehetsChangelog-1.0
    tag: 1.0.0
```

```xml
<Script file="Libs\LibStub\LibStub.lua"/>
<Include file="Libs\LibKehetsChangelog-1.0\LibKehetsChangelog-1.0.xml"/>
```

When many addons embed different copies, LibStub loads the copy with the highest `MINOR`. That copy takes over the changelogs that older copies registered.

## Tests

```sh
lua5.1 tests/test.lua
luacheck .
```
