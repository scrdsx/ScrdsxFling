# Scrdsx Fling

Script for **Fling Things and People** (Roblox) on the Herbata-style click GUI (same kit as ScrdsxRobRush).

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/scrdsx/ScrdsxFling/main/loader.lua?t=" .. os.time()))()
```

RightShift toggles the menu.

- **Player:** Ghost (desync: others see you underground / in the sky / frozen / jittering / spinning; a local outline shows where
  the server thinks you are), Anti-grab, Anti-ragdoll, Anti-void, Anti-fling.
- **Fling:** Grab learner, Strength (launch whatever you let go of), Fling aura, Pin (freeze held toys in the air to build).
- **Players:** pick a player -> Fling, Bring, Void, Go to, Spectate, Loop fling.
- **Visuals:** ESP (box, name, health, distance, flags: TARGET / FRIEND / IN YOUR HANDS / RAGDOLL, off-screen arrows), chams.
- **Movement:** speed, fly, noclip, infinite jump, click teleport.

## How it knows things
- "Held" / "we own it" = `BasePart.ReceiveAge == 0` (or `isnetworkowner`). Grabbing in FTAP hands the grabber network ownership.
- No remote names are hardcoded. The **Grab learner** watches the game's own `FireServer` while you grab something once and
  replays that call on other parts (`ScrdsxFling/learned.json`). The struggle remote is found by name (`struggle`) or skipped.

## Not verified
Nothing has been run in a live server yet. The probe (`tools/probes/fling_probe.lua`) records remotes, value changes and
ownership flips while you grab / get grabbed; its report decides what to fix first.

`python build.py` writes the module list into loader.lua and bundles `dist/ScrdsxFling.lua`.
