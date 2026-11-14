------------------
---- MONITORS ----
------------------
require("modules.monitors")
-------------------
---- AUTOSTART ----
-------------------
require("modules.autostart")
-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------
require("modules.env")
-- what Settings > Startup sets: variables, apps opened at login, XDG autostart
require("modules.startup")
-----------------------
---- LOOK AND FEEL ----
-----------------------
require("modules.decorations")
require("modules.animations")
----------------
----  MISC  ----
----------------
require("modules.misc")
---------------
---- INPUT ----
---------------
require("modules.input")
require("modules.layout")
require("modules.gestures")
---------------------
---- KEYBINDINGS ----
---------------------
require("modules.binds")
--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------
require("modules.windowrules")
require("modules.layerrules")
-- lumen's file dialogs: the variable gtk 3 needs to ask for them, and their rule
require("modules.lumen")
require("modules.glass")
-------------------------------
---- SETTINGS FROM LUCID   ----
-------------------------------
-- what Settings > Windows changes; anything required after this line wins
require("modules.settings")

--------------------------------
---- YOUR OWN CONFIGURATION ----
--------------------------------
-- personal, per-machine settings; created once, never touched by Lucid or the installer
local function maybe_create(file)
    local f = io.open(file)
    if f then
        f:close()
        return
    end
    f = io.open(file, "w")
    if f then f:close() end
end
maybe_create(os.getenv("HOME") .. "/.config/hypr/hypr-user.lua")
pcall(require, "hypr-user")