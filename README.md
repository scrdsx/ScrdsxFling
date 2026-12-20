# Scrdsx Fling

Script for **Fling Things and People** (Roblox) on the Herbata-style click GUI (same kit as ScrdsxRobRush).

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/scrdsx/ScrdsxFling/main/loader.lua?t=" .. os.time()))()
```

RightShift toggles the menu.

- **Player:** Ghost (desync: others see you underground / in the sky / frozen / jittering / spinning, with a local marker),
  Anti-grab (spams the game's own `Struggle`), Anti-correction (blocks the server's freeze / teleport-back and logs every flag),
  Anti-ragdoll, Anti-void, Anti-fling.
- **Aim:** FOV target, Grab aimbot (camera onto the target inside reach), Trigger grab, Silent grab (Q: long-range grab with the
  real grab calls, Q again throws, X drops, I/O distance), Throw aim (ballistic arc with lead), Trajectory preview.
- **Fling:** Strength (overrides the game's 100 studs/s throw cap), Fling aura (away / void / sky), Custom grab carry settings.
- **Players:** pick a player -> Fling, Bring, Void, Sky, Go to, Spectate, Loop fling.
- **Toys:** full 220-toy catalog from MenuToysData (price, toy points, owned), searchable spawner, spawn loop, clear my toys,
  **Toy rig** (IK legs with planted feet you stand on, arms that walk / long legs + arms / long arms / spider / halo / orbit / wings / tail / grab shield),
  **Builder** (wall, floor, stairs, tower, ring, dome, ball, pyramid, bridge to crosshair, cage that follows a player; ghost
  preview; save / load builds to `ScrdsxFling/builds`), **Toy storm** (orbit / ram / rain / crush a player with your toys), **Bomb rain**, builds that top themselves up,
  delete spare toys when the limit is full and use loose map toys,
  magnet, Pin, Toy ESP.
- **Auto:** slot auto-spin on the game's SlotTime timer (coins tracker), plot claim from anywhere, preserve plot time,
  walk through plot barriers, anti-AFK.
- **Server:** server hop (smallest / random / biggest), rejoin, copy join script, join / leave alerts, grab alerts.
- **HUD:** watermark pill (you / ping / fps / players), status card, draggable keybinds panel with on/off pills, target card
  with avatar, module list with accent bars.
- **Visuals:** ESP (box, name, health, distance, HELD / IN YOUR HANDS / RAGDOLL / AIM / TARGET / FRIEND flags, arrows), chams.
- **Movement:** speed, fly, noclip, infinite jump, click teleport.

## Game facts (from the 2026-12-20 ScrdsxDumper dump, place version 6005)
See the header of `src/game/net.lua`: grab = `GrabEvents.CreateGrabLine(part, offset)` -> `ExtendGrabLine(dist)` ->
`SetNetworkOwner(part, camera.CFrame)`, release = `DestroyGrabLine(part)`, throw = client-side velocity clamped 50..100,
reach 20 (30 with Farther Reach), `LocalPlayer.IsHeld`, `CharacterEvents.Struggle`, toy spawn/destroy remotes, and the server's
correction reasons (NonsenseGrab, GotMovedQuickly, GotTeleported, TeleportedOtherPlayer, MovedOtherPlayerTooQuickly, Flying).

## Not verified
Nothing has been run in a live server. Unknown until tested: whether the server accepts grabs past reach with a spoofed camera
position (it may answer NonsenseGrab), how fast a held player may be moved before MovedOtherPlayerTooQuickly, and whether
toys spawn at a far "at crosshair" camera. Anti-correction's flag log is how to find out.

`python build.py` writes the module list into loader.lua and bundles `dist/ScrdsxFling.lua`.
