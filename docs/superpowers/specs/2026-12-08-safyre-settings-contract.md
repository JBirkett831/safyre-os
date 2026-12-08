# Safyre Settings ⇄ meniscus contract

Both sides must match this exactly. Every key is optional; a missing key means
"meniscus default". Unknown keys are kept by the app and ignored by meniscus.

## `$XDG_CONFIG_HOME/safyre/settings.toml` (default `~/.config/safyre/settings.toml`)

```toml
[display."eDP-1"]          # key = connector name as in outputs.json
enabled = true
mode = "2560x1600@60.000"  # WxH@refresh-Hz (refresh with 3 decimals), must be one of the listed modes
scale = 2.0                # 1.0 .. 3.0, steps of 0.25
position = [0, 0]          # logical px, top-left of this monitor in the desk

[night_light]
enabled = false
temperature = 4000         # kelvin, 2500 .. 6500
schedule = "manual"        # "manual" | "sunset" (19:00–07:00 local) | "custom"
from = "19:00"             # used when schedule = "custom"
to = "07:00"

[keyboard]
layouts = ["us"]           # xkb layout names, first = default
variants = [""]            # same length as layouts ("" = none)
options = ""               # xkb options, e.g. "grp:alt_shift_toggle"
repeat_delay = 400         # ms, 150 .. 1000
repeat_rate = 30           # per second, 5 .. 60

[touchpad]
tap_to_click = true
natural_scroll = false     # false = traditional (fingers down = page down), meniscus's current behaviour
speed = 0.0                # libinput accel speed -1.0 .. 1.0
disable_while_typing = true

[mouse]
natural_scroll = false
speed = 0.0

[look]
wallpaper = ""             # absolute path to an image; "" = none
background = "#fbfbfa"     # page colour when there is no wallpaper
cursor_size = 24

[power]
lock_after = 600           # seconds of no input before locking; 0 = never
sleep_after = 0            # seconds of no input before suspend; 0 = never

[clock]
format_24h = true
```

meniscus re-reads the file when it changes and applies everything live
(keyboard: new keymap to the seat; input: to every libinput device, and to
devices that appear later; display: mode/scale/position/enabled per output;
power: restart its swayidle helper with the new times). Invalid value → log a
line, keep the previous value for that key only.

## `$XDG_RUNTIME_DIR/meniscus/outputs.json`

Written by meniscus at start and whenever outputs or their state change
(atomic: temp + rename).

```json
{"outputs":[{"name":"eDP-1","make":"Apple","model":"Built-in","physical_mm":[286,179],
  "enabled":true,"current":"2560x1600@60.000","scale":2.0,"position":[0,0],
  "modes":["2560x1600@60.000","1920x1200@60.000"]}]}
```

## `meniscus --list-bindings`

Prints one shortcut per line, tab-separated: `keys<TAB>what it does`, e.g.
`Super+Enter\tOpen Safyre Terminal`. Exit 0. Needs no display.
