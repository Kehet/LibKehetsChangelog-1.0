std = "lua51" -- WoW runs Lua 5.1
max_line_length = false
unused_args = false -- event handler and callback signatures are fixed by the API

exclude_files = {
    "LibStub/**", -- third-party, public domain
    "tests/**", -- runs outside the game and defines the game globals itself
}

-- WoW API and FrameXML
read_globals = {
    "C_Texture",
    "C_Timer",
    "C_XMLUtil",
    "CreateFrame",
    "InCombatLockdown",
    "IsLoggedIn",
    "LibStub",
    "OKAY",
    "UIParent",
    "UISpecialFrames",
    "WOW_PROJECT_ID",
}
