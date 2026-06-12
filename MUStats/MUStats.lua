-- ============================================================================
-- MUStats Addon - WoW 3.3.5a
-- MU Online style stat panel: opens alongside the paper doll when C is pressed.
-- ============================================================================

-------------------------------------------------------------------------------
-- Colors / style helpers
-------------------------------------------------------------------------------
local COLOR_GOLD    = { 0.94, 0.82, 0.56, 1 }   -- main values
local COLOR_BONUS   = { 0.38, 0.56, 0.82, 1 }   -- gear bonus blue
local COLOR_SPECIAL = { 0.78, 0.60, 0.82, 1 }   -- (S) ATK Power purple
local COLOR_LABEL   = { 0.83, 0.83, 0.83, 1 }   -- white-ish label
local COLOR_HEADER  = { 0.94, 0.82, 0.56, 1 }   -- gold header text

local function SetTextColor(fs, c) fs:SetTextColor(c[1], c[2], c[3], c[4]) end

local function MakeDarkBG(parent)
    parent:SetBackdrop({
        bgFile  = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left=3, right=3, top=3, bottom=3 }
    })
    parent:SetBackdropColor(0.10, 0.03, 0.03, 0.95)
    parent:SetBackdropBorderColor(0.55, 0.18, 0.18, 1)
end

local function MakeInnerBG(parent)
    parent:SetBackdrop({
        bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 8,
        insets = { left=2, right=2, top=2, bottom=2 }
    })
    parent:SetBackdropColor(0.04, 0.01, 0.01, 0.95)
    parent:SetBackdropBorderColor(0.25, 0.08, 0.08, 1)
end

local function NewFS(parent, size, color, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetFont("Fonts\\FRIZQT__.TTF", size or 11, "")
    SetTextColor(fs, color or COLOR_LABEL)
    if justify then fs:SetJustifyH(justify) end
    return fs
end

-- Native MU DEF Rate formulas from Agility (per-class, from your LuaCalc files)
local MU_DEF_RATE_FORMULA = {
    [1]  = function(dex) return math.floor(dex / 3) end,   -- Dark Knight
    [2]  = function(dex) return math.floor(dex / 4) end,   -- Magic Gladiator
    [3]  = function(dex) return math.floor(dex / 7) end,   -- Dark Lord
    [4]  = function(dex) return math.floor(dex / 10) end,  -- Rage Fighter
    [5]  = function(dex) return math.floor(dex / 4) end,   -- Fairy Elf
    [6]  = function(dex) return math.floor(dex / 3) end,   -- Slayer
    [7]  = function(dex) return math.floor(dex / 3) end,   -- Gun Crusher
    [8]  = function(dex) return math.floor(dex / 3) end,   -- Dark Wizard
    [9]  = function(dex) return math.floor(dex / 4) end,   -- Summoner
    [11] = function(dex) return math.floor(dex / 4) end,   -- Grow Lancer
}
-------------------------------------------------------------------------------
-- Class mapping (WoW classId -> MU class name)
-------------------------------------------------------------------------------
local MU_CLASS_NAMES = {
    [1]  = "Dark Knight",
    [2]  = "Magic Gladiator",
    [3]  = "Dark Lord",
    [4]  = "Rage Fighter",
    [5]  = "Fairy Elf",
    [6]  = "Soul Master",
    [7]  = "Rune Wizard",
    [8]  = "Dark Wizard",
    [9]  = "Summoner",
    [11] = "Grow Lancer",
}

-- Only Dark Lord (classId 3) gets Command + Battle Pwr
local function IsDarkLord(classId) return classId == 3 end

-- What the Energy block shows per class, from the canonical MU damage model:
--   "magic" -> Magic DMG  min ~ max   (damage scales from Energy/Wizardry)
--   "skill" -> Skill ATK (%)          (class has a skill-damage multiplier)
--   "rf"    -> AOE ATK + Div ATK       (Rage Fighter's two special rates)
--   "gl"    -> Red Ark Pwr + Rage ATK  (Grow Lancer's two special rates)
--   "none"  -> blank                  (Energy isn't a primary damage stat)
-- The Energy block has 2 sub-rows: row 1 = skillMult (first rate), row 2 =
-- special2 (second rate, sent via SET_RATE2). Single-line modes blank row 2.
-- WoW classId -> MU class:
--   1 DK | 2 MG | 3 DL | 4 RF | 5 FE | 6 Slayer | 7 GunCrusher | 8 DW | 9 Summoner | 11 GL
-- Notes / interim choices:
--   MG(2) uses both skill and magic; shown as Magic DMG for now (dual-line TODO).
--   SU(9) also has Curse DMG (row 2 reserved for it - TODO).
--   FE(5) uses neither as a primary; only some skills scale off Energy -> blank.
local ENERGY_LINE_MODE = {
    [1] = "skill", [2] = "magic", [3] = "skill", [4] = "rf",   [5] = "none",
    [6] = "skill", [7] = "magic", [8] = "magic", [9] = "magic", [11] = "gl",
}
local function EnergyLineMode(classId) return ENERGY_LINE_MODE[classId] or "skill" end

-------------------------------------------------------------------------------
-- Gear bonus row labels  (must match MUItemBonus enum in mod_mucore.cpp)
-- Format: { displayLabel, formatType }
--   formatType: "percent" -> "12.50%",  "flat" -> "+12",  "flag" -> shown if >0
-------------------------------------------------------------------------------
local GEAR_BONUS_ROWS = {
    [1]  = { "Convert MP -> HP",       "percent" },
    [2]  = { "HP Regen",               "percent" },
    [3]  = { "MP Auto Regen",          "percent" },
    [4]  = { "DEF Increase",           "percent" },
    [5]  = { "Armor Durability",       "percent" },
    [6]  = { "HP Increase",            "percent" },
    [7]  = { "Mana Increase",          "percent" },
    [8]  = { "DEF Rate",               "percent" },
    [9]  = { "DMG Red. Rate",          "percent" },
    [10] = { "DMG Reflect Rate",       "percent" },
    [11] = { "STR Increase",           "flat"    },
    [12] = { "AGI Increase",           "flat"    },
    [13] = { "ENG Increase",           "flat"    },
    [14] = { "ATK Success Rate",       "percent" },
    [15] = { "ATK Increase",           "percent" },
    [16] = { "Critical DMG (x1.5)",    "flag"    },
    [17] = { "Excellent DMG (x2.5)",   "flag"    },
    [18] = { "Skill Power",            "percent" },
    [19] = { "Weapon Durability",      "percent" },
    [20] = { "Convert MP -> ATK",      "flag"    },
    [21] = { "Wizardry Increase",      "percent" },
    [22] = { "Convert MP -> Wiz",      "flag"    },
    [23] = { "Excellent DMG Chance",   "percent" },
    [24] = { "ATK/WIZ +2 per 20 Lvl",  "flag"    },
    [25] = { "ATK/WIZ Bonus",          "percent" },
    [26] = { "ATK Speed",              "flat"    },
    [27] = { "Restore HP on Kill",     "flag"    },
    [28] = { "Restore MP on Kill",     "flag"    },
    [29] = { "Luck",                   "flag"    },
    [30] = { "Skill",                  "flag"    },
    [31] = { "Life Bonus Count",       "flat"    },
}

-- The order rows appear in the right panel (top to bottom).
local GEAR_BONUS_ORDER = {
    16, 17, 23, 15, 25, 18, 21, 9, 10, 14, 26, 11, 12, 13,
    6, 7, 2, 3, 1, 20, 22, 27, 28, 4, 8, 5, 19, 29, 30, 31,
}

-------------------------------------------------------------------------------
-- Server-side state (populated by addon messages)
-------------------------------------------------------------------------------
local muState = {
    statPoints   = 0,
    str          = 0, agi = 0, sta = 0, eng = 0, cmd = 0,
    strBonus     = 0, agiBonus = 0, staBonus = 0, engBonus = 0, cmdBonus = 0,
    realm        = "",
    skillMult    = 0,
    special2     = 0,  -- RF Div ATK / GL Rage ATK Pwr (second special rate)
    classId      = 0,
    gearDmg      = 0,
    gearDef      = 0,
    gearRates    = {},   -- [bonusType] = value
    specBonus    = {},   -- [optionIdx] = value (stat specialization bonuses)
    -- SET_COMBAT values (server-computed totals including gear)
    combatDef    = 0,    -- total defense (AGI formula + gear)
    combatAtkRate= 0,    -- total attack rate (formula + gear bonus)
    combatAtkMin = 0,
    combatAtkMax = 0,
    combatMagMin = 0,
    combatMagMax = 0,
    combatAPS    = 0,    -- attacks per second
    combatDefRate= 0,    -- DEF Rate including set/EXC bonuses (server-authoritative)
}

-------------------------------------------------------------------------------
-- TOOLTIP MODULE
-- Adds MU stat requirements + MU class line + dynamic name coloring to item
-- tooltips. Driven by SET_ITEM_REQS (per-template) and SET_ITEM_OPTS
-- (per-instance) addon messages from the server.
-------------------------------------------------------------------------------

-- Per-template: [entry] = { str, agi, sta, eng, cmd, classMask }
-- classMask uses MU class bits (bit 0=DW, 1=DK, 2=FE, 3=MG, 4=DL, 5=SU, 6=RF,
-- 7=GL, 8=RW, 9=SL, 10=GC, 11=KM, 12=LM, 13=IK, 14=AL)
local itemReqs = {}

-- Per-instance: [itemGuid] = { upgrade, luck, skill, exc, life }
local itemOpts = {}

-- Per-template fixed gear bonuses for tooltip display:
--   [entry] = { {type, value}, {type, value}, ... }
-- Bonus type codes match the MUItemBonus enum in mod_mucore.cpp.
local itemBonuses = {}

-- Track in-progress chunked dump
local reqsLoading = false
local optsLoading = false

-- Jewel/consumable item_group value
local MU_ITEM_GROUP_JEWEL = 1

-- Description shown in tooltip for each jewel entry
local JEWEL_DESCRIPTION = {
    [196001] = { "Increases item upgrade level by +1.", "Upgrades items up to +6 with 100% success.", "Used via the Chaos Machine." },
    [196002] = { "Increases item upgrade level by +1.", "Upgrades items up to +9 (40~60% success).", "Failure above +6 resets item to +0.", "Used via the Chaos Machine." },
    [196003] = { "Core ingredient for the Chaos Machine.", "Required for nearly all crafting combinations." },
    [196004] = { "Adds an additional option to an item.", "50% chance to grant or upgrade the option.", "Option upgradeable up to level 4.", "Failure above lv 1 removes the option.", "Used via the Chaos Machine." },
    [196005] = { "Used in high-tier Chaos Machine combinations.", "Required for crafting advanced items and sets." },
    [196006] = { "Adds the Luck option to an item.", "+5% Critical Damage Chance.", "+25% Jewel of Soul upgrade success rate.", "Can only be applied to items at +0.", "Used via the Chaos Machine." },
    [196007] = { "Adds the Skill option to an item.", "Enables special skill visual effects.", "Can only be applied to weapons.", "Used via the Chaos Machine." },
    [196008] = { "Adds an Excellent option to an item.", "Excellent items have greater DMG/DEF.", "Used in Chaos Machine crafting combinations." },
    [196009] = { "Used in advanced Chaos Machine combinations.", "Required for crafting high-level excellent items." },
    [196011] = { "Contains 10 Jewels of Bless.", "Each upgrades item level by +1.", "100% success rate up to +6.", "Used via the Chaos Machine." },
    [196012] = { "Contains 10 Jewels of Soul.", "Each upgrades item level by +1.", "40~60% success rate up to +9.", "Used via the Chaos Machine." },
    [196013] = { "Contains 10 Jewels of Chaos.", "Core ingredient for the Chaos Machine.", "Required for nearly all crafting combinations." },
}

-- MU class names in bit order
local MU_CLASS_DISPLAY = {
    [0]  = "Dark Wizard",
    [1]  = "Dark Knight",
    [2]  = "Fairy Elf",
    [3]  = "Magic Gladiator",
    [4]  = "Dark Lord",
    [5]  = "Summoner",
    [6]  = "Rage Fighter",
    [7]  = "Grow Lancer",
    [8]  = "Rune Wizard",
    [9]  = "Slayer",
    [10] = "Gun Crusher",
    [11] = "Kundun Mage",
    [12] = "Lemuria Mage",
    [13] = "Illusion Knight",
    [14] = "Alchemist",
}

-- 3.3.5a does not have bit32 library; provide a fallback BEFORE first use
if not bit32 then
    bit32 = {
        band = function(a, b)
            local r, p = 0, 1
            while a > 0 and b > 0 do
                if (a % 2 == 1) and (b % 2 == 1) then r = r + p end
                a, b, p = math.floor(a/2), math.floor(b/2), p*2
            end
            return r
        end,
        lshift = function(a, n) return a * 2^n end,
    }
end

-- Build a comma-separated string of MU class names from a bitmask
local function MUClassMaskToNames(mask)
    if not mask or mask == 0 then return nil end
    local names = {}
    for bit = 0, 14 do
        if bit32.band(mask, bit32.lshift(1, bit)) ~= 0 then
            local name = MU_CLASS_DISPLAY[bit]
            if name then table.insert(names, name) end
        end
    end
    if #names == 0 then return nil end
    return table.concat(names, ", ")
end

-- Same as above but returns the names as a list (table) so callers can render
-- one name per line for cleaner tooltips when there are many classes.
local function MUClassMaskList(mask)
    if not mask or mask == 0 then return nil end
    local names = {}
    for bit = 0, 14 do
        if bit32.band(mask, bit32.lshift(1, bit)) ~= 0 then
            local name = MU_CLASS_DISPLAY[bit]
            if name then table.insert(names, name) end
        end
    end
    return names
end

-- Extract item entry from a hyperlink/item link
local function GetItemEntryFromLink(link)
    if not link then return nil end
    local id = string.match(link, "item:(%d+):")
    return id and tonumber(id) or nil
end

-- Extract the item's low GUID from its link.
-- The server stamps the GUID into the permanent enchant slot (field 2 of
-- the item link) via StampGuidIntoItemLink(). This means the GUID travels
-- with the item regardless of bag slot, equip slot, trade, mail, or relog.
-- Returns the GUID as a string (matches g<guid> keys in itemOpts), or nil.
local function GetGuidFromLink(link)
    if not link then return nil end
    -- Item link format: item:ENTRY:PERM_ENCH:gem1:gem2:gem3:gem4:suffix:unique:level
    -- PERM_ENCH is field 2 (second colon-separated number after "item:")
    local guid = string.match(link, "item:%d+:(%d+):")
    if guid and tonumber(guid) and tonumber(guid) > 0 then
        return guid
    end
    return nil
end

-- Get the player's current MU stat for compare (red/green coloring).
-- muState.str et al. already hold (base + spent) — the server's GetMUStats
-- folds spent points into the returned value. muState.strBonus etc. are
-- DISPLAY-ONLY breakdowns showing "you've spent N points here". Adding
-- them back here double-counts: a player with 28 base + 50 spent shows
-- str=78 in the panel, but GetPlayerStat would return 78+50=128 and the
-- red/white requirement coloring would think they have far more stats
-- than they do.
local function GetPlayerStat(statName)
    if statName == "str" then return muState.str end
    if statName == "agi" then return muState.agi end
    if statName == "sta" then return muState.sta end
    if statName == "eng" then return muState.eng end
    if statName == "cmd" then return muState.cmd end
    return 0
end

-- Color codes
local C_RED   = "|cffff2020"
local C_GREEN = "|cff20ff20"
local C_WHITE = "|cffffffff"
local C_GREY  = "|cffaaaaaa"
local C_END   = "|r"

-- Append a stat requirement line if non-zero, MU-style:
--   met:   white  "Strength required: 80"
--   unmet: red    "Strength required: 80"
local function AddReqLine(tooltip, label, required, playerVal)
    if not required or required == 0 then return end
    local color = (playerVal >= required) and C_WHITE or C_RED
    tooltip:AddLine(color .. label .. " required: " .. required .. C_END)
end

-- The item-name dynamic color decision tree.
-- Priority (highest wins): Excellent > Socket > +7 upgrade > Luck/Life > Plain
local function GetItemNameColor(opts)
    if not opts then return nil end
    -- Excellent: bright green (exc bitmask > 0)
    if opts.exc and opts.exc > 0 then return "|cff00ff66" end
    -- Socket: purple  (we don't have socket yet; reserved field)
    -- if opts.socket and opts.socket > 0 then return "|cffa335ee" end
    -- +7 or higher: yellow/gold
    if opts.upgrade and opts.upgrade >= 7 then return "|cffffd100" end
    -- Luck or Life: blue
    if (opts.luck and opts.luck > 0) or (opts.life and opts.life > 0) then
        return "|cff0070dd"
    end
    return nil
end

-- Find and recolor the item name (line 1) in a tooltip
local function PaintItemNameColor(tooltip, color)
    if not color then return end
    -- Get the first text line (item name) of the tooltip
    local nameRegion = _G[tooltip:GetName() .. "TextLeft1"]
    if not nameRegion then return end
    local txt = nameRegion:GetText()
    if not txt then return end
    -- Strip any existing color codes, then re-wrap
    txt = txt:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    nameRegion:SetText(color .. txt .. C_END)
end

-- Find a line in tooltip matching predicate; returns its FontString or nil
local function FindTooltipLine(tooltip, predicate)
    local name = tooltip:GetName()
    for i = 1, tooltip:NumLines() do
        local fs = _G[name .. "TextLeft" .. i]
        if fs then
            local t = fs:GetText()
            if t and predicate(t) then return fs end
        end
    end
    return nil
end

-- Hide WoW's auto-generated "Classes: Warrior, Paladin..." line so we can
-- replace it with the MU equivalent.
local function HideClassesLine(tooltip)
    local fs = FindTooltipLine(tooltip, function(t) return t:find("^Classes:") end)
    if fs then fs:SetText(" ") end   -- empty space keeps tooltip height stable
end

-- Hide WoW's armor type subclass line (Cloth/Leather/Mail/Plate). MU doesn't
-- expose armor type to players, so we strip it for cleanliness.
local function HideArmorTypeLine(tooltip)
    -- Disabled because gloves/wrists in 3.3.5a use different tooltip layouts
    -- and modifying tooltip line objects directly causes overlap corruption.
    return
end

-- Tooltip-friendly labels for each bonus type. Differ from the right-panel
-- terse labels to match the MU client's verbose wording.
local TOOLTIP_BONUS_LABEL = {
    [1]  = function(v) return "Increase Maximum HP by " .. v .. "% of Mana" end,
    [2]  = function(v) return "HP Auto Recovery " .. v .. "%" end,
    [3]  = function(v) return "Mana Auto Recovery " .. v .. "%" end,
    [4]  = function(v) return "Increase Defense by " .. v end,
    [5]  = function(v) return "Increase Armor Durability by " .. v .. "%" end,
    [6]  = function(v) return "Increase Maximum HP by " .. v .. "%" end,
    [7]  = function(v) return "Increase Maximum Mana by " .. v .. "%" end,
    [8]  = function(v) return "Increase Defense Success Rate by " .. v .. "%" end,
    [9]  = function(v) return "Decrease Damage by " .. v .. "%" end,
    [10] = function(v) return "Reflect Damage " .. v .. "%" end,
    [11] = function(v) return "Increase Strength by " .. v end,
    [12] = function(v) return "Increase Agility by " .. v end,
    [13] = function(v) return "Increase Energy by " .. v end,
    [14] = function(v) return "Attack Success Rate +" .. v end,
    [15] = function(v) return "Increase Attack by " .. v .. "%" end,
    [16] = function(_) return "Critical Damage Rate x1.5" end,
    [17] = function(_) return "Excellent Damage Rate x2.5" end,
    [18] = function(v) return "Increase Skill Damage by " .. v .. "%" end,
    [19] = function(v) return "Increase Weapon Durability by " .. v .. "%" end,
    [20] = function(_) return "Convert 5% MP to Attack" end,
    [21] = function(v) return "Increase Wizardry by " .. v .. "%" end,
    [22] = function(_) return "Convert 5% MP to Wizardry" end,
    [23] = function(v) return "Excellent Damage Chance " .. v .. "%" end,
    [24] = function(_) return "+2 ATK/WIZ per 20 Levels" end,
    [25] = function(v) return "ATK/WIZ Bonus " .. v .. "%" end,
    [26] = function(v) return "Attack Speed +" .. v end,
    [27] = function(_) return "Restore HP on Kill (1/8 chance)" end,
    [28] = function(_) return "Restore Mana on Kill (1/8 chance)" end,
    [29] = function(_) return "Luck (success rate of Jewel of Soul +25%, critical damage rate +5%)" end,
    [30] = function(_) return "Skill" end,
    [31] = function(v) return "Life option (" .. v .. "/4)" end,
}

-- Append per-template bonus lines to a tooltip in MU blue.
-- (Kept as a helper; unused now that ShowMUTooltip renders bonuses directly.)
local function AddBonusLines(tooltip, entry)
    local rows = itemBonuses[entry]
    if not rows then return end
    for _, br in ipairs(rows) do
        local labelFn = TOOLTIP_BONUS_LABEL[br[1]]
        if labelFn then
            tooltip:AddLine("|cff0070dd" .. labelFn(br[2]) .. C_END)
        end
    end
end

-- ============================================================
-- MU TOOLTIP FRAME
-- A standalone frame anchored below GameTooltip that shows MU-specific
-- item info. We never add lines to GameTooltip itself, so its backdrop
-- never has sizing issues. This frame has its own backdrop we fully control.
-- ============================================================

-- Apply TipTac's backdrop replacement to GameTooltip so it auto-resizes
-- correctly when we add lines. This is done once on load.
-- ============================================================
-- MU CUSTOM TOOLTIP (NO BLIZZARD DEPENDENCY)
-- ============================================================

local muTooltip = CreateFrame("Frame", "MUCustomTooltip", UIParent)
muTooltip:SetFrameStrata("TOOLTIP")
muTooltip:SetWidth(280)
muTooltip:Hide()
MakeDarkBG(muTooltip)

-- FontString pool: instead of creating a new FontString for every line
-- (and leaking them via Hide() but never reusing), keep a stack and reuse.
muTooltip.pool = {}
muTooltip.active = 0

local function MU_Clear()
    -- Hide all currently-active lines but keep them for reuse
    for i = 1, muTooltip.active do
        local fs = muTooltip.pool[i]
        if fs then
            fs:Hide()
            fs:SetText("")
        end
    end
    muTooltip.active = 0
end

local function MU_Line(text, color, size, y)
    muTooltip.active = muTooltip.active + 1
    local fs = muTooltip.pool[muTooltip.active]
    if not fs then
        fs = muTooltip:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        muTooltip.pool[muTooltip.active] = fs
    end
    fs:SetFont("Fonts\\FRIZQT__.TTF", size or 11, "")
    fs:ClearAllPoints()
    -- Wide box + CENTER justify keeps lines from wrapping; anchoring the line's
    -- top-center to the frame's top-center centers it. The frame width is shrunk
    -- to the widest line afterward (see ShowMUTooltip end), so the overhang is
    -- just transparent padding and the visible text stays centered and tight.
    fs:SetWidth(1024)
    fs:SetJustifyH("CENTER")
    fs:SetPoint("TOP", muTooltip, "TOP", 0, y)
    fs:SetText((color or "|cffffffff") .. text .. "|r")
    fs:Show()
    return fs
end

-- Cleanup strategy:
-- Once we hide GameTooltip (to remove the duplicate), Blizzard's mouse-leave
-- handler can't fire OnHide on it again (already hidden). So we poll the
-- tooltip's owner frame (the slot/bag/button the user is hovering) via
-- OnUpdate and hide muTooltip when the mouse leaves that frame.
muTooltip.owner = nil
muTooltip:SetScript("OnUpdate", function(self)
    if not self.owner then
        self:Hide()
        return
    end
    if not MouseIsOver(self.owner) then
        self:Hide()
    end
end)
muTooltip:SetScript("OnHide", function(self)
    self.owner = nil
end)
-- Shift-click chat links don't have a "hover" — ItemRefTooltip stays up until
-- the user clicks its X. Hide ours when it hides.
if ItemRefTooltip then
    ItemRefTooltip:HookScript("OnHide", function()
        if muTooltip.owner == ItemRefTooltip then
            muTooltip:Hide()
        end
    end)
end

-- Look up per-instance item options for a given lookup key.
-- Supported lookup forms:
--   "slot:N"     equipped item by paperdoll slot (1-indexed) — server pushes s<N>
--   "bag:B:S"    bag item by (clientBagId, clientSlot) — server pushes b<B>_<S>
--                clientBagId: 0=backpack, 1..4=equipped bags
--                clientSlot:  1-indexed within the bag (matches WoW Lua API)
--                NOTE: lookup key uses ':' (caller convenience); wire key
--                uses '_' to avoid colliding with the ':' chunk separator.
--   "<guid>"     plain GUID (legacy / direct)
local function GetItemOpts(itemGuid)
    if not itemGuid then return nil end
    local slotNum = string.match(itemGuid, "^slot:(%d+)$")
    if slotNum then return itemOpts["s" .. slotNum] end
    local bagId, bagSlot = string.match(itemGuid, "^bag:(%d+):(%d+)$")
    if bagId and bagSlot then return itemOpts["b" .. bagId .. "_" .. bagSlot] end
    return itemOpts["g" .. itemGuid]
end

-- Decide item-name color from per-instance options.
--
-- Priority (highest to lowest):
--   1. Excellent  -> always green, regardless of upgrade level
--   2. Upgrade tier:
--        +1, +2      -> white (default)
--        +3, +4      -> peach
--        +5, +6      -> blue
--        +7..+15     -> gold
--   3. Luck / Life only -> blue
--   4. Default -> white
local function ItemNameColor(opts)
    if not opts then return "|cffffffff" end
    -- Excellent always wins
    if opts.exc and opts.exc > 0 then return "|cff00ff66" end
    local upg = opts.upgrade or 0
    if upg >= 7 then return "|cffffd100" end   -- gold
    if upg >= 5 then return "|cff3399ff" end   -- blue
    if upg >= 3 then return "|cffffccaa" end   -- peach
    if upg >= 1 then return "|cffffffff" end   -- +1 / +2 are still white
    if (opts.luck and opts.luck > 0) or (opts.life and opts.life > 0) then
        return "|cff0070dd"
    end
    return "|cffffffff"
end

-- Boots speed cap by upgrade level. Mirrors server-side GetBootSpeedCap in
-- mod_mucore.cpp. Three tiers:
--   +5..+9   -> 50%
--   +10..+14 -> 60%
--   +15      -> 90%
-- Returns 0 for levels below +5 (no buff).
local function GetBootsSpeedCap(upgradeLevel)
    upgradeLevel = upgradeLevel or 0
    if upgradeLevel >= 15 then return 90 end
    if upgradeLevel >= 10 then return 60 end
    if upgradeLevel >= 5  then return 50 end
    return 0
end

-- =============================================================================
-- MU Upgrade Scaling — universal formula applied client-side
--
-- Verified across multiple item tiers (low/mid/high) from guidemuonline.com:
--   - Defense and damage gains are flat additive, identical curve for all items
--   - Stat requirement gains scale per-item based on EXC bonus values
--   - Excellent variants apply a flat per-item bonus before any upgrade scaling
-- =============================================================================

-- Defense / damage gain table. The index is the upgrade level (0-15).
-- Same curve applies to both damage (weapons) and defense (armor/shields).
-- Linear +3 per level through +9, then accelerating to +9 at the top end.
local UPGRADE_STAT_BONUS = {
    [0]  = 0,  [1]  = 3,  [2]  = 6,  [3]  = 9,  [4]  = 12,
    [5]  = 15, [6]  = 18, [7]  = 21, [8]  = 24, [9]  = 27,
    [10] = 31, [11] = 36, [12] = 42, [13] = 49, [14] = 57, [15] = 66,
}

-- Apply upgrade scaling to a base damage/defense value.
local function ScaleStatForUpgrade(baseVal, upgradeLevel)
    if not baseVal or baseVal == 0 then return 0 end
    local bonus = UPGRADE_STAT_BONUS[upgradeLevel or 0] or 0
    return baseVal + bonus
end

-- Apply upgrade scaling to a base requirement value.
-- Formula (linear, validated across Short Sword / Leather Helm / Dragon Knight Helm):
--   final_req = baseReq + round(excReqBonus * 1.8 * upgradeLevel / 15)
-- The excellent variant of an item already has (baseReq + excReqBonus) baked in
-- (server applies it in LoadMUItems when constructing the excellent MUItemStats).
-- For tooltip purposes we replicate that here: itemReqs[entry] holds the BASE
-- requirements for the non-excellent entry. If the item-instance is excellent,
-- we add excReqBonus on top, THEN apply the upgrade scaling.
local function ScaleReqForUpgrade(baseReq, excReqBonus, upgradeLevel, isExcellent)
    if not baseReq or baseReq == 0 then return 0 end
    local bonus = excReqBonus or 0
    local L = upgradeLevel or 0
    local final = baseReq
    if isExcellent then
        final = final + bonus
    end
    if L > 0 then
        -- Per-level scaling factor:  exc_bonus * 1.8 / 15 = exc_bonus * 0.12
        -- Multiply by L levels, round to nearest int.
        local scaled = bonus * 1.8 * L / 15
        final = final + math.floor(scaled + 0.5)
    end
    return final
end


-- Render the MU tooltip for `link`, anchored to `anchorFrame` (a UI frame to
-- pin next to; typically GameTooltip itself so we inherit Blizzard's smart
-- placement). `itemGuid` is optional — pass "slot:N" for equipped items,
-- nil otherwise.
local function ShowMUTooltip(link, anchorFrame, itemGuid)
    if not link or not anchorFrame then return end

    local entry = GetItemEntryFromLink(link)
    if MU_DEBUG then
    end
    if not entry then return end

    local req = itemReqs[entry]
    local bonus = itemBonuses[entry]

    if MU_DEBUG then
        local reqCount = 0; for _ in pairs(itemReqs) do reqCount = reqCount + 1 end
    end

    -- Primary: extract GUID from the link itself (server stamps it into the
    -- perm enchant field so it travels with the item through any bag move).
    -- Fallback: use the caller-supplied itemGuid (slot: or bag: key).
    local linkGuid = GetGuidFromLink(link)
    local effectiveKey = linkGuid or itemGuid
    local opts = GetItemOpts(effectiveKey)

    -- If we have absolutely no MU data for this item, don't show anything
    -- (let Blizzard's normal tooltip handle it via the cleanup hook).
    if not req and not bonus then
        if MU_DEBUG then
        end
        return
    end

    MU_Clear()

    local yOff = -10

    -- ITEM NAME (with optional upgrade suffix and rarity color)
    local name = GetItemInfo(link) or "Unknown Item"
    -- Legacy item rows are named "Exc <x>"; show the full word. Done here at
    -- display time so it's correct even when the client's WDB cache still holds
    -- the old "Exc" name (clearing Cache\WDB fixes it everywhere else).
    name = name:gsub("^Exc ", "Excellent ")
    if opts and opts.upgrade and opts.upgrade > 0 then
        name = name .. " +" .. opts.upgrade
    end
    -- JEWEL / CONSUMABLE — show description instead of stats
    local jewelDesc = JEWEL_DESCRIPTION[entry]
    -- Excellent items: always bright green regardless of upgrade level.
    -- Check opts.exc (from SET_ITEM_OPTS) first, then req[15] isExcellent flag
    -- (from SET_ITEM_REQS) as a fallback for when opts haven't arrived yet.
    local isExcItem = (opts and opts.exc and opts.exc > 0)
                   or (req and req[15] and req[15] == 1)
    local nameColor
    if jewelDesc then
        nameColor = "|cffA335EE"
    elseif isExcItem then
        nameColor = "|cff00ff66"   -- always bright green for exc items
    else
        nameColor = ItemNameColor(opts)
    end
    MU_Line(name, nameColor, 13, yOff)
    yOff = yOff - 18

    if jewelDesc then
        for _, line in ipairs(jewelDesc) do
            MU_Line(line, "|cffFFD700", 11, yOff)
            yOff = yOff - 14
        end
    end

    -- DEFENSE / DAMAGE — scale by upgrade level (skip for jewels)
    -- req[7..9] hold the BASE (or excellent-base) values from the template.
    -- For an upgraded instance we add the universal flat bonus on top.
    if req and not jewelDesc then
        local upgradeLevel = (opts and opts.upgrade) or 0
        local muDef  = ScaleStatForUpgrade(req[7] or 0, upgradeLevel)
        local muDMin = ScaleStatForUpgrade(req[8] or 0, upgradeLevel)
        local muDMax = ScaleStatForUpgrade(req[9] or 0, upgradeLevel)
        -- ATK Increase excellent option (bit 0x0010) raises attack damage by a
        -- rolled percent. If present, boost the displayed damage and color the
        -- line blue so the increase is visible on the weapon itself.
        local atkIncPct = 0
        if opts and opts.exc and math.floor(opts.exc / 0x0010) % 2 == 1 then
            atkIncPct = (opts.excVals and opts.excVals[0x0010]) or 10  -- default 10% if unrolled
        end
        local dmgColor = "|cffffffff"
        if atkIncPct > 0 then
            muDMin = math.floor(muDMin * (1 + atkIncPct / 100) + 0.5)
            muDMax = math.floor(muDMax * (1 + atkIncPct / 100) + 0.5)
            dmgColor = "|cff3f9fff"  -- blue = boosted by ATK Increase
        end
        if muDef > 0 then
            MU_Line("Defense: " .. muDef, "|cffffffff", 11, yOff)
            yOff = yOff - 14
        end
        if muDMax > 0 then
            -- Determine 1H or 2H from GetItemInfo (invType no longer in wire format)
            local handedness = "1-H"
            local _, _, _, _, _, _, _, _, equipLoc = GetItemInfo(link)
            if equipLoc == "INVTYPE_2HWEAPON" then handedness = "2-H" end
            local dmgTxt
            if muDMin == muDMax then
                dmgTxt = handedness .. " ATK DMG: +" .. muDMax
            else
                dmgTxt = handedness .. " ATK DMG: +" .. muDMin .. " ~ " .. muDMax
            end
            MU_Line(dmgTxt, dmgColor, 11, yOff)
            yOff = yOff - 14
        end
    end

    -- DEFENSE RATE (shields) / ATTACK SPEED (weapons)
    if req then
        local drate = req[18] or 0
        local aspd  = req[19] or 0
        if drate > 0 then
            MU_Line("Defense rate: " .. drate, "|cffffffff", 11, yOff)
            yOff = yOff - 14
        elseif aspd > 0 then
            MU_Line("Attack Speed: " .. aspd, "|cffffffff", 11, yOff)
            yOff = yOff - 14
        end
    end

    -- DURABILITY (MU shows it with the top block, before requirements)
    if itemGuid then
        local current, maximum
        local slotNum = string.match(itemGuid, "^slot:(%d+)$")
        if slotNum then
            current, maximum = GetInventoryItemDurability(tonumber(slotNum))
        else
            local bagNum, bagSlot = string.match(itemGuid, "^bag:(%d+):(%d+)$")
            if bagNum and bagSlot then
                current, maximum = GetContainerItemDurability(tonumber(bagNum), tonumber(bagSlot))
            end
        end
        if maximum and maximum > 0 then
            MU_Line("Durability: " .. (current or 0) .. "/" .. maximum, "|cffffffff", 11, yOff)
            yOff = yOff - 14
        end
    end

    -- (Boots speed/swim annotation relocated below the class block.)

    -- REQUIREMENTS (white if met, red if unmet) — scale by upgrade level
    -- req[1..5] hold the BASE requirements. For excellent items the server
    -- already baked the EXC bonus into the requirement values when it built
    -- the excellent MUItemStats (see LoadMUItems server-side). So we only
    -- need to apply the upgrade scaling here, using req[10..14] as the EXC
    -- bonus values needed for the formula's per-level increment.
    if req then
        local upgradeLevel = (opts and opts.upgrade) or 0
        -- For upgrade scaling, the per-level increment is proportional to
        -- the EXC bonus value. This is true whether the item is excellent
        -- or not — both variants share the same per-upgrade increment.
        local function addReq(label, requiredBase, excReqBonus, statName)
            local required = ScaleReqForUpgrade(requiredBase, excReqBonus, upgradeLevel, false)
            if required == 0 then return end
            local playerVal = GetPlayerStat(statName)
            local color = (playerVal >= required) and "|cffffffff" or "|cffff2020"
            MU_Line(label .. " required: " .. required, color, 11, yOff)
            yOff = yOff - 14
        end

        -- Required level (white if met, red if the player hasn't reached it)
        local reqLvl = req[16] or 0
        if reqLvl > 0 then
            local plvl = UnitLevel("player")
            local lcolor = (plvl >= reqLvl) and "|cffffffff" or "|cffff2020"
            MU_Line("Required Level: " .. reqLvl, lcolor, 11, yOff)
            yOff = yOff - 14
        end

        addReq("Strength", req[1], req[10], "str")
        addReq("Agility",  req[2], req[11], "agi")
        addReq("Stamina",  req[3], req[12], "sta")
        addReq("Energy",   req[4], req[13], "eng")
        addReq("Command",  req[5], req[14], "cmd")
    end

    -- CLASSES (MU class names, one per indented line, all red)
    if req then
        local classList = MUClassMaskList(req[6])
        if classList and #classList > 0 then
            yOff = yOff - 6  -- blank gap before class block
            -- Player's own MU class shows white; all others stay red
            local playerClassName = MU_CLASS_NAMES[muState.classId] or ""
            for _, c in ipairs(classList) do
                local lineColor = (c == playerClassName) and "|cffffffff" or "|cffff2020"
                MU_Line("Can be equipped by " .. c, lineColor, 11, yOff)
                yOff = yOff - 13
            end
        end
    end

    -- BOOTS: movement / swimming speed (shown below the class block).
    -- Movement bonus activates once the boots reach +5 (server ramp logic in
    -- mod_mucore.cpp SetBootSpeedAmount). Swimming speed is reserved here for
    -- display; the gameplay effect is not implemented yet.
    do
        local _, _, _, _, _, _, _, _, equipLoc = GetItemInfo(link)
        if equipLoc == "INVTYPE_FEET" then
            -- BOOTS: movement speed (activates once upgraded to +5)
            local upgradeLevel = (opts and opts.upgrade) or 0
            local cap = GetBootsSpeedCap(upgradeLevel)
            yOff = yOff - 6  -- blank gap before boots block
            if upgradeLevel >= 5 and cap > 0 then
                MU_Line("Increases movement speed +" .. cap .. "% out of combat", "|cff3399ff", 11, yOff)
            else
                MU_Line("Increases movement speed when upgraded to +5 or higher", "|cff3399ff", 11, yOff)
            end
            yOff = yOff - 14
        elseif equipLoc == "INVTYPE_HAND" then
            -- GLOVES: swimming speed — same +5 upgrade gate as boots movement.
            -- (Gameplay effect not implemented yet; this is the reserved line.)
            local upgradeLevel = (opts and opts.upgrade) or 0
            yOff = yOff - 6  -- blank gap before gloves block
            if upgradeLevel >= 5 then
                MU_Line("Increases swimming speed", "|cff3399ff", 11, yOff)
            else
                MU_Line("Increases swimming speed when upgraded to +5 or higher", "|cff3399ff", 11, yOff)
            end
            yOff = yOff - 14
        end
    end

    -- WIZARDRY DAMAGE (caster weapons) — MU blue, after the class block
    if req and (req[17] or 0) > 0 then
        yOff = yOff - 6  -- blank gap
        MU_Line("Increases Wizardry Damage " .. req[17] .. "%", "|cff3f9fff", 11, yOff)
        yOff = yOff - 14
    end

    yOff = yOff - 6  -- blank gap before options/bonuses

    -- BONUSES (per-template gear bonuses in MU blue) — above the class block
    if bonus then
        for _, b in ipairs(bonus) do
            local fn = TOOLTIP_BONUS_LABEL[b[1]]
            if fn then
                MU_Line(fn(b[2]), "|cff0070dd", 11, yOff)
                yOff = yOff - 13
            end
        end
    end

    -- PER-INSTANCE OPTIONS (luck/life/skill/excellent flags) — also above classes
    if opts then
        -- WEAPON SKILL slot — first in the options group (after wizardry).
        -- Full rules (bows/crossbows and excellent items always grant skill)
        -- are not implemented yet; for now this shows the per-instance flag.
        if opts.skill and opts.skill > 0 then
            MU_Line("Skill", "|cffffffff", 11, yOff)
            yOff = yOff - 13
        end
        if opts.luck and opts.luck > 0 then
            MU_Line("Luck (success rate of Jewel of Soul +25%)", "|cff0070dd", 11, yOff)
            yOff = yOff - 13
            MU_Line("Luck (critical damage rate +5%)", "|cff0070dd", 11, yOff)
            yOff = yOff - 13
        end
        if opts.life and opts.life > 0 then
            MU_Line("Life option (" .. opts.life .. "/4)", "|cff0070dd", 11, yOff)
            yOff = yOff - 13
        end
        if opts.exc and opts.exc > 0 then
            -- Each excellent option is shown as a separate bright-green line.
            -- Color is ALWAYS bright green regardless of upgrade level (per spec).
            -- To add/rename options: edit EXCELLENT_OPTION_LABELS below.
            -- Bit positions must match the EXC_W_*/EXC_A_* enums in mod_mucore.cpp.
            local EXCELLENT_OPTION_LABELS = {
                -- WEAPON options (low 16 bits)
                [0x0001] = "+10 Strength",
                [0x0002] = "+10 Dexterity",
                [0x0004] = "+10 Energy",
                [0x0008] = "ATK Success Rate +10%",
                [0x0010] = "ATK Increase",
                [0x0020] = "Critical DMG x1.5",
                [0x0040] = "Excellent DMG x2.5",
                [0x0080] = "Skill Power +15%",
                [0x0100] = "5% MP -> ATK",
                [0x0200] = "Wizardry +10%",
                [0x0400] = "ATK/WIZ +2 per 20 Levels",
                [0x0800] = "ATK/WIZ +5%",
                [0x1000] = "ATK Speed",
                [0x2000] = "Restore HP on Kill",
                [0x4000] = "Restore MP on Kill",
                [0x8000] = "Excellent Hit Chance +2%",
                -- ARMOR options (high bits — stored same bitmask, non-overlapping)
                [0x00010000] = "5% MP -> HP",
                [0x00020000] = "HP Regen +0.5%/tick",
                [0x00040000] = "MP Regen +0.5%/tick",
                [0x00080000] = "DEF +4%",
                [0x00100000] = "Durability +10%",
                [0x00200000] = "Max HP +7%",
                [0x00400000] = "Max Mana +7%",
                [0x00800000] = "DEF Rate +10%",
                [0x01000000] = "Damage Reduction 5%",
                [0x02000000] = "Reflect Damage 10%",
            }
            local excColor = "|cff00ff66"  -- bright green, ALWAYS
            for bit = 0, 31 do
                local mask = 2^bit
                if math.floor(opts.exc / mask) % 2 == 1 then
                    local label = EXCELLENT_OPTION_LABELS[mask]
                    -- ATK Increase carries a rolled percent — append it.
                    if mask == 0x0010 then
                        local v = (opts.excVals and opts.excVals[0x0010]) or 10
                        label = "ATK Increase +" .. v .. "%"
                    elseif mask == 0x1000 then
                        -- ATK Speed: rolled percent of TOTAL attack speed (not ms).
                        local v = (opts.excVals and opts.excVals[0x1000]) or 5
                        label = "ATK Speed +" .. v .. "%"
                    end
                    if label then
                        MU_Line(label, excColor, 11, yOff)
                        yOff = yOff - 13
                    end
                end
            end
        end
    end

    -- (Classes block relocated above the bonuses/options section.)

    -- Fit the frame width to the widest visible line (removes the dead side
    -- padding) and the height to the content.
    local maxW = 0
    for i = 1, muTooltip.active do
        local w = muTooltip.pool[i]:GetStringWidth()
        if w > maxW then maxW = w end
    end
    muTooltip:SetWidth(maxW + 24)
    muTooltip:SetHeight(-yOff + 10)

    -- Capture the anchor frame's screen position BEFORE we hide it, then clamp
    -- so the tooltip never runs off any screen edge (bag slots sit bottom-right,
    -- which is why wide tooltips like Jewel of Bless were overflowing).
    local anchorLeft = anchorFrame:GetLeft() or 0
    local anchorTop  = anchorFrame:GetTop()  or 0

    local screenW = UIParent:GetWidth()
    local screenH = UIParent:GetHeight()
    local tipW = muTooltip:GetWidth()
    local tipH = muTooltip:GetHeight()
    local left, top = anchorLeft, anchorTop
    if left + tipW > screenW - 4 then left = screenW - tipW - 4 end
    if left < 4 then left = 4 end
    if top - tipH < 4 then top = tipH + 4 end          -- keep bottom on-screen
    if top > screenH - 4 then top = screenH - 4 end     -- keep top on-screen

    muTooltip:ClearAllPoints()
    muTooltip:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)

    -- Track which UI frame we're "attached to" for the mouse-leave check.
    -- For GameTooltip: its owner is the slot/bag/loot button being hovered.
    -- For ItemRefTooltip (shift-click chat link): no hover; treat the tooltip
    --   itself as the owner so MouseIsOver works on the tooltip window.
    if anchorFrame == ItemRefTooltip then
        muTooltip.owner = ItemRefTooltip
    else
        muTooltip.owner = anchorFrame.GetOwner and anchorFrame:GetOwner() or anchorFrame
    end

    muTooltip:Show()

    -- Now hide the duplicate Blizzard tooltip. Safe to call: muTooltip's
    -- cleanup is no longer driven by GameTooltip:OnHide.
    anchorFrame:Hide()
end

-- ====== Tooltip hook installation ======
-- Each WoW UI tooltip method gives us slightly different parameters.
-- We hook them all to cover bags, equip slots, merchants, loot, links.

local function HookTooltips()
    -- Override right-click on bag items to equip MU custom items.
    -- WoW's client right-click handler silently ignores items with entry IDs
    -- outside the range it knows about. We intercept the click and manually
    -- pick up + equip the item if it's an MU item.
    hooksecurefunc("UseContainerItem", function(bag, slot, onSelf)
        -- Only intercept if the item wasn't already handled (cursor is empty)
        if onSelf then return end
        local itemId = GetContainerItemID(bag, slot)
        if not itemId then return end
        -- Check if this is one of our MU items (entry range 191000+)
        if itemId < 191000 then return end
        -- If cursor is already holding something, don't interfere
        local cursorType = GetCursorInfo()
        if cursorType then return end
        -- Pick up the item and auto-equip it
        PickupContainerItem(bag, slot)
        -- Find the right equip slot and click it
        local _, _, _, _, _, _, _, _, equipLoc = GetItemInfo(itemId)
        if equipLoc and equipLoc ~= "" then
            -- Map equipLoc string to slot number
            local slotMap = {
                INVTYPE_HEAD      = 1,
                INVTYPE_NECK      = 2,
                INVTYPE_SHOULDER  = 3,
                INVTYPE_BODY      = 4,
                INVTYPE_CHEST     = 5,
                INVTYPE_WAIST     = 6,
                INVTYPE_LEGS      = 7,
                INVTYPE_FEET      = 8,
                INVTYPE_WRIST     = 9,
                INVTYPE_HAND      = 10,
                INVTYPE_FINGER    = 11,
                INVTYPE_TRINKET   = 13,
                INVTYPE_CLOAK     = 15,
                INVTYPE_WEAPON    = 16,
                INVTYPE_SHIELD    = 17,
                INVTYPE_RANGED    = 18,
            }
            local slotId = slotMap[equipLoc]
            if slotId then
                -- Use AutoEquipCursorItem which equips whatever is on cursor
                AutoEquipCursorItem()
            end
        end
    end)

    -- ============================================================
    -- MU SPELL TOOLTIP FIXUP
    --
    -- WoW's client auto-appends a cast-time line ("Instant" / "Instant
    -- Cast") to every instant spell tooltip. MU skills are all instant,
    -- so that line is meaningless here — what actually gates re-casting
    -- is the attack-speed cooldown the server applies on cast. We strip
    -- the client's cast-time line and, when we know the player's attack
    -- speed (muState.combatAPS, sent in SET_COMBAT), replace it in place
    -- with the real cooldown cadence in the MU tooltip blue.
    --
    -- We detect an MU spell by the signature lines our Spell.dbc
    -- descriptions carry ("Basic Skill Damage" / "Range 6") rather than
    -- GetSpell(), which doesn't dependably return a spell id in 3.3.5.
    -- ============================================================
    do
        local MU_TIP_BLUE_R, MU_TIP_BLUE_G, MU_TIP_BLUE_B = 0.56, 0.77, 1.0

        -- Is this tooltip showing one of our MU skills?
        local function MU_IsOurSpellTip(tt)
            for i = 1, tt:NumLines() do
                local l = _G["GameTooltipTextLeft" .. i]
                local txt = l and l:GetText()
                if txt and (txt:find("Basic Skill Damage", 1, true)
                         or txt:find("Range 6", 1, true)) then
                    return true
                end
            end
            return false
        end

        -- Does this fontstring text look like the client's cast-time line?
        local function MU_IsCastTimeText(txt)
            if not txt then return false end
            if txt == "Instant" then return true end
            if txt:match("^Instant") then return true end          -- "Instant Cast"
            if txt:match("[Ii]nstant") and txt:match("[Cc]ast") then return true end
            if txt:match("%d") and txt:match("[Ss]ec") and txt:match("[Cc]ast") then
                return true                                          -- "X sec cast"
            end
            return false
        end

        local function MU_FixSpellTip(tt)
            if not MU_IsOurSpellTip(tt) then return end

            -- Attack-speed cadence => cooldown. Global (attack-speed based),
            -- same value for every MU skill; nil if we haven't heard a
            -- SET_COMBAT yet, in which case we just drop the line.
            local aps = muState.combatAPS or 0
            local cdText = (aps > 0)
                and string.format("Cooldown %.2fs", 1.0 / aps)
                or nil

            local changed = false
            for i = 1, tt:NumLines() do
                for _, side in ipairs({ "Left", "Right" }) do
                    local fs = _G["GameTooltipText" .. side .. i]
                    local txt = fs and fs:GetText()
                    if MU_IsCastTimeText(txt) then
                        if cdText then
                            fs:SetText(cdText)
                            fs:SetTextColor(MU_TIP_BLUE_R, MU_TIP_BLUE_G, MU_TIP_BLUE_B)
                        else
                            fs:SetText(" ")
                        end
                        changed = true
                    end
                end
            end

            if changed then tt:Show() end  -- re-fit after text change
        end

        -- Entry points that render spell cast time in 3.3.5: spellbook +
        -- generic SetSpell go through GameTooltip:SetSpell; action-bar
        -- buttons go through GameTooltip:SetAction. Hook both.
        if GameTooltip.SetSpell then
            hooksecurefunc(GameTooltip, "SetSpell", function(self) MU_FixSpellTip(self) end)
        end
        if GameTooltip.SetAction then
            hooksecurefunc(GameTooltip, "SetAction", function(self) MU_FixSpellTip(self) end)
        end
    end

    -- ============================================================
    -- TOOLTIP HOOKS — single clean system
    --
    -- Strategy: let GameTooltip do its normal work (so it gets correct
    -- positioning, ItemRef behavior, etc), then anchor our muTooltip to
    -- it and let GameTooltip:OnHide drive our cleanup. We DO NOT hide
    -- GameTooltip ourselves — that would break OnHide-driven cleanup
    -- and cause the sticky-tooltip bug.
    --
    -- One hook per entry point. No PaperDollItemSlotButton overrides
    -- (those caused the slot-9/10 wrist/glove path conflicts).
    -- ============================================================

    -- Lazy resync on bag tooltip hover.
    --
    -- Background: AzerothCore's PlayerScript doesn't expose intra-bag
    -- item moves, AND this client doesn't pass BAG_UPDATE_DELAYED through
    -- to addon event handlers (verified empirically — neither event-driven
    -- approach delivered notifications). So the addon's b<bag>_<slot>
    -- keyed itemOpts cache goes stale whenever the player reorganizes.
    --
    -- Fallback: trigger sync from the tooltip hover itself. When the
    -- player points at a bag slot AND we have no opts row for that
    -- position (the smoking gun for stale-cache-after-move), fire a
    -- .musync round-trip. Debounced so a flurry of hovers doesn't
    -- spam the server.
    --
    -- First-hover-after-move shows base values briefly. Subsequent
    -- hovers within ~150ms render correctly. Players who organize bags
    -- frequently might notice the lag; everyone else won't see it.
    local lastLazySync = 0
    local LAZY_SYNC_COOLDOWN = 1.5   -- seconds; matches typical sync round-trip

    local function MaybeLazySync(bag, slot)
        if MU_DEBUG then
            DEFAULT_CHAT_FRAME:AddMessage("|cff8888FF[MUStats]|r MaybeLazySync called bag=" .. tostring(bag) .. " slot=" .. tostring(slot))
        end
        local opts = GetItemOpts("bag:" .. bag .. ":" .. slot)
        if MU_DEBUG then
            DEFAULT_CHAT_FRAME:AddMessage("|cff8888FF[MUStats]|r  opts lookup result: " .. tostring(opts))
        end
        if opts then
            return  -- we have data for this position, no sync needed
        end
        local now = GetTime()
        if now - lastLazySync < LAZY_SYNC_COOLDOWN then
            if MU_DEBUG then
                DEFAULT_CHAT_FRAME:AddMessage("|cff8888FF[MUStats]|r  on cooldown, skipping sync")
            end
            return
        end
        lastLazySync = now
        if MU_DEBUG then
            DEFAULT_CHAT_FRAME:AddMessage("|cff8888FF[MUStats]|r  firing .musync")
        end
        RunSlashCommand(".musync")
    end

    hooksecurefunc(GameTooltip, "SetInboxItem", function(self, index, attachIndex)
        local link = GetInboxItemLink(index, attachIndex or 1)
        if link then ShowMUTooltip(link, self, nil) end
    end)

    hooksecurefunc(GameTooltip, "SetBagItem", function(self, bag, slot)
        local link = GetContainerItemLink(bag, slot)
        if not link then return end
        -- Link carries the GUID in perm enchant field — ShowMUTooltip extracts
        -- it automatically. No bag:slot key needed, no server round-trip.
        ShowMUTooltip(link, self, "bag:" .. bag .. ":" .. slot)
    end)

    hooksecurefunc(GameTooltip, "SetInventoryItem", function(self, unit, slot)
        local link = GetInventoryItemLink(unit, slot)
        if not link then return end
        local guidKey = (unit == "player") and ("slot:" .. slot) or nil
        ShowMUTooltip(link, self, guidKey)
    end)

    -- Trade window: items in the trade slots use SetTradePlayerItem / SetTradeTargetItem
    hooksecurefunc(GameTooltip, "SetTradePlayerItem", function(self, tradeSlot)
        local link = GetTradePlayerItemLink(tradeSlot)
        if not link then return end
        -- Try to find this item in the player's bags so durability can show
        local guidKey = nil
        local tradeEntry = GetItemEntryFromLink(link)
        for bag = 0, 4 do
            for slot = 1, GetContainerNumSlots(bag) do
                local bagLink = GetContainerItemLink(bag, slot)
                if bagLink and GetItemEntryFromLink(bagLink) == tradeEntry then
                    guidKey = "bag:" .. bag .. ":" .. slot
                    break
                end
            end
            if guidKey then break end
        end
        ShowMUTooltip(link, self, guidKey)
    end)

    hooksecurefunc(GameTooltip, "SetTradeTargetItem", function(self, tradeSlot)
        local link = GetTradeTargetItemLink(tradeSlot)
        if link then ShowMUTooltip(link, self, nil) end
    end)

    hooksecurefunc(GameTooltip, "SetMerchantItem", function(self, index)
        local link = GetMerchantItemLink(index)
        if link then ShowMUTooltip(link, self, nil) end
    end)

    hooksecurefunc(GameTooltip, "SetLootItem", function(self, slot)
        local link = GetLootSlotLink(slot)
        if link then ShowMUTooltip(link, self, nil) end
    end)

    hooksecurefunc(GameTooltip, "SetHyperlink", function(self, link)
        if link and link:find("^item:") then
            ShowMUTooltip(link, self, nil)
        end
    end)

    -- Shift-click item links open ItemRefTooltip (separate frame).
    if ItemRefTooltip then
        hooksecurefunc(ItemRefTooltip, "SetHyperlink", function(self, link)
            if link and link:find("^item:") then
                ShowMUTooltip(link, self, nil)
            end
        end)
    end
end

-- Parse SET_ITEM_REQS chunk content (after the header)
--
-- Wire format (server emits, all fields integer):
--   <entry>=<reqStr>/<reqAgi>/<reqSta>/<reqInt>/<reqCmd>/<classMask>/
--           <def>/<dmgMin>/<dmgMax>/
--           <excReqStr>/<excReqAgi>/<excReqSta>/<excReqInt>/<excReqCmd>
--
-- itemReqs[entry] schema (1-indexed array):
--   [1] reqStr        [8]  dmgMin
--   [2] reqAgi        [9]  dmgMax
--   [3] reqSta        [10] excReqStr
--   [4] reqInt        [11] excReqAgi
--   [5] reqCmd        [12] excReqSta
--   [6] classMask     [13] excReqInt
--   [7] defense       [14] excReqCmd
--                     [15] isExcellent (1 = excellent item)
--
-- Server may emit older 9-field rows during upgrades; we fall through legacy
-- 9-field and 6-field parsers in turn so partial rollouts don't break anything.
local function ParseItemReqsChunk(parts)
    for i = 2, #parts do
        local entry, vals = string.match(parts[i], "^(%d+)=(.+)$")
        if entry and vals then
            -- Split the row into its integer fields. Reading by index with a
            -- default of 0 makes this tolerant of ANY field count the server
            -- emits (15, 17, 19, ...) — extra trailing fields are read when
            -- present and absent ones default to 0, so partial server/addon
            -- rollouts never blank out tooltips.
            local f = {}
            for n in string.gmatch(vals, "%-?%d+") do
                f[#f + 1] = tonumber(n)
            end
            if #f >= 6 then
                itemReqs[tonumber(entry)] = {
                    f[1] or 0,  f[2] or 0,  f[3] or 0,   -- str/agi/sta
                    f[4] or 0,  f[5] or 0,  f[6] or 0,   -- int/cmd/classMask
                    f[7] or 0,  f[8] or 0,  f[9] or 0,   -- defense/dmgMin/dmgMax
                    f[10] or 0, f[11] or 0, f[12] or 0,  -- excReqStr/Agi/Sta
                    f[13] or 0, f[14] or 0,              -- excReqInt/Cmd
                    f[15] or 0,                          -- [15] isExcellent
                    f[16] or 0,                          -- [16] required level
                    f[17] or 0,                          -- [17] wizardry damage
                    f[18] or 0,                          -- [18] shield def-rate
                    f[19] or 0                           -- [19] attack speed
                }
            end
        end
    end
end

local function ParseItemOptsChunk(parts)
    for i = 2, #parts do
        -- Wire-format keys, three flavors:
        --   g<guid>      - bag/inventory item, keyed by SQL GUID
        --   s<slot>      - equipped item, keyed by 1-indexed paperdoll slot
        --   b<bag>_<slot> - bag item, keyed by client (bag, slot). Uses '_'
        --                   between the two numbers because ':' is already
        --                   the row separator inside a SET_ITEM_OPTS chunk.
        -- Legacy fallback: bare <guid>=... (no prefix). Kept for backwards
        -- compat with older server builds that pre-date the prefix scheme.
        local key, vals = string.match(parts[i], "^(b%d+_%d+)=(.+)$")
        if not key then
            key, vals = string.match(parts[i], "^([gs]?%d+)=(.+)$")
        end
        if key and vals then
            -- Tolerant parse: 5 fixed numeric fields, then an OPTIONAL 6th field
            -- carrying exc_values as "flag:val,flag:val". The old anchored 5-field
            -- pattern silently failed (opts went nil) whenever the server appended
            -- exc_values, so per-option rolled amounts never reached the tooltip.
            local u, lk, sk, ex, lf, ev = string.match(vals,
                "^(%d+)/(%d+)/(%d+)/(%d+)/(%d+)/?(.*)$")
            if u then
                local excVals = {}
                if ev and ev ~= "" then
                    for flag, val in string.gmatch(ev, "(%d+):(%d+)") do
                        excVals[tonumber(flag)] = tonumber(val)
                    end
                end
                itemOpts[key] = {
                    upgrade = tonumber(u),
                    luck    = tonumber(lk),
                    skill   = tonumber(sk),
                    exc     = tonumber(ex),
                    life    = tonumber(lf),
                    excVals = excVals,
                }
            end
        end
    end
end

-- ====== Item bonuses (fixed per-template, displayed in MU style on tooltip) ======
-- (TOOLTIP_BONUS_LABEL moved earlier in file so ShowMUTooltip can see it.)


local function ParseItemBonusesChunk(parts)
    for i = 2, #parts do
        local entry, vals = string.match(parts[i], "^(%d+)=(.+)$")
        if entry and vals then
            local rows = {}
            for pair in string.gmatch(vals, "[^|]+") do
                local t, v = string.match(pair, "^(%d+)/([%-%d%.]+)$")
                if t and v then
                    table.insert(rows, { tonumber(t), tonumber(v) })
                end
            end
            if #rows > 0 then
                itemBonuses[tonumber(entry)] = rows
            end
        end
    end
end

-- Append per-template bonus lines to a tooltip in MU blue
-- END TOOLTIP MODULE
-------------------------------------------------------------------------------

-------------------------------------------------------------------------------
-- Build LEFT panel
-------------------------------------------------------------------------------
local leftFrame = CreateFrame("Frame", "MUStatsLeftFrame", UIParent)
leftFrame:SetWidth(310)
leftFrame:SetHeight(580)
leftFrame:SetFrameStrata("HIGH")
leftFrame:SetToplevel(true)
MakeDarkBG(leftFrame)
leftFrame:Hide()

-- Title bar
local titleBar = CreateFrame("Frame", nil, leftFrame)
titleBar:SetHeight(22)
titleBar:SetPoint("TOPLEFT", 10, -10)
titleBar:SetPoint("TOPRIGHT", -10, -10)
local titleTex = titleBar:CreateTexture(nil, "BACKGROUND")
titleTex:SetAllPoints()
titleTex:SetTexture(0.30, 0.06, 0.06, 1)
local titleText = NewFS(titleBar, 13, COLOR_HEADER)
titleText:SetPoint("CENTER")
titleText:SetText("Character")

-- Single tab (Normal only - others removed per user request)
local tabBar = CreateFrame("Frame", nil, leftFrame)
tabBar:SetHeight(20)
tabBar:SetPoint("TOPLEFT", titleBar, "BOTTOMLEFT", 0, -4)
tabBar:SetPoint("TOPRIGHT", titleBar, "BOTTOMRIGHT", 0, -4)
local tab = CreateFrame("Frame", nil, tabBar)
tab:SetAllPoints(tabBar)
local tabTex = tab:CreateTexture(nil, "BACKGROUND")
tabTex:SetAllPoints()
tabTex:SetTexture(0.35, 0.10, 0.10, 1)
local tabText = NewFS(tab, 12, COLOR_HEADER)
tabText:SetPoint("CENTER")
tabText:SetText("Normal")

-- Helper to make a section box
local function MakeSection(parent, height, anchor, offsetY)
    local box = CreateFrame("Frame", nil, parent)
    box:SetHeight(height)
    box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, offsetY or -4)
    box:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, offsetY or -4)
    MakeInnerBG(box)
    return box
end

-- Helper to make a labeled row inside a section
local function MakeRow(parent, yOffset, label)
    local lbl = NewFS(parent, 11, COLOR_LABEL)
    lbl:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, yOffset)
    lbl:SetText(label)

    local val = NewFS(parent, 11, COLOR_GOLD, "RIGHT")
    val:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, yOffset)

    return lbl, val
end

-- Info section (Class / Level / Guild / Server)
local infoBox = MakeSection(leftFrame, 62, tabBar, -4)
local _, infoClass  = MakeRow(infoBox, -4,  "Class")
local _, infoLevel  = MakeRow(infoBox, -16, "Level")
local _, infoGuild  = MakeRow(infoBox, -28, "Guild")
local _, infoServer = MakeRow(infoBox, -40, "Server")

-- Points section
local ptsBox = MakeSection(leftFrame, 50, infoBox)
local _, ptsRemain = MakeRow(ptsBox, -4,  "Pts Remaining")
local _, ptsFC     = MakeRow(ptsBox, -16, "Fruit Create")
local _, ptsFD     = MakeRow(ptsBox, -28, "Fruit Decrease")

-- Stat block factory
-- Returns table { box, lbl, val, bonus, plusBtn, [sub rows] }
local function MakeStatBlock(parent, anchor, label, subRows)
    local h = 18 + (#subRows * 12)
    local box = MakeSection(parent, h, anchor)

    local lbl = NewFS(box, 12, COLOR_LABEL)
    lbl:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -4)
    lbl:SetText(label)

    -- "+" button
    local plus = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
    plus:SetWidth(16); plus:SetHeight(16)
    plus:SetText("+")
    plus:SetPoint("TOPRIGHT", box, "TOPRIGHT", -88, -3)

    local val = NewFS(box, 12, COLOR_GOLD, "RIGHT")
    val:SetPoint("TOPRIGHT", box, "TOPRIGHT", -50, -4)

    local bonus = NewFS(box, 11, COLOR_BONUS, "RIGHT")
    bonus:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, -4)

    local subs = {}
    for i, subLabel in ipairs(subRows) do
        local sLbl = NewFS(box, 10, COLOR_LABEL)
        sLbl:SetPoint("TOPLEFT", box, "TOPLEFT", 14, -18 - ((i-1) * 12))
        sLbl:SetText("* " .. subLabel)

        local sVal = NewFS(box, 10, COLOR_LABEL, "RIGHT")
        sVal:SetPoint("TOPRIGHT", box, "TOPRIGHT", -8, -18 - ((i-1) * 12))
        subs[i] = { sLbl, sVal }
    end

    return { box=box, lbl=lbl, val=val, bonus=bonus, plus=plus, subs=subs }
end

local strBlock = MakeStatBlock(leftFrame, ptsBox,    "Strength", { "(S) ATK Power", "ATK Power", "ATK Rate" })
local agiBlock = MakeStatBlock(leftFrame, strBlock.box, "Agility",  { "(S) DEF", "DEF", "ATK Speed", "DEF Rate" })
local staBlock = MakeStatBlock(leftFrame, agiBlock.box, "Stamina",  { })
local engBlock = MakeStatBlock(leftFrame, staBlock.box, "Energy",   { "Skill ATK (%)", "" })
local cmdBlock = MakeStatBlock(leftFrame, engBlock.box, "Command",  { "Battle Pwr (%)" })

-- Special color for (S) sub rows
SetTextColor(strBlock.subs[1][1], COLOR_SPECIAL)
SetTextColor(strBlock.subs[1][2], COLOR_SPECIAL)
SetTextColor(agiBlock.subs[1][1], COLOR_SPECIAL)
SetTextColor(agiBlock.subs[1][2], COLOR_SPECIAL)

-- HP/Mana section (added at bottom)
local hpBox = MakeSection(leftFrame, 30, cmdBlock.box)
local _, hpVal   = MakeRow(hpBox, -4,  "HP")
local _, manaVal = MakeRow(hpBox, -16, "Mana")

-- Crit / Excellent section
local critBox = MakeSection(leftFrame, 30, hpBox)
local _, critVal = MakeRow(critBox, -4,  "Crit Chance")
local _, excVal  = MakeRow(critBox, -16, "Excellent Chance")

-------------------------------------------------------------------------------
-- Build RIGHT panel (hidden by default, toggled via arrow button)
-------------------------------------------------------------------------------
local rightFrame = CreateFrame("Frame", "MUStatsRightFrame", UIParent)
rightFrame:SetWidth(250)
rightFrame:SetHeight(580)
rightFrame:SetFrameStrata("HIGH")
rightFrame:SetToplevel(true)
MakeDarkBG(rightFrame)
rightFrame:Hide()

local rightTitleBar = CreateFrame("Frame", nil, rightFrame)
rightTitleBar:SetHeight(22)
rightTitleBar:SetPoint("TOPLEFT", 10, -10)
rightTitleBar:SetPoint("TOPRIGHT", -10, -10)
local rightTitleTex = rightTitleBar:CreateTexture(nil, "BACKGROUND")
rightTitleTex:SetAllPoints()
rightTitleTex:SetTexture(0.30, 0.06, 0.06, 1)
local rightTitleText = NewFS(rightTitleBar, 13, COLOR_HEADER)
rightTitleText:SetPoint("CENTER")
rightTitleText:SetText("Effect and Option")

-- Scroll content area for bonus rows
local rightScroll = CreateFrame("ScrollFrame", "MUStatsRightScroll", rightFrame, "UIPanelScrollFrameTemplate")
rightScroll:SetPoint("TOPLEFT", rightTitleBar, "BOTTOMLEFT", 0, -4)
rightScroll:SetPoint("BOTTOMRIGHT", rightFrame, "BOTTOMRIGHT", -28, 10)

local rightContent = CreateFrame("Frame", nil, rightScroll)
rightContent:SetWidth(218)
rightContent:SetHeight(2000)  -- arbitrary, fits all rows
rightScroll:SetScrollChild(rightContent)

-- Pre-create rows for all bonus types; show/hide on update
local gearRowFS = {}
for i, bonusType in ipairs(GEAR_BONUS_ORDER) do
    local info = GEAR_BONUS_ROWS[bonusType]
    if info then
        local lbl = NewFS(rightContent, 11, COLOR_LABEL)
        lbl:SetPoint("TOPLEFT", rightContent, "TOPLEFT", 6, -((i-1) * 14) - 4)
        lbl:SetText("* " .. info[1])

        local val = NewFS(rightContent, 11, COLOR_GOLD, "RIGHT")
        val:SetPoint("TOPRIGHT", rightContent, "TOPRIGHT", -6, -((i-1) * 14) - 4)

        gearRowFS[bonusType] = { lbl=lbl, val=val, format=info[2] }
        lbl:Hide(); val:Hide()
    end
end

-------------------------------------------------------------------------------
-- Arrow toggle button (sits on right edge of left panel)
-------------------------------------------------------------------------------
local arrowBtn = CreateFrame("Button", "MUStatsArrowBtn", leftFrame)
arrowBtn:SetWidth(16); arrowBtn:SetHeight(40)
arrowBtn:SetPoint("LEFT", leftFrame, "RIGHT", -2, 0)
local arrowTex = arrowBtn:CreateTexture(nil, "BACKGROUND")
arrowTex:SetAllPoints()
arrowTex:SetTexture(0.35, 0.10, 0.10, 1)
local arrowText = NewFS(arrowBtn, 14, COLOR_HEADER)
arrowText:SetPoint("CENTER")
arrowText:SetText(">")

local function PositionRightPanel()
    rightFrame:ClearAllPoints()
    rightFrame:SetPoint("TOPLEFT", leftFrame, "TOPRIGHT", 4, 0)
end

arrowBtn:SetScript("OnClick", function()
    if rightFrame:IsShown() then
        rightFrame:Hide()
        arrowText:SetText(">")
    else
        PositionRightPanel()
        rightFrame:Show()
        arrowText:SetText("<")
    end
end)

-------------------------------------------------------------------------------
-- Refresh: pull live values from WoW API + muState
-------------------------------------------------------------------------------
local function FormatRange(a, b)
    if a == b then return tostring(a) end
    return a .. " ~ " .. b
end

local function RefreshPanel()
    local classId = muState.classId
    if classId == 0 then
        classId = select(3, UnitClass("player")) or 0
    end

    -- Header / info
    titleText:SetText(UnitName("player") or "Character")
    infoClass:SetText(MU_CLASS_NAMES[classId] or (UnitClass("player") or "?"))
    infoLevel:SetText(tostring(UnitLevel("player")))
    local guild = GetGuildInfo("player")
    infoGuild:SetText(guild or "-")
    infoServer:SetText(muState.realm ~= "" and muState.realm or (GetRealmName() or "-"))

    -- Points
    ptsRemain:SetText(tostring(muState.statPoints))
    ptsFC:SetText("0 / 0")
    ptsFD:SetText("0 / 0")

    -- STR / AGI / STA / ENG / CMD
    local function fmtBonus(v) return v > 0 and ("(+" .. v .. ")") or "" end

    strBlock.val:SetText(tostring(muState.str))
    strBlock.bonus:SetText(fmtBonus(muState.strBonus))

    agiBlock.val:SetText(tostring(muState.agi))
    agiBlock.bonus:SetText(fmtBonus(muState.agiBonus))

    staBlock.val:SetText(tostring(muState.sta))
    staBlock.bonus:SetText(fmtBonus(muState.staBonus))

    engBlock.val:SetText(tostring(muState.eng))
    engBlock.bonus:SetText(fmtBonus(muState.engBonus))

    cmdBlock.val:SetText(tostring(muState.cmd))
    cmdBlock.bonus:SetText(fmtBonus(muState.cmdBonus))

    -- DL-only: hide Command block for non-DL
    if IsDarkLord(classId) then
        cmdBlock.box:Show()
    else
        cmdBlock.box:Hide()
    end

    -- STR sub rows
    -- (S) ATK Power: stat specialization, option 1
    local sAtk = muState.specBonus[1] or 0
    strBlock.subs[1][2]:SetText("+" .. sAtk)
    -- ATK Power: use server-computed damage range (includes gear)
    local atkMin = muState.combatAtkMin
    local atkMax = muState.combatAtkMax
    strBlock.subs[2][2]:SetText(FormatRange(atkMin, atkMax))
    -- ATK Rate: use server-computed total (formula + gear bonus)
    strBlock.subs[3][2]:SetText(tostring(muState.combatAtkRate))

    -- AGI sub rows
    -- (S) DEF: stat specialization, option 4
    local sDef = muState.specBonus[4] or 0
    agiBlock.subs[1][2]:SetText("+" .. sDef)
    -- DEF: use server-computed total defense (AGI formula + gear.defense)
    agiBlock.subs[2][2]:SetText(tostring(muState.combatDef))
    -- ATK Speed: the server sends combatAPS = attacks PER SECOND (1000/physMS),
    -- not seconds. Convert to seconds-per-swing so this reads identically to
    -- WoW's "Speed" paperdoll field and to the UnitAttackSpeed() fallback
    -- (which is also seconds). Higher AGI / faster weapon => smaller number.
    local aps = muState.combatAPS
    local swingSpeed = (aps > 0) and (1.0 / aps) or (UnitAttackSpeed("player") or 0)
    agiBlock.subs[3][2]:SetText(string.format("%.2fs", swingSpeed))
    -- DEF Rate display.
    -- Prefer server-authoritative value (combatDefRate from SET_COMBAT)
    -- since it includes set-bonus multipliers and EXC armor flat bonuses
    -- that the addon's local formula doesn't know about. Fall back to
    -- the local agility-based calc if server hasn't pushed a value yet
    -- (very early in login, or pre-set-bonus server builds).
    --
    -- muState.agi already includes spent points (server folds them in).
    -- agiBonus is the display-only "+N spent" indicator; don't add it
    -- again here or local DEF Rate would be inflated.
    local classId = muState.classId
    if classId == 0 then 
        classId = select(3, UnitClass("player")) or 1 
    end
    local defRateForDisplay
    if muState.combatDefRate > 0 then
        defRateForDisplay = muState.combatDefRate
    else
        local dex = muState.agi
        local defRateFunc = MU_DEF_RATE_FORMULA[classId] or function(d) return math.floor(d / 4) end
        defRateForDisplay = defRateFunc(dex)
    end
    agiBlock.subs[4][2]:SetText(tostring(defRateForDisplay))
	
    -- ENG sub rows: row 1 = first rate, row 2 = second rate (RF/GL only).
    local engMode = EnergyLineMode(classId)
    local pct = function(v) return (v and v > 0) and (v .. "%") or "0%" end
    if engMode == "magic" then
        engBlock.subs[1][1]:SetText("* Magic DMG")
        local lo = muState.combatMagMin or 0
        local hi = muState.combatMagMax or 0
        engBlock.subs[1][2]:SetText(hi > 0 and (lo .. " ~ " .. hi) or "-")
        engBlock.subs[2][1]:SetText("")
        engBlock.subs[2][2]:SetText("")
    elseif engMode == "rf" then
        -- Rage Fighter: AOE ATK (first rate) + Div ATK (second rate). Melee
        -- ATK power scales from stamina and shows as ATK Power in the STR block.
        engBlock.subs[1][1]:SetText("* AOE ATK (%)")
        engBlock.subs[1][2]:SetText(pct(muState.skillMult))
        engBlock.subs[2][1]:SetText("* Div ATK (%)")
        engBlock.subs[2][2]:SetText(pct(muState.special2))
    elseif engMode == "gl" then
        -- Grow Lancer: Red Ark Pwr (first rate) + Rage ATK Pwr (second rate).
        engBlock.subs[1][1]:SetText("* Red Ark Pwr (%)")
        engBlock.subs[1][2]:SetText(pct(muState.skillMult))
        engBlock.subs[2][1]:SetText("* Rage ATK Pwr (%)")
        engBlock.subs[2][2]:SetText(pct(muState.special2))
    elseif engMode == "none" then
        -- Energy isn't a primary damage stat for this class (e.g. Fairy Elf).
        engBlock.subs[1][1]:SetText("")
        engBlock.subs[1][2]:SetText("")
        engBlock.subs[2][1]:SetText("")
        engBlock.subs[2][2]:SetText("")
    else -- "skill"
        engBlock.subs[1][1]:SetText("* Skill ATK (%)")
        engBlock.subs[1][2]:SetText(pct(muState.skillMult))
        engBlock.subs[2][1]:SetText("")
        engBlock.subs[2][2]:SetText("")
    end

    -- CMD sub
    if IsDarkLord(classId) then
        -- Dark Lord Battle Power (BP.lua): weighted sum of all stats.
        -- STR*.30 + AGI(Dex)*.20 + VIT(Sta)*.10 + ENG*.15 + CMD(Leadership)*.30
        local battlePwr = math.floor(
            muState.str * 0.30 +
            muState.agi * 0.20 +
            muState.sta * 0.10 +
            muState.eng * 0.15 +
            muState.cmd * 0.30)
        cmdBlock.subs[1][2]:SetText(battlePwr .. "%")
    end

    -- HP / Mana
    hpVal:SetText(UnitHealthMax("player") .. " / " .. UnitHealth("player"))
    manaVal:SetText(UnitPowerMax("player") .. " / " .. UnitPower("player"))

    -- Crit / Excellent
    critVal:SetText(string.format("%.2f%%", GetCritChance() or 0))
    excVal:SetText("-")  -- wire up from server when excellent chance stat is sent

    -- Right panel: gear rates
    for bonusType, row in pairs(gearRowFS) do
        local v = muState.gearRates[bonusType]
        if v and v > 0 then
            if row.format == "percent" then
                row.val:SetText(string.format("%.2f%%", v))
            elseif row.format == "flat" then
                row.val:SetText("+" .. v)
            elseif row.format == "flag" then
                row.val:SetText("Enabled")
            end
            row.lbl:Show(); row.val:Show()
        else
            row.lbl:Hide(); row.val:Hide()
        end
    end
end

-------------------------------------------------------------------------------
-- Open / close logic
-------------------------------------------------------------------------------
local function PositionLeftPanel()
    leftFrame:ClearAllPoints()
    leftFrame:SetPoint("TOPLEFT", CharacterFrame, "TOPRIGHT", 4, 0)
end

-- Run a dot-command as if the user typed it. Plain SendChatMessage(".cmd","SAY")
-- sends the text as a chat message, NOT a command. We have to push through the
-- chat edit box to trigger command processing.
local function RunSlashCommand(cmd)
    local editBox = ChatEdit_ChooseBoxForSend(DEFAULT_CHAT_FRAME) or DEFAULT_CHAT_FRAME.editBox
    if not editBox then return end
    editBox:SetText(cmd)
    ChatEdit_SendText(editBox, 0)
end

local function OpenBoth()
    if not CharacterFrame:IsShown() then
        ShowUIPanel(CharacterFrame)
    end
    PositionLeftPanel()
    RefreshPanel()
    leftFrame:Show()
    -- Request fresh data from server every time panel opens
    RunSlashCommand(".musync")
end

local function CloseBoth()
    leftFrame:Hide()
    rightFrame:Hide()
    arrowText:SetText(">")
    if CharacterFrame:IsShown() then
        HideUIPanel(CharacterFrame)
    end
end

local function ToggleBoth()
    if leftFrame:IsShown() or CharacterFrame:IsShown() then
        CloseBoth()
    else
        OpenBoth()
    end
end

-- Keep panels in sync with CharacterFrame
CharacterFrame:HookScript("OnHide", function()
    leftFrame:Hide()
    rightFrame:Hide()
    arrowText:SetText(">")
end)

CharacterFrame:HookScript("OnShow", function()
    PositionLeftPanel()
    RefreshPanel()
    leftFrame:Show()
end)

-------------------------------------------------------------------------------
-- Stat-spend buttons (uses .addstr / .addagi / .addsta / .addint / .addspi)
-- These match mod_mucore's MUCoreCommandScript registrations.
-- Note: command 'addint' = Energy stat, 'addspi' = Command stat (DL only).
-------------------------------------------------------------------------------
local STAT_CMD = {
    str = "addstr",
    agi = "addagi",
    sta = "addsta",
    eng = "addint",   -- "intellect" column = Energy
    cmd = "addspi",   -- "spirit" column = Command (DL only)
}

local function SendSpend(stat)
    local cmd = STAT_CMD[stat]
    if not cmd then return end
    RunSlashCommand("." .. cmd)
end

strBlock.plus:SetScript("OnClick", function() SendSpend("str") end)
agiBlock.plus:SetScript("OnClick", function() SendSpend("agi") end)
staBlock.plus:SetScript("OnClick", function() SendSpend("sta") end)
engBlock.plus:SetScript("OnClick", function() SendSpend("eng") end)
cmdBlock.plus:SetScript("OnClick", function() SendSpend("cmd") end)

-------------------------------------------------------------------------------
-- Addon message handler  (server -> client)
--
-- Server format: messages are sent via CHAT_MSG_WHISPER + LANG_ADDON (id 9),
-- from-player to-player, with payload formatted as "KEY:val1:val2:...".
-- There is NO addon prefix; the first token IS the command.
-------------------------------------------------------------------------------
-- Toggle on for debugging: type /mu debug to see incoming messages
local MU_DEBUG = false

-- Per-command receive counter. Persists across reloads via /mu status so we
-- can tell, without having to enable debug mode and reload, whether the
-- server has ever pushed a given message type.
local recvCounts = {}

-- Warp Command Window state. The window/minimap button are defined near the end
-- of the file; these forward locals let the message handler feed them.
local warpRows = {}
local WarpRender, ShowWarpWindow
local UpdateXPBar  -- custom XP bar (defined near end of file)

local function HandleAddonMessage(message, sender)
    if not message then return end
    if MU_DEBUG then
        DEFAULT_CHAT_FRAME:AddMessage("|cff8888FF[MU recv]|r " .. message)
    end

    -- Filter: only handle our own message types, ignore real whispers
    -- (We trust LANG_ADDON filtering done in the event hook below.)
    local parts = {}
    for token in string.gmatch(message, "[^:]+") do
        table.insert(parts, token)
    end

    local cmd = parts[1]
    if not cmd then return end

    -- Bump count for this message type before processing
    recvCounts[cmd] = (recvCounts[cmd] or 0) + 1

    if cmd == "SET_LEVEL" then
        -- level display uses UnitLevel(), nothing to store

    elseif cmd == "SET_COMBAT" then
        -- SET_COMBAT:hp:mana:def:atkRate:atkMin:atkMax:magMin:magMax:aps:defRate
        -- defRate (field 11) is server-authoritative — it folds in EXC armor
        -- option flat bonuses and the set-bonus multiplier, neither of which
        -- the addon's local-only formula knows about. Field is optional for
        -- backward compat with older servers; falls back to 0 (which means
        -- "use local calc" in the display path).
        muState.combatDef     = tonumber(parts[4]) or 0
        muState.combatAtkRate = tonumber(parts[5]) or 0
        muState.combatAtkMin  = tonumber(parts[6]) or 0
        muState.combatAtkMax  = tonumber(parts[7]) or 0
        muState.combatMagMin  = tonumber(parts[8]) or 0
        muState.combatMagMax  = tonumber(parts[9]) or 0
        muState.combatAPS     = tonumber(parts[10]) or 0
        muState.combatDefRate = tonumber(parts[11]) or 0

    elseif cmd == "SET_STATPOINTS" then
        muState.statPoints = tonumber(parts[2]) or 0

    elseif cmd == "SET_STATS" then
        -- Format from mod_mucore: base stats (5) + spent points (5)
        -- str:agi:sta:int:cmd:spStr:spAgi:spSta:spInt:spCmd
        muState.str = tonumber(parts[2]) or 0
        muState.agi = tonumber(parts[3]) or 0
        muState.sta = tonumber(parts[4]) or 0
        muState.eng = tonumber(parts[5]) or 0   -- "intellect" in DB
        muState.cmd = tonumber(parts[6]) or 0
        muState.strBonus = tonumber(parts[7])  or 0
        muState.agiBonus = tonumber(parts[8])  or 0
        muState.staBonus = tonumber(parts[9])  or 0
        muState.engBonus = tonumber(parts[10]) or 0
        muState.cmdBonus = tonumber(parts[11]) or 0

    elseif cmd == "SET_EXTRA" then
        -- New layout (realm LAST so it can't shift numeric indices):
        --   SET_EXTRA:<gearDmg>:<gearDef>:<skillMult>:<classId>:<realm>
        muState.gearDmg   = tonumber(parts[2]) or 0
        muState.gearDef   = tonumber(parts[3]) or 0
        muState.skillMult = tonumber(parts[4]) or 0
        muState.classId   = tonumber(parts[5]) or 0
        muState.realm     = parts[6] or ""

    elseif cmd == "SET_RATE2" then
        -- Secondary special multiplier rate (RF Div ATK / GL Rage ATK Pwr).
        -- 0 for classes that don't use a second rate.
        muState.special2 = tonumber(parts[2]) or 0

    elseif cmd == "SET_GEAR_RATES" then
        -- Format: SET_GEAR_RATES:1=4:9=8:...  (only non-zero entries sent)
        muState.gearRates = {}
        for i = 2, #parts do
            local k, v = string.match(parts[i], "^(%d+)=(.+)$")
            if k and v then
                muState.gearRates[tonumber(k)] = tonumber(v) or 0
            end
        end

    elseif cmd == "SET_SPEC" then
        -- Format: SET_SPEC:<opt>=<val>:<opt>=<val>:...
        -- opt 1 = Spl ATK Power, 4 = Spl DEF, etc (see MUSpecOption in mod_mucore.cpp)
        muState.specBonus = {}
        for i = 2, #parts do
            local k, v = string.match(parts[i], "^(%d+)=(.+)$")
            if k and v then
                muState.specBonus[tonumber(k)] = tonumber(v) or 0
            end
        end

    elseif cmd == "SET_ITEM_REQS_BEGIN" then
        -- Start of full requirements dump. Wipe so stale entries can't linger.
        itemReqs = {}
        reqsLoading = true

    elseif cmd == "SET_ITEM_REQS" then
        ParseItemReqsChunk(parts)

    elseif cmd == "SET_ITEM_REQS_END" then
        reqsLoading = false
        local n = 0; for _ in pairs(itemReqs) do n = n + 1 end
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD700[MUStats]|r Item reqs loaded: " .. n .. " items")

    elseif cmd == "SET_ITEM_BONUSES_BEGIN" then
        itemBonuses = {}

    elseif cmd == "SET_ITEM_BONUSES" then
        ParseItemBonusesChunk(parts)

    elseif cmd == "SET_ITEM_BONUSES_END" then
        if MU_DEBUG then
            local n = 0; for _ in pairs(itemBonuses) do n = n + 1 end
            DEFAULT_CHAT_FRAME:AddMessage("|cffFFD700[MUStats]|r Loaded "..n.." item bonus templates")
        end

    elseif cmd == "SET_ITEM_OPTS_BEGIN" then
        itemOpts = {}
        optsLoading = true

    elseif cmd == "SET_ITEM_OPTS" then
        ParseItemOptsChunk(parts)

    elseif cmd == "SET_ITEM_OPTS_END" then
        optsLoading = false

    elseif cmd == "SET_ITEM_OPTS_CLEAR" then
        itemOpts = {}

    elseif cmd == "WARP_BEGIN" then
        warpRows = {}

    elseif cmd == "WARP_DEST" then
        -- parts[2] = "id|name|minlevel|cost" (pipe-delimited so names keep spaces)
        local payload = parts[2] or ""
        local id, nm, lvl, cost = string.match(payload, "^(%d+)|(.-)|(%d+)|(%d+)$")
        if id then
            table.insert(warpRows, {
                id = tonumber(id), name = nm,
                minLevel = tonumber(lvl), cost = tonumber(cost),
            })
        end

    elseif cmd == "WARP_END" then
        if WarpRender then WarpRender() end

    elseif cmd == "WARP_FAIL" then
        -- server already prints the reason in chat; nothing to do UI-side

    elseif cmd == "SET_XP" then
        -- SET_XP:level:currentXP:nextLevelXP
        local lvl  = tonumber(parts[2])
        local cur  = tonumber(parts[3])
        local maxv = tonumber(parts[4])
        muState.serverLevel = lvl or muState.serverLevel
        if UpdateXPBar then UpdateXPBar(lvl, cur, maxv) end
    end

    if leftFrame:IsShown() then
        RefreshPanel()
    end
end

-------------------------------------------------------------------------------
-- Event + binding wiring
--
-- The server sends addon data via SMSG_MESSAGECHAT with CHAT_MSG_WHISPER +
-- LANG_ADDON. Chat frame *filters* (ChatFrame_AddMessageEventFilter) only run
-- when the chat frame attempts to render a message - LANG_ADDON whispers may
-- get discarded before that, so filters can miss them. Instead, register the
-- real CHAT_MSG_WHISPER event and inspect the language argument directly.
-------------------------------------------------------------------------------

local function IsAddonPayload(msg)
    if not msg then return false end
    return msg:find("^SET_STATPOINTS")
        or msg:find("^SET_STATS")
        or msg:find("^SET_EXTRA")
        or msg:find("^SET_GEAR_RATES")
        or msg:find("^SET_SPEC")
        or msg:find("^SET_RATE2")
        or msg:find("^SET_LEVEL")
        or msg:find("^SET_COMBAT")
        or msg:find("^SET_ITEM_REQS")
        or msg:find("^SET_ITEM_BONUSES")
        or msg:find("^SET_ITEM_OPTS")
        or msg:find("^WARP_")
        or msg:find("^SET_XP")
end

-- Display filter: hide our payloads from the chat window if WoW does try to
-- render them. Returning true suppresses the line.
local function ChatHideFilter(self, event, msg, sender, lang, ...)
    if IsAddonPayload(msg) then
        return true
    end
    return false
end
-- IMPORTANT: Do NOT filter CHAT_MSG_WHISPER — in WoW 3.3.5 ChatFrame_AddMessageEventFilter
-- runs before OnEvent, so filtering whispers would block our SET_ITEM_REQS handler entirely.
ChatFrame_AddMessageEventFilter("CHAT_MSG_WHISPER_INFORM", ChatHideFilter)
ChatFrame_AddMessageEventFilter("CHAT_MSG_ADDON",          ChatHideFilter)

-- Actual processing via real events
-- ── MU death UI ──────────────────────────────────────────────────────────
-- The server auto-revives the player at a safe town ~1s after death, so the
-- native "release spirit" popup is pointless and just flickers. Hide it and
-- show our own message instead. NOTE: if the server-side auto-revive is ever
-- turned off, remove this block or there will be no way to release.
hooksecurefunc("StaticPopup_Show", function(which)
    if which == "DEATH" then
        StaticPopup_Hide("DEATH")
    end
end)
local muDeath = CreateFrame("Frame")
muDeath:RegisterEvent("PLAYER_DEAD")
muDeath:SetScript("OnEvent", function()
    StaticPopup_Hide("DEATH")
    UIErrorsFrame:AddMessage("You died - respawning in a safe zone", 1.0, 0.3, 0.3)
end)

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("CHAT_MSG_WHISPER")
events:RegisterEvent("CHAT_MSG_WHISPER_INFORM")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("UNIT_STATS")
events:RegisterEvent("UNIT_DAMAGE")
events:RegisterEvent("UNIT_INVENTORY_CHANGED")
events:SetScript("OnEvent", function(self, event, arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8, arg9)
    if event == "PLAYER_LOGIN" then
        SetBinding("C", nil)
        SetBindingClick("C", "MUStatsBindBtn")
        SaveBindings(GetCurrentBindingSet())
        -- Install item tooltip hooks (server data arrives after PLAYER_ENTERING_WORLD)
        HookTooltips()
        -- Restore persistent settings (MU_DEBUG) so we don't have to flip it
        -- on after every /console reloadui.
        MUStatsDB = MUStatsDB or {}
        if MUStatsDB.debug then MU_DEBUG = true end
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD700[MUStats]|r Loaded. Press C or type /mu" ..
            (MU_DEBUG and "  |cff8888FF(debug ON)|r" or ""))

    elseif event == "PLAYER_ENTERING_WORLD" then
        -- Ask server to push current stats via the .musync command we added.
        -- This guarantees fresh data after the addon's event handlers are wired,
        -- in case the server's first SyncPlayerData() fired before the addon
        -- could listen for it.
        RunSlashCommand(".musync")

    elseif event == "CHAT_MSG_WHISPER"
        or event == "CHAT_MSG_WHISPER_INFORM"
        or event == "CHAT_MSG_ADDON" then
        -- arg1=msg, arg2=sender ... we just check the payload format.
        local msg = arg1
        if IsAddonPayload(msg) then
            HandleAddonMessage(msg, arg2)
        end

    elseif event == "UNIT_STATS" or event == "UNIT_DAMAGE" or event == "UNIT_INVENTORY_CHANGED" then
        if leftFrame:IsShown() then RefreshPanel() end
    end
end)

-- Invisible click button bound to C
local btn = CreateFrame("Button", "MUStatsBindBtn", UIParent, "SecureActionButtonTemplate")
btn:Hide()
btn:SetScript("OnClick", function() ToggleBoth() end)

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------
SLASH_MUSTATS1 = "/mu"
SLASH_MUSTATS2 = "/mustats"
SlashCmdList["MUSTATS"] = function(arg)
    if arg == "debug" then
        MU_DEBUG = not MU_DEBUG
        MUStatsDB = MUStatsDB or {}
        MUStatsDB.debug = MU_DEBUG
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD700[MUStats]|r debug = " .. tostring(MU_DEBUG))
        return
    end
    if arg == "sync" then
        RunSlashCommand(".musync")
        return
    end
    if arg == "opts" then
        -- Diagnostic: dump current itemOpts table so we can see what the
        -- server actually pushed via SET_ITEM_OPTS. Useful for debugging
        -- "upgrade level not showing on tooltip" — if the relevant key
        -- isn't here, the server didn't send it (or sent it under a
        -- different key than the tooltip lookup expects).
        local count = 0
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD700[MUStats]|r itemOpts dump:")
        for k, v in pairs(itemOpts) do
            count = count + 1
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "  %s = upgrade:%d luck:%d skill:%d exc:%d life:%d",
                tostring(k),
                v.upgrade or 0, v.luck or 0, v.skill or 0,
                v.exc or 0, v.life or 0))
        end
        if count == 0 then
            DEFAULT_CHAT_FRAME:AddMessage("  (empty — server hasn't pushed any item opts)")
        else
            DEFAULT_CHAT_FRAME:AddMessage("  total: " .. count .. " entries")
        end
        return
    end
    if arg == "reqs" then
        -- Diagnostic: dump itemReqs (per-entry server-pushed requirement data).
        local count = 0
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD700[MUStats]|r itemReqs dump:")
        for entry, r in pairs(itemReqs) do
            count = count + 1
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "  %d = str:%d agi:%d sta:%d eng:%d cmd:%d mask:%d def:%d dmg:%d-%d  exc[str:%d agi:%d sta:%d eng:%d cmd:%d]",
                entry,
                r[1]  or 0, r[2]  or 0, r[3]  or 0, r[4]  or 0,
                r[5]  or 0, r[6]  or 0, r[7]  or 0, r[8]  or 0, r[9]  or 0,
                r[10] or 0, r[11] or 0, r[12] or 0, r[13] or 0, r[14] or 0))
        end
        if count == 0 then
            DEFAULT_CHAT_FRAME:AddMessage("  (empty)")
        else
            DEFAULT_CHAT_FRAME:AddMessage("  total: " .. count .. " entries")
        end
        return
    end
    if arg == "status" then
        -- Diagnostic: list every addon-message type ever received this session
        -- and how many times. If a type is missing, the server hasn't sent it.
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD700[MUStats]|r message recv counts:")
        local any = false
        -- Sort for stable readout
        local keys = {}
        for k in pairs(recvCounts) do table.insert(keys, k) end
        table.sort(keys)
        for _, k in ipairs(keys) do
            any = true
            DEFAULT_CHAT_FRAME:AddMessage(string.format("  %s : %d", k, recvCounts[k]))
        end
        if not any then
            DEFAULT_CHAT_FRAME:AddMessage("  (no addon messages received this session)")
        end
        return
    end
    ToggleBoth()
end

-------------------------------------------------------------------------------
-- WARP COMMAND WINDOW + minimap button
-- Data arrives from the server via WARP_BEGIN / WARP_DEST / WARP_END (handled
-- in HandleAddonMessage). Rows that the player can't use (level/gold) are
-- colored so the requirement is obvious; the server re-validates on click.
-------------------------------------------------------------------------------
do
    local WARP_W, WARP_ROW_H = 320, 22
    local TOP_PAD, BOT_PAD = 64, 44  -- space for header / close button

    local warpFrame = CreateFrame("Frame", "MUWarpFrame", UIParent)
    warpFrame:SetWidth(WARP_W)
    warpFrame:SetHeight(160)
    warpFrame:SetFrameStrata("DIALOG")
    warpFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    warpFrame:SetBackdrop({
        bgFile   = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 },
    })
    warpFrame:SetMovable(true)
    warpFrame:EnableMouse(true)
    warpFrame:RegisterForDrag("LeftButton")
    warpFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    warpFrame:SetScript("OnDragStop",  function(self) self:StopMovingOrSizing() end)
    warpFrame:Hide()

    local title = warpFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", warpFrame, "TOP", 0, -16)
    title:SetText("Warp Command Window")
    title:SetTextColor(1, 0.82, 0)

    local hMap = warpFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hMap:SetPoint("TOPLEFT", warpFrame, "TOPLEFT", 24, -44)
    hMap:SetText("Zones"); hMap:SetTextColor(0.6, 0.8, 1)
    local hLvl = warpFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hLvl:SetPoint("TOP", warpFrame, "TOP", 30, -44)
    hLvl:SetText("Min. Level"); hLvl:SetTextColor(0.6, 0.8, 1)
    local hCost = warpFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hCost:SetPoint("TOPRIGHT", warpFrame, "TOPRIGHT", -24, -44)
    hCost:SetText("Gold"); hCost:SetTextColor(0.6, 0.8, 1)

    local closeBtn = CreateFrame("Button", nil, warpFrame, "UIPanelButtonTemplate")
    closeBtn:SetText("Close")
    closeBtn:SetWidth(WARP_W - 48); closeBtn:SetHeight(22)
    closeBtn:SetPoint("BOTTOM", warpFrame, "BOTTOM", 0, 16)
    closeBtn:SetScript("OnClick", function() warpFrame:Hide() end)

    warpFrame.rows = {}
    local function GetRow(i)
        local r = warpFrame.rows[i]
        if not r then
            r = CreateFrame("Button", nil, warpFrame)
            r:SetHeight(WARP_ROW_H)
            r:SetPoint("TOPLEFT",  warpFrame, "TOPLEFT",  16, -TOP_PAD - (i-1)*WARP_ROW_H)
            r:SetPoint("TOPRIGHT", warpFrame, "TOPRIGHT", -16, -TOP_PAD - (i-1)*WARP_ROW_H)
            local hl = r:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
            hl:SetBlendMode("ADD"); hl:SetAlpha(0.4)
            r.fsName = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            r.fsName:SetPoint("LEFT", r, "LEFT", 8, 0); r.fsName:SetJustifyH("LEFT")
            r.fsLvl = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            r.fsLvl:SetPoint("CENTER", r, "CENTER", 30, 0)
            r.fsCost = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            r.fsCost:SetPoint("RIGHT", r, "RIGHT", -8, 0); r.fsCost:SetJustifyH("RIGHT")
            r:SetScript("OnClick", function(self)
                if UnitLevel("player") < self.minLevel then
                    DEFAULT_CHAT_FRAME:AddMessage("|cffFF0000[Warp]|r You don't meet the level requirement.")
                    return
                end
                RunSlashCommand(".muwarp " .. self.destId)
                warpFrame:Hide()
            end)
            warpFrame.rows[i] = r
        end
        return r
    end

    -- assign to the forward-declared upvalue (NOT a new local)
    WarpRender = function()
        local plvl  = UnitLevel("player")
        local money = GetMoney()  -- copper
        for _, r in ipairs(warpFrame.rows) do r:Hide() end
        for i, d in ipairs(warpRows) do
            local r = GetRow(i)
            r.destId   = d.id
            r.minLevel = d.minLevel
            r.fsName:SetText(d.name)
            r.fsLvl:SetText(d.minLevel)
            r.fsCost:SetText(d.cost)
            local canLvl  = plvl >= d.minLevel
            local canGold = money >= d.cost * 10000
            if not canLvl then
                r.fsName:SetTextColor(1, 0.3, 0.3)
                r.fsLvl:SetTextColor(1, 0.3, 0.3)
                r.fsCost:SetTextColor(1, 0.3, 0.3)
            else
                r.fsName:SetTextColor(1, 1, 1)
                r.fsLvl:SetTextColor(0.8, 0.8, 0.8)
                r.fsCost:SetTextColor(canGold and 1 or 1, canGold and 0.84 or 0.4, canGold and 0 or 0.4)
            end
            r:Show()
        end
        local n = #warpRows
        warpFrame:SetHeight(TOP_PAD + n * WARP_ROW_H + BOT_PAD)
    end

    ShowWarpWindow = function()
        RunSlashCommand(".muwarplist")  -- ask server for a fresh, faction-filtered list
        warpFrame:Show()
    end

    -- Minimap button (compass icon) -------------------------------------------
    local mb = CreateFrame("Button", "MUWarpMinimapButton", Minimap)
    mb:SetWidth(32); mb:SetHeight(32)
    mb:SetFrameStrata("MEDIUM"); mb:SetFrameLevel(8)
    mb:RegisterForClicks("LeftButtonUp")
    mb:RegisterForDrag("LeftButton")

    local icon = mb:CreateTexture(nil, "BACKGROUND")
    icon:SetTexture("Interface\\Icons\\Spell_Arcane_PortalStormwind")
    icon:SetWidth(20); icon:SetHeight(20)
    icon:SetPoint("CENTER", 0, 0)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    local ring = mb:CreateTexture(nil, "OVERLAY")
    ring:SetWidth(54); ring:SetHeight(54)
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    ring:SetPoint("TOPLEFT", 0, 0)

    local radius = 80
    local function PlaceAtAngle(a)
        mb:ClearAllPoints()
        mb:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * radius, math.sin(a) * radius)
    end
    PlaceAtAngle(2.2)  -- default: upper-left of the minimap ring

    local function DragUpdate()
        local mx, my = Minimap:GetCenter()
        local scale  = Minimap:GetEffectiveScale()
        local cx, cy = GetCursorPosition()
        cx, cy = cx / scale, cy / scale
        PlaceAtAngle(math.atan2(cy - my, cx - mx))
    end
    mb:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", DragUpdate) end)
    mb:SetScript("OnDragStop",  function(self) self:SetScript("OnUpdate", nil) end)
    mb:SetScript("OnClick", function() ShowWarpWindow() end)
    mb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Warp Command")
        GameTooltip:AddLine("Click to open the warp menu.", 1, 1, 1)
        GameTooltip:Show()
    end)
    mb:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-------------------------------------------------------------------------------
-- CUSTOM XP BAR (for level cap > client max — Blizzard's bar hides past its
-- internal max-level table). Fed by SET_XP:level:cur:max from the server.
-------------------------------------------------------------------------------
do
    -- Custom MU-style experience bar. Blizzard's MainMenuExpBar hides past the
    -- client's internal max level, so we draw our own and feed it via
    -- SET_XP:level:cur:max from the server.
    if MainMenuExpBar then
        MainMenuExpBar:HookScript("OnShow", function(self) self:Hide() end)
        MainMenuExpBar:Hide()
    end

    -- Match the default bar's footprint; fall back if the client reports 0
    -- before first layout.
    local defW = (MainMenuExpBar and MainMenuExpBar:GetWidth())  or 0
    local defH = (MainMenuExpBar and MainMenuExpBar:GetHeight()) or 0
    if not defW or defW < 50 then defW = 540 end
    if not defH or defH < 6  then defH = 13  end

    local SEGMENTS    = 10  -- MU divides the bar into cells; 10% each.
    local BAR_Y_OFFSET = -8 -- vertical nudge vs MainMenuBar top; more negative
                            -- = lower (closer to / overlapping the action bar).

    local holder = CreateFrame("Frame", "MUXPBarHolder", UIParent)
    holder:SetWidth(defW + 8); holder:SetHeight(defH + 8)
    -- MEDIUM (not HIGH) so class stance/shapeshift buttons can be drawn on top
    -- of the bar; still above the LOW MainMenuBar art so it stays visible.
    holder:SetFrameStrata("MEDIUM")
    holder:SetFrameLevel(10)
    if MainMenuBar then
        holder:SetPoint("BOTTOM", MainMenuBar, "TOP", 0, BAR_Y_OFFSET)
    else
        holder:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 60)
    end
    holder:SetBackdrop({
        bgFile   = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    holder:SetBackdropColor(0, 0, 0, 0.85)
    holder:SetBackdropBorderColor(0.45, 0.30, 0.08, 1)  -- warm bronze frame
    holder:Hide()

    local bar = CreateFrame("StatusBar", "MUXPBar", holder)
    bar:SetPoint("TOPLEFT", holder, "TOPLEFT", 4, -4)
    bar:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -4, 4)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)

    -- MU amber fill with a vertical gloss (bright top, darker bottom).
    local fill = bar:GetStatusBarTexture()
    local function ApplyFillGradient()
        if fill.SetGradientAlpha then
            fill:SetGradientAlpha("VERTICAL",
                0.78, 0.30, 0.02, 1,   -- bottom (darker amber)
                1.00, 0.70, 0.18, 1)   -- top (bright amber)
        else
            bar:SetStatusBarColor(1.0, 0.55, 0.10)
        end
    end
    ApplyFillGradient()

    -- Dark recessed trough behind the fill.
    local trough = bar:CreateTexture(nil, "BACKGROUND")
    trough:SetAllPoints()
    trough:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
    trough:SetVertexColor(0.10, 0.05, 0.02, 0.95)

    -- Glossy highlight strip along the top edge.
    local gloss = bar:CreateTexture(nil, "OVERLAY")
    gloss:SetTexture("Interface\\Buttons\\WHITE8X8")
    gloss:SetPoint("TOPLEFT",  bar, "TOPLEFT",  0, 0)
    gloss:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
    gloss:SetHeight(math.max(1, math.floor(defH * 0.30)))
    gloss:SetVertexColor(1, 0.92, 0.6, 0.25)

    -- Segment dividers: SEGMENTS-1 thin dark lines = SEGMENTS equal cells,
    -- like the real MU experience bar.
    for i = 1, SEGMENTS - 1 do
        local div = bar:CreateTexture(nil, "OVERLAY")
        div:SetTexture("Interface\\Buttons\\WHITE8X8")
        div:SetVertexColor(0, 0, 0, 0.55)
        div:SetWidth(1)
        div:SetPoint("TOP",    bar, "TOP",    0, 0)
        div:SetPoint("BOTTOM", bar, "BOTTOM", 0, 0)
        div:SetPoint("LEFT",   bar, "LEFT", defW * (i / SEGMENTS), 0)
    end

    local text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER", 0, 0)
    text:SetTextColor(1, 1, 1)
    text:SetShadowColor(0, 0, 0, 1)
    text:SetShadowOffset(1, -1)

    -- assign to the forward-declared upvalue
    UpdateXPBar = function(level, cur, maxv)
        if maxv and maxv > 0 and cur then
            bar:SetMinMaxValues(0, maxv)
            bar:SetValue(cur)
            ApplyFillGradient()  -- re-assert after the value change
            -- Pure-MU display: just current / max, centered.
            text:SetText(cur .. " / " .. maxv)
            holder:Show()
        else
            holder:Hide()  -- max level / no next-level XP
        end
    end

    holder:EnableMouse(false)

    -- Draw class stance/shapeshift buttons ON TOP of the XP bar. The XP holder
    -- sits at MEDIUM; bumping the stance bar to HIGH keeps stance buttons (and
    -- any future tanking/utility stances) clickable and visible over the bar.
    -- Add other frames here ("and such") the same way if needed.
    if ShapeshiftBarFrame then
        ShapeshiftBarFrame:SetFrameStrata("HIGH")
    end
end
