-- Velocity Frame Style: portrait disc and combat glow. FrameBase owns each bar's
-- four-layer surface stack. No opaque card plate may cover those translucent surfaces.
--
-- The portrait stays above the glow. Combat glow = tinted duplicate of each bar's upper outline + portrait rim.
--
-- VFS_Chrome = { holder, disc, discSoft, plate (invisible stack envelope), glow = { frame, disc, rings = { [kind] = border }, anim } }
local ADDON_NAME, VFS = ...
local Util, Client, DB = VFS.Util, VFS.Client, VFS.DB

local Chrome = {}
VFS.Chrome = Chrome

-- Every disc here is a GENERATED white/alpha shape (Scripts\GenerateRoundedBorderAtlas.cs -> VFS.RoundedShapes), tinted
-- at runtime. No Blizzard-owned art (TempPortraitAlphaMask) so colours are ours to change without new assets.
local function CIRCLE() return VFS.RoundedShapes.disc end
local function SOFT_DISC() return VFS.RoundedShapes.softDisc end

-- Fixed M0 geometry per frame (EasyFrames-Forever constants; spec table). All relative to the unit button.
-- health/power: { width, height }; platePad: plate padding beyond the bars; nameRow: height of the name row above health.
-- discPad: disc radius beyond the portrait's half-size. plateOverlap: how far the plate's left end reaches into the disc
-- (as a fraction of the disc radius; 1.0 = to the disc centre).
-- With geometric chrome there is no art slot to fill, so power bars are the SAME width as the health bar and flush
-- under it (EF's wider power bars - 117 / 125 / 76 - were sized to EF's painted slots and read as misaligned here).
Chrome.LAYOUT = {
  -- mana: the druid forms mana bar (SPECS/14), same width as power, flush under it
  player    = { health = { w = 113, h = 24 }, power = { w = 113, h = 12 }, mana = { w = 113, h = 8 }, nameRow = 12, platePad = 4, discPad = 5, plateOverlap = 1.0, side = "right" },
  target    = { health = { w = 113, h = 24 }, power = { w = 113, h = 12 }, nameRow = 12, platePad = 4, discPad = 5, plateOverlap = 1.0, side = "left" },
  pet       = { health = { w = 70,  h = 10 }, power = { w = 70,  h = 7 },  nameRow = 11, platePad = 3, discPad = 3, plateOverlap = 1.0, side = "right" },
  tot       = { health = { w = 70,  h = 10 }, power = { w = 70,  h = 7 },  nameRow = 11, platePad = 3, discPad = 3, plateOverlap = 1.0, side = "right" },
  pettarget = { health = { w = 113, h = 24 }, power = { w = 113, h = 12 }, nameRow = 12, platePad = 4, discPad = 5, plateOverlap = 1.0, side = "left" },
  -- Focus is a Target clone (spec 12); Focus Target is a ToT clone.
  focus       = { health = { w = 113, h = 24 }, power = { w = 113, h = 12 }, nameRow = 12, platePad = 4, discPad = 5, plateOverlap = 1.0, side = "left" },
  focustarget = { health = { w = 70,  h = 10 }, power = { w = 70,  h = 7 },  nameRow = 11, platePad = 3, discPad = 3, plateOverlap = 1.0, side = "right" },
}
-- side = which side of the portrait the bars sit on: "right" (player/pet: portrait left) | "left" (target: portrait right)

-- Combat glow thickness selects the FEATHERED glow atlas in FrameBase.CreateSurfaceBorder: same inner rounded rect as
-- the 4-unit black border, alpha fading to zero at 6 units, ADD-blended so it brightens the border and bleeds past it.
Chrome.COMBAT_OUTLINE_THICKNESS = VFS.FrameBase and VFS.FrameBase.COMBAT_GLOW_WIDTH or 6

local function PlateColor()
  local g = DB.Global()
  local c = g.plateColor or { 0.02, 0.02, 0.02 }
  return c[1], c[2], c[3], g.plateAlpha or 0.9
end

-- Build ------------------------------------------------------------------------------------------------
-- Where the glow ring sits relative to the bar's upper black ring (bar + vfsBorderLevelOffset):
--   "over"  (player, pet, tot, focus): +1, on top of the black border - the bright, full outline.
--   "under" (target-like: target, pettarget, focustarget): -1, i.e. the bar's own level. The ring never overlaps the
--           fill (it is outside the surface rect), the black border covers its inner part and only the feathered
--           bleed past the border shows - a subtle halo. Owner 2026-11-28: "target frames look better with the subtle
--           glow UNDER the borders".
Chrome.GLOW_RING_PLACEMENT = { target = "under", pettarget = "under", focustarget = "under" }

-- One combat-glow ring for a bar: same rounded atlas as the black border, ADD-blended, levelled relative to that bar's
-- upper black ring per GLOW_RING_PLACEMENT. Shared by Create (health/power) and AddBarRing (bars a frame module adds
-- later, e.g. the druid mana bar - SPECS/14).
function Chrome.CreateBarRing(glowFrame, stock, frameID)
  local ring = VFS.FrameBase.CreateSurfaceBorder(glowFrame, stock, Chrome.COMBAT_OUTLINE_THICKNESS)
  if ring.SetBorderBlendMode then ring:SetBorderBlendMode("ADD") end
  local delta = Chrome.GLOW_RING_PLACEMENT[frameID] == "under" and -1 or 1
  local function SyncLevel()
    ring:SetFrameStrata(stock:GetFrameStrata())
    ring:SetFrameLevel(math.max(0, stock:GetFrameLevel() + (stock.vfsBorderLevelOffset or 1) + delta))
  end
  SyncLevel()
  ring.vfsSyncLevel = SyncLevel   -- Chrome.Create re-runs this after glowFrame itself is re-levelled / re-strata'd
  hooksecurefunc(stock, "SetFrameLevel", SyncLevel)
  hooksecurefunc(stock, "SetFrameStrata", SyncLevel)
  return ring
end

function Chrome.AddBarRing(st, kind)
  local c, bar = st.chrome, st.bars[kind]
  if not c or not bar or c.glow.rings[kind] then return end
  c.glow.rings[kind] = Chrome.CreateBarRing(c.glow.frame, bar.stock, st.id)
  Chrome.ApplyColors(st)
end

function Chrome.Create(st)
  if st.chrome then return st.chrome end
  local button = st.button
  local portrait = Client.Portrait(st.id)
  local hb = st.bars.health and st.bars.health.stock
  if not hb then return nil end
  -- Holder for the plate disc. Its level (and the portrait layer's and the glow's) is set by SyncPortraitLayer below,
  -- stacked DOWN from the lowest bar backdrop; the initial value here is a placeholder.
  local holder = CreateFrame("Frame", nil, button)
  holder:SetAllPoints(button)
  holder:SetFrameStrata(hb:GetFrameStrata())
  holder:SetFrameLevel(0)

  -- Disc (BACKGROUND) and soft rim behind it
  local discSoft = holder:CreateTexture(nil, "BACKGROUND", nil, -8)
  discSoft:SetTexture(SOFT_DISC())
  local disc = holder:CreateTexture(nil, "BACKGROUND", nil, -7)
  disc:SetTexture(CIRCLE())

  -- Geometry only: each bar now owns its border and translucent surface.
  -- This envelope remains solely to anchor the outer combat outline.
  local plate = CreateFrame("Frame", nil, holder)
  plate:EnableMouse(false)

  -- Circular portrait glow plus a throbbing tinted DUPLICATE of every bar's upper outline (owner, Era 2026-11-25): one
  -- glow ring per bar, same rounded atlas, same inner rect, drawn one level above that bar's black ring. Not an envelope
  -- around the whole stack - the glow matches the outlines that clip the bars. Rings are created per bar below; all of
  -- them live on glowFrame, whose alpha the bounce animation drives.
  local glowFrame = CreateFrame("Frame", nil, holder)
  glowFrame:SetAllPoints(holder)
  glowFrame:SetFrameLevel(2)   -- placeholder; SyncPortraitLayer sets the real level
  local gDisc = glowFrame:CreateTexture(nil, "ARTWORK"); gDisc:SetTexture(SOFT_DISC()); gDisc:SetBlendMode("ADD")
  glowFrame:SetAlpha(0)
  local anim = glowFrame:CreateAnimationGroup()
  anim:SetLooping("BOUNCE")
  local a1 = anim:CreateAnimation("Alpha"); a1:SetFromAlpha(0.35); a1:SetToAlpha(1); a1:SetDuration(0.8)
  -- Per-bar glow rings. Parented to glowFrame (inherits its alpha) but levelled with the bar so each sits just above
  -- that bar's upper black ring, which FrameBase keeps at bar level + vfsBorderLevelOffset (1, or 2 with predictions).
  local rings = {}
  for kind, bar in pairs(st.bars) do rings[kind] = Chrome.CreateBarRing(glowFrame, bar.stock, st.id) end
  -- SetFrameStrata / SetFrameLevel on a PARENT propagate to its children: every time glowFrame is pinned to the
  -- BACKGROUND strata (SyncPortraitLayer below) the rings would be dragged down under the bars with it, and only a
  -- Blizzard re-level of the stock bar would lift them back (TargetFrame gets one per target change, PlayerFrame
  -- almost never - owner 2026-11-28: "glow slipped to a lower layer"). Re-pin the rings after any glowFrame change.
  local function ResyncRings() Chrome.SyncRingLevels(st) end
  hooksecurefunc(glowFrame, "SetFrameStrata", ResyncRings)
  hooksecurefunc(glowFrame, "SetFrameLevel", ResyncRings)

  -- THE STACK (owner, Era 2026-11-26, after three rounds of chasing Blizzard's bar levels). The portrait group - plate
  -- disc, portrait, black rim, rim glow - goes on a LOWER STRATA than the bars, not a lower level. Strata beats level
  -- unconditionally, so it no longer matters that Blizzard re-levels TargetFrame's bars on every target change (they
  -- dropped back to L1 after every lift we made). We never touch a Blizzard bar's level again.
  --   BACKGROUND strata: holder L1 (plate)  <  portraitLayer L2 (portrait + rim)  <  glowFrame L3 (rim glow)
  --   LOW strata (the bars' own): bar backdrops  <  bars  <  bar rings  <  bar glow rings  <  adornment (badge)  <  text
  -- Caveat: BACKGROUND strata frames sit under every LOW-strata frame on screen, not just ours - so a LOW-strata
  -- element from another addon over the portrait would cover it. Acceptable: nothing else lives over the unit frames.
  -- The portrait keeps its original visibility parent and anchors; only its drawing parent moves.
  local GROUP_STRATA = "BACKGROUND"
  if portrait then
    local originalParent = portrait:GetParent()
    local portraitLayer = CreateFrame("Frame", nil, originalParent)
    portraitLayer:SetAllPoints(originalParent)
    portraitLayer:EnableMouse(false)
    st.portraitLayer = portraitLayer
    local function SyncPortraitLayer()
      -- Fixed, absolute, and independent of the bars. Nothing here can go negative or race a Blizzard re-level.
      holder:SetFrameStrata(GROUP_STRATA);        holder:SetFrameLevel(1)
      portraitLayer:SetFrameStrata(GROUP_STRATA); portraitLayer:SetFrameLevel(2)
      glowFrame:SetFrameStrata(GROUP_STRATA);     glowFrame:SetFrameLevel(3)
      -- The badge and text live on the bars' strata and must still clear the bars' rings: one audited sync.
      VFS.FrameBase.SyncAdornmentLevels(st)
    end
    SyncPortraitLayer()
    portrait:SetParent(portraitLayer)
    -- The black rim rides the same layer as the portrait so it tucks under the bars with it.
    VFS.FrameBase.AttachPortraitRim(st, portraitLayer)
    VFS.FrameBase.SyncAdornmentLevels(st)
    st.syncPortraitLayer = SyncPortraitLayer
    -- Blizzard may re-strata the portrait's ORIGINAL parent chain; if it ever drags our layer with it, re-pin.
    for _, bar in pairs(st.bars) do hooksecurefunc(bar.stock, "SetFrameLevel", function() VFS.FrameBase.SyncAdornmentLevels(st) end) end
  end

  st.chrome = { holder = holder, disc = disc, discSoft = discSoft, plate = plate,
                glow = { frame = glowFrame, disc = gDisc, rings = rings, anim = anim } }
  Chrome.Layout(st)
  Chrome.ApplyColors(st)
  return st.chrome
end

-- Layout --------------------------------------------------------------------------------------------------
function Chrome.Layout(st)
  local c = st.chrome; if not c then return end
  local L = Chrome.LAYOUT[st.id]; if not L then return end
  local portrait = Client.Portrait(st.id)
  local hb = st.bars.health and st.bars.health.stock
  local pb = st.bars.power and st.bars.power.stock
  if not portrait or not hb then return end

  -- Disc around the portrait
  local pw = portrait:GetWidth() or 60
  local r = pw / 2 + L.discPad
  c.disc:ClearAllPoints(); c.disc:SetPoint("CENTER", portrait, "CENTER"); c.disc:SetSize(r * 2, r * 2)
  c.discSoft:ClearAllPoints(); c.discSoft:SetPoint("CENTER", portrait, "CENTER"); c.discSoft:SetSize(r * 2 + 6, r * 2 + 6)
  c.glow.disc:ClearAllPoints(); c.glow.disc:SetPoint("CENTER", portrait, "CENTER"); c.glow.disc:SetSize(r * 2 + 10, r * 2 + 10)

  -- Invisible envelope for the combat outline: the actual bar stack plus its border.
  -- No opaque card-sized background behind the 30%-alpha individual bar surfaces.
  local pad = VFS.FrameBase.BAR_BORDER_WIDTH
  local lowest = (not st.powerAbsent and pb) or hb
  c.plate:ClearAllPoints()
  c.plate:SetPoint("TOPLEFT", hb, "TOPLEFT", -pad, pad)
  c.plate:SetPoint("BOTTOMRIGHT", lowest, "BOTTOMRIGHT", pad, -pad)
end

function Chrome.ApplyColors(st)
  local c = st.chrome; if not c then return end
  local r, g, b, a = PlateColor()
  c.disc:SetVertexColor(r, g, b, a)
  c.discSoft:SetVertexColor(r, g, b, a * 0.35)
  local gc = DB.Global().combatGlowColor or { 1, 0.1, 0.1 }
  c.glow.disc:SetVertexColor(gc[1], gc[2], gc[3], 0.7)
  -- Full alpha: the atlas carries the falloff and the frame animation carries the throb.
  for _, ring in pairs(c.glow.rings) do ring:SetBorderColor(gc[1], gc[2], gc[3], 1) end
end

-- Combat glow: shown while the unit is in combat (same signal Blizzard's flash uses) -----------------------
-- Re-pin every bar glow ring to its bar (bar strata, bar + borderOffset + 1). Called whenever the glow turns on: on the
-- Mainline Player/Target frames the bars live inside containers Blizzard re-levels without ever calling SetFrameLevel
-- on the bar itself, so none of our hooks fire and the rings end up under the bars (owner 2026-11-28, Forever).
function Chrome.SyncRingLevels(st)
  local c = st.chrome; if not c then return end
  for _, ring in pairs(c.glow.rings) do if ring.vfsSyncLevel then ring.vfsSyncLevel() end end
end

function Chrome.UpdateCombat(st)
  local c = st.chrome; if not c then return end
  local on = DB.Frame(st.id).enabled and DB.Global().showCombatGlow ~= false and UnitExists(st.unit) and UnitAffectingCombat(st.unit) == true
  if on then
    if not c.glow.anim:IsPlaying() then Chrome.SyncRingLevels(st); c.glow.frame:SetAlpha(1); c.glow.anim:Play() end
  else
    if c.glow.anim:IsPlaying() then c.glow.anim:Stop() end
    c.glow.frame:SetAlpha(0)
  end
end

function Chrome.SetShown(st, shown)
  if st.chrome then st.chrome.holder:SetShown(shown) end
end