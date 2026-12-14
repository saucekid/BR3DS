# Decisions

Choices made while porting that affect look, rules or scope, with the reason.

## Rendering

**Reference renders.** `tools/godot/shot.gd` renders `main.tscn` in Godot 4.1.4 (scripts stripped, autoplay off, dialogue UI and the black "viewblocker" loading rect hidden) from the CameraManager sockets. `--lighting` renders Godot's lighting-only debug view. `tools/ab_compare.py --stretched` puts an Azahar capture beside one. Lighting is tuned against these.

**Posterize off.** The scene has a visible "posterization test" node, but Godot's own renders of the scene use all 256 levels per channel, so it has no visible effect in the original. The port leaves it off (renderer setting `posterize`).

**Light model (second version).** Godot sums omni lights in linear space (`color * energy * NdotL * att`, with `att = max(1-(d/r)^4,0)^2 * d^-decay`), multiplies by the linear albedo, then applies ACES (white 1.0, so radiance clips at 1), sRGB, and brightness/contrast/saturation. On PICA:
- each light's distance LUT holds `att * energy * exposure / 4` for the light's peak energy; animated energy scales the light colour instead of rebuilding the LUT. The lighting unit therefore outputs light/4, and combiner stage 1 scales it back up ×4, so up to 4× overlapping light survives the hardware clamp;
- combiner: `tex*tex` (sRGB to about linear) × light → radiance x; then `1-(1-x)^4` stands in for `srgb(aces(x))` (max error 0.06); then brightness/contrast (see `renderer3d.cpp`).

The first version applied the curve to the light before multiplying by the texture. Overlapping lights then clipped to flat full brightness and washed out the texture detail. Godot's lighting-only render showed it.

**Saturation moved out of the frame.** The original's post-process saturation (0.26 in main) is static: no animation track changes it. It no longer fits in the combiner alongside the curve, so it's split between:
- light colours, desaturated at runtime by the scene's value;
- textures, desaturated to 0.55 at pack time (`TEX_SATURATION` in `pack.py`).

**Tuned constants.** `exposure 0.6`, light-colour gamma 2.2 (true sRGB). Mean colour against Godot: home 85/75/59 vs 84/68/57; dealer view 57/50/43 vs 55/43/36.

**Textures uncompressed in romfs.** `tex3ds -z none`: bigger files, but the CPU no longer decompresses each texture. Load time fell from 12.1 s to 5.4 s in Azahar (before hero textures grew).

**Hero textures at 512 px.** Textures used by hero meshes (table, shotgun, dealer, health counter, items) may be up to 512 px; everything else is capped at 256. Romfs textures grow to 28 MB and load time to about 7.5 s in Azahar.

**Anti-aliasing.** The top screen renders supersampled and the display transfer downsamples: 2×2 (480×800) with the 3D slider off; 2× along the framebuffer width for each eye in 3D, to fit VRAM. Fragment cost on real hardware is 4× (mono); dev toggle X. Falls back to no AA if VRAM allocation fails.

**Shadows: one soft shadow map instead of per-light cube maps.** In the original, the table's corner lights cast omni (cube-map) shadows, which is far too expensive on PICA. The port renders one 256×256 perspective shadow map from a virtual light at the energy-weighted centre of the shadow-casting lights over the table, looking straight down with a 120° cone.
- It attenuates only the 2 strongest shadow-casting lights, so shadows stay partial as in the original, where each light's shadow falls in a different place.
- Casters are opaque meshes that reach above the table surface and overlap the table area, excluding room-sized geometry and anything within 1.5 units of the light.
- The map stores linear depth (W-buffer) and is sampled in PICA's perspective shadow mode.
- Soft edges: after the depth pass, the casters are drawn 8 more times, offset by 1–2 texels, with a partial "lit" intensity. PICA keeps the minimum per texel, and a lit sample returns it, so each shadow gets a gradient edge; the 2×2 filtered lookup smooths it further.
- The map is re-rendered only when a caster or the light moves (FNV hash of caster transforms and skeleton pose serials).
- Note: "light_tabletop interior" is not the table light; its cull mask (0xFFF40000) only reaches special layers.

Dev toggle: A.

## Game flow

**Flow layer.** `src/game/flow.cpp` stages the rules (`src/game/rules.cpp`) on the table with the original's own animations, camera sockets and pacing: dealer arrival, health counter boot, item grabbing, shells shown then loaded, shooting, ejecting, dealer turns. A small step runner (`seq.h`) stands in for the original's awaits; animation method keys (eject, health update, examine shell, phone text, cuffs) trigger the moments they trigger in the original.

**Data comes from the user's game at build time.** `tools/pack.py` writes `romfs/data/layout.txt` (camera sockets, shell slots, item grid nodes and offsets, health symbols, eject meshes, shell colours) from `main.tscn`. `tools/godot/strings.gd` writes `romfs/data/text_EN.txt` from the game's own localization. Both are git-ignored like the rest of `romfs/`.

**Shells and items are props.** The shell and item instance scenes are packed separately and drawn at transforms inside the table scene (lit by its lights, casting shadows) instead of being merged into it. Live and blank shells are two copies of the shell scene, tinted with the original's live/blank colours.

**Temporary simplifications, to be replaced:**
- The dialogue line uses the system font on a dark backdrop, not the original font and UI.
- The bottom screen is a text console (prompt, both item grids, cursor). The designed bottom-screen UI is a later slice.
- The item box: grabbed items appear in front of the camera with no briefcase animation.
- Deaths: being shot is a short blackout and the health update. The defibrillator, true death and heaven sequences are not staged yet.
- The barrel segment does not visibly come off after the handsaw.
- No audio yet.
- No intro, waiver or round indicator.
- A normal death restarts the batch with a fresh seed, without the death scene.

**Dev controls (BR3DS_DEV builds):**
- L+R together: jump to the next batch.
- Hold ZR: 4× speed.
- SELECT: free socket camera (L/R cycle sockets, Y debug lighting, X anti-aliasing).
- SELECT+START: exit.

## Health counter and table details

**3D text (Label3D) is baked at pack time.** Each label is drawn once with the game's own font (from the user's files) into a white texture on a quad. The player's name, which the original fills in from the signed waiver, is baked as "PLAYER" until the waiver exists.

**Glowing displays.** Materials whose look is a flat, full-strength emission colour (the counter's symbols and lines) are drawn unshaded. Their texture keeps only its alpha, stored as `la4`; the colour is mixed 51% toward white. This reproduces how the original's ACES tonemapping turns the pure green into a pale mint, measured against a Godot render of the same view (`docs/evidence/counter-vs-godot.png`: brightest pixels 230/255/218 there, 225/255/225 here). These planes are also drawn without back-face culling: they come from Godot-generated plane meshes whose winding is the reverse of the imported models.

**Sawn-off barrel.** The "shotgun cut segment" node is hidden by the original's `HideSegment` animation key. After the shot, the camera goes to "grow barrel" and the segment fades back in, with the original's timing.

**Shells in the compartment** keep the original instance root's scale but not its rotation (the original replaces it on spawn). They are placed relative to the compartment every frame, so they fall away with it when it flips.

## Table presentation details (round intro, items, small motions)

- **Bottom screen.** A "table monitor" in the counter's mint phosphor style: charges, whose turn, cuff/sawn-off state, the shells you know, both item grids (icons are rendered from the item models at start-up and recoloured), and touch buttons. Charges show only while the counter is on, and a last single charge flashes (0.6 s cycle) like the counter's digit.
- **Dialogue box.** Uses the original box geometry (a 38.93 × 1.748 panel at Godot y 424, scaled to 400 px), the receipt font from the game, typed at 0.02 s per character with the text-shaker jitter. Compared against Godot in `evidence/dialogue-vs-godot.png`. The font is 1.25× the nominal size because the bcfnt line feed includes leading.
- **Health counter boot.** Names and divider light up first; the charges appear 0.85 s later (the original's beep point; no audio yet). At 1 HP the digit plays the game's own "flicker digit" animation.
- **Blinking LEDs.** The 112 `BlinkerBranch` lights from main.tscn (red on the table device, green on the audio rack) swap between their two materials with each light's own random delay range.
- **Round indicator.** Before round I of each batch the camera goes to the counter, the marker is set to the batch's position and plays "round blinking" for 2 s.
- **Item intro.** At the first item round, the dealer says the "more interesting" line facing you, the compartments and briefcase open, and the item-count lines play once. The flags last for the session only (there is no save yet). Leftover items are cleared with "clear items" when a batch is won.
- **Item motion.** As in ItemManager.LerpItem: 0.45 s ease(0.4) lerp from the briefcase pose to the in-hand pose, then from wherever it is to the slot (grid node + the item's own offset). The first placement flashes the grid indicator for 1 s.
- **Hover lift.** Pointing at an item (your turn, or while stealing) raises it along its PickupIndicator axis (originalAxis → axisOffset over `dur`), packed per item as `hover|` lines.
- **Shakes.** A live shot shakes the camera for 0.3 s (CameraShaker, intensity 1 world unit split ±0.5). While you hold the shotgun deciding, it jitters up to 0.015 every 0.05 s (ObjectShaker).
- **Not yet:** sounds tied to these (beep, item grab/place, shell drops), barrel smoke after a live shot, and the decision-text "fire" scale pop.

## Bottom screen: your side of the table

- The bottom screen is a top-down render of your half of the real table (lit, shadows, the items in their slots), with "up" toward the dealer. It is re-rendered into one shared 512x256 VRAM texture only when something on it changes (items, the gun, the prompt), so it costs no frame time while you think.
- It shows only when the move is yours (your turn, placing an item, stealing with adrenaline, the gun in hand) and fades to black for camera moves, dialogue and the dealer's turn.
- Touch: touching an item shows its card (name in the counter's dot font, description in the receipt font) and lifts it on the top screen; holding it 0.6 s (a bar fills) uses it. Tap or swipe up on the shotgun to pick it up. Placing: tap a pulsing empty slot. Stealing: the dealer's half, tap the item. Gun in hand: DEALER / YOU over the dimmed table. The D-pad cursor shows the same card.
- The shotgun rests between your grids with the stock toward you (that is where the original puts it), so it is a touch target in place rather than a tab at the top edge.

## Shot, revival, choice text, audio

- Live shot: the muzzle light (199 → 0 in 0.1 s), the flash model for 0.04 s, a warm wash for the contrast spike (0.3 s), a 0.3 s camera shake, and 82 smoke puffs from the barrel (the smoke texture, drawn as soft sprites).
- Shot yourself and survived: DeathManager's timing: black, the defib sound at 0.4 s, at 1.25 s the heartbeat, the revival brightness, the paddles and a shake; 0.6 s later they are taken away.
- DEALER / YOU fade in over 1 s with the gun in hand; the one pointed at brightens 0.4 → 1.0 in 0.1 s (TextInteraction).
- Audio: short sounds are resident PCM (32 kHz), long ones are Ogg streams on a decoder thread. Animation audio tracks play through their speaker node with the clip's start and end offsets and the node's volume and pitch; a node plays one sound at a time, as an AudioStreamPlayer does. Typing clicks every 0.02 s at pitch 0.5–0.6. Music per batch (MusicManager) behind the original's low-pass (156 Hz, 436 Hz in the last batch), silent while you are dead, opening up after the revival. The DSP's biquad is unstable that low, so a one-pole stage does the cutoff with a gentle biquad above it.
- Emulator: Azahar needs `sdmc:/3ds/dspfirm.cdc` in its virtual SD for NDSP, as a real console does.

## Killing shot, PLAYER WINS, waiver view, dev quick start

- **Killing shot** (ShotgunShooting, live shell on the dealer with health reaching 0): time slows to 0.2 and eases
  back to 1 over 7 s (TimeScaleManager: `ease(c, 0.4)`, its own clock scaled by time itself). The pitch-shifted
  speakers go 0.1 -> their pitch on the same curve; the port applies that to the music stream (`audio::setPitch`).
- **Blood splatter**: 0.17 s after the shot the splatter sound (pitch 0.3..0.5) and the four `textures/blood` layers,
  0.08 s apart, drawn additively over the top view (the plane's material is `blend_mode = add`) and fading out over
  2 s. The layers are packed to 256x128 rgb565 (`romfs:/ui/splatter0..3.t3x`).
- **End of a batch** follows DeathManager.Kill -> UpdateDisplayRoutine(showPlayerWin) -> EndMainBatch: camera to the
  counter at 2.2 s, the dealer's zero shown at 3.0 s with the counter noise, counter off at 4.0 s, PLAYER WINS (the
  baked `indicator_player win` Label3D) with its jingle at 5.0 s for 2.33 s, then the next batch with no prompt.
  The final batch's ending (briefcase, car, stats) is still a placeholder.
- **Waiver on the bottom**: shown only once the pickup animation is over (the Signature prompt), rendered with only
  the machine's subtree (`renderView(..., isolate)`) on black. Key hitboxes are each key collider mesh's projected
  bounds, so Backspace (wide) and Enter (tall) match their shapes.
- **Fades**: the bottom view rises out of black over 0.45 s (smoothstep); the top fades in from black over 1.2 s at
  the start of the game and after every blackout.
- **Dev** (BR3DS_DEV): SELECT on the title goes straight into the game with the waiver signed; L+Y sets up the
  killing shot (last round, dealer at 1, live shell first).
- `tools/azahar_shot.ps1` finds the bottom screen from a capture (any window size); `-Seconds` is the wait before
  the first key, so keep it short and put waits in `-Keys`.
- **Text turning into boxes**: `C2D_Prepare` does not set the blender, and the 3D passes leave it opaque
  (ONE/ZERO after posterize) or in logic-op mode. `begin2D()` restores alpha blending at the start of every 2D pass.
- **The name on the counter**: Label3D text is baked, so for `text_player` (the signed name, SetupHealth) and
  `indicator_player win` (`PLAYERWIN` "%s WINS!") the pack also writes the font's glyphs at the bake's raster size
  (`romfs/ui/counterglyphs.bin`) and each label's bake layout (`label|...` in the layout). When the name is set,
  the CPU composes it like the bake (same alignment, stretched to 256x64, Morton-tiled white + alpha) into a
  texture that replaces the label's own, so it lights, posterizes and lies in the counter's plane like DEALER.
  It is composed once per name. A render-to-texture version drew nothing, and a VRAM copy needs its source kept
  until the queued copy runs.
- **Texture pages in the emulator**: the runtime label texture sits in 4 KB pages of its own. Sharing a page
  with vertex data rewritten every frame made Azahar re-upload it each frame (a third of full speed).
- **The GPU heap was full**: textures (32 MB), the scenes' geometry and the resident sounds left 270 KB of the
  64 MB linear heap at the title, so buffers made during play (the dealer's skinned eyes) failed to allocate.
  The eyes vanished and Azahar crawled at 18% on writes through the null pointer. The linear heap is now 76 MB
  (11 MB free in play, shown as `lin` on the dev line). Skinning and the shadow pass skip a buffer that could not
  be allocated, and audio leaves a 2 MB reserve. The dealer's head stays simplified: at full detail it cost more
  memory than it was worth.
- **Inside the open table**: the original's lamps each shadow from their own angle, so little light reaches the
  machinery inside the table when it opens. One top-down shadow map lets light straight down through the
  openings, so the `tabletop interior_table pivot` subtree is lit at half strength (`kUnderTable`, matched to
  the original by eye). Shadowing every lamp there left it pure black. Making the tabletop a caster, or framing
  the shadow map on its real bounds, streaked the wooden rim, so the map keeps its default frame. The table is
  looked up in the first scene that has one: the title menu renders first, and the lookup used to stop there.
- **Your death** (DeathManager.Kill "player"): the shell is ejected as the screen goes black (DeathEjection). The
  bottom screen goes black too. After the revival the camera goes to the counter, the loss shows 0.8 s later with
  its noise, and at one charge left "CAREFUL, NOW ..." shows for 3 s, once a batch (HealthCounter).
- **Blood splatter fade**: the original fades the additive plane in linear light before the sRGB output, so it
  stays visible most of its 2 s. Here the alpha is `(1 - t/2)^(1/2.2)`.
- **Dealer shot by you** (DeathManager.Kill + ShootingDealerEjection + UpdateDisplayRoutine): crash at 0.4 s with
  "player eject shell2", the gun down 2 s later, the camera to the counter at 2.2 s, the loss shown 0.8 s on, back
  to the dealer 0.7 s later, then he returns. After PLAYER WINS the camera turns to the dealer (MainBatchSetup).

## Intro (IntroManager) and audit fixes

- **The bathroom intro**: a Main game now starts in the restroom, as the original does. The camera follows the
  scene's own Camera node while `intro parent/animator_intro` plays:
  - "camera idle bathroom": the view clears after 0.5 s with the music (behind its low-pass) and the restroom
    ambience, and the door prompt comes 3 s later.
  - "camera exit bathroom": 5 s later, the backroom door can be kicked.
  - "camera enter backroom": its method keys drive the rest. KickDoorLobby: 0.25 s on, the music opens to 20 kHz
    over 5 s (FilterController, ease 0.4) and the ambience stops. PanFilter closes it again. BeginGame hides the
    club and runs MainBatchSetup.

  The animation keeps carrying the camera to the seat for its last 1.89 s (or until the game first moves the
  camera), then the rig takes over from that pose. The first batch does not lerp to the dealer (`lerping` is
  false until the first round setup).
- **Door prompt**: the original's mouse brackets on the door become one bracketed button on the bottom screen
  (tap it or press A). The pills and the CRT only appear once the original has a save file, so a first play has
  neither, and neither does the port. The mouse hint is left out.
- **Dev quick start** (SELECT on the title) skips the intro along with the waiver.
- **Blockout.HideClub**: the restroom and the `_CLUB` lights and mesh in the backroom are hidden when the game
  begins. The port never hid them, so the club lights were lighting the room the whole game.
- **Round indicator hum**: it loops from the moment the display lights (not 0.8 s later) and is stopped before
  the shutdown sound (`speaker_roundHum.stop()`); it used to play on after the round screen. The other looping
  `.stop()` calls in the scripts (double-or-nothing slots, god mode, the ending) are not in the port.

## Club light, signed name, streams, scripted tests

- **The club light under the balcony** (BpmLight): from MainTrackLoad it re-plays "hit" (energy 89 → 16 over
  0.4 s) every `bpmIncrement` of the batch's track (0.41/0.42/0.47 s), exported as the sixth field of the
  `music|` layout line. It stops when HideClub hides the light.
- **The waiver machine view** was rendered as a second full 3D pass every frame (30 FPS at the machine). It is
  now re-rendered only when a hash of the machine subtree (transforms, visibility, material swaps) or its
  framing changes.
- **The signed name on the release form**: SignatureManager.Input_Enter writes each letter into
  letter_signed_joined_N and letter_signed_separate_N as it punches it (Label3D, Averia Serif 107, black, its
  outline transparent). The port packs AveriaSerif-Regular.ttf as `serif.bcfnt` and draws the punched letters
  flat on both forms, each only while its form is shown.
- **The intro's music** starts with the restroom ambience when the view clears (MainTrackLoad at 0.5 s), not
  under the black screen.
- **Stream slots**: 3 → 6. The intro has the music, the ambience and both door kicks streaming at once, and with
  three slots a new sound cut the oldest off. When all are busy the oldest one-shot is replaced, never a loop.
- **Scripted tests** (dev builds): `tools/autotest.ps1` writes `sdmc:/br3ds/test.txt`, starts Azahar minimised
  and waits for `done.txt`. The game reads the script (wait / press / hold / tap / shot / until <state>),
  injects the inputs on game time through one input hook, and saves its own render targets (display transfer to
  linear, raw BGR) to `sdmc:/br3ds/shots`, which `tools/at_shots.py` turns into PNGs. Typing into the Azahar
  window raced the game's timing and the user's own input; the test file is deleted after each run, so a normal
  start never replays it. Scripts live in `tools/tests/`.
- **Stamped letters vs the machine**: the letters are a 2D overlay with no depth test, so they showed through
  the machine. Until they are drawn as 3D textures (runtime label textures, like the counter's name), they only
  appear once the machine is hidden, on the form as it is put away.
- **Music dropping out at the lobby door**: the dev line's underrun counter stayed at 0 and the music stream
  stayed open, so the decoder was not starving. The low-pass sweep to 20 kHz passed through the range where
  NDSP's fixed-point filter coefficients are unreliable (near its 16.4 kHz Nyquist), so from 8 kHz the filter is
  now simply off.
- **Polyphonic speakers (not done yet)**: many speakers have `max_polyphony = 60`, so the original overlaps
  repeated sounds on one speaker (the beer animation keys two tracks on "rack shotgun_animator" 0.2 s apart).
  The port's `speak()` stops a node's previous sound first.

## Shells: opaque alpha, glossy lift, graded colour
The original's "fade out shell" keys the alpha of opaque materials, which Godot ignores, so ejected shells stay solid
until hidden. The renderer now ignores colour alpha on opaque materials and skips the draw at 0. The shells'
roughness-0 materials look nearly black without the reflections Godot gives them. They get MF_GLOSSY (a small
emission lift of 0.12 x diffuse) and a darker, greyer colour in the pack step (saturation 0.35, x0.7), to match
the original's muted red and dark slate.

## Bottom screen during item distribution
The table view stays up while the box is open (Flow::boxOut) instead of fading between items. Its cache signature
covers the box subtree, the shotgun subtree and every item prop. The top-down camera sits 15% higher so the item
grids clear the screen edges.

## Respawn
After a normal death in the main game: IntroManager.RevivalBathroomStart. The batch restarts, the camera is on the
bathroom floor (pos_floor, rot_floor) and the smoker revives you. The timing is as in the original: the defib after
1 s, then 0.85 s, then "YOU'RE LUCKY", then "GET UP, <name>! / THE NIGHT IS YOUNG.", then the 2 s brightness fade
out and back in on the idle bathroom. The door is available 3 s later. The batch plays its second music loop once,
and the dealer greets you with "WELCOME BACK.". A true death keeps the old Continue screen (heaven is not ported).
Dev: `give die` in a test script.

## Lights per object
The rooms have more lights than the PICA's 8 slots, and each light reaches only some layers (its cull mask).
Each frame, every light that reaches the line of sight (up to 24) becomes a candidate, ranked by peak energy
times the share of the view it covers. Each object takes the best 8 for its own bounds and layers. At draw time
those lights go into slots: a light stays in its slot while it is in use, and a new one prefers a slot whose
falloff LUT already fits, so LUTs are rarely rebuilt. This replaced one global set chosen around a point
4 units ahead of the camera. That set left out the light above the dealer (OmniLight3D6), and with 9 lights for
8 slots it swapped the muzzle-smoke light and OmniLight3D every frame, which made shadows flicker.

## Plane_020 drawn from both sides
backroom visual parent/Plane_020 (the brick wall above the defibrillator side) faces away from the seat. Its
winding matches its normals and its material culls back faces, yet the original shows it there. The port drew a
black patch, so its material is made double-sided at load (Flow constructor). Found with the dev
`give set:cullOffBit=N` bisection (no culling for nodes whose index has bit N).

## Posterize on, colour balance
The original's "posterization test" pass is visible after all: frames of the original show its banding. It is
now on by default (the existing AND-mask pass, 8 levels). A per-channel balance in grading stage 4
(R 1.03, G 0.97, B 1.22), and texture saturation lowered from 0.55 to 0.42, bring the dealer view's mean colours
within a few percent of a frame of the original.

## Dev line GPU time
The dev line shows `gpu` (C3D_GetDrawingTime) next to `cpu`. Azahar does not emulate the GPU's timing, so only
hardware shows real GPU-bound frame times.

## Dealer reaches for his items (HandManager.PickupItemFromTable)
Before each "dealer use X", the dealer's hand parent lerps to the item over 0.7 s with Godot's ease(c, 0.2).
He uses the left hand for beer, cigarettes, medicine, inverter and adrenaline, and the right for the rest.
The target is the item prop's world position in the hands' local space, at y -0.587 (gridOffsetArray). Negative
local z is his right side, which picks the head look ("dealer look right/left"), the hand rotation (±33°) and,
when stealing, the camera ("player item grid left/right", mirrored). Knuckle cracks play at the start and at the
grab. The in-hand item shows when the hand arrives and the prop leaves the table then (grabFreeze_). The hand
goes back, "look forward from ...", and the hand parents snap home (HandFailsafe). Stealing uses his own
adrenaline first (reach, "dealer use adrenaline"), then reaches across. The use sounds play on
"speaker interaction_dealer". Cigarettes wait 1.1 s longer.

## Medicine deaths
Player (MedicineDeath): the death sound on "speaker medicine deaths", the view blocked, the defibrillator 0.4 s
later, then the heartbeat, revival flash and filter pan 0.85 s after that. A death at 0 health goes to the
death path. Dealer (UseMedicine_Dealer): when dying, 5 s, his death sound, "dealer death medicine", a shake at
0.41 s, the counter at 1.01 s, RESET 0.5 s later, then 2 s; otherwise 4.07 s, then the counter, then 2 s.
Beer fades the ejected shell 1.4 s into the animation; the burner phone holds 7.9 s.

## Performance: half smoothing, cached light LUTs, a throttled bottom view
The top screen renders 2x along one axis only (480x400 down to 240x400), half the fill of 2x2. Each light's
falloff LUT is cached per light, so moving a light between slots never rebuilds one. A light that grows past
its peak (the muzzle flash) gets 2x headroom, so a ramp costs a few rebuilds. While the gun moves, the bottom
screen's table view re-renders at most 15 times a second instead of every frame. The colour balance went back
to R 1.0, G 1.0, B 1.08 (B 1.22 read pink on the console).

## Posterize off by default; grading stays in the scene stages (2026-12-12)
A render-to-texture post pass, in Godot's order (tonemap, then brightness/contrast/saturation per pixel, then floor(c*7)/7), matched
the reference table's level distribution almost exactly (exposure 1.05, gains 1/1.04/1). The user preferred the earlier look without
posterizing, so it was reverted: the grading stays folded into the scene's combiner stages (exposure 0.6, gains 1/1/1.08) and
`posterize` defaults to false (the dev `give set:posterize=1` still turns on the old 8-level AND mask).

## Dealer's crushed head (2026-12-12)
DealerIntelligence.SwapDealerMesh (called by DeathManager on each non-final dealer death) moves "dealer head mesh" off render layer 1
and "dealer head crushed" onto it, once; the scene reloads between games. Flow::setDealerCrushed does the same with the node layers,
and clears it on a new game and the revival. The dealer's item animations' method keys were all already handled; UseMedicine_Dealer
no longer refreshes the counter itself, since dealerAct follows MedicineManager's own timing.

## The ending (2026-12-12)
BriefcaseMachine.MainRoutine and EndingManager.BeginEnding are followed step for step (Flow::startEnding, openBriefcase,
beginEndingScene): the machine's eyes and rise, the latches and lid (A or a tap, one each), the 10.7 s pan, the snap to
black, the car scene with the ending grade (brightness 5.68 is capped at 2x by the combiner), the typed CONGRATULATIONS,
the six stats firing in, PRESS ANY KEY, and the fade back to the title (main jumps back to the title loop). The stats are
counted as PlayerData counts them. The ending text is drawn 1.5x the original's size, with its lines spaced to match: at
400x240 the original's 56 px receipt text is about 9 px tall. The dealer and his hands are hidden as the ending starts.

## Peeked shell, item cameras (2026-12-12)
ShellExamine.SetupShell swaps surface 1 to plain live/blank materials; the port tinted the emissive red one, so a blank
read as pink. The glow is now cleared with the tint. The player's item animations key the Camera node (rotation, fov,
and position for the saw and pills); the port ignored those tracks. playItemCam starts the node at the rig's pose,
follows it for the animation's length, then hands back to the rig.

## Shoot choice on the top screen (2026-12-12)
The original's DEALER / YOU Label3Ds were drawn on the table in the top view, then removed at the user's request; the
bottom screen keeps its large touch labels. The renderer keeps the steelfish TopLabel font and bracket support.

## Music, phone and regrow timing (2026-12-12)
MusicManager: EndMainBatch stops the track with the win jingle and LoadTrack_FadeIn restarts it 2 s after the next
batch is set up (plus 2.6 s when the barrel grows back first), fading in over 5 s (the music's SpeakerController).
ShotgunShooting.CheckIfFinalShot stops it once in the last batch: on a live shot when the shooter's own health, less the
shot's damage, is 2 or under (the original compares the shooter's health, not the target's; kept as is).
The burner phone's line shows at its SendDialogue key (3.2 s) and goes 3 s later, as HideText does, instead of when the
use ends. SegmentManager.GrowBarrel plays "speaker parent/grow barrel" as the segment starts fading back in.
Dev test runs log each sound cue and music change to sdmc:/br3ds/log.txt.

## Revival fade, phone screen, cigarette routine, smoke emitters

- **Revival fade:** after "GET UP / THE NIGHT IS YOUNG" the picture fades to black and back through a black overlay (`Flow::ppBlack`). The earlier light dimming missed unlit and emissive surfaces and floored at 10%, so the room never went black.
- **Burner phone screen:** the screen quads (`phone screen_UI`, `phone screen_UI2`) face away from the camera in the packed scene, so back-face culling hid them and the screen looked black. Their override materials are now drawn from both sides. The scrolling cracked texture (uv1 offset and scale tracks) and the red at 6.1 s show as in the original.
- **Cigarettes:** the `UpdateDisplayRoutineCigarette_*` call keys `HealthCounter`'s routine: the camera to the counter, the charge (and a beep if it changes) 0.8 s later, then back home 0.7 s on with `player revert cigarette`, which hides the stub. On the dealer side it goes back to the dealer, with the dealer hands' RESET.
- **Smoke emitters:** every GPUParticles3D besides the muzzle smoke runs from its own process settings, packed by `pack.py`: amount over lifetime, explosiveness, direction and spread, speed range, world-space gravity, scale range, and the two ends of the scale curve. The draw is the shared `mat_smoke` billboard. Covered: the zippo wisp, the exhale, the chamber puff and the smoking man. The original's alpha of 0.055 per particle doesn't show on the 3DS panel, so these use 0.15. The muzzle smoke keeps its own tuned model.

## Lighter flame, expired medicine, shotgun selection, Double or Nothing

- **Lighter flame:** the original has no flame model. `mat_smoke` is lit, so the zippo's fast-rising wisp is lit orange by `light_zippo flame` (energy 18, range 0.47) beside it, and that is the flame. Emitter particles take their own light's colour: Godot's linear falloff, with the colour normalised to keep the hue. The exhale is tinted the same way by its ember light.
- **Smoke drawing:** puffs are now camera-facing quads of the particle draw pass (the smoke QuadMesh with `mat_smoke`), drawn in the 3D alpha pass. They depth-test against the cigarette, hands and gun; the old 2D overlay drew the flame over the cigarette.
- **Expired medicine:** follows `MedicineManager.UseMedicine`. Every speaker is cut at 3.05 s (`speakersOff_`); 1.35 s later the roll. A bad pill gets `MedicineDeath`: the defibrillator paddles shown and removed, then the counter routine with its noise. A good pill gets the speakers back, then the counter routine with a beep if the charge changed.
- **Shotgun on the bottom screen:** the D-pad cursor on the gun frames it and shows "SHOTGUN" with `SHOTGUN DESC`. Touching the gun reads it the same way; holding it for 0.6 s picks it up, like the items. The old single tap no longer picks it up; the swipe up still does.
- **Double or Nothing:** started the original's way, from the bathroom pills. The bottle shows on a fresh start once the mode is unlocked, which finishing the main game does (`sdmc:/br3ds/pills.dat`, as `Unlocker` writes its save). The bottom screen offers DOOR / PILLS. PILLS plays "camera check pills" and fades in "CONSUME PILLS? / MAY IMPAIR YOUR ABILITY TO DRIVE / YES NO". YES makes the run Double or Nothing: the same intro and table, every round random.
- **Winning three batches** runs `BeginScoreLerp`:
  - the counter shuts down and the music ends;
  - the slot machine runs and the camera turns to "yes no";
  - the score counts up on the counter: the first time 70000 less 40000 per ten minutes played (at least 10), later the last score doubled;
  - "DOUBLE OR / NOTHING?" shows and the machine rises.
- **The choice:** the bottom screen renders the machine's YES / NO keys face on, live, with frames to tap; the D-pad and A work too. YES plays the three batches again for double. NO goes to the ending with the score as the cash and "ROUNDS BEAT" in place of shots fired.
- The "DOUBLE UNLOCK" line isn't in the extracted text, so unlocking writes the save without showing it.
- **Pill bottle shine:** the renderer had no specular at all, and stage 1 of the combiner dropped the lighting's secondary (specular) colour. Lighting now has a Phong lobe (D0 on N·H, exponent 14), and stage 1 adds the secondary colour (multiply-add). Only materials flagged `MF_SPECULAR` get a specular colour (0.14, ×4 in the combiner), so nothing else changes. Flagged so far: the pill bottle, whose plastic catches the bathroom lights in the original.
- **Pill choice text:** "CONSUME PILLS? / MAY IMPAIR YOUR ABILITY TO DRIVE" is on the top screen; YES / NO are only on the bottom screen.
- **Ejected shell fade:** ShellEjectManager.FadeOutShell keys the shell's materials' alpha 1 → 0 over 1 s, but those materials are opaque here (our renderer, like Godot, ignores an opaque material's alpha). Instead the shell node and its children fade with the node's transparency over 1 s, then hide. A new ejection resets the shell to solid.
- **Hardware GPU time (~50 ms reported on a New 3DS XL):** Azahar runs the PICA on the PC's GPU and doesn't model its cost, so its frame times don't predict hardware. Cuts:
  - The top-screen supersampling (2x width) is off by default. It doubled every pixel's fill.
  - Soft shadows use 5 passes instead of 9.
  - The shadow map is redrawn at most every other frame while things move (a frame behind in between).
  - The specular LUT is bound only around MF_SPECULAR draws.
- **Counter icons:** the charge bolts and round marks (SHARP_TEX, plus the embedded "defib charge png") are packed RGBA8 with hard alpha. The whole image carries the icon's own colour, with no mipmaps. They're drawn unshaded, so they glow at full strength. They used to be ETC1A4 with lanczos mips: at ~20 px on screen the small mips mixed the green with the white transparent pixels into a pale grey speckle. Display text (mask textures) also skips mipmaps.
- **When the ejected shell fades:** the original has no timer. ShellEjectManager.FadeOutShell runs at four points:
  - when that side next shoots (ShotgunShooting.Shoot, DealerIntelligence.Shoot);
  - when the player drinks a beer (1.4 s in), or when the dealer decides to drink one;
  - for both shells when a new batch is loaded (RoundManager MainBatchSetup / RestartBatch).
  Until then the shell lies on the table. We fade at the same points; a shell that isn't on the table is skipped (hasFaded).
- **Display mint:** the counter's Label3Ds are pure green (0, 1, 0) in the scene, but the original's display glow shows them as a pale mint. Our baked display text already comes out (222, 255, 236). The letters drawn at runtime used pure green (Double or Nothing score and text) or (60, 255, 60) (signature machine). Both now use that mint.
- **Hardware GPU cost estimate:** Azahar's `C3D_GetDrawingTime()` is near zero, so the dev overlay adds "est", a model of the New 3DS's GPU time. The renderer counts the frame's work:
  - pixels rasterised (from each draw's screen bounds; the PICA has no early depth test, so hidden pixels cost too), and those pixels weighted by lights, texture and blending;
  - indices, draw calls, shadow-map indices and pixels, target pixels, posterize pixels, and one per frame.
  The estimate is those counts times ns-per-unit costs. The built-in costs are cycle priors scaled to the one hardware figure we have (~50 ms with the old 2x AA and 9-pass shadows). To calibrate: copy tools/tests/gpubench.txt to the console's SD as sdmc:/br3ds/test.txt and run the dev build. It plays to the table and runs "give bench": 4 camera sockets × 12 settings (AA, shadows off/hard/soft, lighting), 1.5 s each, writing measured GPU time and counters to sdmc:/br3ds/gpubench.csv. Then `python tools/gpufit.py gpubench.csv gpucost.txt` fits non-negative costs and reports per-row error. Copy gpucost.txt to sdmc:/br3ds/ (Azahar's too) to use it.
- **Options menu (title):** modelled on menu.tscn's options.
  - OPTIONS opens a sub-menu (the original's "sub options select"): AUDIO/VIDEO, GRAPHICS (ours), RETURN.
  - AUDIO/VIDEO is the original's page, using its own images: the "master volume adjustment deck" with clickable + and − keys (OptionsManager.Adjust: 5% a press), its readout in the dot-matrix green, and the two monitors.
  - The monitors stood for windowed / fullscreen; here they're the PERFORMANCE / QUALITY graphics presets:
    - PERFORMANCE: no supersampling, hard shadows;
    - QUALITY: 2x supersampling, soft shadows.
  - GRAPHICS sets each one: anti-aliasing, shadows (off / hard / soft), and the 3D slider's depth (low / medium / high).
  - Like OptionsManager.SaveSettings / LoadSettings, everything is saved to sdmc:/br3ds/settings.txt. The default is PERFORMANCE (the New 3DS's GPU is the limit).
- **Title always supersampled:** the logo's thin strokes break up at the top screen's 240 rows without anti-aliasing. The menu scene is cheap, so the title forces it; the setting applies at the table.
- **DefibCutter (final batch) ported:** our rules already cut the wire (health locked to 1 at 2 or less); now the flow shows it.
  - At the final batch's first round start (main mode): the dealer's three "final showdown" lines (once a run, else "BETTER NOT"), then InitialSetup, with its own camera sockets, motor, boot and console beeps, the console lines appearing, and the blades opening and lowering.
  - At the start of the turn after a side drops to 2: CutWire. The dealer, and "ARE YOU READY?" the first time. The blade closes, with its sound, and the wire swaps to its cut model. That side's counter display goes dark (BreakDisplay), the error light flashes with its beeps, and the camera goes back.
  - The true-death music starts with the first cut.
  - HealthCounter.SwapSkullSymbols: at the final batch's counter boot (beep pitched to 0.09), the skull / broken charge symbols move onto the camera's layer and their bolts off it.
  - The table reset (a new run, a retry) restores everything.
- **Original features not yet ported** (found by checking every script against the port):
  - heaven.tscn, the true death's scene (HeavenManager: the door, retry, exit); a true death here still shows "...";
  - the bathroom CRT's stats and leaderboard (CrtManager);
  - SaveFileManager's mid-run save.
  - Desktop-only systems are left out on purpose: keybinds, controller detection, cursor, Steam, leaderboards, achievements, window mode, the hold-to-exit prompt.

## Missing objects on the top screen (forced title AA)
Toggling anti-aliasing per frame for the title left the top render target in a bad state, and whole meshes (the felt,
items) vanished from the top screen. The toggle is gone. The title logo is now box-filtered at pack time to 256x128
(SCREEN_TEX in pack.py), so its thin strokes stay solid without AA.

## Round display before the charges
RoundManager.MainBatchSetup turns the counter off (DisableCounter) before RoundIndicator, and the charges boot only
afterwards in ShellSpawner. roundIndicator() now switches the counter off first, so "I II skull" no longer overlaps the
health charges.

## Game-flow audit against the original scripts
- EndMainBatch, final batch: the true-death music stops, the counter goes off and both error lights blip before the ending.
- BeginPlayerTurn: 0.6 s pause before the controls return.
- ShellSpawner: from the final batch on, the shell counts are no longer read out. "YOU KNOW THE DRILL." is shown once
  (2.5 s), and later rounds show the shells for 1.3 s.
- ShotgunShooting.Shoot: 0.25 s before the player's shot animation.
- DealerIntelligence.Shoot: the 0.2 s pause is only for shooting himself.
- Cigarettes: 5 s before control returns (was 4.5).
- HandcuffManager: camera turns, 0.6 s, cuff animation, 0.8 s.
Not ported: heaven.tscn after a true death (we show "..." and restart the batch), and an endless death reloading
straight into the intro instead of the bathroom revival.

## Heaven (true death)
heaven.tscn is packed with the other scenes and run by main.cpp after a death once the player's wire is cut
(HeavenManager). Black for 1 s, music, "camera pan down" then "camera idle". At 11.1 s the door: a bracketed DOOR button
on the bottom screen (the original's bracket on the 3D door). "move" runs: the doors open, the flight, brightness
1.26 -> 8, and DEAD fades in on the top screen. At 15.6 s RETRY and EXIT appear in black on the bottom screen (in the
original they're on the top screen; moved at the user's request), with the original's "<  >" cursor. Either choice
fades to black over 3.12 s. RETRY plays the normal bathroom intro (no pills), keeps the batch, and the dealer greets
with a low-pitched "..." (dealerLowPitched). EXIT quits.
- mkbcfnt crashes on OLDSSCH_.TTF, so DEAD / RETRY / EXIT are rendered by PIL at pack time as sprites (hv_*.t3x); the
  cursor uses the fake receipt font, as ui_retry does. The "you are dead" picture is never visible in the original
  (self_modulate alpha 0), so it isn't ported.
- Fog: the environment's fog (fog_light_color x energy, density) is now loaded and drawn with PICA fog. Godot fogs the
  sky too, so the clear colour is the graded fog colour. A fogged scene draws to a W-buffer scaled to 0..1 so the LUT
  steps evenly in distance; other scenes keep the Z-buffer (setting the W-buffer for the table broke its depth
  precision: compartment outlines showed through the felt).
- The floor's two 150 m triangles reach behind the camera, and the PICA culls them the wrong way, so its material is
  drawn double-sided.
- The white-out also gets an overlay that follows the animated brightness, since the grading alone can't lift dark
  geometry to white.

## Dealer greeting, endless deaths
MainBatchSetup greets once per scene load: "WELCOME BACK." after a revival, "..." otherwise. Previously only the
revival greeting existed. In double or nothing a death reloads into a fresh normal game from the bathroom (endless is
per scene in the original), and EndlessMode never reads out the shell counts or "YOU KNOW THE DRILL.".

## HOME Menu banner and icon
- tools/make_banner.py builds, into the git-ignored build/meta, from the user's own files: the 48x48 icon from
  project.godot's desktop icon, and a 3D banner (the title logo on a plane behind, the shotgun model hovering in
  front, bobbing and swaying over 4 s) converted to CGFX with the HM port's pycgfx, plus 3 s of the title music as
  the banner sound. `make banner` (part of `make assets`); never commit build/meta.

## Heaven death screen
- The top screen shows the original's `you are dead.png` (YOU ARE / DEAD) where the TextureRect puts it, fading in
  13.5 .. 18.7 s; RETRY / EXIT stay on the bottom screen, stacked, in fake receipt with its `<   >` cursor.

## Fog and the background
- A colour background is not fogged (Godot fogs geometry only): the clear colour is no longer the fog colour. This
  had turned the title's black background grey.

## Bathroom CRT
- Offered with the pills (double or nothing unlocked): DOOR / PILLS / SCREEN. Ported CRT.Bootup (boot text,
  partition counters, VOLTA logo and melody, icons, stats lines), CycleWindow (windows 0..2 are Steam leaderboards:
  NO CONNECTION here) and the exit (shut-down, brightness revert, door prompt).
- Ours: the keys are on the bottom screen like the double or nothing machine (a face-on render of the key strip
  only, a frame and word on each; D-pad left/right, A window, B exit); the top camera eases in onto the screen
  while it is on, since its text is unreadable at 400x240 from the original's camera.
- The lifetime stats live in sdmc:/br3ds/playerstats.dat, added to at the ending (EndingManager.IncrementGlobalStats).
  The original adds cigarettes to the previous doors kicked; we add them to cigarettes.

## HOME Menu banner
The first 3D CGFX banner crashed the HOME Menu on hardware. It had five textured materials, an alpha-blended logo
plane and nested animated nodes. A CIA without any banner crashed too, when its gift box was unwrapped.

The 3D banner is rebuilt plain, and it is the default again:
- one opaque material with one 256×256 atlas;
- three sibling nodes under the root: the flat logo (white rectangles traced from its pixels, on a black card,
  with no transparency), the shotgun, and its pump;
- the gun hovers and racks its pump on a 4 s loop, with the pump's keys baked to follow the gun.

`BANNER3D=0` builds the flat 2D banner instead.

## Memory check at launch
The game needs more than the old 3DS's 64 MB application region. A 3dsx gets 96 MB and the CIA asks for
SystemModeExt 124MB. Started straight from an installer, the console can still be in a smaller mode. With under
90 MB the game now shows a message ("launch from the HOME Menu") instead of crashing in its loads.

## Shotgun on the dealer's self-kill
DealerDeath without the player's shot plays "enemy return shotgun self" and the live shell's eject. The later
"enemy put down shotgun" was wrong for that path and is gone. The player's kill keeps
"player place on table after eject".

## Shoot choice, heaven, lease text
- Shoot choice: up selects the dealer, down selects you, left/right toggle. Each word has a bracket frame.
- Heaven: RETRY/EXIT in bracket frames that follow the D-pad. RETRY reloads the table (death.tscn goes straight to
  main.tscn). The port re-deals the same batch, with no pills and the low-voiced greeting.
- The lease letters and key flash use the pale LCD white (222,255,236), not neon green.

## Fog: depth range, title shells, background
- The fogged scene's projection far plane is a few times the distance at which the fog is total, not the camera's
  4000. The title's thick fog was total within ~11 units, and the W-buffer's precision there showed as speckle on
  the shells.
- Godot mixes fog in HDR before tonemapping, so the title's lit shells keep their colour. Mixed after grading here,
  a fog that thick (density > 0.1) is capped at 12 %. Unshaded materials (the logo) skip it.
- The empty background takes the fog colour (fog_sky_affect: heaven's white sky). The exception is the title's thick
  dark fog, which shows black.
- Title-screen shell textures use RGB565/RGBA4, not ETC1 (sharper at their size).

## Bathroom CRT controls
The bottom screen draws the 3D key strip in a band and three buttons under it: <, >, EXIT. LEFT/RIGHT page through
the windows, B exits. The port has no WINDOW button: its 3D key doesn't render (its material override is the only
one on the panel) and paging covers it.

## Shell materials and closing the software
- The ejected shells and the examined one shared one material in the main scene, so tinting one recoloured all of
  them. Each now gets its own material copy at setup (Godot sets these per node as surface overrides).
- Closing from the HOME Menu (or EXIT in heaven) left the music streaming thread running past romfsExit: a data
  abort. Audio now shuts down first.
- The shoot choice's words and brackets are capped at 130 px wide and slid inside the screen.

## Script-held sounds and sound memory
- Sounds a script sets on a speaker before playing it (`sound_*` / `soundArray_*` exports) were never packed, so
  24 sounds the original uses could not play. pack.py now writes every script's sounds (`snd|<node>.<export>|ids`)
  and speakers (`spk|<node>.<export>|<scene path>`), and the flow plays them through `scriptSfx`:
  - the dealer's hands landing on the table, with its own cuffed version;
  - the briefcase and item compartment sounds;
  - the shell latch, and the live/blank indicator blips;
  - the five item-grab sounds in turn;
  - the dealer's own item-use sounds;
  - the dialogue click: click 4, click 1 in the bathroom revival, and the ending's own click.
- At that point only 117 of 141 sounds fitted in linear memory. Sounds of 5 s or longer now stream (was 8 s), so
  every short sound stays resident and about 5 MB of linear memory is left free.

## Double or nothing unlock
The first main-game ending now plays Unlocker.UnlockRoutine: 1 s after the fade, "DOUBLE OR NOTHING" UNLOCKED is
typed on black with low clicks (pitch 0.2–0.4), held for 4 s, faded over 1 s, then the menu. Text2D gained `center`
and `overBlack`; text over the black overlay needs a higher z because citro2d tests depth. The strings dump now also
scans the scripts, for keys passed to tr() through a variable.

## Leaks and hitches (performance pass)
- The renderer keeps a cache and skinned vertex buffers per scene. The title and heaven scenes are rebuilt on each
  visit, so these entries were never dropped (linear memory lost per visit), and a new scene at the same address
  reused the stale cache. `Scene::onDestroy` now lets the renderer forget a scene as it is destroyed.
- The audio stream thread held its lock while opening, seeking and decoding Ogg files, so a play / stop / volume
  call from the game could wait on romfs and the decoder for a frame or more. It now copies the requests under the
  lock and does the file work outside it.
- Dev builds log `spike` lines (a frame over 40 ms and 1.6x the running average) with the one-off work done that
  frame (light LUT rebuilds, label redraws, skin buffer allocations, sounds started), and a per-category split of
  the GPU estimate each second (`perf ms`).
- A per-object light limit (LIGHTING setting) was tried and dropped: two or three lights saved ~7-9 ms of the
  estimate but left visible seams between the table's meshes.

## First-launch crash and banner skinning
- The app fixed the linear heap at 76 MB (`__ctru_linear_heap_size`). libctru's startup panics (svcBreak, shown by
  Luma as a prefetch abort) when the heaps don't fit the free application memory, which happens when the console
  starts the game in a smaller memory mode (the first launch after installing). It panicked before main, so the
  memory check there never ran. Now the regular heap is fixed (`__ctru_heap_size` 47 MB; the game uses ~43 MB) and
  libctru gives the linear heap the rest: ~76 MB in the 124 MB mode, as before, and in a smaller mode main starts
  and shows its "not enough memory" message.
- Banner: the HOME Menu spins every 3D banner itself, one turn per 10 s (that, not our animation, turned the whole
  thing). Official banners counter it with a bone turning the other way, but our version of that (a mesh-less
  "autorotate" parent, a billboard logo, pycgfx output patched as a Platinum port does) crashed the HOME Menu. So the
  CGFX stays pycgfx's own, in the layout that loaded (three top-level mesh nodes, each with its own track), and the
  counter-turn is in the keys: positions turned in make_banner.py, +360 degrees added to each bone's y rotation in
  tools/banner_cgfx.py. The gun sways about the vertical only (no roll), so the two y angles add. No skinning (that
  crashed too), one material, white logo, the pump racks every 5 s.

## Revival, regrow, hover and shadow fixes
- Dealer keeps the turn after a shot (the player cuffed) with a sawn barrel: he puts the gun down first, the barrel
  regrows on the table (its camera looks there), then he picks it up again. Before, it regrew in his hands and the
  regrow camera showed an empty table.
- Revival in the bathroom: the doors and the player's leg are put back to the pose the scene loaded with (the bathroom
  exit animation had left the doors kicked open, the bathroom door out of view). `resetTable` also clears
  `grabFreeze_` (a death during the dealer's item use left the table drawing his previous inventory) and the hovers.
- The item name and description are on the top screen again, as the original's "item description" labels (1.5x
  their size for the small screen); the bottom-screen tooltip is gone. The shotgun slides 0.4 along its local x
  in 0.05 s while pointed at (its PickupIndicator).
- Shadows: only lights hanging over the table take the one shadow map, ranked by their own brightness. Before, any
  shadow-casting light could (wrong dark patches in the club), and the ranking came from the view, so the shadowed
  light changed as the camera moved (a flicker).
- Dealer hands: resetTable puts them home, empty and hidden (resetDealerHands). A death in the middle of his pickup cut
  the sequence and left a hand out over the table, holding the item, into the next life. The player's cuff bar is
  hidden there too: a death while cuffed left it floating.
- The dealer cuffing the player: HandcuffManager.CheckPlayerHandCuffs_Animation turns the camera to the cuffs, tries
  them 0.6 s later and turns back 0.8 s after that (updateCuffCheck). Only the bar's animation played, off camera.
- Animation audit: every method-track call in the scenes is handled (KickDoorBackroom is empty in the game), and every
  animation the game's scripts play by name is played or done in code, except ItemManager.GrabSpook, now added
  (grabSpook): once per save (sdmc:/br3ds/god.dat for playerData.seenGod), the second grab of batch 2's second round
  draws a release form with the god sound and the music cut, puts it back 2.8 s later, and the grab is made again.
  "hide items" (only from ItemClear_Remote) and "cut out" (CutOutBackground) are never called in the game. Dev:
  `give spook`.
- Banner framing: the HOME Menu draws the banner only between its bars (about lines 40 to 212), which cut off the
  logo's top. make_banner.py places by the banner camera: the logo (cropped to its drawn pixels) on lines 52 to 134,
  the gun's lowest point, bob included, on line 198. The HOME Menu title (SMDH short title) is BR3DS.
- Shells: the shell props no longer go into the shadow map (Prop::castShadow). Small and round, each shadowed itself
  in patches: on the console, some rounds' shells came out dark to black, the shadowed light being what lights them.
- The empty background (no fog) is cleared to black as the grading makes it, 0.5 * (1 - contrast) times the gains,
  not pure black: Godot grades the background with the rest. The gaps between the club's ceiling trusses showed as
  pitch-black patches against the lifted dark grey.
- Banner meshes name their node's bone (SOBJ mesh MeshNodeName, which pycgfx leaves empty): the reframed banner
  crashed the HOME Menu where the one before it loaded, and both hardware-tested ports bind it ("some banners crash
  without it"). Only those three string references change in the CGFX.
- The bloody "GOD" release form (GrabSpook) is packed like the waiver (PAPER_TEX: uncompressed RGB565, box-filtered,
  256 x 512, colours kept): as a plain texture it was cut to 256 x 256 and ETC1 broke it into blue and purple specks.
- Banner crash hunt: the reframed banner (parts moved and resized to fit the bars) crashed the HOME Menu, binding
  MeshNodeName did not stop it. Test builds: A = the 15:59 banner that loaded, B = the same scene pushed 28 units back
  (BANNER_PUSH=28: smaller on screen, geometry unchanged). Note: `make cia` packs whatever build/meta/banner.bnr is
  there; run `make banner` first.

- HOME Menu name: APP_TITLE (SMDH) is "Buckshot Roulette". The makerom -DAPP_TITLE stays "BR3DS" because the exheader process name is limited to 8 characters.
- Banner music: make_banner.py found ffmpeg only via LOCALAPPDATA, which the devkitPro login shell drops, so banners built from make were silent without warning. It now also tries C:/Users/<user>/AppData/Local, warns on silence, and scales the 3 s clip to peak ~29000 (the track opens quiet). B layout (BANNER_PUSH=28) confirmed loading on hardware.
- Muzzle flash, as "muzzle flash fire" and the cone's "fire": the light 199 -> 0 in 0.1 s; the cone's material (keyed from alpha 0, so it never showed) gets alpha 1 and fades by node transparency in 0.04 s; the contrast spike 2.65 -> 0.8 (Godot two-key cubic) is a post pass (reverse-subtract then x k by dst-colour blending, 2-3 fills, only for 0.3 s) instead of the warm wash. Each starts at full on the shot's first drawn frame.
- Shadows: the lights the map darkens are chosen in renderShadowMap from the scene (strongest peak over the table), no longer from the view's light candidates, which handed the shadow between lights as the camera turned. Shell props have receiveShadow=false (env shadow mode switched per draw, cached).
- SMDH description is "Buckshot Roulette" too (was "Unofficial fan port ...").
- Barrel regrow: Rules::startBatch cleared a sawn barrel without BarrelRegrown, so a batch won (or restarted) on a sawn shot left the segment hidden through the next batch. It now emits it; the batch-won sequence plays the regrow before MainBatchSetup (EndMainBatch); resetTable restores the segment (a scene reload in the original). queueRegrow waits 0.6 s first, +2 s after a live self-shot (waitingForHealthCheck2, cleared only by a regrow), as EndTurn.
- Cuffed dealer: EndTurn waits 1.4 s (waitingForReturn: he was shot and sat back down) and/or 1.8 s (waitingForHealthCheck: you shot yourself live while he was cuffed) before DealerCheckHandCuffs.
- Dealer turn (DealerChoice): before a shot, 1.8 s if waitingForDealerReturn (set when he sits back down uncuffed after a shot, and on your live self-shot; only an item use clears it, so it repeats until then, as in the original), then the grab (1.9 s to the shot, GrabShotgun running alongside the 0.9 + 1 s wait) or 1 s if already holding; 0.45 s after putting the gun down for an item; the hand-crack sound on the grab. The decision logic already matched (dealer_ai.cpp).
- Player items (ItemInteraction.PickupItemFromTable): the item now glides from its slot toward pos_hand (stolen: pos_hand_stealing) over lerpDuration 0.5 s, gone at 0.4 s, with its PickupIndicator.sound_pickup (packed as usesnd|pickup:<item scene>); a stolen item then waits 0.4 s for the camera home. The per-item use timings already matched.

## Intro and ending timing check (2026-12-14)
- Intro: the view now clears 1 s in (IntroManager._ready waits 0.5 s before MainBathroomStart's own 0.5 s).
- Ending: batchWon already blips both error lights and waits 0.4 s; startEnding no longer blips again or waits
  another 0.4 s. It turns to the dealer and waits 0.7 s (EndMainBatch), or after double or nothing's NO starts the
  briefcase routine with the camera move (RoundManager.Response).
- The ending music fades out over 3 s on the key press (it was cut), and the car drive ambience fades in over 8 s
  55 s into the ending (EndingManager.AmbienceFade). Speakers can fade (Flow::sfxFade, main.cpp SpeakerFade).

## Stereo 3D cost
- With the slider up the top screen is never supersampled: 3D with QUALITY was four times mono's fill
  (est. ~112 ms -> ~51 ms in the emulator test).
- Each draw takes its 4 strongest lights in stereo (8 in mono); the per-draw model-view, cull side and shadow
  rows are worked out by the first eye and reused by the second.
- Dev: `give set:slider=1` forces stereo in tests, `give set:costDump=1` writes the costliest draws.

## SPLIT TABLE option (experimental; GRAPHICS page, saved as `dealerview`)
- On your turn (prompt Turn, camera at "home") the top screen eases (0.45 s) to a camera over the dealer's half,
  and eases back as you act, so item and shotgun animations start from the original view. Not in the original.
- The top camera is worked out from the bottom screen's view of your half (Monitor::splitTopCamera): its lower
  frustum edge falls on the line along the bottom screen's top edge, at 400/320 of the bottom's scale there (the
  top screen is wider and centred over it), looking down 8 degrees, fov 60. The table runs on across the gap.
- Item names and descriptions (your turn, stealing) go along the bottom of the bottom screen, laid out as the
  original's item description (white, centred, shadow down-left, the name larger) over a faint dark band.
- Choosing who to shoot: DEALER / YOU without brackets (a fully black bottom screen was tried and dropped).
- Tried and dropped at the user's request: keeping the split view on for the whole game; a small render of the
  health counter in the bottom screen's corner.
