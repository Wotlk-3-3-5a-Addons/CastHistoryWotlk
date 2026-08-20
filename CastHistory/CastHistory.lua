--[[-------------------------------------------------------------------------
    CastHistory - for WoW 3.3.5a (WotLK)

    A row of icons for the spells you most recently cast. Newest appears on
    the right, older ones slide left, and the oldest fades off the end.
    Damage dealt by each cast is shown underneath its icon.

    Slash commands: /ch
---------------------------------------------------------------------------]]

local ADDON = "CastHistory"

-------------------------------------------------------------------------
-- Defaults
-------------------------------------------------------------------------

local defaults = {
    point      = "CENTER",
    x          = 0,
    y          = -150,
    maxIcons   = 5,
    iconSize   = 36,
    spacing    = 4,
    locked     = true,
    fadeTime   = 0.40,   -- how long the drop-off fade takes
    expire     = 5,      -- fade an icon after N idle seconds (0 = never)
    trackPet   = true,
    trackSwing = false,
    trackHeal  = true,
    trackDoT   = true,
    showMisses = true,
}

-------------------------------------------------------------------------
-- State
-------------------------------------------------------------------------

local active = {}   -- active[1] is the NEWEST cast
local fading = {}
local pool   = {}
local db
local playerGUID, petGUID

local SWING_ID   = -1
local SWING_ICON = "Interface\\Icons\\INV_Sword_04"

-------------------------------------------------------------------------
-- Root frame
-------------------------------------------------------------------------

local root = CreateFrame("Frame", "CastHistoryFrame", UIParent)
root:SetMovable(true)
root:EnableMouse(false)
root:SetClampedToScreen(true)

-------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------

local function FormatAmount(n)
    if n >= 1000000 then return string.format("%.1fm", n / 1000000) end
    return tostring(n)
end

local function AcquireButton()
    local b = table.remove(pool)
    if b then b:Show() return b end

    b = CreateFrame("Frame", nil, root)

    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetAllPoints(b)
    b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    b.border = b:CreateTexture(nil, "BORDER")
    b.border:SetPoint("TOPLEFT", b, "TOPLEFT", -1, 1)
    b.border:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 1, -1)
    b.border:SetTexture(0, 0, 0, 0.85)

    b.text = b:CreateFontString(nil, "OVERLAY")
    b.text:SetPoint("TOP", b, "BOTTOM", 0, -1)
    b.text:SetJustifyH("CENTER")

    return b
end

local function ReleaseButton(b)
    b:Hide()
    b:ClearAllPoints()
    b:SetAlpha(1)
    table.insert(pool, b)
end

local function UpdateText(e)
    local b = e.button
    if not b then return end

    local size = math.max(9, math.floor(db.iconSize * 0.34))

    if e.missType then
        b.text:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
        b.text:SetText(e.missType)
        b.text:SetTextColor(0.7, 0.7, 0.7)
        return
    end

    if e.amount <= 0 then
        b.text:SetText("")
        return
    end

    b.text:SetFont(STANDARD_TEXT_FONT, e.crit and (size + 4) or size, "OUTLINE")
    b.text:SetText(FormatAmount(e.amount))

    if e.healing then
        b.text:SetTextColor(0.4, 1.0, 0.4)
    elseif e.crit then
        b.text:SetTextColor(1.0, 0.9, 0.3)
    else
        b.text:SetTextColor(1.0, 1.0, 1.0)
    end
end

local function Layout()
    local step = db.iconSize + db.spacing
    root:SetWidth(step * db.maxIcons)
    root:SetHeight(db.iconSize + 14)

    for i = 1, #active do
        local e = active[i]
        local b = e.button
        b:SetWidth(db.iconSize)
        b:SetHeight(db.iconSize)
        b:ClearAllPoints()
        b:SetPoint("TOPRIGHT", root, "TOPRIGHT", -((i - 1) * step), 0)
        UpdateText(e)
    end
end

-------------------------------------------------------------------------
-- History
-------------------------------------------------------------------------

local function BeginFade(e)
    e.fadeStart = GetTime()
    table.insert(fading, e)
end

local function PushSpell(spellId, icon, name)
    local e = {
        spellId  = spellId,
        name     = name,
        amount   = 0,
        crit     = false,
        healing  = false,
        missType = nil,
        born     = GetTime(),
    }

    local b = AcquireButton()
    b.icon:SetTexture(icon)
    b:SetAlpha(1)
    e.button = b

    table.insert(active, 1, e)

    while #active > db.maxIcons do
        BeginFade(table.remove(active))
    end

    Layout()
    return e
end

-- Damage attaches to the most recent live cast of that spell. Matching by
-- name as well as id covers spells whose damage comes from a different id
-- than the cast, such as Seed of Corruption's detonation.
local function FindEntry(spellId, spellName)
    if spellId then
        for i = 1, #active do
            if active[i].spellId == spellId then return active[i] end
        end
    end
    if spellName then
        for i = 1, #active do
            if active[i].name == spellName then return active[i] end
        end
    end
    return nil
end

local function AddDamage(e, amount, crit, healing)
    if not e then return end
    e.amount = e.amount + (amount or 0)
    if healing then e.healing = true end
    if crit then e.crit = true end
    e.missType = nil
    e.lastHit = GetTime()
    UpdateText(e)
end

local function ClearAll()
    for i = 1, #active do ReleaseButton(active[i].button) end
    for i = 1, #fading do ReleaseButton(fading[i].button) end
    active, fading = {}, {}
end

-------------------------------------------------------------------------
-- Fade / expiry driver
-------------------------------------------------------------------------

root:SetScript("OnUpdate", function(self, elapsed)
    local now = GetTime()

    local i = 1
    while i <= #fading do
        local e = fading[i]
        local pct = (now - e.fadeStart) / db.fadeTime
        if pct >= 1 then
            ReleaseButton(e.button)
            table.remove(fading, i)
        else
            e.button:SetAlpha(1 - pct)
            i = i + 1
        end
    end

    if db.expire > 0 and #active > 0 then
        local oldest = active[#active]
        local ref = oldest.lastHit or oldest.born
        if now - ref > db.expire then
            BeginFade(table.remove(active))
            Layout()
        end
    end
end)

-------------------------------------------------------------------------
-- Cast detection
--
-- UNIT_SPELLCAST_SUCCEEDED comes from the client's own spell system rather
-- than the server combat log. TrinityCore-based servers do not reliably emit
-- SPELL_CAST_SUCCESS for spells that have a cast time, which is why Shadow
-- Bolt, Unstable Affliction, Haunt, Seed of Corruption, Demonic Circle:
-- Summon and Summon Infernal were all missing while instants worked fine.
--
-- 3.3.5a args: unit, spellName, spellRank, lineID, spellID
-- spellID is not always populated on private-server clients, so fall back to
-- looking the spell up by name.
-------------------------------------------------------------------------

local lastKey, lastAt = nil, 0

local function OnCastSucceeded(...)
    local unit, spellName = ...
    local spellId = select(5, ...)

    if unit ~= "player" and not (unit == "pet" and db.trackPet) then return end

    local name, icon
    if spellId and spellId ~= 0 then
        name, _, icon = GetSpellInfo(spellId)
    end
    if not icon and spellName then
        name, _, icon = GetSpellInfo(spellName)
        spellId = spellId or 0
    end
    if not icon then return end
    name = name or spellName

    -- ignore a duplicate of the same cast in the same instant
    local now = GetTime()
    local key = (spellId and spellId ~= 0) and spellId or name
    if key == lastKey and (now - lastAt) < 0.10 then return end
    lastKey, lastAt = key, now

    if CastHistoryDebug then
        print("|cff33ff99CH|r " .. tostring(name) .. "  id=" .. tostring(spellId)
            .. "  unit=" .. tostring(unit))
    end

    PushSpell(spellId or 0, icon, name)
end

-------------------------------------------------------------------------
-- Combat log (damage only)
-------------------------------------------------------------------------
-- 3.3.5a: args 1-8 are timestamp, event, sourceGUID, sourceName, sourceFlags,
-- destGUID, destName, destFlags. Event payload starts at 9.

local function OnCombatLog(...)
    local event      = select(2, ...)
    local sourceGUID = select(3, ...)

    local isPlayer = (sourceGUID == playerGUID)
    local isPet    = (db.trackPet and petGUID and sourceGUID == petGUID)
    if not isPlayer and not isPet then return end

    if event == "SPELL_DAMAGE" or event == "RANGE_DAMAGE" then
        local spellId, spellName = select(9, ...)
        local e = FindEntry(spellId, spellName)
        if not e and isPet then
            local icon = select(3, GetSpellInfo(spellId))
            if icon then e = PushSpell(spellId, icon, spellName) end
        end
        AddDamage(e, select(12, ...), select(18, ...), false)

    elseif event == "SPELL_PERIODIC_DAMAGE" then
        if not db.trackDoT then return end
        local spellId, spellName = select(9, ...)
        AddDamage(FindEntry(spellId, spellName), select(12, ...), select(18, ...), false)

    elseif event == "SPELL_HEAL" or event == "SPELL_PERIODIC_HEAL" then
        if not db.trackHeal then return end
        local spellId, spellName = select(9, ...)
        AddDamage(FindEntry(spellId, spellName), select(12, ...), select(15, ...), true)

    elseif event == "SWING_DAMAGE" then
        if not db.trackSwing then return end
        local e = FindEntry(SWING_ID) or PushSpell(SWING_ID, SWING_ICON, "Melee")
        AddDamage(e, select(9, ...), select(15, ...), false)

    elseif event == "SPELL_MISSED" then
        if not db.showMisses then return end
        local spellId, spellName = select(9, ...)
        local e = FindEntry(spellId, spellName)
        if e and e.amount == 0 then
            e.missType = select(12, ...)
            UpdateText(e)
        end
    end
end

-------------------------------------------------------------------------
-- Moving
-------------------------------------------------------------------------

local function ApplyLock()
    if db.locked then
        root:EnableMouse(false)
        root:SetBackdrop(nil)
    else
        root:EnableMouse(true)
        root:SetBackdrop({
            bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        root:SetBackdropColor(0, 0.6, 1, 0.35)
    end
end

root:RegisterForDrag("LeftButton")
root:SetScript("OnDragStart", function(self)
    if not db.locked then self:StartMoving() end
end)
root:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, _, x, y = self:GetPoint()
    db.point, db.x, db.y = point, x, y
end)

local function Reposition()
    root:ClearAllPoints()
    root:SetPoint(db.point, UIParent, db.point, db.x, db.y)
end

-------------------------------------------------------------------------
-- Demo
-------------------------------------------------------------------------

local function Demo()
    ClearAll()
    local samples = { 686, 30108, 59164, 27243, 348 }
    for i = 1, math.min(db.maxIcons, #samples) do
        local name, _, icon = GetSpellInfo(samples[i])
        if icon then
            local e = PushSpell(samples[i], icon, name)
            e.amount = math.random(800, 12000)
            e.crit = (i % 3 == 0)
            UpdateText(e)
        end
    end
end

-------------------------------------------------------------------------
-- Slash
-------------------------------------------------------------------------

SLASH_CASTHISTORY1 = "/ch"
SLASH_CASTHISTORY2 = "/casthistory"

local function Print(m) print("|cff33ff99CastHistory|r: " .. m) end

SlashCmdList["CASTHISTORY"] = function(msg)
    local cmd, arg = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    local num = tonumber(arg)

    if cmd == "unlock" then
        db.locked = false; ApplyLock(); Demo()
        Print("unlocked - drag it, then /ch lock")

    elseif cmd == "lock" then
        db.locked = true; ApplyLock(); ClearAll(); Print("locked.")

    elseif cmd == "count" and num then
        db.maxIcons = math.max(1, math.min(12, math.floor(num)))
        ClearAll(); Layout(); Print("showing " .. db.maxIcons .. " icons.")

    elseif cmd == "size" and num then
        db.iconSize = math.max(12, math.min(96, math.floor(num)))
        ClearAll(); Layout(); Print("icon size " .. db.iconSize .. ".")

    elseif cmd == "expire" and num then
        db.expire = math.max(0, num)
        Print("idle fade after " .. db.expire .. "s (0 = never).")

    elseif cmd == "pet" then
        db.trackPet = not db.trackPet
        Print("pet spells " .. (db.trackPet and "ON" or "OFF"))

    elseif cmd == "melee" then
        db.trackSwing = not db.trackSwing
        Print("melee " .. (db.trackSwing and "ON" or "OFF"))

    elseif cmd == "dot" then
        db.trackDoT = not db.trackDoT
        Print("DoT tick damage " .. (db.trackDoT and "ON" or "OFF"))

    elseif cmd == "debug" then
        CastHistoryDebug = not CastHistoryDebug
        Print("debug " .. (CastHistoryDebug and "ON - casts print to chat" or "OFF"))

    elseif cmd == "demo" then
        Demo()

    elseif cmd == "reset" then
        for k, v in pairs(defaults) do db[k] = v end
        ClearAll(); Reposition(); ApplyLock(); Layout()
        Print("reset to defaults.")

    else
        Print("commands:")
        print("  /ch unlock      - show a demo row and allow dragging")
        print("  /ch lock        - lock it back down")
        print("  /ch count 5     - number of icons in the row")
        print("  /ch size 36     - icon size in pixels")
        print("  /ch expire 5    - fade idle icons after N seconds (0 = never)")
        print("  /ch pet | melee | dot   - toggle what gets tracked")
        print("  /ch debug       - print detected casts to chat")
        print("  /ch reset       - restore defaults")
    end
end

-------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("UNIT_PET")
ev:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
ev:RegisterEvent("COMBAT_LOG_EVENT_UNFILTERED")

ev:SetScript("OnEvent", function(self, event, ...)
    if event == "COMBAT_LOG_EVENT_UNFILTERED" then
        OnCombatLog(...)

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        OnCastSucceeded(...)

    elseif event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        CastHistoryDB = CastHistoryDB or {}
        db = CastHistoryDB
        for k, v in pairs(defaults) do
            if db[k] == nil then db[k] = v end
        end

    elseif event == "PLAYER_LOGIN" then
        playerGUID = UnitGUID("player")
        petGUID    = UnitGUID("pet")
        Reposition(); ApplyLock(); Layout()

    elseif event == "UNIT_PET" then
        if ... == "player" then petGUID = UnitGUID("pet") end
    end
end)
