# 15 - Danger cues on the owned target-like frames (Pet Target, ToT, Focus, Focus Target) + Level badge fix

**Status:** owner request 2026-11-30 (Era): "no level number on pet-target or target-of-target; want the bar colour change,
animated warning and skull count at the threshold, just like the Target frame." Structured Q&A 2026-11-30: ALL cue pieces
(row, red Level, sweep+dimmer, reactionHealth incl. ToT), same account-wide `DB.Danger()` settings, **no new toggles**,
extend to Focus / Focus Target too for consistency.
**Builds on:** `SPECS/13_Target_Danger_Cues.md` (Target-only v1; its "Open questions" already foresaw `DangerCue.Apply(st)` per frame).

## Part A - BUG: Level badge never exists on owned frames

`Frames\OwnedUnitFrame.lua` `Create()`:

```
199  FrameBase.PortraitBadge(st)          -- calls Client.Portrait(spec.id) -> Root(id) -> OwnedUnitFrame.Get(id) -> registry[id]
...
203  registry[spec.id] = o                -- ...which is still nil here => PortraitBadge returns nil, st.portraitBadge = nil
```

Consequence: `st.slots.portrait = nil`, so every element anchored to `portrait` (the Level default since 2026-11-25) is hidden by
`TextLayout.Layout` (`slots[e.anchor]` nil -> `fs:Hide()`). Same on Era and Forever; affects pettarget, tot, focus, focustarget.
`Chrome.Create` (line 204) runs after the registry write and therefore DOES find the portrait - which is why the disc/rim look right.

- [ ] A1 Move `VFS.Frames[spec.id] = st; o.state = st; registry[spec.id] = o` to just BEFORE `st.host = TextLayout.CreateHost(...)` /
      `FrameBase.PortraitBadge(st)`. No other change. (`FrameBase.Acquire` is not used by owned frames, so nothing else reads the
      registry earlier.)
- [ ] A2 Verify on Era: `/vfs stack pettarget` prints a `badge` line; `/vfs text tot` shows `level anchor=portrait shown=true`.

## Part B - Danger cues generalised: `Danger.CUE_FRAMES`

```lua
-- Core\Danger.lua
Danger.CUE_FRAMES = { target = true, pettarget = true, tot = true, focus = true, focustarget = true }   -- VFS_FrameID set
Danger.CUE_UNITS  = { target = true, pettarget = true, targettarget = true, focus = true, focustarget = true } -- unit tokens (TextLayout has no frame id)
function Danger.IsCueFrame(id)    return Danger.CUE_FRAMES[id] == true end
function Danger.IsCueUnit(unit)   return Danger.CUE_UNITS[unit] == true end
```

| Piece | Today | Change |
|---|---|---|
| Red Level number | `TextLayout.ColorFor`: `unit == "target"` | `Danger.IsCueUnit(unit)` |
| Danger row (skulls + level above the name) | `Frames\Target.lua` `CreateDangerRow` / `ApplyDangerRow` / `DangerRowFontSize`, hard-coded `"target"` | **Move** into `Frames\DangerCue.lua` as `DangerCue.CreateRow(st)` / `DangerCue.ApplyRow(st)`, keyed on `st.id`. Target.lua calls the moved functions; behaviour on Target unchanged. |
| Sweep + dimmer | `DangerCue.Apply`: `st.id ~= "target"` -> return | `not Danger.IsCueFrame(st.id)` -> return |
| `reactionHealth` bar colour | `FrameBase.REACTION_HEALTH_FRAMES = { target, pettarget, focus, focustarget }` | add `tot = true` (owner 2026-11-30: ToT is an enemy whenever my target is friendly). Update the comment ("never ToT" is retired). |
| One entry point | `Target.ApplyDanger(st)` | new `DangerCue.ApplyAll(st)` = `ApplyRow(st)` + `ApplyHealthColor(hb, st.unit, st.id)` + `Apply(st)`; Target.ApplyDanger becomes a thin call to it. |

### Owned frames - where the calls go (`Frames\OwnedUnitFrame.lua`)
- [ ] B1 `Create`: after `st.slots = {...}` call `VFS.DangerCue.CreateRow(st)` (needs `st.nameRow`, which `NameRowAbove` just made).
- [ ] B2 `UpdateMisc(o)`: append `VFS.DangerCue.ApplyAll(o.state)`. Covers pettarget (0.2 s poller) and every event ToT/Focus/FocusTarget
      already route to `Update` (UNIT_LEVEL, UNIT_FACTION, UNIT_FLAGS, UNIT_CLASSIFICATION_CHANGED, PLAYER_TARGET_CHANGED, UNIT_TARGET).
      `UpdateBars` already colours the bar through `ApplyHealthColor(.., o.spec.id)`; ApplyAll's colour call is idempotent.
- [ ] B3 `SetSample(o, true)`: hide the row and stop the sweep (`DangerCue.Clear(st)`: row Hide, sweep Stop/Hide, dim Hide). Edit Mode shows no cue.
- [ ] B4 Unit gone (`Update` early-returns when `not UnitExists`): the secure driver hides the whole button, so nothing lingers; but
      `OnUnitChanged` -> `Update` repaints on the next unit. No extra work.
- [ ] B5 Player level moved: bootstrap `VelocityFrameStyle.lua` else-branch - on `PLAYER_LEVEL_UP` or (`UNIT_LEVEL`, `player`) also call
      `PetTarget.Update()`, `ToT.Update()`, `Focus.Update()`, `FocusTarget.Update()` (thresholds are relative to our level). Today those
      branches only fire for `arg1 == <own unit>`.
- [ ] B6 Small frames (tot / focustarget): the row anchors `BOTTOMRIGHT -> nameRow TOPRIGHT` exactly as on Target; it may extend above the
      button rect (LibEditMode box). Accepted - it is a transient cue, not layout. Font = Level size + 2 as on Target.

### Sweep on owned health bars
`DangerCue.Acquire` parents to `st.bars.health.stock` and reads `hb.vfsBorderLevelOffset` - both exist on owned bars (`AcquireBackdrop`
sets the offset). `SyncAdornmentLevels` already floors `host.top` above the ring, so the row/text stay above the sweep. No level work.

### "Darker red bar" (owner wording)
That is `reactionHealth` red (1, 0.2, 0.2) under the 50 % black dimmer while the sweep runs - the same two mechanisms as Target.
Nothing new; it follows automatically once B1-B2 land and `reactionHealth` is on (Theme section, Options).

## Part C - Options
No new widgets (owner Q3 = A). Update the Target page's Danger box header text from "Target frame" wording to "target-like frames
(Target, Pet Target, Target of Target, Focus, Focus Target)" and make every setter call `DangerCue.ApplyAllFrames()` (loops
`VFS.Frames`, `IsCueFrame`) instead of `Target.ApplyDanger()` so the owned frames repaint immediately on a slider change.

## Tests
- [ ] `Tests\Danger.lua`: `IsCueFrame` / `IsCueUnit` membership (tot/targettarget in, player/pet out).
- [ ] `Tests\FrameRegistry.lua` (if it stubs OwnedUnitFrame): registry is populated before `PortraitBadge` is reached - or a note that A1
      is covered by the in-game check A2 only.

## Files
`Core\Danger.lua`, `Core\TextLayout.lua`, `Frames\DangerCue.lua`, `Frames\Target.lua`, `Frames\OwnedUnitFrame.lua`, `Frames\FrameBase.lua`
(REACTION_HEALTH_FRAMES), `UI\FramePage.lua`, `VelocityFrameStyle.lua` (B5), `SPECS\13` (open questions -> resolved here), `SPECS\00` file list.

## Checklist
- [x] A1 Level badge ordering fix (registry write moved above PortraitBadge) - A2 in-game check pending
- [x] B Danger generalisation (CUE_FRAMES/CUE_UNITS, row moved to DangerCue, ApplyAll/Clear/ApplyAllFrames, ToT in reactionHealth, B5 bootstrap)
- [x] C Options wording + ApplyAllFrames; Tests/Danger.lua green (lua5.1); luac -p clean on every touched file
- [ ] Owner Era play-test: hunter pet on a +2 mob -> Pet Target shows skull row, red level, sweep; ToT of a friendly NPC targeting a mob -> same.