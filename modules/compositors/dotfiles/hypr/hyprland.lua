-- Hyprland Lua config for my.compositors.hyprland.
-- Mirrors the Umbriel monitors, workspaces, keybinds and Noctalia setup on nixnix.

-- Noctalia color template hook (require("noctalia").apply_theme()).
local ok, noctalia = pcall(require, "noctalia")
if ok and noctalia.apply_theme then
    noctalia.apply_theme()
end

------------------
---- MONITORS ----
------------------

hl.monitor({ output = "DP-1", mode = "3440x1440@144.001", position = "1920x1420", scale = "1" })
hl.monitor({ output = "DP-2", mode = "3440x1440@144.001", position = "5360x1426", scale = "1" })
hl.monitor({ output = "HDMI-A-1", mode = "preferred", position = "4999x346", scale = "1" })

-------------------
---- ENVIRONMENT --
-------------------

hl.env("XCURSOR_THEME", "Bibata-Modern-Ice")
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")

-------------------
---- AUTOSTART ----
-------------------

hl.on("hyprland.start", function()
    hl.exec_cmd("noctalia")
    hl.exec_cmd("kwepaperpicker")
    hl.exec_cmd("vesktop")
end)

-----------------------
---- LOOK AND FEEL ----
-----------------------

hl.config({
    general = {
        gaps_in = 5,
        gaps_out = 10,
        border_size = 2,
        layout = "dwindle",
        col = {
            active_border = "rgba(82d3e0ff)",
            inactive_border = "rgba(3f484aff)",
        },
    },
    decoration = {
        rounding = 6,
        rounding_power = 2,
        active_opacity = 0.95,
        inactive_opacity = 0.8,
        shadow = {
            enabled = true,
            range = 10,
            render_power = 3,
            color = 0xee1a1a1a,
        },
        blur = {
            enabled = true,
            size = 3,
            passes = 1,
            noise = 0.0,
            contrast = 0.9,
            brightness = 0.89,
            vibrancy = 0.1696,
        },
    },
    animations = {
        enabled = true,
    },
    input = {
        kb_layout = "us",
        follow_mouse = 1,
        sensitivity = 0,
        numlock_by_default = true,
        repeat_rate = 25,
        repeat_delay = 600,
        touchpad = {
            natural_scroll = false,
        },
    },
    misc = {
        disable_hyprland_logo = true,
        force_default_wallpaper = 0,
    },
    binds = {
        scroll_event_delay = 150,
    },
})

hl.window_rule({
    name = "kitty-floating",
    match = { class = "^kitty$" },
    float = true,
    size = "1066 587",
})

hl.window_rule({
    name = "noctalia-settings",
    match = { class = "^dev\\.noctalia\\.Noctalia$" },
    float = true,
    size = "1020 900",
})

hl.layer_rule({
    name = "noctalia",
    match = { namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$" },
    no_anim = true,
    ignore_alpha = 0.5,
    blur = true,
    blur_popups = true,
})

---------------------
---- WORKSPACES ----
---------------------

-- Global workspace IDs per output: DP-1 1-9, DP-2 11-19, HDMI-A-1 21-29.
-- The extra slots 7-9 stay unnamed dynamic workspaces; HDMI-A-1 is all dynamic.
local workspace_offsets = {
    ["DP-1"] = 0,
    ["DP-2"] = 10,
    ["HDMI-A-1"] = 20,
}

local dp1_names = { "♛", "♦", "♠", "♣", "♥", "♚" }
local dp2_names = { "♛²", "♦²", "♠²", "♣²", "♥²", "♚²" }

for i, name in ipairs(dp1_names) do
    hl.workspace_rule({
        workspace = tostring(i),
        monitor = "DP-1",
        default_name = name,
        persistent = true,
        default = i == 1,
    })
end

for i, name in ipairs(dp2_names) do
    hl.workspace_rule({
        workspace = tostring(10 + i),
        monitor = "DP-2",
        default_name = name,
        persistent = true,
        default = i == 1,
    })
end

for slot = 7, 9 do
    hl.workspace_rule({ workspace = tostring(slot), monitor = "DP-1" })
    hl.workspace_rule({ workspace = tostring(10 + slot), monitor = "DP-2" })
end

for slot = 1, 9 do
    hl.workspace_rule({
        workspace = tostring(20 + slot),
        monitor = "HDMI-A-1",
        default = slot == 1,
    })
end

local function slot_workspace(slot)
    local monitor = hl.get_active_monitor()
    local offset = monitor and workspace_offsets[monitor.name] or 30
    return tostring(offset + slot)
end

---------------------
---- KEYBINDINGS ----
---------------------

-- Noctalia shell
hl.bind("SUPER + Space", hl.dsp.exec_cmd("noctalia msg panel-toggle launcher"))
hl.bind("SUPER + SHIFT + C", hl.dsp.exec_cmd("noctalia msg panel-toggle clipboard"))
hl.bind("SUPER + SHIFT + W", hl.dsp.exec_cmd("noctalia msg panel-toggle wallpaper"))
hl.bind("SUPER + ALT + S", hl.dsp.exec_cmd("noctalia msg settings-toggle"))
hl.bind("SUPER + ALT + R", hl.dsp.exec_cmd("noctalia msg config-reload"))
hl.bind("SUPER + SHIFT + B", hl.dsp.exec_cmd("noctalia msg bar-toggle"))
hl.bind("SUPER + SHIFT + D", hl.dsp.exec_cmd("noctalia msg dock-toggle"))
hl.bind("SUPER + ALT + W", hl.dsp.exec_cmd("noctalia msg panel-toggle theblackdon/theme-switcher:wallpapers"))
hl.bind("SUPER + R", hl.dsp.exec_cmd("noctalia msg plugin theblackdon/theme-switcher:wallpaper-ipc all next"))
hl.bind("ALT + Tab", hl.dsp.exec_cmd("noctalia msg window-switcher hold"))
hl.bind("ALT + SHIFT + Tab", hl.dsp.exec_cmd("noctalia msg window-switcher hold reverse"))
hl.bind("SUPER + L", hl.dsp.exec_cmd("noctalia msg session lock"))
hl.bind("CTRL + ALT + Delete", hl.dsp.exec_cmd("noctalia msg panel-toggle session"))
-- Super+Alt+U opens Umbriel Settings in Umbriel; not applicable here.

-- Applications
hl.bind("SUPER + Return", hl.dsp.exec_cmd("kitty"))
hl.bind("SUPER + CTRL + T", hl.dsp.exec_cmd("kitty"))
hl.bind("SUPER + T", hl.dsp.exec_cmd("ghostty --gtk-single-instance=true"))
hl.bind("SUPER + Z", hl.dsp.exec_cmd("/home/don/.local/bin/ghostty --title=TuiOS --class=com.tuios.TuiOS -e /home/don/.nix-profile/bin/tuios"))
hl.bind("SUPER + F", hl.dsp.exec_cmd("lgl-luciole"))
hl.bind("SUPER + S", hl.dsp.exec_cmd("steam"))
hl.bind("SUPER + D", hl.dsp.exec_cmd("flatpak run com.discordapp.Discord"))
hl.bind("SUPER + B", hl.dsp.exec_cmd("helium --enable-features=VaapiVideoDecoder,PlatformHEVCDecoderSupport"))
hl.bind("SUPER + O", hl.dsp.exec_cmd("/run/current-system/sw/bin/flatpak run --branch=stable --arch=x86_64 --command=obs com.obsproject.Studio"))
hl.bind("SUPER + V", hl.dsp.exec_cmd("/home/don/.local/bin/veadotube-mini"))
hl.bind("SUPER + G", hl.dsp.exec_cmd("Telegram"))
hl.bind("SUPER + SHIFT + F", hl.dsp.exec_cmd("firebotv5"))
hl.bind("SUPER + ALT + E", hl.dsp.exec_cmd("lgl-emoji-picker"))
hl.bind("SUPER + ALT + V", hl.dsp.exec_cmd("kitty -e vm-curator"))
hl.bind("SUPER + CTRL + W", hl.dsp.exec_cmd("lgl-papercutter"))
hl.bind("CTRL + ALT + F", hl.dsp.exec_cmd("/home/don/Documents/fifine-control-deck-0.12.8-x86_64.AppImage"))

-- Custom commands
hl.bind("SUPER + CTRL + F", hl.dsp.exec_cmd("kitty --hold fastfetch"))
hl.bind("SUPER + SHIFT + X", hl.dsp.exec_cmd("ghostty --wait-after-command -e ki"))
hl.bind("SUPER + ALT + F", hl.dsp.exec_cmd("ghostty --wait-after-command -e fastfetch"))
hl.bind("SUPER + ALT + K", hl.dsp.exec_cmd("ghostty -e kx"))
hl.bind("SUPER + H", hl.dsp.exec_cmd("herdr-app"))
hl.bind("SUPER + ALT + D", hl.dsp.exec_cmd("gyro4u"))
hl.bind("ALT + SHIFT + W", hl.dsp.exec_cmd("kwepaperpicker toggle"))
hl.bind("CTRL + ALT + SHIFT + W", hl.dsp.exec_cmd("kwepaperpicker"))
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd("noctalia msg screenshot-region"))

-- Screenshots
hl.bind("Print", hl.dsp.exec_cmd("noctalia msg screenshot-fullscreen"))
hl.bind("SHIFT + Print", hl.dsp.exec_cmd("noctalia msg screenshot-region"))
hl.bind("ALT + Print", hl.dsp.exec_cmd("noctalia msg screenshot-window"))
hl.bind("SUPER + SHIFT + A", hl.dsp.exec_cmd("noctalia msg screenshot-annotate"))
hl.bind("SUPER + CTRL + A", hl.dsp.exec_cmd("noctalia msg annotate"))

-- Window and tiling
hl.bind("SUPER + Left", hl.dsp.focus({ direction = "left" }), { repeating = true })
hl.bind("SUPER + Down", hl.dsp.focus({ direction = "down" }), { repeating = true })
hl.bind("SUPER + Up", hl.dsp.focus({ direction = "up" }), { repeating = true })
hl.bind("SUPER + Right", hl.dsp.focus({ direction = "right" }), { repeating = true })
hl.bind("SUPER + SHIFT + Left", hl.dsp.window.swap({ direction = "left" }))
hl.bind("SUPER + SHIFT + Down", hl.dsp.window.swap({ direction = "down" }))
hl.bind("SUPER + SHIFT + Up", hl.dsp.window.swap({ direction = "up" }))
hl.bind("SUPER + SHIFT + Right", hl.dsp.window.swap({ direction = "right" }))
hl.bind("SUPER + C", hl.dsp.window.move({ into_group = "left" }))
hl.bind("SUPER + E", hl.dsp.window.move({ out_of_group = true }))
hl.bind("SUPER + W", hl.dsp.window.float({ action = "toggle" }))
hl.bind("SUPER + Q", hl.dsp.window.close())
hl.bind("SUPER + CTRL + Escape", hl.dsp.window.kill())
hl.bind("ALT + F", hl.dsp.window.fullscreen())
hl.bind("SUPER + Page_Up", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
hl.bind("SUPER + K", hl.dsp.window.pin({ action = "toggle" }))
-- Overview, minimize, show desktop, layout-master count/toggle, extent cycling,
-- shortcut inhibition and zoom have no built-in Hyprland equivalents.

-- Workspaces and outputs
for slot = 1, 9 do
    local index = slot
    hl.bind("SUPER + " .. slot, function()
        hl.dispatch(hl.dsp.focus({ workspace = slot_workspace(index) }))
    end)
    hl.bind("SUPER + SHIFT + " .. slot, function()
        hl.dispatch(hl.dsp.window.move({ workspace = slot_workspace(index) }))
    end)
end

hl.bind("SUPER + CTRL + Down", hl.dsp.focus({ workspace = "m+1" }), { repeating = true })
hl.bind("SUPER + CTRL + Up", hl.dsp.focus({ workspace = "m-1" }), { repeating = true })
hl.bind("SUPER + mouse_up", hl.dsp.focus({ workspace = "m-1" }))
hl.bind("SUPER + mouse_down", hl.dsp.focus({ workspace = "m+1" }))
hl.bind("SUPER + ALT + mouse_up", hl.dsp.window.move({ workspace = "m-1" }))
hl.bind("SUPER + ALT + mouse_down", hl.dsp.window.move({ workspace = "m+1" }))
hl.bind("SUPER + CTRL + ALT + Down", hl.dsp.window.move({ workspace = "m+1" }))
hl.bind("SUPER + CTRL + ALT + Up", hl.dsp.window.move({ workspace = "m-1" }))
hl.bind("SUPER + CTRL + Left", hl.dsp.focus({ monitor = "l" }), { repeating = true })
hl.bind("SUPER + CTRL + Right", hl.dsp.focus({ monitor = "r" }), { repeating = true })
hl.bind("SUPER + CTRL + SHIFT + Left", hl.dsp.window.move({ monitor = "l" }))
hl.bind("SUPER + CTRL + SHIFT + Right", hl.dsp.window.move({ monitor = "r" }))

-- Scratchpad extras (Hyprland special workspace)
hl.bind("SUPER + CTRL + Space", hl.dsp.workspace.toggle_special("scratchpad"))
hl.bind("SUPER + CTRL + SHIFT + Space", hl.dsp.window.move({ workspace = "special:scratchpad" }))

-- Media, volume and brightness (routed through Noctalia OSDs)
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("noctalia msg volume-up"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("noctalia msg volume-down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("noctalia msg volume-mute"), { locked = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("noctalia msg mic-mute"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("noctalia msg media toggle"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("noctalia msg media next"), { locked = true, repeating = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("noctalia msg media previous"), { locked = true, repeating = true })
hl.bind("XF86AudioStop", hl.dsp.exec_cmd("noctalia msg media stop"), { locked = true })
hl.bind("SHIFT + XF86AudioRaiseVolume", hl.dsp.exec_cmd("noctalia msg volume-up 1"), { locked = true, repeating = true })
hl.bind("SHIFT + XF86AudioLowerVolume", hl.dsp.exec_cmd("noctalia msg volume-down 1"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("noctalia msg brightness-up"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("noctalia msg brightness-down"), { locked = true, repeating = true })
