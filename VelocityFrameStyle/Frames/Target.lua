-- Velocity Frame Style: the TargetFrame module. Stock bars styled in place and sized to the fixed M0 layout
-- (EF-Forever: health 113x24, power 129x12; bars LEFT of the portrait). Blizzard's reaction strip is chrome (alpha 0);
-- the name row sits on our plate. Skull (HighLevelTexture) is kept and re-anchored onto the level element.
local ADDON_NAME, VFS = ...
local Client, DB, FrameBase, Chrome, Geometry = VFS.Client, VFS.DB, VFS.FrameBase, VFS.Chrome, VFS.Geometry

local Target = {}
VFS.Target = Target

local function PlaceBars(st)
  local L = Chrome.LAYOUT.target
  local hb, pb = FrameBase.Bar(st, "health"), FrameBase.Bar(st, "power")
  if hb then Geometry.PlaceBar("target", hb, { point = "RIGHT", relTo = st.button, relPoint = "RIGHT", x = -86, y = 6, width = L.health.w, height = L.health.h }) end
  if pb and hb then Geometry.PlaceBar("target", pb, { point = "TOPRIGHT", relTo = hb, relPoint = "BOTTOMRIGHT", x = 0, y = -FrameBase.BAR_BORDER_WIDTH, width = L.power.w, height = L.power.h }) end
end

local function PlaceSkull(st)
  local skull = Client.ClassificationIcon("target")
  local level = st.host.text.level
  if skull and level then skull:ClearAllPoints(); skull:SetPoint("CENTER", level, "CENTER", 0, 0) end
end

-- Danger row / sweep / bar colour (SPECS/13): Frames\DangerCue.lua owns them since SPECS/15 (shared with owned frames).
local ApplyDanger   -- forward (defined below as Target.ApplyDanger)

-- Era TargetFrame auras: Blizzard pins the FIRST buff/debuff row at TOPLEFT -> TargetFrame BOTTOMLEFT (21, 28), a
-- fixed height sized for its stock bars; our taller stack ends lower, so row 1 ran into the power bar. After every
-- UpdateAuras re-anchor only the auras that are anchored to the TargetFrame itself (row starts) to hang below our
-- lowest bar's border instead. Later rows chain off row 1 and follow. Aura buttons are unprotected: legal in combat.
-- Forever's TargetFrame lays auras out differently (no buttons anchored to the frame bottom) so this finds nothing
-- there; Forever goes through ReanchorAuraContainer below.
local AURA_GAP_BELOW_BORDER = 2
local function ReanchorEraAuraRowStarts(st)
  local lowest = st.slots and st.slots.below
  if not lowest or not TargetFrame then return end
  local y = -(FrameBase.BAR_BORDER_WIDTH + AURA_GAP_BELOW_BORDER)
  for _, prefix in ipairs({ "TargetFrameBuff", "TargetFrameDebuff" }) do
    local i = 1
    while true do
      local aura = _G[prefix .. i]
      if not aura then break end
      if aura:IsShown() and aura:GetNumPoints() > 0 then
        local point, relTo, relPoint, x = aura:GetPoint(1)
        if relTo == TargetFrame and point == "TOPLEFT" and relPoint == "BOTTOMLEFT" then
          aura:ClearAllPoints()
          aura:SetPoint("TOPLEFT", lowest, "BOTTOMLEFT", 0, y)
        end
      end
      i = i + 1
    end
  end
end

-- Forever (Mainline) TargetFrame auras: ONE container (TargetFrameContent.TargetFrameContentContextual.Auras) that
-- TargetFrameMixin:AnchorAuraContainer pins to TargetFrameContainer.FrameTexture - the frame ART - at (5, 9) above its
-- bottom edge (or below its top edge when Edit Mode "Buffs on Top" mirrors it). The art is alpha-zeroed chrome here but
-- keeps its stock geometry, sized for Blizzard's stock bars; our taller stack ends lower, so row 1 sat on the power
-- bar (owner screenshots 2026-12-02). Blizzard re-runs AnchorAuraContainer on every aura update / threat-indicator
-- show-hide / Buffs-on-Top toggle, so we hook it (Create) and re-pin to OUR stack: below the lowest bar's border, or
-- above the name row (danger row when shown) for the mirrored case. The container is an unprotected Frame: legal in
-- combat. Blizzard's own AnchorSpellBarToAuraContainer runs after and the cast bar follows the container.
local function ReanchorAuraContainer(st)
  if not TargetFrame or not TargetFrame.GetAuraContainer then return end
  local container = TargetFrame:GetAuraContainer()
  local lowest = st.slots and st.slots.below
  if not container or not lowest then return end
  local mirrored = container.IsFlowLayoutMirroredVertically and container:IsFlowLayoutMirroredVertically() == true
  container:ClearAllPoints()
  if mirrored then
    local top = (st.dangerText and st.dangerText:IsShown() and st.dangerText) or st.nameRow or st.slots.above or lowest
    container:SetPoint("BOTTOMLEFT", top, "TOPLEFT", 0, AURA_GAP_BELOW_BORDER)
  else
    container:SetPoint("TOPLEFT", lowest, "BOTTOMLEFT", 0, -(FrameBase.BAR_BORDER_WIDTH + AURA_GAP_BELOW_BORDER))
  end
end

local function ReanchorAuraRowStarts(st)
  if TargetFrame and TargetFrame.GetAuraContainer then
    ReanchorAuraContainer(st)
  else
    ReanchorEraAuraRowStarts(st)
  end
end
Target.ReanchorAuraRowStarts = ReanchorAuraRowStarts

function Target.Create()
  local st = FrameBase.Acquire("target")
  if not st then return end
  PlaceBars(st)
  local hb, pb = FrameBase.Bar(st, "health"), FrameBase.Bar(st, "power")
  st.slots = { health = hb, power = pb, nameplate = hb and FrameBase.NameRowAbove(st, hb), above = hb, below = pb or hb, portrait = st.portraitBadge }
  if VFS.DangerCue then VFS.DangerCue.CreateRow(st) end
  FrameBase.HookCommon(st)
  if TargetFrame.CheckClassification then hooksecurefunc(TargetFrame, "CheckClassification", function() PlaceBars(st); FrameBase.Restyle("target"); PlaceSkull(st); ApplyDanger(st) end) end
  if TargetFrame.UpdateHealthBarVisuals then hooksecurefunc(TargetFrame, "UpdateHealthBarVisuals", function() PlaceBars(st) end) end
  if TargetFrame_CheckClassification then hooksecurefunc("TargetFrame_CheckClassification", function() PlaceBars(st); FrameBase.Restyle("target"); PlaceSkull(st); ApplyDanger(st) end) end
  if TargetFrame.UpdateAuras then hooksecurefunc(TargetFrame, "UpdateAuras", function() ReanchorAuraRowStarts(st) end) end
  if TargetFrame.AnchorAuraContainer then hooksecurefunc(TargetFrame, "AnchorAuraContainer", function() ReanchorAuraContainer(st) end) end
  if TargetFrame_UpdateAuras then hooksecurefunc("TargetFrame_UpdateAuras", function(frame) if frame == TargetFrame then ReanchorAuraRowStarts(st) end end) end
  FrameBase.Restyle("target")
  PlaceSkull(st)
  ApplyDanger(st)
  ReanchorAuraRowStarts(st)
  return st
end

-- Everything the danger settings drive, in one place: DangerCue.ApplyAll (row text, bar colour, sweep). The red Level
-- is TextLayout.ColorFor's job on ApplyTexts. Shared with the owned frames since SPECS/15.
function Target.ApplyDanger(st)
  st = st or VFS.Frames.target
  if not st then return end
  if VFS.DangerCue then VFS.DangerCue.ApplyAll(st) end
end
ApplyDanger = Target.ApplyDanger

function Target.OnEvent(event, unit)
  local st = VFS.Frames.target
  if not st then return end
  if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
    ApplyDanger(st)        -- reactionHealth on Forever keys an attacked neutral off OUR combat state (Core\Danger.lua)
  elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_ENTERING_WORLD" then
    PlaceBars(st); FrameBase.Restyle("target"); PlaceSkull(st); FrameBase.OnCombatChanged(st); ApplyDanger(st)
  elseif event == "UNIT_FLAGS" and unit == "target" then
    FrameBase.OnCombatChanged(st); ApplyDanger(st)        -- UnitCanAttack can flip with the flags
  elseif (event == "UNIT_LEVEL" and unit == "player") or event == "PLAYER_LEVEL_UP" then
    FrameBase.ApplyTexts(st); ApplyDanger(st)              -- our level moved: thresholds are relative to it
  elseif (event == "UNIT_LEVEL" or event == "UNIT_FACTION" or event == "UNIT_CLASSIFICATION_CHANGED" or event == "UNIT_NAME_UPDATE") and unit == "target" then
    FrameBase.ApplyTexts(st); PlaceSkull(st); ApplyDanger(st)
  end
end