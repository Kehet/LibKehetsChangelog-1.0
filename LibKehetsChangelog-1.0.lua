-- Shows what changed in an addon since the player last saw it, in one native window shared by all addons.
-- Needs only LibStub: no Ace3.
local MAJOR, MINOR = "LibKehetsChangelog-1.0", 2
local lib = LibStub:NewLibrary(MAJOR, MINOR)
if not lib then
    return
end

-- Kept on the library so a newer copy that loads later takes over what older copies registered
lib.addons = lib.addons or {}
lib.order = lib.order or {}
lib.eventFrame = lib.eventFrame or CreateFrame("Frame")

-- Seconds after login before the window opens, so it does not fight the loading screen and login messages
local LOGIN_DELAY = 3

local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_Book_09"
local TITLE = "What's New"
local NOT_INTERESTED = "Don't show changes to this addon after login"

local CONTENT_WIDTH = 400
local FRAME_WIDTH = CONTENT_WIDTH + 46
local FRAME_HEIGHT = 480
local BULLET_INDENT = 14
local DIVIDER_ATLAS = "Options_HorizontalDivider"

-- Clients that ship a template use it, the others fall back to an older look
local function HasTemplate(name)
    return C_XMLUtil ~= nil and C_XMLUtil.GetTemplateInfo ~= nil and C_XMLUtil.GetTemplateInfo(name) ~= nil
end

-- Splits "1.10.2" into { 1, 10, 2 }. Text around the numbers, such as a "v" prefix, is ignored.
local function ParseVersion(version)
    local parts = {}
    for number in tostring(version):gmatch("%d+") do
        table.insert(parts, tonumber(number))
    end
    return parts
end

-- Negative when a is older than b, zero when they are the same, positive when a is newer
local function CompareVersions(a, b)
    local pa, pb = ParseVersion(a), ParseVersion(b)
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then
            return x - y
        end
    end
    return 0
end
lib.CompareVersions = CompareVersions

-- Game flavours an entry or a change can target, and the WOW_PROJECT_* constants that identify them.
-- Names that a client lacks are skipped, so each client matches only its own flavour.
local FLAVOR_PROJECTS = {
    retail = { "WOW_PROJECT_MAINLINE" },
    classic = { "WOW_PROJECT_CLASSIC" },
    tbc = { "WOW_PROJECT_BURNING_CRUSADE_CLASSIC" },
    wrath = { "WOW_PROJECT_WRATH_CLASSIC" },
    cata = { "WOW_PROJECT_CATACLYSM_CLASSIC" },
    mists = { "WOW_PROJECT_MISTS_CLASSIC" },
    -- Camelot is the internal name the Forever client ships with
    forever = { "WOW_PROJECT_FOREVER", "WOW_PROJECT_CAMELOT" },
}

-- The flavour of the running client, or nil when the client is not in the list
local function GetFlavor()
    if WOW_PROJECT_ID == nil then
        return nil
    end
    for flavor, constants in pairs(FLAVOR_PROJECTS) do
        for _, constant in ipairs(constants) do
            if _G[constant] ~= nil and _G[constant] == WOW_PROJECT_ID then
                return flavor
            end
        end
    end
end
lib.GetFlavor = GetFlavor

-- Turns a list of flavour names into a set, and stops on a name that is not in FLAVOR_PROJECTS
local function ParseFlavors(flavors, where)
    if flavors == nil then
        return nil
    end
    if type(flavors) == "string" then
        flavors = { flavors }
    end
    local set = {}
    for _, flavor in ipairs(flavors) do
        if not FLAVOR_PROJECTS[flavor] then
            error(MAJOR .. ": Register(name, info): " .. where .. " has unknown flavor '" .. tostring(flavor) .. "'", 3)
        end
        set[flavor] = true
    end
    return set
end

-- No flavour list means every client; an unknown client gets only the lines without a list
local function ForFlavor(set, flavor)
    return set == nil or (flavor ~= nil and set[flavor] == true)
end

local function GetSaved(addon)
    if addon.getSaved then
        return addon.getSaved()
    end
end

-- The newest version of all entries, also the ones for other flavours, so that seen stays up to date
local function GetNewest(addon)
    return addon.newest
end

-- The entries newer than the one the player saw last, newest first.
-- Nil when there is nothing to show, or the saved variables are not loaded yet.
local function GetUnseen(addon)
    local saved = GetSaved(addon)
    if not saved or not GetNewest(addon) then
        return nil
    end

    -- The player ticked "not interested": keep up to date silently, so unticking does not show a backlog
    if saved.changelogHidden then
        saved.changelogSeen = GetNewest(addon)
        return nil
    end

    local seen = saved.changelogSeen
    if seen == nil then
        if not addon.showOnFirstRun then
            -- A new install has nothing to catch up on
            saved.changelogSeen = GetNewest(addon)
            return nil
        end
        return addon.entries
    end

    local unseen = {}
    for _, entry in ipairs(addon.entries) do
        if CompareVersions(entry.version, seen) > 0 then
            table.insert(unseen, entry)
        end
    end
    return #unseen > 0 and unseen or nil
end
lib.GetUnseen = GetUnseen

local function MarkSeen(addon)
    local saved = GetSaved(addon)
    if saved and GetNewest(addon) then
        saved.changelogSeen = GetNewest(addon)
    end
end

local function IsHidden(addon)
    local saved = GetSaved(addon)
    return saved ~= nil and saved.changelogHidden == true
end

local function SetHidden(addon, hidden)
    local saved = GetSaved(addon)
    if saved then
        saved.changelogHidden = hidden or nil
    end
end

-- Window ----------------------------------------------------------------------------------------

local frame
local pools = { text = {}, texture = {}, check = {} }
local used = { text = 0, texture = 0, check = 0 }

-- Font strings and textures are kept and reused each time the window is filled
local function Acquire(kind, font)
    used[kind] = used[kind] + 1
    local region = pools[kind][used[kind]]
    if not region then
        if kind == "text" then
            region = frame.content:CreateFontString(nil, "OVERLAY")
            region:SetJustifyH("LEFT")
            region:SetJustifyV("TOP")
            region:SetWordWrap(true)
        elseif kind == "check" then
            region = CreateFrame("CheckButton", nil, frame.content, "UICheckButtonTemplate")
            region:SetSize(24, 24)
        else
            region = frame.content:CreateTexture(nil, "ARTWORK")
        end
        pools[kind][used[kind]] = region
    end
    region:ClearAllPoints()
    if font then
        region:SetFontObject(font)
    end
    region:Show()
    return region
end

local function ReleaseAll()
    for kind, pool in pairs(pools) do
        for _, region in ipairs(pool) do
            region:Hide()
        end
        used[kind] = 0
    end
end

-- Adds a line of text below the previous one and returns the new offset from the top
local function AddText(y, text, font, indent, gap)
    local region = Acquire("text", font)
    region:SetWidth(CONTENT_WIDTH - indent)
    region:SetText(text)
    region:SetPoint("TOPLEFT", indent, -y)
    return y + region:GetStringHeight() + (gap or 0), region
end

local function AddDivider(y)
    local line = Acquire("texture")
    line:SetTexCoord(0, 1, 0, 1)
    -- The divider of the native settings lists where the client has it
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(DIVIDER_ATLAS) then
        line:SetAtlas(DIVIDER_ATLAS)
    else
        line:SetColorTexture(1, 1, 1, 0.15)
    end
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", 0, -y)
    line:SetPoint("TOPRIGHT", 0, -y)
    return y + 10
end

-- One addon: icon and name, then each version with its changes as a bulleted list
local function AddSection(y, addon, entries)
    local icon = Acquire("texture")
    icon:SetTexture(addon.icon or DEFAULT_ICON)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon:SetSize(24, 24)
    icon:SetPoint("TOPLEFT", 0, -y)

    local title = Acquire("text", "GameFontNormalLarge")
    title:SetWidth(CONTENT_WIDTH - 32)
    title:SetText(addon.title)
    title:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    y = y + 32

    for _, entry in ipairs(entries) do
        local heading = "Version " .. entry.version
        if entry.date then
            heading = heading .. "  |cFF808080" .. entry.date .. "|r"
        end
        y = AddText(y, heading, "GameFontNormal", 0, 4)

        for _, change in ipairs(entry.changes) do
            local bullet = Acquire("text", "GameFontHighlight")
            bullet:SetWidth(BULLET_INDENT)
            bullet:SetText("•")
            bullet:SetPoint("TOPLEFT", 4, -y)
            y = AddText(y, change, "GameFontHighlight", BULLET_INDENT + 4, 3)
        end
        y = y + 8
    end

    -- Per addon opt-out of the window after login. Show still opens it, so the player can tick it off again.
    if addon.getSaved then
        local check = Acquire("check")
        check:SetPoint("TOPLEFT", -2, -y)
        check:SetChecked(IsHidden(addon))
        check:SetScript("OnClick", function(self) SetHidden(addon, self:GetChecked()) end)

        local label = Acquire("text", "GameFontNormalSmall")
        label:SetWidth(0)
        label:SetText(NOT_INTERESTED)
        label:SetPoint("LEFT", check, "RIGHT", 2, 0)
        -- The label is part of the button, as in the native check boxes
        check:SetHitRectInsets(0, -label:GetStringWidth() - 4, 0, 0)
        y = y + 28
    end
    return y
end

local function Fill(sections)
    ReleaseAll()
    local y = 4
    for i, section in ipairs(sections) do
        if i > 1 then
            y = AddDivider(y + 2)
        end
        y = AddSection(y, section.addon, section.entries)
    end
    frame.content:SetHeight(y)
    frame.scroll:SetVerticalScroll(0)

    -- A single addon puts its own icon in the portrait
    local icon = #sections == 1 and sections[1].addon.icon or DEFAULT_ICON
    if frame.SetPortraitToAsset then
        frame:SetPortraitToAsset(icon)
    end
end

local function CreateWindow()
    -- The portrait window with an inset and a bottom bar, as the native windows use
    local buttonFrame = HasTemplate("ButtonFrameTemplate")
    frame = CreateFrame("Frame", "LibKehetsChangelogFrame", UIParent, buttonFrame and "ButtonFrameTemplate" or "BasicFrameTemplate")
    frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()

    if not frame.CloseButton then
        frame.CloseButton = CreateFrame("Button", nil, frame, "UIPanelCloseButtonDefaultAnchors")
    end

    -- Close with Escape
    table.insert(UISpecialFrames, frame:GetName())

    if frame.SetTitle then
        frame:SetTitle(TITLE)
    else
        frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        frame.title:SetPoint("TOP", 0, -5)
        frame.title:SetText(TITLE)
    end

    -- The template's inset, or one in the same place on clients without the template
    local inset = frame.Inset
    if not inset then
        inset = CreateFrame("Frame", nil, frame, HasTemplate("InsetFrameTemplate") and "InsetFrameTemplate" or nil)
        inset:SetPoint("TOPLEFT", 4, -60)
        inset:SetPoint("BOTTOMRIGHT", -6, 26)
    end

    -- The thin native scroll bar where the client has it, the old one with arrow buttons elsewhere
    local modern = HasTemplate("ScrollFrameTemplate")
    local scroll = CreateFrame("ScrollFrame", nil, frame, modern and "ScrollFrameTemplate" or "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 10, -8)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -26, 6)
    if modern and scroll.ScrollBar and scroll.ScrollBar.SetHideIfUnscrollable then
        scroll.ScrollBar:SetHideIfUnscrollable(true)
    end
    frame.scroll = scroll

    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(CONTENT_WIDTH, 1)
    scroll:SetScrollChild(content)
    frame.content = content

    local okay = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    okay:SetSize(120, 22)
    okay:SetPoint("BOTTOMRIGHT", -6, 4)
    okay:SetText(OKAY or "Okay")
    okay:SetScript("OnClick", function() frame:Hide() end)

    -- Whatever closes the window, the changes in it count as seen
    frame:SetScript("OnHide", function()
        if frame.listedAddons then
            for _, addon in ipairs(frame.listedAddons) do
                MarkSeen(addon)
            end
            frame.listedAddons = nil
        end
    end)
end

-- Opens the window with the given sections. Each section is { addon = ..., entries = ... }.
local function Open(sections)
    if #sections == 0 then
        return
    end
    if not frame then
        CreateWindow()
    end

    -- Opened again while open: keep what is already listed and add the rest
    if frame:IsShown() and frame.sections then
        local listed = {}
        for _, section in ipairs(frame.sections) do
            listed[section.addon] = true
        end
        for _, section in ipairs(sections) do
            if not listed[section.addon] then
                table.insert(frame.sections, section)
            end
        end
        sections = frame.sections
    end

    frame.sections = sections
    frame.listedAddons = {}
    for _, section in ipairs(sections) do
        table.insert(frame.listedAddons, section.addon)
    end
    Fill(sections)
    frame:Show()
end

-- Login check ------------------------------------------------------------------------------------

local function ShowUnseen()
    local sections = {}
    for _, name in ipairs(lib.order) do
        local addon = lib.addons[name]
        local entries = GetUnseen(addon)
        if entries then
            table.insert(sections, { addon = addon, entries = entries })
        end
    end
    Open(sections)
end

-- Waits for the login delay and the end of combat, and checks once for all addons that registered by then
local function ScheduleCheck()
    if lib.checkPending then
        return
    end
    lib.checkPending = true
    C_Timer.After(LOGIN_DELAY, function()
        if InCombatLockdown() then
            lib.eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
            return
        end
        lib.checkPending = false
        ShowUnseen()
    end)
end

lib.eventFrame:UnregisterAllEvents()
lib.eventFrame:RegisterEvent("PLAYER_LOGIN")
lib.eventFrame:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_REGEN_ENABLED" then
        self:UnregisterEvent("PLAYER_REGEN_ENABLED")
        lib.checkPending = false
    end
    ScheduleCheck()
end)

-- API --------------------------------------------------------------------------------------------

-- Registers the changelog of an addon. See README.md for the fields of info.
function lib:Register(name, info)
    if type(name) ~= "string" then
        error(MAJOR .. ": Register(name, info): name must be a string", 2)
    end
    if type(info) ~= "table" or type(info.entries) ~= "table" then
        error(MAJOR .. ": Register(name, info): info.entries must be a table", 2)
    end
    if info.getSaved ~= nil and type(info.getSaved) ~= "function" then
        error(MAJOR .. ": Register(name, info): info.getSaved must be a function", 2)
    end

    -- Keep only what this client's flavour should see. An entry left with no changes is dropped.
    local flavor = GetFlavor()
    local entries = {}
    local newest
    for i, entry in ipairs(info.entries) do
        if entry.version == nil then
            error(MAJOR .. ": Register(name, info): entry " .. i .. " has no version", 2)
        end
        if newest == nil or CompareVersions(entry.version, newest) > 0 then
            newest = entry.version
        end

        local where = "entry " .. tostring(entry.version)
        if ForFlavor(ParseFlavors(entry.flavors, where), flavor) then
            local changes = {}
            for _, change in ipairs(entry.changes or {}) do
                local text, flavors = change, nil
                if type(change) == "table" then
                    text, flavors = change.text or change[1], change.flavors
                end
                if ForFlavor(ParseFlavors(flavors, where), flavor) then
                    table.insert(changes, text)
                end
            end
            if #changes > 0 then
                table.insert(entries, { version = entry.version, date = entry.date, changes = changes })
            end
        end
    end
    table.sort(entries, function(a, b) return CompareVersions(a.version, b.version) > 0 end)

    if not lib.addons[name] then
        table.insert(lib.order, name)
    end
    lib.addons[name] = {
        name = name,
        title = info.title or name,
        icon = info.icon,
        getSaved = info.getSaved,
        showOnFirstRun = info.showOnFirstRun == true,
        entries = entries,
        newest = newest,
    }

    -- An addon loaded on demand registers after login
    if IsLoggedIn and IsLoggedIn() then
        ScheduleCheck()
    end
end

-- Opens the window with the whole changelog of a registered addon, or its newest `count` versions
function lib:Show(name, count)
    local addon = lib.addons[name]
    if not addon then
        error(MAJOR .. ": Show(name): '" .. tostring(name) .. "' is not registered", 2)
    end
    local entries = addon.entries
    if count and count < #entries then
        entries = {}
        for i = 1, count do
            entries[i] = addon.entries[i]
        end
    end
    Open({ { addon = addon, entries = entries } })
end
