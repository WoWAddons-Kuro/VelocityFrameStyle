-- Velocity Frame Style: the ONE audited exception to R2 (never move a Blizzard region).
-- Era's stock bars are plain, unmasked StatusBar children that EasyFrames-Era resizes/re-anchors safely; the slot
-- in the frame art is bigger than Blizzard's bar, so filling it needs SetHeight/SetPoint on the stock bar. Only bars
-- listed by Client.MovableBars(frameID) may be touched, only out of combat, only through this file; a blocked call
-- is reported once (Util.WarnOnce) and never retried in combat. On Forever MovableBars() is empty: nothing happens.
local ADDON_NAME, VFS = ...
local Util = VFS.Util

local Geometry = {}
VFS.Geometry = Geometry

local function Allowed(frameID, bar)
  -- Bars WE created (bar.vfsOwned: the druid mana bar, SPECS/14) are always ours to place; the MovableBars
  -- audit is for Blizzard's stock regions only.
  if bar and bar.vfsOwned then return true end
  local movable = VFS.Client.MovableBars(frameID)
  return movable and movable[bar] == true
end

-- Width via TWO horizontal anchors, not SetWidth. A frame anchored on both its left and right edges takes its width
-- from the anchors and IGNORES SetWidth - which is exactly what Blizzard does to the Target/Player health bar IN
-- COMBAT: TempMaxHealthLossMixin:Update_MaxHealthLoss (UnitFrame.Shared.lua) runs healthBar:SetWidth(container width
-- = 126) on every max-health-modifier update (every target change), our hook could not Reassert under
-- InCombatLockdown, and the bar sat at 126 while power stayed 113 until the next out-of-combat re-place (owner,
-- Forever 2026-12-02: "health getting too long", left edges of health and power no longer flush). With both edges
-- anchored the in-combat SetWidth is simply a no-op. Height stays SetHeight: Blizzard never SetHeights these bars.
local OPPOSITE_H = { LEFT = "RIGHT", RIGHT = "LEFT", TOPLEFT = "TOPRIGHT", TOPRIGHT = "TOPLEFT",
                     BOTTOMLEFT = "BOTTOMRIGHT", BOTTOMRIGHT = "BOTTOMLEFT" }
local function ApplySpec(b, s, flag)
  local x, y = s.x or 0, s.y or 0
  b:ClearAllPoints()
  local opposite = s.width and OPPOSITE_H[s.point]
  if opposite then
    -- primary edge as given; the opposite edge `width` away on the same relative point
    local dx = s.point:find("RIGHT", 1, true) and -s.width or s.width
    if flag then
      b:SetPoint(s.point, s.relTo, s.relPoint, x, y, flag)
      b:SetPoint(opposite, s.relTo, s.relPoint, x + dx, y, flag)
    else
      b:SetPoint(s.point, s.relTo, s.relPoint, x, y)
      b:SetPoint(opposite, s.relTo, s.relPoint, x + dx, y)
    end
  else
    if flag then b:SetPoint(s.point, s.relTo, s.relPoint, x, y, flag) else b:SetPoint(s.point, s.relTo, s.relPoint, x, y) end
    if s.width then b:SetWidth(s.width) end
  end
  if s.height then b:SetHeight(s.height) end
end

local hookedBars = {}   -- every stock bar PlaceBar has hooked; walked by OnRegenEnabled

-- Re-anchor + resize a stock bar. Returns true when applied, false when skipped (not allowed / in combat).
-- spec = { point, relTo, relPoint, x, y, width, height }
function Geometry.PlaceBar(frameID, bar, spec)
  if not bar or not Allowed(frameID, bar) then return false end
  if InCombatLockdown() then return false end
  if VFS.DB.Frame(frameID) then
    spec.width = VFS.DB.BarDimension(frameID, "barWidth")
    -- Stock bars take the user's dimension sliders; an owned extra bar (mana) keeps the height its module asked for.
    if not bar.vfsOwned then
      local kind = bar == VFS.Client.HealthBar(frameID) and "healthHeight" or "powerHeight"
      spec.height = VFS.DB.BarDimension(frameID, kind)
    end
  end
  local ok, err = pcall(ApplySpec, bar, spec, "VFS")
  if not ok then Util.WarnOnce("geometry:" .. frameID, "could not place a bar on " .. frameID .. ": " .. tostring(err)) end
  -- Blizzard re-anchors AND re-sizes bars in its own art functions; re-assert after either. Size matters as much as
  -- position: on Forever, shifting into Bear changes max health, which re-runs PlayerFrame_UpdateHealthBarVisuals ->
  -- healthBarContainer/HealthBar:SetWidth(124) with NO SetPoint, so a point-only hook let the health bar grow to 124
  -- while power/mana stayed 113 (owner 2026-11-27: "bars get short on Bear and stay that way until /reload").
  if ok and not bar.vfsGeometryHooked then
    bar.vfsGeometryHooked = true
    bar.vfsGeometrySpec = spec
    hookedBars[bar] = true
    local reasserting = false
    local function Reassert(b)
      if reasserting or not b.vfsGeometrySpec then return end
      -- Blocked in combat: remember, and VelocityFrameStyle.lua calls Geometry.OnRegenEnabled when it ends.
      if InCombatLockdown() then b.vfsGeometryPending = true; return end
      reasserting = true
      b.vfsGeometryPending = nil
      pcall(ApplySpec, b, b.vfsGeometrySpec, "VFS")
      reasserting = false
    end
    bar.vfsGeometryReassert = Reassert
    hooksecurefunc(bar, "SetPoint", function(b, _, _, _, _, _, flag)
      if flag ~= "VFS" then Reassert(b) end
    end)
    hooksecurefunc(bar, "SetWidth", Reassert)
    hooksecurefunc(bar, "SetHeight", Reassert)
    hooksecurefunc(bar, "SetSize", Reassert)
  elseif ok then
    bar.vfsGeometrySpec = spec
  end
  return ok
end

-- Combat just ended: re-place every stock bar Blizzard touched while we could not answer.
function Geometry.OnRegenEnabled()
  if InCombatLockdown() then return end
  for bar in pairs(hookedBars) do
    if bar.vfsGeometryPending and bar.vfsGeometryReassert then bar.vfsGeometryReassert(bar) end
  end
end

-- Resize inner surfaces only; border/background/text anchors follow automatically.
function Geometry.ApplyBarDimensions(st)
  if InCombatLockdown() then st.dimensionsPending = true; return false end
  st.dimensionsPending = nil
  -- Owned frames (pettarget, tot - Frames\OwnedUnitFrame.lua): the bars are ours, always resizable.
  local owned = VFS.OwnedUnitFrame and VFS.OwnedUnitFrame.Get(st.id)
  local width = VFS.DB.BarDimension(st.id, "barWidth")
  local healthH, powerH = VFS.DB.BarDimension(st.id, "healthHeight"), VFS.DB.BarDimension(st.id, "powerHeight")
  for kind, bar in pairs(st.bars) do
    if (owned or Allowed(st.id, bar.stock)) and not bar.stock.vfsOwned then   -- owned extra bars keep their own height
      local height = kind == "health" and healthH or powerH
      local spec = bar.stock.vfsGeometrySpec
      if spec then
        -- placed by PlaceBar: width lives in the two anchors, so re-apply the spec (SetWidth alone would be ignored)
        spec.width, spec.height = width, height
        pcall(ApplySpec, bar.stock, spec, "VFS")
      else
        bar.stock:SetWidth(width)
        bar.stock:SetHeight(height)
      end
    end
  end
  -- Small owned frame: the button rect (= the Edit Mode selection box) follows the bars.
  if owned and owned.spec.small then VFS.OwnedUnitFrame.FitSmall(owned, width, healthH, powerH) end
  return true
end