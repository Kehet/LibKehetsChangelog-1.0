-- Runs the library outside the game with stand-ins for the WoW API: lua5.1 tests/test.lua
local libraries = {}

LibStub = setmetatable({}, {
    __call = function(_, major)
        return libraries[major] or error("Library " .. major .. " is not loaded")
    end,
})

function LibStub:NewLibrary(major, minor)
    local library = libraries[major]
    if library and library.minor >= minor then
        return nil
    end
    library = library or {}
    library.minor = minor
    libraries[major] = library
    return library
end

-- A frame, font string or texture that accepts any method and remembers what it was given
local function NewObject()
    local object = { scripts = {}, events = {}, shown = true, height = 0 }
    return setmetatable(object, {
        __index = function(_, method)
            return function() end
        end,
    })
end

local function NewRegion()
    local region = NewObject()
    function region:SetText(text) self.text = text end
    function region:GetStringHeight() return 12 end
    function region:GetStringWidth() return 200 end
    function region:Show() self.shown = true end
    function region:Hide() self.shown = false end
    return region
end

local created = {}
local createdFrames = {}
function CreateFrame(_, name)
    local frame = NewObject()
    frame.name = name
    function frame:SetScript(script, handler) self.scripts[script] = handler end
    function frame:RegisterEvent(event) self.events[event] = true end
    function frame:UnregisterEvent(event) self.events[event] = nil end
    function frame:UnregisterAllEvents() self.events = {} end
    function frame:GetName() return self.name end
    function frame:Show() self.shown = true end
    function frame:Hide()
        local wasShown = self.shown
        self.shown = false
        if wasShown and self.scripts.OnHide then
            self.scripts.OnHide(self)
        end
    end
    function frame:IsShown() return self.shown end
    function frame:SetChecked(checked) self.checked = checked and true or false end
    function frame:GetChecked() return self.checked end
    if name == nil then
        table.insert(createdFrames, frame)
    end
    function frame:SetHeight(height) self.height = height end
    function frame:CreateFontString()
        local region = NewRegion()
        table.insert(created, region)
        return region
    end
    function frame:CreateTexture() return NewRegion() end
    if name then
        _G[name] = frame
    end
    return frame
end

local timers = {}
C_Timer = { After = function(_, callback) table.insert(timers, callback) end }
local function RunTimers()
    local pending = timers
    timers = {}
    for _, callback in ipairs(pending) do
        callback()
    end
end

local inCombat = false
function InCombatLockdown() return inCombat end
local loggedIn = false
function IsLoggedIn() return loggedIn end
UIParent = NewObject()
UISpecialFrames = {}
OKAY = "Okay"

dofile("LibKehetsChangelog-1.0.lua")
local lib = LibStub("LibKehetsChangelog-1.0")

local failures = 0
local function Check(name, condition)
    if condition then
        print("ok   " .. name)
    else
        failures = failures + 1
        print("FAIL " .. name)
    end
end

local function Login()
    loggedIn = true
    lib.eventFrame.scripts.OnEvent(lib.eventFrame, "PLAYER_LOGIN")
    RunTimers()
end

local function ShownTexts()
    local texts = {}
    for _, region in ipairs(created) do
        if region.shown and region.text then
            table.insert(texts, region.text)
        end
    end
    return table.concat(texts, "\n")
end

-- Versions
Check("compares numerically", lib.CompareVersions("1.10.0", "1.9.3") > 0)
Check("ignores a v prefix", lib.CompareVersions("v2.0", "2.0.0") == 0)
Check("older is negative", lib.CompareVersions("2.0.0", "2.0.1") < 0)

-- Register and the login check
local savedA = { changelogSeen = "1.0.0" }
local savedB = {}
local savedC = { changelogSeen = "3.0.0" }

lib:Register("AddonA", {
    title = "Addon A",
    getSaved = function() return savedA end,
    entries = {
        { version = "1.0.0", changes = { "First release" } },
        { version = "1.2.0", date = "2026-12-15", changes = { "Second change" } },
        { version = "1.1.0", changes = { "First change" } },
    },
})
lib:Register("AddonB", {
    title = "Addon B",
    getSaved = function() return savedB end,
    entries = { { version = "0.5.0", changes = { "B change" } } },
})
lib:Register("AddonC", {
    getSaved = function() return savedC end,
    entries = { { version = "3.0.0", changes = { "C change" } } },
})

Check("entries sorted newest first", lib.addons.AddonA.entries[1].version == "1.2.0")
Check("title defaults to the name", lib.addons.AddonC.title == "AddonC")
Check("nothing shown before login", LibKehetsChangelogFrame == nil)

Login()
local window = LibKehetsChangelogFrame
local texts = ShownTexts()
Check("window opens after login", window ~= nil and window:IsShown())
Check("shows unseen versions", texts:find("Second change", 1, true) and texts:find("First change", 1, true))
Check("hides seen versions", not texts:find("First release", 1, true))
Check("first run is not shown", not texts:find("B change", 1, true))
Check("first run records newest", savedB.changelogSeen == "0.5.0")
Check("up-to-date addon is not shown", not texts:find("C change", 1, true))
Check("shows the date", texts:find("2026-12-15", 1, true) ~= nil)
Check("seen is not saved while open", savedA.changelogSeen == "1.0.0")

window:Hide()
Check("closing marks seen", savedA.changelogSeen == "1.2.0")

-- Combat delays the window
inCombat = true
savedC.changelogSeen = "2.0.0"
lib.eventFrame.scripts.OnEvent(lib.eventFrame, "PLAYER_LOGIN")
RunTimers()
Check("waits for combat to end", not window:IsShown() and lib.eventFrame.events.PLAYER_REGEN_ENABLED)
inCombat = false
lib.eventFrame.scripts.OnEvent(lib.eventFrame, "PLAYER_REGEN_ENABLED")
RunTimers()
Check("opens after combat", window:IsShown() and ShownTexts():find("C change", 1, true) ~= nil)
window:Hide()

-- Registering after login, as an addon loaded on demand does
local savedD = { changelogSeen = "1.0.0" }
lib:Register("AddonD", {
    getSaved = function() return savedD end,
    entries = { { version = "1.0.1", changes = { "D change" } } },
})
RunTimers()
Check("late register opens the window", window:IsShown() and ShownTexts():find("D change", 1, true) ~= nil)
window:Hide()

-- Show on demand
lib:Show("AddonA", 2)
texts = ShownTexts()
Check("Show lists the newest versions", texts:find("Second change", 1, true) and texts:find("First change", 1, true))
Check("Show respects the count", not texts:find("First release", 1, true))
window:Hide()

-- Not interested
local function VisibleCheckBoxes()
    local boxes = {}
    for _, f in ipairs(createdFrames) do
        if f.shown and f.scripts.OnClick and type(rawget(f, "checked")) == "boolean" then
            table.insert(boxes, f)
        end
    end
    return boxes
end

savedA.changelogSeen = "1.0.0"
lib:Show("AddonA")
local boxes = VisibleCheckBoxes()
Check("one check box per addon", #boxes == 1 and boxes[1].checked == false)
boxes[1]:SetChecked(true)
boxes[1].scripts.OnClick(boxes[1])
Check("ticking saves the opt-out", savedA.changelogHidden == true)
window:Hide()

savedA.changelogSeen = "1.0.0"
lib.eventFrame.scripts.OnEvent(lib.eventFrame, "PLAYER_LOGIN")
RunTimers()
Check("opted-out addon does not open at login", not window:IsShown())
Check("opted-out addon stays up to date", savedA.changelogSeen == "1.2.0")

lib:Show("AddonA")
boxes = VisibleCheckBoxes()
Check("Show still opens an opted-out addon, ticked", window:IsShown() and #boxes == 1 and boxes[1].checked == true)
boxes[1]:SetChecked(false)
boxes[1].scripts.OnClick(boxes[1])
Check("unticking clears the opt-out", savedA.changelogHidden == nil)
window:Hide()

-- Flavours: the stand-in client is Forever, which ships the constant as Camelot
WOW_PROJECT_MAINLINE, WOW_PROJECT_CLASSIC, WOW_PROJECT_CAMELOT = 1, 2, 18
WOW_PROJECT_ID = 18
Check("detects Forever by its Camelot constant", lib.GetFlavor() == "forever")

local savedF = { changelogSeen = "1.0.0" }
lib:Register("AddonF", {
    getSaved = function() return savedF end,
    entries = {
        { version = "1.3.0", flavors = { "classic" }, changes = { "Era only entry" } },
        {
            version = "1.2.0",
            changes = {
                "Everywhere",
                { text = "Forever only", flavors = { "forever" } },
                { text = "Retail only", flavors = "retail" },
            },
        },
        { version = "1.1.0", changes = { { text = "Mists only", flavors = { "mists" } } } },
    },
})
RunTimers()
texts = ShownTexts()
Check("shows lines without flavours", texts:find("Everywhere", 1, true) ~= nil)
Check("shows lines for this flavour", texts:find("Forever only", 1, true) ~= nil)
Check("hides lines for other flavours", not texts:find("Retail only", 1, true) and not texts:find("Era only", 1, true))
Check("drops an entry left with no lines", #lib.addons.AddonF.entries == 1 and not texts:find("1.1.0", 1, true))
window:Hide()
Check("seen counts entries of other flavours", savedF.changelogSeen == "1.3.0")

WOW_PROJECT_ID = 99
Check("unknown client has no flavour", lib.GetFlavor() == nil)
lib:Register("AddonG", { entries = { { version = "1.0.0", changes = { "Plain", { text = "Targeted", flavors = { "forever" } } } } } })
Check("unknown client keeps only untargeted lines", #lib.addons.AddonG.entries[1].changes == 1)
Check("unknown flavour name errors", not pcall(lib.Register, lib, "Bad", { entries = { { version = "1", flavors = { "wotlk" }, changes = { "x" } } } }))
WOW_PROJECT_ID = 18

Check("Show of an unknown addon errors", not pcall(lib.Show, lib, "Nope"))
Check("Register checks entries", not pcall(lib.Register, lib, "Bad", {}))
Check("Register checks versions", not pcall(lib.Register, lib, "Bad", { entries = { {} } }))

if failures > 0 then
    print(failures .. " failed")
    os.exit(1)
end
print("all passed")
