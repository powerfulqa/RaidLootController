-- RLC_UI.lua
-- The window, its shared widgets, the Loot and Raid pages, the next-step
-- glow that ties them together, and the minimap button. The other tabs are
-- in RLC_UI_*.lua. Plain frames from stock templates, redrawn from state on every
-- NS.Refresh(); nothing here changes state except through NS.Act.
local _, NS = ...
local Rules = NS.Rules
local Loot = NS.Loot

local W, H = 720, 518 -- 18 px taller than the pages need: the Next box
local ROW = 22

local STATE_TEXT = {
    pending = "|cff999999Waiting|r",
    interest = "|cffffd100Open for interest|r",
    rolling = "|cff00ff00Rolling|r",
    done = "Won",
    cancelled = "|cff999999Removed|r",
}
local MODE_TEXT = {
    normal = "for players without an item",
    open = "open to everyone",
    reserve = "wishlists first",
}
local HOW_TEXT = { roll = "roll", open = "open roll", reserve = "wishlist", manual = "given" }
local PHASE_TEXT = {
    reserve = "|cff66ccffWishlists open|r",
    live = "|cff00ff00Raid in progress|r",
    ended = "|cff999999Ended|r",
}

-- ---- widgets -------------------------------------------------------------------

local function Button(parent, text, w, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

-- What a button does, shown when the mouse is over it: its label as the
-- title, then `text`. Shown on a greyed-out button too, which is when a
-- player most wants to know.
-- text: a string, or a function for a button whose job follows the state.
local flyout -- the one menu (showFlyout, made below): no tooltip over its button while open
local function Tip(button, text)
    button:SetMotionScriptsWhileDisabled(true)
    button:SetScript("OnEnter", function(self)
        if flyout and flyout:IsShown() and flyout.owner == self then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        -- A tick box keeps its label in .Text, not on the button itself.
        GameTooltip:AddLine(self:GetText() or (self.Text and self.Text:GetText()) or "")
        GameTooltip:AddLine((type(text) == "function" and text() or text) or "", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
end

local AddGlow, ResizeGrip = NS.Kit.AddGlow, NS.Kit.ResizeGrip

-- ---- what the host would allow ----------------------------------------------------
-- The buttons and the breadcrumb glow follow the host's own rules (Rules.Intent),
-- so a greyed button would be refused and a glowing one is not.

-- When this client saw each item go up (interest or rolling), in server
-- time: the host times the same waits from its own copy, which is never
-- later than ours, so our waits are a little longer, never shorter.
-- up: since it went up in this mode; at: since its roll last opened.
local upSeen = {} -- session id .. "\t" .. key -> { mode, up, sig, at, n }
local function trackUp(S)
    if not S then
        return
    end
    local now = GetServerTime()
    for key, item in pairs(S.items) do
        local k = S.id .. "\t" .. key
        if item.state == "interest" or item.state == "rolling" then
            local e = upSeen[k]
            if not e or e.mode ~= item.mode then
                e = { mode = item.mode, up = now }
                upSeen[k] = e
            end
            local n = 0
            for _ in pairs(item.rolls) do
                n = n + 1
            end
            -- A call, a tie or wiped rolls (a boss pull) opens the roll again.
            local sig = item.state .. "/" .. Rules.SetToCSV(item.restrict)
            if e.sig ~= sig or n < (e.n or 0) then
                e.sig, e.at = sig, now
            end
            e.n = n
        else
            upSeen[k] = nil
        end
    end
end
-- Seconds since the item went up, and since its roll last opened.
local function upFor(S, item)
    local e = upSeen[S.id .. "\t" .. item.key]
    local now = GetServerTime()
    return e and now - e.up or 0, e and now - e.at or 0
end

-- Redraw once a wait runs out, so a greyed button lights up on time.
local laterTimer, laterAt
local function later(wait)
    if not wait or wait <= 0 then
        return
    end
    local at = GetTime() + wait
    if laterTimer and laterAt > GetTime() and laterAt <= at then
        return -- an earlier redraw is already due
    end
    if laterTimer then
        laterTimer:Cancel()
    end
    laterAt = at
    laterTimer = C_Timer.NewTimer(wait, function()
        laterTimer = nil
        NS.Refresh()
    end)
end

local function inFight()
    return C_InstanceEncounter.IsEncounterInProgress() == true
end

-- Whether a player still here and allowed asked for the item.
-- Someone who may roll wants it; second: a regular does (regulars roll
-- first, and the host waits for the others to ask).
local function anyWanter(S, item)
    local any, dry = false, false
    for name in pairs(item.wants) do
        local c = NS.ClassOf(name)
        if c and Rules.Eligible(S, item, name, c) then
            any = true
            dry = dry or (S.dry ~= nil and S.dry[name] == true)
        end
    end
    return any, dry
end

-- Call roll: whether the host takes it now, and seconds until it is worth
-- a glow (everyone has had the interest wait to ask).
local function callState(S, item)
    if item.state ~= "interest" or inFight() then
        return false
    end
    if item.mode == "reserve" then
        return true, 0
    end
    local wait = math.max(0, Rules.InterestWait(S) + 1 - upFor(S, item))
    local any, dry = anyWanter(S, item)
    return wait == 0 or item.mode ~= "normal" or (any and not dry), wait
end

-- Close roll: whether the host takes it now, and seconds until it is worth
-- a glow. The same test as the host's CLOSE: the minimum roll time passed,
-- or the roll is limited to named players and all of them rolled.
local function closeState(S, item)
    if item.state ~= "rolling" then
        return false
    end
    local all, rolled = item.restrict ~= nil and next(item.restrict) ~= nil, false
    for name in pairs(item.restrict or {}) do
        local c = NS.ClassOf(name)
        if c and Rules.Eligible(S, item, name, c) and not item.rolls[name] then
            all = false
        end
    end
    for name in pairs(item.rolls) do
        local c = NS.ClassOf(name)
        rolled = rolled
            or (
                c ~= nil
                and Rules.Eligible(S, item, name, c)
                and (item.mode ~= "reserve" or Rules.Wished(S, name, item.itemID))
            )
    end
    local _, open = upFor(S, item)
    local wait = math.max(0, Rules.RollWait(S) + 1 - open)
    -- Nobody rolled: a roll limited to some players (regulars, reservers,
    -- a tie) widens after the wait, as the host's CLOSE does.
    local limited = item.restrict ~= nil and next(item.restrict) ~= nil
    local ok = (rolled or limited) and (all or wait == 0)
    return ok, all and 0 or wait
end

-- Open to all: refused while a reserver is here, a player without an item
-- it suits wants it, or before the interest wait.
local function openOK(S, item)
    if (item.state ~= "interest" and item.state ~= "rolling") or item.mode == "open" then
        return false
    end
    if item.mode == "reserve" then
        for name in pairs(item.restrict or {}) do
            if NS.ClassOf(name) then
                return false
            end
        end
    elseif item.mode == "normal" then
        local view = { classMask = item.classMask, mode = "normal", specs = item.specs }
        for name in pairs(item.wants) do
            local c = NS.ClassOf(name)
            if c and not S.locks[name] and Rules.Suits(S, view, name, c) then
                return false
            end
        end
    end
    return upFor(S, item) >= Rules.InterestWait(S) + 1
end

-- Whether a roll is open: locks, specs and Who can roll wait until it closes.
local function rollOpen(S)
    local cur = S and S.active and S.items[S.active]
    return cur ~= nil and cur.state == "rolling"
end

-- I want this needs a loot spec on record for spec-limited items.
local function needSpec(S, item, me)
    return item.specs ~= nil and not item.restrict and item.mode ~= "open" and not S.specs[me]
end

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- A one-line input box with a grey hint while it is empty. onChange(box)
-- runs after every change. Escape empties it.
local function InputBox(parent, w, hintText, onChange)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(w, 20)
    box:SetAutoFocus(false)
    box.hint = Text(box, "GameFontDisableSmall")
    box.hint:SetPoint("LEFT", 2, 0)
    box.hint:SetText(hintText)
    box:SetScript("OnTextChanged", function(self)
        self.hint:SetShown(self:GetText() == "")
        if onChange then
            onChange(self)
        end
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    return box
end

local function ItemTooltip(owner, itemString)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetHyperlink(itemString)
    GameTooltip:Show()
    -- Shift (or "always compare") shows the game's own side by side: the
    -- tooltip does it itself, and calling it from here would only taint it.
end

-- Bumped whenever the game loads an item: lists that skip a rebuild must
-- still redraw once names and links arrive.
local itemInfoGen = 0

-- The dark list-box and flyout backdrop.
local BACKDROP = {
    bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true,
    tileSize = 16,
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
-- A solid fill under a popup's own backdrop: a UI skin's lighter panel
-- (DaylightUI) let the page show through the spec menu (seen 2026-12-22).
local function solidBacking(frame)
    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    bg:SetPoint("TOPLEFT", 3, -3)
    bg:SetPoint("BOTTOMRIGHT", -3, 3)
    bg:SetColorTexture(0, 0, 0, 0.9)
end

-- Lowest item level among a worn value ("item:1,item:2"), or nil. Kept per
-- worn value once every item in it is known: the people list redraws on
-- every roll.
local wornLevels = {}
local function wornLevel(worn)
    if not worn then
        return nil
    end
    if wornLevels[worn] then
        return wornLevels[worn]
    end
    local low, known = nil, true
    for s in worn:gmatch("[^,]+") do
        local lvl = C_Item.GetDetailedItemLevelInfo(s)
        if not lvl then
            known = false
        elseif not low or lvl < low then
            low = lvl
        end
    end
    if known then
        wornLevels[worn] = low
    end
    return low
end

-- Tooltip for a player who wants an item: what they wear in that slot and
-- the raw stat change the new item would bring. No weights: officers judge.
local function WornTooltip(owner, name, item)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(NS.ColorName(name))
    local worn = item.worn and item.worn[name]
    if not worn then
        GameTooltip:AddLine("No gear info: no addon, nothing in that slot, or not asked yet.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
        return
    end
    local _, newLink = C_Item.GetItemInfo(item.itemString)
    for s in worn:gmatch("[^,]+") do
        local _, link = C_Item.GetItemInfo(s)
        local lvl = C_Item.GetDetailedItemLevelInfo(s)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Wears " .. (link or NS.LinkOf(s)) .. (lvl and (" (ilvl " .. lvl .. ")") or ""))
        if not (newLink and link) then
            GameTooltip:AddLine("Stats loading, hover again.", 0.6, 0.6, 0.6)
        else
            local delta = C_Item.GetItemStatDelta(newLink, link) or {}
            local keys = {}
            for k, v in pairs(delta) do
                if v ~= 0 then
                    keys[#keys + 1] = k
                end
            end
            table.sort(keys)
            for _, k in ipairs(keys) do
                local v = delta[k]
                local text = (v == math.floor(v) and string.format("%+d", v) or string.format("%+.1f", v))
                    .. " "
                    .. (_G[k] or k)
                GameTooltip:AddLine(text, v > 0 and 0.1 or 1, v > 0 and 1 or 0.3, v > 0 and 0.1 or 0.3)
            end
            if #keys == 0 then
                GameTooltip:AddLine("No stat change.", 0.6, 0.6, 0.6)
            end
        end
    end
    GameTooltip:Show()
end

-- Scrolling list of clickable rows. `cols` is a list of column widths; an
-- optional icon goes before the first column.
-- `headers` (optional) labels the columns, in a row just above the list.
local function List(parent, w, h, cols, withIcon, onClick, headers)
    local sf = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    sf.scrollBarHideable = true -- the template hides the bar while the rows fit
    sf:SetSize(w - 24, h)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(w - 24, 1)
    sf:SetScrollChild(child)
    -- WoWClearance's list box: dark tooltip fill, bronze edge, column
    -- labels inside the top of the box, room for the scroll bar on the right.
    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    box:SetPoint("TOPLEFT", sf, "TOPLEFT", -6, headers and 18 or 6)
    box:SetPoint("BOTTOMRIGHT", sf, "BOTTOMRIGHT", 26, -6)
    box:SetFrameLevel(math.max(0, sf:GetFrameLevel() - 1))
    box:SetBackdrop(BACKDROP)
    box:SetBackdropColor(0, 0, 0, 0.6)
    box:SetBackdropBorderColor(0.4, 0.35, 0.25, 1)

    local rows = {}
    local list = { frame = sf, headers = {}, box = box } -- box: the edge, hidden with the list by a page that hides it

    -- Column widths are minimums. A list stretched by its anchors (a
    -- resized window) shares the extra width out in proportion.
    local widths, base = { unpack(cols) }, 0
    for _, cw in ipairs(cols) do
        base = base + cw
    end
    local function layout(r) -- a row, or nil for the header row
        local x = withIcon and (ROW + 4) or 2
        for c, cw in ipairs(widths) do
            local cell = r and r.cols[c] or not r and list.headers[c]
            if cell then
                cell:SetWidth(cw)
                if r then
                    cell:SetPoint("LEFT", x, 0)
                else
                    cell:SetPoint("BOTTOMLEFT", sf, "TOPLEFT", x, 2)
                end
            end
            x = x + cw + 4
        end
    end
    sf:SetScript("OnSizeChanged", function(_, width)
        child:SetWidth(width)
        local k = math.max(1, (base + width - (w - 24)) / base)
        for c, cw in ipairs(cols) do
            widths[c] = math.floor(cw * k)
        end
        layout()
        for _, r in ipairs(rows) do
            layout(r)
        end
    end)

    -- Column labels. They become sort buttons once the caller sorts with
    -- list:Sort; click once to sort, again to reverse.
    if headers then
        for c in ipairs(cols) do
            if headers[c] and headers[c] ~= "" then
                local hdr = CreateFrame("Button", nil, sf)
                hdr:SetHeight(16) -- the click target, inside the box's 18 px header strip
                hdr:EnableMouse(false)
                hdr.text = hdr:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                hdr.text:SetPoint("LEFT")
                hdr.text:SetText(headers[c])
                hdr.arrow = hdr:CreateTexture(nil, "OVERLAY")
                hdr.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
                hdr.arrow:SetSize(9, 8)
                hdr.arrow:SetPoint("LEFT", hdr.text, "RIGHT", 3, 0)
                hdr.arrow:Hide()
                hdr:SetScript("OnClick", function()
                    if list.sortCol == c then
                        list.desc = not list.effDesc
                    else
                        list.sortCol, list.desc = c, nil
                    end
                    NS.Refresh()
                end)
                list.headers[c] = hdr
            end
        end
        layout()
    end

    -- Reorder `arr` in place by the clicked column. keys[c](entry) gives a
    -- number or a string for column c; columns without a key don't sort.
    -- First click: numbers high to low, text A to Z. Ties keep the order the
    -- caller built, so the default order is the tie-breaker.
    function list:Sort(arr, keys)
        for c, hdr in pairs(self.headers) do
            hdr:EnableMouse(keys[c] ~= nil)
            hdr.arrow:SetShown(c == self.sortCol and keys[c] ~= nil)
        end
        local key = self.sortCol and keys[self.sortCol]
        if not key then
            return
        end
        local vals, pos = {}, {}
        for i, e in ipairs(arr) do
            local v = key(e)
            if type(v) == "string" then
                v = v:lower()
            end
            vals[e], pos[e] = v, i
        end
        local sample = vals[arr[1]]
        local desc = self.desc
        if desc == nil then
            desc = type(sample) == "number"
        end
        self.effDesc = desc
        table.sort(arr, function(a, b)
            local va, vb = vals[a], vals[b]
            if va == vb or type(va) ~= type(vb) then
                return pos[a] < pos[b]
            end
            if desc then
                return va > vb
            end
            return va < vb
        end)
        -- Blizzard's sort arrow points up; flipped for high to low.
        if desc then
            self.headers[self.sortCol].arrow:SetTexCoord(0, 0.5625, 1, 0)
        else
            self.headers[self.sortCol].arrow:SetTexCoord(0, 0.5625, 0, 1)
        end
    end
    local function build(i)
        local r = CreateFrame("Button", nil, child)
        r:SetHeight(ROW)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        r:SetPoint("RIGHT", child, "RIGHT")
        r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        r.sel = r:CreateTexture(nil, "BACKGROUND")
        r.sel:SetAllPoints()
        r.sel:SetColorTexture(1, 0.82, 0, 0.18)
        if withIcon then
            r.icon = r:CreateTexture(nil, "ARTWORK")
            r.icon:SetSize(ROW - 2, ROW - 2)
            r.icon:SetPoint("LEFT", 2, 0)
        end
        r.cols = {}
        for c in ipairs(cols) do
            r.cols[c] = Text(r)
        end
        layout(r)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        r:SetScript("OnClick", function(self, button)
            if button == "RightButton" then
                if list.onRightClick then
                    list.onRightClick(self.data)
                end
            elseif onClick then
                onClick(self.data)
            end
        end)
        r:SetScript("OnEnter", function(self)
            if list.onEnter then
                list.onEnter(self, self.data)
            end
        end)
        r:SetScript("OnLeave", GameTooltip_Hide)
        return r
    end
    -- fill(row, i) sets row.data, row.icon and row.cols, and returns true
    -- when the row is the selected one.
    function list:Set(n, fill)
        for i = 1, n do
            local r = rows[i] or build(i)
            rows[i] = r
            r.sel:SetShown(fill(r, i) == true)
            r:Show()
        end
        for i = n + 1, #rows do
            rows[i]:Hide()
        end
        child:SetHeight(math.max(1, n * ROW))
        -- The template only hides its bar when the scroll range CHANGES, so a
        -- list that always fits would keep showing it. Decide here too.
        sf.ScrollBar:SetShown(n * ROW > sf:GetHeight())
    end
    return list
end

-- ---- window ----------------------------------------------------------------------

local f = CreateFrame("Frame", "RaidLootControllerFrame", UIParent, "ButtonFrameTemplate")
f:SetSize(W, H)
f:SetPoint("CENTER")
f:SetFrameStrata("HIGH")
f:SetToplevel(true)
f:SetMovable(true)
f:SetResizable(true)
f:SetResizeBounds(W, H) -- every page is laid out for this size or bigger
f:SetDontSavePosition(true) -- the layout cache must not fight saveWindow
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetClampedToScreen(true)

-- Size and place, kept in the real saved table so /rlc demo keeps them too.
local POINTS = { TOPLEFT = 1, TOP = 1, TOPRIGHT = 1, LEFT = 1, CENTER = 1, RIGHT = 1 }
POINTS.BOTTOMLEFT, POINTS.BOTTOM, POINTS.BOTTOMRIGHT = 1, 1, 1
local function saveWindow()
    f:StopMovingOrSizing()
    local point, _, rel, x, y = f:GetPoint()
    if RaidLootControllerDB then
        RaidLootControllerDB.window = { w = f:GetWidth(), h = f:GetHeight(), point = point, rel = rel, x = x, y = y }
    end
end
local applyOpacity
local function restoreWindow()
    applyOpacity()
    local s = RaidLootControllerDB and RaidLootControllerDB.window
    if type(s) ~= "table" then
        return
    end
    local w, h = tonumber(s.w), tonumber(s.h)
    if w and h then
        f:SetSize(math.max(W, w), math.max(H, h))
    end
    if POINTS[s.point] and POINTS[s.rel] and tonumber(s.x) and tonumber(s.y) then
        f:ClearAllPoints()
        f:SetPoint(s.point, UIParent, s.rel, s.x, s.y)
    end
end

-- Background opacity, 20-100 (%), kept in the real saved table like the
-- size. Only the backdrop fades: text and buttons stay readable.
local OPACITY_MIN = 20
do
    local label = Text(f, "GameFontDisableSmall")
    label:SetPoint("BOTTOMLEFT", 16, 10)
    label:SetText("Opacity")
    local slider = CreateFrame("Slider", nil, f, "UISliderTemplate")
    slider:SetSize(100, 17)
    slider:SetPoint("LEFT", label, "RIGHT", 8, 0)
    slider:SetMinMaxValues(OPACITY_MIN, 100)
    slider:SetValueStep(5)
    slider:SetObeyStepOnDrag(true)
    -- A track of our own: a UI skin strips the template's, leaving the knob alone.
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(0.5, 0.5, 0.5, 0.5)
    track:SetHeight(3)
    track:SetPoint("LEFT", 4, 0)
    track:SetPoint("RIGHT", -4, 0)
    local value = Text(f, "GameFontDisableSmall")
    value:SetPoint("LEFT", slider, "RIGHT", 8, 0)
    local function opacity()
        local v = tonumber(RaidLootControllerDB and RaidLootControllerDB.opacity)
        return v and math.max(OPACITY_MIN, math.min(100, math.floor(v))) or 100
    end
    applyOpacity = function()
        local v = opacity()
        -- A skin addon hides the template art and draws its own background:
        -- DaylightUI's window shell (a frame inside ours, its fill `bg`).
        local dui = rawget(_G, "DaylightUI")
        local Style = type(dui) == "table" and dui.Style
        local shell = Style and Style.GetShell and Style.GetShell(f)
        for _, tex in pairs({ f.Bg, f.TopTileStreaks, f.Inset and f.Inset.Bg or nil, shell and shell.bg or nil }) do
            tex:SetAlpha(v / 100)
        end
        slider:SetValue(v)
        value:SetText(v .. "%")
    end
    function NS.SetOpacity(v)
        if RaidLootControllerDB then
            RaidLootControllerDB.opacity = v
        end
        applyOpacity()
    end
    slider:SetScript("OnValueChanged", function(_, v, userInput)
        if userInput then
            NS.SetOpacity(v)
        end
    end)
    slider:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Opacity: " .. opacity() .. "%")
        GameTooltip:AddLine("How see-through the window background is.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    slider:SetScript("OnLeave", GameTooltip_Hide)
end

local pages, tabs = {}, {}
-- Tab key -> whether this player sees that tab (NS.FullView, layoutTabs).
local shown, layoutTabs = {}, nil
local current = "raid" -- the first tab; an item going up switches to Loot
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", saveWindow)

ResizeGrip(f, saveWindow)
ButtonFrameTemplate_HidePortrait(f)
f:SetTitle("Raid Loot Controller")
f:Hide()
tinsert(UISpecialFrames, "RaidLootControllerFrame") -- Escape closes it

-- An item dropped anywhere on the window is added (officers).
f:SetScript("OnReceiveDrag", Loot.AddFromCursor)
f:SetScript("OnMouseUp", function()
    if GetCursorInfo() == "item" then
        Loot.AddFromCursor()
    end
end)

-- ---- copy window ------------------------------------------------------------------
-- Text to copy out of the game (a raid's results, a bug report). Opens
-- without keyboard focus so it can stay up while you play; clicking the
-- text selects all of it for one Ctrl+C. As in WoWClearance.

-- w, h: optional size; a single link needs far less than a report.
function NS.ShowCopy(title, text, w, h)
    NS.Kit.ShowCopy("RaidLootControllerCopy", title, text, w, h)
    -- Over the roll card (FULLSCREEN_DIALOG): the player just asked for it.
    local copy = _G.RaidLootControllerCopy
    if copy then
        copy:SetFrameStrata("FULLSCREEN_DIALOG")
        copy:Raise()
    end
end

-- Yes/No before anything that cannot be taken back. fn runs on Yes. Our
-- own box, not StaticPopup (Blizzard's table and state, a taint path). On
-- UIParent like the flyout, centred on the window: as the window's child it
-- took the window's strata (HIGH) and opened under the Import window
-- (DIALOG), seen in game 2026-12-19. Closing the window (Escape too) still
-- closes it as No.
-- With onType (a function, or true) it asks for a line of text instead:
-- OK / Cancel, fn(text) on OK, and onType(edit) after each typed change.
do
    -- Named for RLC_Daylight.lua, which dresses it like the flyout.
    local box = CreateFrame("Frame", "RaidLootControllerConfirm", UIParent, "BackdropTemplate")
    box:SetSize(360, 100)
    box:SetPoint("CENTER", f)
    box:SetFrameStrata("FULLSCREEN_DIALOG") -- over the Import window and the copy window
    box:SetToplevel(true)
    box:SetClampedToScreen(true)
    box:EnableMouse(true) -- clicks stop here, not on the page under it
    box:SetBackdrop(BACKDROP)
    box:SetBackdropColor(0, 0, 0, 0.95)
    solidBacking(box)
    box:Hide()
    local text = Text(box, "GameFontHighlight", "CENTER")
    text:SetPoint("TOPLEFT", 16, -16)
    text:SetPoint("TOPRIGHT", -16, -16)
    text:SetWordWrap(true)
    local edit = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
    edit:SetSize(240, 20)
    edit:SetPoint("BOTTOM", 0, 42)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(48)
    local onYes, onType
    local yes = Button(box, YES, 90, function()
        local fn = onYes
        onYes = nil
        local typed = edit:IsShown() and edit:GetText() or nil
        box:Hide()
        if fn then
            fn(typed)
        end
    end)
    edit:SetScript("OnEnterPressed", function()
        yes:Click()
    end)
    edit:SetScript("OnEscapePressed", function()
        box:Hide()
    end)
    edit:SetScript("OnTextChanged", function(self, userInput)
        if userInput and type(onType) == "function" then
            onType(self)
        end
    end)
    yes:SetPoint("BOTTOMRIGHT", box, "BOTTOM", -4, 12)
    local no = Button(box, NO, 90, function()
        box:Hide()
    end)
    no:SetPoint("BOTTOMLEFT", box, "BOTTOM", 4, 12)
    box:SetScript("OnHide", function()
        onYes, onType = nil, nil
        edit:ClearFocus()
    end)
    f:HookScript("OnHide", function()
        box:Hide()
    end)
    function NS.Confirm(msg, fn, typeFn)
        onYes, onType = fn, typeFn
        text:SetText(msg)
        edit:SetShown(typeFn ~= nil)
        edit:SetText("")
        yes:SetText(typeFn and OKAY or YES)
        no:SetText(typeFn and CANCEL or NO)
        box:SetHeight(text:GetStringHeight() + (typeFn and 94 or 64))
        box:Show()
        box:Raise()
        if typeFn then
            edit:SetFocus()
        end
        PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
    end
end

local function page(key)
    local p = CreateFrame("Frame", nil, f)
    p:SetPoint("TOPLEFT", 12, -90) -- under the Next box; input boxes draw a few px above their frame
    p:SetPoint("BOTTOMRIGHT", -12, 30)
    p:Hide()
    pages[key] = p
    return p
end

-- Pages without a tab of their own, opened from a button on their parent
-- tab's page; the parent tab stays lit while they are shown.
local PARENT_TAB = { versions = "raid", commands = "help" }

local function showPage(key)
    layoutTabs()
    local lit = PARENT_TAB[key] or key
    if not shown[lit] then -- a tab this player does not see: Raid instead
        key, lit = "raid", "raid"
    end
    current = key
    for k, p in pairs(pages) do
        p:SetShown(k == key)
    end
    for k, b in pairs(tabs) do
        if k == lit then
            b:LockHighlight()
        else
            b:UnlockHighlight()
        end
        b.mark:SetShown(k == lit)
    end
    NS.Refresh()
end

-- Left to right in the order a raid night uses them: set up on Raid, roll
-- on Loot, look back on History and Stats, then the extras.
local TABS = {
    { "raid", "Raid" },
    { "loot", "Loot" },
    { "history", "History" },
    { "stats", "Stats" },
    { "catalog", "Catalogue" },
    { "help", "Help" },
}
for _, def in ipairs(TABS) do
    local b = Button(f, def[2], 113, function()
        showPage(def[1])
    end) -- placed by layoutTabs, below
    -- "Go to this tab": a pulsing gold outline. The button glow (a soft
    -- wash) reads as a smudge on a dark tab, and a bar would look like the
    -- open tab's mark.
    local cue = CreateFrame("Frame", nil, b)
    cue:SetAllPoints()
    cue:SetFrameLevel(b:GetFrameLevel() + 2)
    for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" } }) do
        local t = cue:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(1, 0.82, 0, 1)
        t:SetHeight(2)
        t:SetPoint(e[1])
        t:SetPoint(e[2])
    end
    for _, e in ipairs({ { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = cue:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(1, 0.82, 0, 1)
        t:SetWidth(2)
        t:SetPoint(e[1])
        t:SetPoint(e[2])
    end
    cue:Hide()
    local pulse = cue:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local a = pulse:CreateAnimation("Alpha")
    a:SetFromAlpha(0.3)
    a:SetToAlpha(1)
    a:SetDuration(0.6)
    function b.SetGlow(on)
        cue:SetShown(on)
        if on then
            pulse:Play()
        else
            pulse:Stop()
        end
    end
    -- A gold bar under the open tab: the locked highlight alone is too
    -- faint to tell, and a UI skin addon can flatten it away.
    b.mark = b:CreateTexture(nil, "OVERLAY")
    b.mark:SetColorTexture(1, 0.82, 0, 1)
    b.mark:SetHeight(3)
    b.mark:SetPoint("BOTTOMLEFT", 3, 0)
    b.mark:SetPoint("BOTTOMRIGHT", -3, 0)
    b.mark:Hide()
    tabs[def[1]] = b
end

-- Two views. Whoever runs a raid sees every tab. A raider sees Raid,
-- Catalogue and Help: the roll card is where they say they want an item
-- and roll. More shows them the rest (saved), Less hides it again.
do
    local RAIDER_TABS = { raid = true, catalog = true, help = true }
    -- A value the game hides (secret) counts as no; read before comparing.
    local function yes(v)
        return NS.CanRead(v) and v == true
    end
    -- Leads or assists the group, a guild officer, an officer or the host
    -- of this raid, or in a solo demo or hosting a group demo. A group
    -- demo's joiners see what a raider sees: the demo is that walk-through.
    local function runsRaids()
        local demo = NS.Demo
        if
            NS.IsOfficer()
            or NS.IsHost()
            or (demo ~= nil and demo.active == true and (demo.group == nil or demo.group == NS.Me()))
        then
            return true
        end
        if yes(UnitIsGroupLeader("player")) or yes(UnitIsGroupAssistant("player")) then
            return true
        end
        local gi = C_GuildInfo
        return IsInGuild()
            and (
                (IsGuildLeader ~= nil and yes(IsGuildLeader()))
                or (gi ~= nil and gi.IsGuildOfficer ~= nil and yes(gi.IsGuildOfficer()))
            )
    end
    local function showAll()
        return RaidLootControllerDB ~= nil and RaidLootControllerDB.showAll == true
    end
    function NS.FullView()
        return runsRaids() or showAll()
    end
    local more = Button(f, "More", 56, function()
        if RaidLootControllerDB then
            RaidLootControllerDB.showAll = not showAll() or nil
        end
        showPage(current)
    end)
    Tip(more, "Show or hide the Loot, History and Stats tabs. The roll card is all you need to roll.")
    -- The view as one number, so the tabs are laid out only when it changes.
    local laidOut
    local function view()
        local runs = runsRaids()
        local all = runs or showAll()
        -- With the roll card off (/rlc card), Loot is the only place to roll.
        local cardOff = NS.DB ~= nil and NS.DB.rollCard == false
        return (runs and 1 or 0) + (all and 2 or 0) + (cardOff and 4 or 0), runs, all, cardOff
    end
    function layoutTabs()
        local sig, runs, all, cardOff = view()
        if sig == laidOut then
            return
        end
        laidOut = sig
        local n = 0
        for _, def in ipairs(TABS) do
            local key = def[1]
            shown[key] = all or RAIDER_TABS[key] == true or (key == "loot" and cardOff)
            n = n + (shown[key] and 1 or 0)
        end
        -- Six tabs fill the row at the minimum width; beside Less they narrow.
        local w, x = (n == #TABS and not runs) and 103 or 113, 12
        for _, def in ipairs(TABS) do
            local b = tabs[def[1]]
            b:SetShown(shown[def[1]])
            if shown[def[1]] then
                b:SetWidth(w)
                b:SetPoint("TOPLEFT", x, -30)
                x = x + w + 3
            end
        end
        more:SetShown(not runs)
        more:SetText(all and "Less" or "More")
        more:SetPoint("TOPLEFT", x, -30)
    end
    -- Becoming a guild officer, or the guild roster arriving after login,
    -- changes the view. The roster event comes often: redraw only on a change.
    local function recheck()
        if NS.DB and view() ~= laidOut then
            NS.Refresh()
        end
    end
    NS.On("PLAYER_GUILD_UPDATE", recheck)
    NS.On("GUILD_ROSTER_UPDATE", recheck)
    -- Ask for the roster once, as the game's own guild window does: the
    -- officer flag may read false until it has arrived.
    NS.On("PLAYER_LOGIN", function()
        if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then
            C_GuildInfo.GuildRoster()
        end
    end)
end

-- The one next step for this player, in plain words, under the tabs. With
-- no step, a grey tip for the tab that is open (TAB_TIPS, below myStep).
-- In a box of its own at the top of the dark inset, which starts right
-- under the tabs (the template starts it lower, where the line would sit
-- on its edge).
f.Inset:ClearAllPoints()
f.Inset:SetPoint("TOPLEFT", 4, -56)
f.Inset:SetPoint("BOTTOMRIGHT", -6, 26)
local nextBox = CreateFrame("Frame", nil, f, "BackdropTemplate")
nextBox:SetPoint("TOPLEFT", 12, -60)
nextBox:SetPoint("TOPRIGHT", -14, -60)
nextBox:SetHeight(24)
nextBox:SetBackdrop(BACKDROP)
nextBox:SetBackdropColor(0, 0, 0, 0.6)
nextBox:SetBackdropBorderColor(0.4, 0.35, 0.25, 1)
local nextText = Text(nextBox, "GameFontNormal")
nextText:SetPoint("LEFT", 8, 0)
nextText:SetPoint("RIGHT", -8, 0)
-- A page asked for by name (Help's Open buttons, /rlc versions). A tab the
-- player does not see opens all of them, as More does: they asked for it.
NS.ShowPage = function(key)
    layoutTabs()
    if tabs[key] and not shown[key] and RaidLootControllerDB then
        RaidLootControllerDB.showAll = true
    end
    current = key
    NS.Show()
end

-- Sort key for an item: its name once the client has it, else its ID.
local function itemKey(itemString)
    return C_Item.GetItemInfo(itemString) or itemString
end

-- What every page builds with, in this file or its own (RLC_UI_*.lua,
-- RLC_Help.lua). Each page sets UI.refresh[its tab key] to its redraw,
-- which gets the session (or nil).
local UI = {
    Text = Text,
    Button = Button,
    Tip = Tip,
    List = List,
    InputBox = InputBox,
    ItemTooltip = ItemTooltip,
    page = page,
    itemKey = itemKey,
    HOW_TEXT = HOW_TEXT,
    upFor = upFor,
    needSpec = needSpec,
    rollOpen = rollOpen,
    showPage = showPage,
    inFight = inFight,
    window = f,
    refresh = {},
}
NS.UI = UI

-- A slim line between a page's parts (the Commands page's section rule).
-- The caller anchors it; vertical lines are 1 px wide, others 1 px tall.
function UI.Rule(parent, vertical)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(unpack(NS.Kit.DIVIDER))
    if vertical then
        t:SetWidth(1)
    else
        t:SetHeight(1)
    end
    return t
end

-- Why can't I?, clicked again and again for the same answer on the same
-- item: from the third time, a joke instead (the real reason stays in the
-- button's tooltip). Shared by the Loot tab and the roll card.
local WHY_JOKES = {
    "Still no. Clicking harder does not change the rules.",
    "The rules have not changed in the last few seconds. We checked.",
    "Rolls above 80 are reserved for other people today.",
    "Have you tried turning it off and on again?",
    "Computer says no.",
    "Your persistence is noted. Your roll is not.",
    "This button has feelings, you know.",
    "The loot council (one addon, no feelings) has spoken.",
}
local CLASS_JOKES = {
    HUNTER = "Because you are a hunter.",
    ROGUE = "Sneaking up on the item won't work either.",
    WARLOCK = "No. And your imp can't roll for you.",
    MAGE = "You can conjure water. Not loot.",
    PALADIN = "Bubble-hearthing with the item is not allowed.",
    PRIEST = "Praying for a different answer won't help.",
    DRUID = "Shapeshifting won't change your loot spec.",
    WARRIOR = "Hitting the button harder won't help.",
    SHAMAN = "The spirits say no.",
}
-- The fifth click in a row: the whole story behind the one line, in a
-- window, with the rules it comes from and where to read them (at this
-- version's tag, or main for a copy without one).
local WHY_WINDOW_AT = 5
local SOURCE = "https://github.com/powerfulqa/RaidLootController/blob/%s/%s"
local function plainClass(token)
    return GetClassInfo(Rules.CLASS_ID[token] or 0) or token
end
function UI.WhyText(S, item, why)
    local me = NS.Me()
    local token = Rules.CLASS_TOKEN[NS.ClassOf(me) or 0]
    local t = {}
    local function add(fmt, ...)
        t[#t + 1] = select("#", ...) > 0 and fmt:format(...) or fmt
    end
    local function nameOf(it)
        return it.itemString and C_Item.GetItemInfo(it.itemString) or "an item"
    end
    add("%s: %s", nameOf(item), why)
    add("")
    if item.restrict and not item.restrict[me] then
        local names = {}
        for n in pairs(item.restrict) do
            names[#names + 1] = NS.Short(n)
        end
        table.sort(names)
        add("This round is only for: %s.", table.concat(names, ", "))
    end
    if S.locks[me] then
        local won
        for _, it in pairs(S.items) do
            if it.state == "done" and it.winner == me and it.how ~= "open" then
                won = nameOf(it)
            end
        end
        add(won and ("You won %s this raid."):format(won) or "An officer marked you as having an item this raid.")
    end
    if not Rules.HasClass(item.classMask, Rules.CLASS_ID[token]) then
        local can = {}
        for id, tok in pairs(Rules.CLASS_TOKEN) do
            if Rules.HasClass(item.classMask, id) then
                can[#can + 1] = plainClass(tok)
            end
        end
        table.sort(can)
        add("Only these classes can use it: %s.", table.concat(can, ", "))
    end
    if item.mode ~= "open" and item.specs then
        local mine = S.specs[me]
        local spec = mine and NS.Specs.BY_KEY[mine]
        add("Best for: %s.", NS.Specs.Describe(item.specs, plainClass))
        add("Your loot spec: %s.", spec and (plainClass(spec.class) .. " " .. spec.name) or "none picked yet")
        local facts = item.itemString and C_Item.GetItemInfo(item.itemString) and NS.Specs.ItemFacts(item.itemString)
        if facts then
            add("")
            add(
                "How the addon picks the specs (rules, not stat weights: a spec takes an item "
                    .. "when it wears that armor, uses that weapon, and wants the item's stats):"
            )
            for _, line in ipairs(NS.Specs.Explain(facts, Rules.CLASS_SPECS[token] or {}, plainClass, mine)) do
                add("- " .. line)
            end
            local csv = Rules.SetToCSV((NS.Specs.SuitedSpecs(facts)))
            if (csv ~= "" and csv or Rules.NO_SPEC) ~= Rules.SetToCSV(item.specs) then
                add("An officer changed who this item is for, so Best for is theirs, not the lines above.")
            end
        elseif item.itemString and not C_Item.GetItemInfo(item.itemString) then
            add("The item's details are still loading. Click Why can't I? again in a moment.")
        end
    end
    add("")
    add("The loot rules:")
    add("1. Everyone gets one item before anyone gets two. A win counts for the rest of the raid.")
    add("2. Players here who wished for an item come first on it. Those without a win go ahead.")
    add(
        "3. Regulars (at %d%% of the last %d raids) roll first on an item they want.",
        Rules.REGULAR_SHARE * 100,
        Rules.REGULAR_WINDOW
    )
    add(
        "4. An item goes to the classes and specs it suits. If none of them want it, it opens to "
            .. "everyone after the wait, and a win on it does not count."
    )
    add("5. Every roll is the game's own /roll. A tie rolls again.")
    add("")
    add("Read the rules yourself: copy a link (click the text, Ctrl+C) into a browser.")
    local ref = tostring(NS.VERSION):match("^v%d+%.%d+%.%d+$") and NS.VERSION or "main"
    add("Who may roll (Rules.WhyNot): " .. SOURCE:format(ref, "RLC_Rules.lua"))
    add("Who an item suits (Specs.SuitedSpecs): " .. SOURCE:format(ref, "RLC_Specs.lua"))
    return table.concat(t, "\n")
end

local whyAsked = { key = nil, why = nil, n = 0 }
function UI.AskWhy(key, why)
    if not why then
        return
    end
    if whyAsked.key == key and whyAsked.why == why then
        whyAsked.n = whyAsked.n + 1
    else
        whyAsked.key, whyAsked.why, whyAsked.n = key, why, 1
    end
    if whyAsked.n < 3 then
        NS.Notice(why)
        return
    end
    local S = NS.S()
    if whyAsked.n >= WHY_WINDOW_AT and S and S.items[key] then
        NS.ShowCopy("Why can't I?", UI.WhyText(S, S.items[key], why), 560, 440)
        return
    end
    local _, token = UnitClass("player")
    local joke = CLASS_JOKES[token]
    if not joke or math.random(2) == 1 then
        joke = WHY_JOKES[math.random(#WHY_JOKES)]
    end
    NS.Notice(joke .. " (Hover the button for the real reason.)", "joke")
end

-- The Why can't I? button (Loot tab and roll card). Set .why and .whyKey.
function UI.WhyButton(parent)
    local b = Button(parent, "Why can't I?", 110, function(self)
        UI.AskWhy(self.whyKey, self.why)
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Why can't I?")
        GameTooltip:AddLine(self.why or "", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end
UI.nextBox = nextBox -- RLC_Daylight.lua leaves its border to us

-- Called on GET_ITEM_INFO_RECEIVED. True when a page was waiting for that
-- item (UI.itemArrived, set by the Catalogue for its search). Lists that skip
-- a rebuild redraw only for items shown or asked for (asked: NS.LinkOf),
-- not for every item load in the game.
function NS.ItemInfoArrived(itemID, asked)
    local cared = UI.itemArrived ~= nil and UI.itemArrived(itemID) or false
    if cared or asked then
        itemInfoGen = itemInfoGen + 1
    end
    return cared
end

-- ---- Loot page ----------------------------------------------------------------------

local lp = page("loot")
local selKey, selPlayer
local rowGlowKey -- the queue row that glows: the next step is on an item not selected

-- The panes split at x = 264 on Loot, History and the Catalogue alike, so
-- the line does not jump when you switch tabs.
local queue = List(lp, 260, 300, { 120, 86 }, true, function(item)
    selKey = item.key
    selPlayer = nil
    NS.Refresh()
end, { "Item", "Status" })
queue.frame:SetPoint("TOPLEFT", 4, -20)
queue.frame:SetPoint("BOTTOMLEFT", lp, "BOTTOMLEFT", 4, 62)
queue.onEnter = function(row, item)
    ItemTooltip(row, item.itemString)
end

local addLootBtn = Button(lp, "Add from loot", 130, function()
    Loot.AddFromWindow()
end)
addLootBtn:SetPoint("BOTTOMLEFT", 0, 0)
AddGlow(addLootBtn)

-- Right side: the selected item.
-- Shown on the right while there is no item to show.
local emptyText = Text(lp, "GameFontHighlight")
emptyText:SetPoint("TOPLEFT", 282, -30)
emptyText:SetPoint("TOPRIGHT", -10, -30)
emptyText:SetWordWrap(true)
emptyText:SetSpacing(4)

local rp = CreateFrame("Frame", nil, lp)
rp:SetPoint("TOPLEFT", 272, -8)
rp:SetPoint("BOTTOMRIGHT")
local lootSplit = UI.Rule(lp, true)
lootSplit:SetPoint("TOPLEFT", 264, -4)
lootSplit:SetPoint("BOTTOMLEFT", 264, 0)

local bigIcon = CreateFrame("Button", nil, rp)
bigIcon:SetSize(36, 36)
bigIcon:SetPoint("TOPLEFT", 0, 0)
bigIcon.tex = bigIcon:CreateTexture(nil, "ARTWORK")
bigIcon.tex:SetAllPoints()
bigIcon:SetScript("OnEnter", function(self)
    if self.itemString then
        ItemTooltip(self, self.itemString)
    end
end)
bigIcon:SetScript("OnLeave", GameTooltip_Hide)

local itemName = Text(rp, "GameFontNormalLarge")
itemName:SetPoint("TOPLEFT", bigIcon, "TOPRIGHT", 8, 0)
itemName:SetPoint("TOPRIGHT", rp, "TOPRIGHT", 0, 0)
local itemInfo = Text(rp)
itemInfo:SetPoint("TOPLEFT", itemName, "BOTTOMLEFT", 0, -4)
itemInfo:SetPoint("TOPRIGHT", itemName, "BOTTOMRIGHT", 0, -4)
local specInfo = Text(rp)
specInfo:SetPoint("TOPLEFT", itemInfo, "BOTTOMLEFT", 0, -3)
specInfo:SetPoint("TOPRIGHT", itemInfo, "BOTTOMRIGHT", 0, -3)
local myInfo = Text(rp, "GameFontNormalSmall")
myInfo:SetPoint("TOPLEFT", bigIcon, "BOTTOMLEFT", 0, -14)
myInfo:SetWidth(380)
myInfo:SetWordWrap(true)

local wantBtn = Button(rp, "I want this", 110, function()
    local S = NS.S()
    local item = S and selKey and S.items[selKey]
    if item then
        if item.wants[NS.Me()] then
            NS.Act("WANT", item.key, 0)
        else
            NS.Act("WANT", item.key, 1, Loot.WornFor(item.itemString))
        end
    end
end)
wantBtn:SetPoint("TOPLEFT", myInfo, "BOTTOMLEFT", 0, -6)
local rollBtn = Button(rp, "Roll (1-100)", 110, function()
    RandomRoll(1, 100)
end)
rollBtn:SetPoint("TOPLEFT", wantBtn, "TOPLEFT") -- I want this is gone by then
-- In I want this's place when you can't: the one rule stopping you.
local whyBtn = UI.WhyButton(rp)
whyBtn:SetPoint("TOPLEFT", wantBtn, "TOPLEFT")
AddGlow(wantBtn)
AddGlow(rollBtn)

local people = List(rp, 390, 190, { 130, 150, 50 }, false, function(name)
    selPlayer = name
    NS.Refresh()
end, { "Player", "Interest", "Roll" })
people.frame:SetPoint("TOPLEFT", wantBtn, "BOTTOMLEFT", 4, -24)
people.frame:SetPoint("BOTTOMLEFT", rp, "BOTTOMLEFT", 4, 58)
people.frame:SetPoint("BOTTOMRIGHT", rp, "BOTTOMRIGHT", -26, 58)
people.onEnter = function(row, name)
    local S = NS.S()
    local item = S and selKey and S.items[selKey]
    if item and name then
        WornTooltip(row, name, item)
    end
end

-- Officer controls.
local admin = CreateFrame("Frame", nil, rp)
admin:SetPoint("BOTTOMLEFT", 0, 0)
admin:SetPoint("BOTTOMRIGHT", 0, 0)
admin:SetHeight(50)
local adminButtons = {}
local function adminButton(text, w, x, y, fn)
    local b = Button(admin, text, w, fn)
    b.col, b.y = x / 100, y
    adminButtons[#adminButtons + 1] = b
    return b
end
-- Three equal columns across whatever width the panel has; a button with
-- span 2 takes two.
admin:SetScript("OnSizeChanged", function(_, width)
    local bw = math.floor((width - 8) / 3)
    for _, b in ipairs(adminButtons) do
        b:SetWidth(bw * (b.span or 1) + 4 * ((b.span or 1) - 1))
        b:SetPoint("BOTTOMLEFT", b.col * (bw + 4), b.y)
    end
end)
rp:SetScript("OnSizeChanged", function(_, width)
    myInfo:SetWidth(width)
end)
local function onSel(kind)
    return function()
        if selKey then
            NS.Act(kind, selKey)
        end
    end
end
-- Top row: the one next step for the item, always in the same place (Start,
-- then Call roll, then Close roll; Undo win once won), and Open to all.
-- Bottom row: the rarer tools. Only the buttons that fit the item's state show.
local BW, BX = 96, 100
local startBtn = adminButton("Start", BW, 0, 26, onSel("START"))
local callBtn = adminButton("Call roll", BW, 0, 26, onSel("CALL"))
local closeBtn = adminButton("Close roll", BW, 0, 26, onSel("CLOSE"))
local openBtn = adminButton("Open to all", BW, BX * 2, 26, onSel("OPEN"))
local specBtn = adminButton("Who can roll", BW, 0, 0, function(self)
    NS.ShowSpecMenu(self)
end)
local awardBtn = adminButton("Give to player", BW, BX, 0, function()
    if selKey and selPlayer then
        NS.Act("AWARD", selKey, selPlayer)
    end
end)
-- One click from Give to player: ask first.
local function confirmSel(kind, msg)
    return function()
        if selKey then
            local key = selKey
            NS.Confirm(msg, function()
                NS.Act(kind, key)
            end)
        end
    end
end
local cancelBtn = adminButton("Remove item", BW, BX * 2, 0, confirmSel("CANCEL", "Remove this item? Nobody gets it."))
local undoBtn =
    adminButton("Undo win", BW, 0, 26, confirmSel("UNDO", "Take this win back? The item goes back to waiting."))
for _, b in ipairs({ startBtn, callBtn, closeBtn, undoBtn }) do
    b.span = 2
end
AddGlow(startBtn)
AddGlow(callBtn)
AddGlow(closeBtn)
Tip(
    addLootBtn,
    "Put the items in the open loot window on the list. You can also drop an item from your bags on this window."
)
Tip(wantBtn, "Say you want this item. Click again to take it back.")
Tip(rollBtn, "Roll for the item being rolled for. The same as typing /roll.")
Tip(startBtn, "Put this item up, so players can say they want it.")
Tip(callBtn, "Ask the players who want it to roll.")
Tip(closeBtn, "End the roll. The highest roll wins.")
Tip(openBtn, "Open this item to everyone, players who already won an item included.")
Tip(specBtn, "Choose which specs may roll for this item.")
Tip(awardBtn, "Give this item to the player you clicked in the list, without a roll.")
Tip(cancelBtn, "Take this item off the list. Nobody wins it.")
Tip(undoBtn, "Take the win back, so the item can be given again.")

-- Class-coloured, localized class name for a class token.
local function classLabel(token)
    local name = GetClassInfo(Rules.CLASS_ID[token] or 0) or token
    local color = C_ClassColor.GetClassColor(token)
    return color and color:WrapTextInColorCode(name) or name
end

local function specName(key)
    local spec = key and NS.Specs.BY_KEY[key]
    return spec and spec.name or "?"
end

local queueSig -- what the queue list was last built from
local MINE = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t "
local function refreshLoot(S)
    -- An ended raid's items are History's: the Raid tab says no raid is running.
    local live = S ~= nil and S.phase ~= "ended"
    local order = live and S.order or {}
    local mySpec = S and S.specs[NS.Me()]
    -- The queue only changes with items, states, winners, the selection, the
    -- sort, our spec or item data arriving; a want or a roll alone leaves it.
    local sig = {
        tostring(selKey),
        tostring(rowGlowKey),
        tostring(queue.sortCol),
        tostring(queue.desc),
        itemInfoGen,
        tostring(mySpec),
    }
    for _, key in ipairs(order) do
        local item = S.items[key]
        sig[#sig + 1] = tostring(item) .. "=" .. item.state .. "=" .. tostring(item.winner)
    end
    sig = table.concat(sig, ";")
    if sig ~= queueSig then
        queueSig = sig
        order = { unpack(order) } -- a copy: sorting must never touch S.order
        queue:Sort(order, {
            function(key)
                return itemKey(S.items[key].itemString)
            end,
            function(key)
                local item = S.items[key]
                return item.state == "done" and ("won " .. NS.Short(item.winner)) or item.state
            end,
        })
        queue:Set(#order, function(r, i)
            local item = S.items[order[i]]
            r.data = item
            r.icon:SetTexture(NS.IconOf(item.itemString))
            r.cols[1]:SetText(NS.LinkOf(item.itemString))
            -- "Open" here: the full "Open for interest" does not fit the narrow column.
            -- A tick: still to come and best for our loot spec.
            local mine = item.state ~= "done"
                and item.state ~= "cancelled"
                and mySpec
                and item.specs
                and item.specs[mySpec]
            r.cols[2]:SetText(
                (mine and MINE or "")
                    .. (
                        item.state == "done" and NS.ColorName(item.winner, true)
                        or item.state == "interest" and "|cffffd100Open|r"
                        or STATE_TEXT[item.state]
                    )
            )
            if not r.SetGlow then
                AddGlow(r)
            end
            r.SetGlow(item.key == rowGlowKey)
            return item.key == selKey
        end)
    end

    local officer = NS.IsOfficer()
    local pending = (Loot.lootOpen and officer) and Loot.PendingFromWindow() or 0
    addLootBtn:SetShown(officer)
    addLootBtn:SetEnabled(pending > 0)
    addLootBtn:SetText(pending > 0 and ("Add " .. pending .. " from loot") or "Add from loot")
    admin:SetShown(officer)
    -- Lists run down to the officer controls, or to the bottom without them.
    local qy = officer and 62 or 6
    queue.frame:SetPoint("BOTTOMLEFT", lp, "BOTTOMLEFT", 4, qy)
    local py = officer and 64 or 6
    people.frame:SetPoint("BOTTOMLEFT", rp, "BOTTOMLEFT", 4, py)
    people.frame:SetPoint("BOTTOMRIGHT", rp, "BOTTOMRIGHT", -26, py)

    local item = live and selKey and S.items[selKey] or nil
    rp:SetShown(item ~= nil)
    emptyText:SetShown(item == nil)
    if not S then
        emptyText:SetText(
            "No raid yet.\n\nThe raid leader starts one on the Raid tab with New raid. "
                .. "Then everyone can make a wishlist there before the raid starts."
        )
    elseif not live then
        emptyText:SetText("No raid running.\n\nThe last raid's loot is in History.")
    elseif not item then
        emptyText:SetText(
            "No items yet.\n\nWhen a boss dies, the master looter adds the loot here. "
                .. "Then click I want this, and Roll when rolls are called."
        )
    end
    if not item then
        return
    end
    local me = NS.Me()
    local myClass = NS.ClassOf(me)
    bigIcon.itemString = item.itemString
    bigIcon.tex:SetTexture(NS.IconOf(item.itemString))
    itemName:SetText(NS.LinkOf(item.itemString))

    local stateText = item.state == "done"
            and ("Won by " .. NS.ColorName(item.winner) .. " (" .. (HOW_TEXT[item.how] or "") .. ")")
        or STATE_TEXT[item.state]
    itemInfo:SetText(stateText .. " - " .. MODE_TEXT[item.mode])
    specInfo:SetText("Best for: " .. NS.Specs.Describe(item.specs, classLabel))

    local canWant = Rules.CanWant(S, item, me, myClass)
    local wanted = item.wants[me]
    -- A roll in a boss fight is not read, and the fight's end wipes the rolls.
    local fight = item.state == "rolling" and inFight() and Rules.CanRoll(S, item, me, myClass)
    local canRoll = not fight and Rules.CanRoll(S, item, me, myClass)
    if item.state == "done" and item.how == "reserve" and not item.rolls[item.winner] then
        myInfo:SetText("It went to a player who wished for it, with no roll.")
    elseif item.state == "done" or item.state == "cancelled" or item.state == "pending" then
        myInfo:SetText("")
    elseif fight then
        myInfo:SetText("|cffff8800Rolls count after the fight.|r")
    elseif canRoll then
        myInfo:SetText("|cff00ff00You can roll now.|r")
    elseif item.rolls[me] then
        myInfo:SetText("You rolled " .. item.rolls[me] .. ".")
    elseif canWant and not wanted and needSpec(S, item, me) then
        myInfo:SetText("|cffff8800Pick your loot spec on the Raid tab first. Then you can ask for this item.|r")
    elseif canWant then
        myInfo:SetText(wanted and "You want this item." or "You can ask for this item.")
    else
        -- The same reason Why can't I? gives (Rules.WhyNot), never a second one.
        myInfo:SetText("|cffff8800" .. (Rules.WhyNot(S, item, me, myClass) or "You can't roll for this item.") .. "|r")
    end
    -- Once rolls are open, Roll is all a player needs: wanting changes nothing.
    wantBtn:SetShown(item.state == "interest" and (canWant or wanted))
    wantBtn:SetText(wanted and "Not interested" or "I want this")
    wantBtn:SetEnabled(wanted or not needSpec(S, item, me))
    rollBtn:SetShown(item.state == "rolling")
    rollBtn:SetEnabled(canRoll)
    whyBtn.why, whyBtn.whyKey = Rules.WhyNot(S, item, me, myClass), item.key
    whyBtn:SetShown(whyBtn.why ~= nil and not wantBtn:IsShown())
    rollBtn:ClearAllPoints()
    if whyBtn:IsShown() then
        rollBtn:SetPoint("LEFT", whyBtn, "RIGHT", 6, 0)
    else
        rollBtn:SetPoint("TOPLEFT", wantBtn, "TOPLEFT")
    end

    -- Everyone who wants it, rolled, or may roll (reserve or tie), highest
    -- roll first.
    local names, seen = {}, {}
    local function add(name)
        if not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    for name in pairs(item.wants) do
        add(name)
    end
    for name in pairs(item.rolls) do
        add(name)
    end
    for name in pairs(item.restrict or {}) do
        add(name)
    end
    if selPlayer and not seen[selPlayer] then
        selPlayer = nil -- no longer in the list (Undo win): Give to player must not keep them
    end
    table.sort(names, function(a, b)
        local ra, rb = item.rolls[a] or -1, item.rolls[b] or -1
        if ra ~= rb then
            return ra > rb
        end
        return a < b
    end)
    people:Sort(names, {
        NS.Short,
        function(name)
            return (item.wants[name] and 2 or 0) + (Rules.Wished(S, name, item.itemID) and 1 or 0)
        end,
        function(name)
            return item.rolls[name] or -1
        end,
    })
    people:Set(#names, function(r, i)
        local name = names[i]
        r.data = name
        r.cols[1]:SetText(NS.ColorName(name))
        local tags = {}
        if item.wants[name] then
            local lvl = wornLevel(item.worn and item.worn[name])
            tags[#tags + 1] = "wants it" .. (lvl and ("|cff999999 (wears ilvl " .. lvl .. ")|r") or "")
        end
        if Rules.Wished(S, name, item.itemID) then
            tags[#tags + 1] = "|cff66ccffwishlist|r"
        end
        if S.dry and S.dry[name] then
            tags[#tags + 1] = "|cff66ff66regular|r"
        end
        if S.locks[name] and item.winner ~= name then
            tags[#tags + 1] = "|cffff8800has an item|r"
        end
        r.cols[2]:SetText(table.concat(tags, ", "))
        r.cols[3]:SetText(item.rolls[name] and ("|cffffffff" .. item.rolls[name] .. "|r") or "")
        return name == selPlayer
    end)

    -- Greyed when the host would refuse it (Rules.Intent).
    local finished = item.state == "done" or item.state == "cancelled"
    local cur = S.active and S.items[S.active]
    local busy = cur ~= nil and cur ~= item and (cur.state == "interest" or cur.state == "rolling")
    local callOK, callWait = callState(S, item)
    local closeOK, closeWait = closeState(S, item)
    later(callWait)
    later(closeWait)
    if item.state == "interest" or item.state == "rolling" then
        later(Rules.InterestWait(S) + 1 - upFor(S, item))
    end
    local st = item.state
    local up = st == "interest" or st == "rolling"
    startBtn:SetShown(st == "pending")
    callBtn:SetShown(st == "interest")
    closeBtn:SetShown(st == "rolling")
    undoBtn:SetShown(st == "done")
    openBtn:SetShown(up)
    specBtn:SetShown(st == "pending" or st == "interest")
    awardBtn:SetShown(not finished)
    cancelBtn:SetShown(not finished)
    startBtn:SetEnabled(not busy)
    callBtn:SetEnabled(callOK)
    closeBtn:SetEnabled(closeOK)
    openBtn:SetEnabled(openOK(S, item))
    specBtn:SetEnabled(not rollOpen(S))
    awardBtn:SetEnabled(selPlayer ~= nil and NS.ClassOf(selPlayer) ~= nil)
    undoBtn:SetEnabled(not item.delivered or NS.IsHost())
end

-- ---- spec menus ------------------------------------------------------------------------
-- A home-made pop-up list. On Forever a Menu (MenuUtil) opened from addon
-- code crashes the client, and UIDropDownMenu taints; this is the
-- WoWClearance selector look. entries: { text = "...", onClick = fn,
-- checked = fn, col = true starts a new column }; an entry without onClick
-- is a heading. radio: one choice, closes after the pick. Otherwise ticks
-- stay open, and buttons without `checked` close it.

local FLY_W, FLY_H = 170, 18
flyout = CreateFrame("Frame", "RaidLootControllerFlyout", UIParent, "BackdropTemplate")
flyout:SetFrameStrata("DIALOG") -- above the window (HIGH)
flyout:SetToplevel(true)
flyout:SetClampedToScreen(true)
flyout:EnableMouse(true)
flyout:SetBackdrop(BACKDROP)
flyout:SetBackdropColor(0, 0, 0, 0.92)
solidBacking(flyout)
flyout.rows = {}
flyout:Hide()
-- A click anywhere outside the list and its button closes it. Not in
-- UISpecialFrames: Escape would close the main window with it.
flyout:SetScript("OnUpdate", function(self)
    if IsMouseButtonDown() and not self:IsMouseOver() and not (self.owner and self.owner:IsMouseOver()) then
        self:Hide()
    end
end)
flyout:SetScript("OnHide", function(self)
    self.owner = nil
end)
f:HookScript("OnHide", function()
    flyout:Hide()
end)

-- Redraw the ticks (after a click, and on NS.Refresh: the host's answer).
local function flyoutSync()
    if not flyout:IsShown() then
        return
    end
    for _, r in ipairs(flyout.rows) do
        if r:IsShown() and r.entry.checked then
            local on = r.entry.checked() == true
            if flyout.radio then
                r.box:SetTexCoord(on and 0.25 or 0, on and 0.5 or 0.25, 0, 1)
            else
                r.check:SetShown(on)
            end
        end
    end
end

local function showFlyout(owner, entries, radio)
    if flyout:IsShown() and flyout.owner == owner then
        flyout:Hide()
        return
    end
    flyout.owner, flyout.radio = owner, radio
    GameTooltip:Hide() -- the button's tooltip would sit over the tab row beside the open menu
    local col, y, tall = 0, 0, 0
    for i, e in ipairs(entries) do
        local r = flyout.rows[i]
        if not r then
            r = CreateFrame("Button", nil, flyout)
            r:SetSize(FLY_W, FLY_H)
            r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            r.box = r:CreateTexture(nil, "ARTWORK")
            r.box:SetSize(16, 16)
            r.box:SetPoint("LEFT", 2, 0)
            r.check = r:CreateTexture(nil, "OVERLAY")
            r.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
            r.check:SetAllPoints(r.box)
            r.text = Text(r)
            r.text:SetPoint("RIGHT", -2, 0)
            r:SetScript("OnClick", function(self)
                PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
                if flyout.radio or not self.entry.checked then
                    flyout:Hide()
                end
                self.entry.onClick()
                flyoutSync()
            end)
            flyout.rows[i] = r
        end
        if e.col and y > 0 then
            col, y = col + 1, 0
        end
        r:SetPoint("TOPLEFT", 8 + col * FLY_W, -8 - y * FLY_H)
        y = y + 1
        tall = math.max(tall, y)
        r.entry = e
        r:EnableMouse(e.onClick ~= nil)
        r.text:SetFontObject(e.onClick and "GameFontHighlightSmall" or "GameFontNormalSmall")
        r.text:SetPoint("LEFT", e.checked and 20 or 4, 0)
        r.text:SetText(e.text)
        r.box:SetShown(e.checked ~= nil)
        r.check:Hide()
        if e.checked then
            r.box:SetTexture(radio and "Interface\\Buttons\\UI-RadioButton" or "Interface\\Buttons\\UI-CheckBox-Up")
            r.box:SetTexCoord(0, radio and 0.25 or 1, 0, 1)
        end
        r:Show()
    end
    for i = #entries + 1, #flyout.rows do
        flyout.rows[i]:Hide()
    end
    flyout:SetSize((col + 1) * FLY_W + 16, tall * FLY_H + 16)
    flyout:ClearAllPoints()
    -- Upward when it does not fit below (clamping would cover the button),
    -- on screen or inside the window: a menu off a bottom button would hang
    -- over the window's edge.
    local below = (owner:GetBottom() or 0) * owner:GetEffectiveScale()
    local floor = f:IsShown() and f:GetBottom() and f:GetBottom() * f:GetEffectiveScale()
    if floor and below >= floor then
        below = below - floor
    end
    -- Its right edge on the button's when it would pass the window's right
    -- edge (Options... sits top right).
    local right = f:IsShown() and f:GetRight() and f:GetRight() * f:GetEffectiveScale()
    local left = (owner:GetLeft() or 0) * owner:GetEffectiveScale()
    local h = right and left < right and left + flyout:GetWidth() * flyout:GetEffectiveScale() > right and "RIGHT"
        or "LEFT"
    if below < flyout:GetHeight() * flyout:GetEffectiveScale() + 2 then
        flyout:SetPoint("BOTTOM" .. h, owner, "TOP" .. h, 0, 2)
    else
        flyout:SetPoint("TOP" .. h, owner, "BOTTOM" .. h, 0, -2)
    end
    flyout:Show()
    flyout:Raise()
    flyoutSync()
end

-- Officers: which specs may roll for the selected item. Each tick takes
-- effect at once. "Suggested" re-runs the item rules; "Any spec" lifts the
-- limit. Ticks go to a local set while the list is open: a non-host
-- officer's item.specs changes only when the host's answer comes back, so
-- quick ticks built from it would drop each other.
function NS.ShowSpecMenu(owner)
    local S = NS.S()
    local item = S and selKey and S.items[selKey]
    if not item then
        return
    end
    local key, chosen = item.key, {}
    for k in pairs(item.specs or {}) do
        chosen[k] = true
    end
    -- A snapshot rebuilds S, so look the item up each time; gone closes the list.
    local function live()
        local now = NS.S()
        item = now and now.items[key]
        if not item then
            flyout:Hide()
        end
        return item
    end
    local function send(set)
        NS.Act("SPECS", key, Rules.SetToCSV(set))
    end
    local entries = {
        { text = "Who can roll" },
        {
            text = "Suggested for this item",
            onClick = function()
                if live() then
                    local _, csv = NS.Specs.DescribeItem(item.itemString)
                    send(Rules.CSVToSpecs(csv) or {})
                end
            end,
        },
        {
            text = "Any spec",
            onClick = function()
                if live() then
                    send({})
                end
            end,
        },
    }
    -- Specs.LIST keeps each class together; three classes to a column.
    local class, n = nil, 0
    for _, spec in ipairs(NS.Specs.LIST) do
        if spec.class ~= class then
            class, n = spec.class, n + 1
            entries[#entries + 1] = { text = classLabel(class), col = n > 1 and n % 3 == 1 }
        end
        entries[#entries + 1] = {
            text = spec.name,
            checked = function()
                return live() ~= nil and chosen[spec.key] == true
            end,
            onClick = function()
                if live() then
                    chosen[spec.key] = not chosen[spec.key] or nil
                    send(chosen)
                end
            end,
        }
    end
    showFlyout(owner, entries)
end

-- Pick a spec for one player: yourself (stored on this character and sent
-- to the host), or, for officers, anyone in the raid.
local function showPlayerSpecMenu(owner, name)
    local me = NS.Me()
    local token = name == me and select(2, UnitClass("player")) or Rules.CLASS_TOKEN[NS.ClassOf(name) or 0]
    if not token then
        NS.Notice("Can't tell that player's class.")
        return
    end
    local entries = { { text = NS.Short(name) .. " - spec" } }
    if name == me then
        entries[2] = {
            text = "From my talents",
            checked = function()
                return NS.DB.mySpec[me] == nil
            end,
            onClick = function()
                NS.Specs.Choose(nil)
            end,
        }
    end
    for _, spec in ipairs(NS.Specs.LIST) do
        if spec.class == token then
            entries[#entries + 1] = {
                text = spec.name,
                checked = function()
                    local S = NS.S()
                    if name == me then
                        return NS.DB.mySpec[me] == spec.key
                    end
                    return S ~= nil and S.specs[name] == spec.key
                end,
                onClick = function()
                    if name == me then
                        NS.Specs.Choose(spec.key)
                    else
                        NS.Act("SETSPEC", name, spec.key)
                    end
                end,
            }
        end
    end
    showFlyout(owner, entries, true)
end
UI.specName, UI.showFlyout, UI.showPlayerSpecMenu = specName, showFlyout, showPlayerSpecMenu

-- ---- refresh -------------------------------------------------------------------------

local pendingRefresh = false
local lastActive

-- ---- next step (breadcrumbs) ------------------------------------------------------------
-- Exactly one thing glows per player: the click the raid is waiting on from
-- them. On another tab, that tab's button glows; with the window shut, the
-- minimap button. Same rules as the host's (Rules.Intent), so it never
-- leads to a refusal. Returns { id, tab, text, key, soft } or nil.

local START_AFTER = 1800 -- seconds after New raid before Start raid glows outside an instance

local function inRaidInstance()
    local _, kind = GetInstanceInfo()
    return NS.CanRead(kind) and kind == "raid"
end

local function myStep(S)
    local me = NS.Me()
    local live = S ~= nil and S.phase ~= "ended"
    local item = live and S.active and S.items[S.active] or nil
    local myClass = NS.ClassOf(me)

    -- An item waiting on this player.
    if item and item.state == "rolling" and not inFight() and Rules.CanRoll(S, item, me, myClass) then
        return { id = "roll", tab = "loot", key = item.key, text = "Next: click Roll (1-100)." }
    end
    if item and item.state == "interest" and not item.wants[me] and Rules.CanWant(S, item, me, myClass) then
        if needSpec(S, item, me) then
            return {
                id = "spec",
                tab = "raid",
                text = "Next: pick your loot spec on the Raid tab, then ask for the item.",
            }
        end
        return { id = "want", tab = "loot", key = item.key, text = "Next: click I want this if you can use the item." }
    end

    -- Officers run the loot.
    if live and NS.IsOfficer() then
        if item and item.state == "rolling" then
            local ok, wait = closeState(S, item)
            if ok and wait == 0 then
                return { id = "close", tab = "loot", key = item.key, text = "Next: click Close roll." }
            end
            later(wait)
        elseif item and item.state == "interest" then
            local ok, wait = callState(S, item)
            if ok and wait == 0 then
                return { id = "call", tab = "loot", key = item.key, text = "Next: click Call roll." }
            end
            later(wait)
        end
        local n = Loot.lootOpen and Loot.PendingFromWindow() or 0
        if n > 0 then
            return { id = "add", tab = "loot", text = "Next: click Add " .. n .. " from loot." }
        end
        if not (item and (item.state == "interest" or item.state == "rolling")) then
            local sel = selKey and S.items[selKey]
            local key = sel and sel.state == "pending" and selKey or nil
            for _, k in ipairs(S.order) do
                key = key or (S.items[k].state == "pending" and k or nil)
            end
            if key then
                return { id = "start", tab = "loot", key = key, text = "Next: pick a waiting item and click Start." }
            end
        end
    end

    -- The host starts the raid in the instance (or after a while).
    if live and NS.IsHost() and S.phase == "reserve" then
        local wait = START_AFTER - (GetServerTime() - (S.created or 0))
        if inRaidInstance() or wait <= 0 then
            return {
                id = "begin",
                tab = "raid",
                text = "Next: click Start raid when the raid begins. Wishlists close then.",
            }
        end
        later(wait)
    end
    if not live and IsInRaid() and UnitIsGroupLeader("player") then
        return { id = "new", tab = "raid", text = "Next: click New raid to start a raid." }
    end

    -- Your loot spec: confirmed before the start, or at least known.
    if live then
        local mine, picked = NS.Specs.Mine()
        if S.phase == "reserve" and mine and not picked then
            return {
                id = "confirm",
                tab = "raid",
                text = "Next: click Confirm if that is the spec you want gear for, or Change loot spec.",
            }
        elseif
            not mine
            and (
                S.phase == "reserve" and next(S.items) == nil
                or not S.specs[me] and not rollOpen(S) and not (item and (item.wants[me] or item.rolls[me]))
            )
        then
            return {
                id = "spec",
                tab = "raid",
                text = "Next: click Change loot spec and pick the spec you want gear for.",
            }
        end
        -- Reserving is optional: a soft glow, and not on the minimap.
        if S.phase == "reserve" and next(S.items) == nil and #Rules.WishList(S, me) == 0 and picked then
            return {
                id = "reserve",
                tab = "raid",
                soft = true,
                text = "Next (optional): put up to 5 items you want on your wishlist.",
            }
        end
    end
end

-- A notice (NS.Notice) takes the Next box for NOTICE_FOR seconds.
local NOTICE_FOR = 8
local notice -- { text, info, untilT }
function NS.Notice(text, info)
    if not f:IsShown() then
        NS.Print(text)
        return
    end
    notice = { text = text, info = info, untilT = GetTime() + NOTICE_FOR }
    if not info then
        PlaySound(SOUNDKIT.IG_QUEST_LOG_ABANDON_QUEST) -- a warning: the click's own sound is not enough
    end
    NS.Refresh()
    C_Timer.After(NOTICE_FOR + 0.1, NS.Refresh)
end

local TAB_NAME = {
    raid = "Raid",
    loot = "Loot",
    history = "History",
    stats = "Stats",
    catalog = "Catalogue",
    versions = "Versions",
    commands = "Commands",
    help = "Help",
}
-- Where this player wants and rolls: the Loot tab, or for a raider without
-- it the roll card.
local function lootAt()
    return shown.loot and "Loot tab" or "roll card"
end
-- While an item is up and nothing waits on the player.
local UP_TIPS = {
    interest = function()
        return "An item is up. Players say if they want it, then rolls are called. (" .. lootAt() .. ")"
    end,
    rolling = function()
        return "Rolls are open. The roll closes when the timer ends. (" .. lootAt() .. ")"
    end,
}
-- What this tab is for, when nothing waits on the player. S may be nil.
local TAB_TIPS = {
    raid = function(S)
        if not S or S.phase == "ended" then
            -- The same test as the Raid tab's New raid button (canLead and the full view).
            local lead = not IsInGroup() or UnitIsGroupLeader("player") or UnitIsGroupAssistant("player")
            if lead and NS.FullView() then
                return "No raid running. Start one here with New raid."
            end
            return "No raid running. Pick your loot spec now, and star items you want in the Catalogue."
        elseif S.phase == "reserve" then
            return "Wishlists are open: up to 5 items. Wished by you alone, an item is yours if it is your first win. Wished by several, they roll."
        end
        return "The raid is on. One item each before anyone gets two. Loot shows on the " .. lootAt() .. "."
    end,
    loot = function(S)
        if S and S.phase == "live" then
            return "Waiting for the next boss. Its items show up here, and you will be told when to click."
        end
        return "Items from each boss show here during a raid. Pick one to see who it suits."
    end,
    history = function()
        if next(NS.DB.history) == nil then
            return "Raids show here as they are played. Import raids adds ones from before the addon."
        end
        return "Pick a raid on the left to see who won what. Discord gives it as text to paste."
    end,
    stats = function()
        return "Who came to how many raids, and how many items each player won. Hover a player or a heading for more."
    end,
    catalog = function()
        local S = NS.S()
        if S and S.phase ~= "ended" and not NS.WishesOpen(S) then
            return "Wishlists are closed for tonight. Stars count from the next raid."
        end
        if UI.catMore then -- set by the Catalogue: its list stops at a cap
            return "Showing the first matches only. Type more in the search, or pick a boss, to see the rest."
        end
        return "Tick My spec to see items for you. Click an item, then Wish to star it."
    end,
    versions = function()
        return "Who has the addon. Whisper link sends the download to group members without it."
    end,
    commands = function()
        return "Every command. Run does it now, How shows what to type."
    end,
    help = function()
        return "Search, or open a section. The two guides at the top walk through a raid night."
    end,
}

-- Steps -> the button that glows when its tab is shown.
local STEP_BUTTON = {
    want = wantBtn,
    roll = rollBtn,
    close = closeBtn,
    call = callBtn,
    add = addLootBtn,
    start = startBtn,
}
UI.STEP_BUTTON = STEP_BUTTON -- RLC_UI_Raid.lua adds its buttons
local glowing -- the frame glowing now
local function glowOnly(target)
    if glowing ~= target then
        if glowing then
            glowing.SetGlow(false)
        end
        if target then
            target.SetGlow(true)
        end
        glowing = target
    end
end

local mmButton
UI.refresh.loot = refreshLoot

local function refreshNow()
    pendingRefresh = false
    if not NS.DB then
        return
    end
    local S = NS.S()
    layoutTabs() -- the view follows the group, the guild and the raid
    if f:IsShown() and not shown[PARENT_TAB[current] or current] then
        showPage("raid") -- that tab went with a role this player lost
    end
    -- A new item up for rolls pops the window open on the Loot page. A
    -- raider without the Loot tab gets the roll card alone.
    local active = S and S.phase ~= "ended" and S.active
    if active and active ~= lastActive then
        selKey, selPlayer = active, nil
        if not f:IsShown() and shown.loot then
            current = "loot"
            NS.Show()
        end
    end
    lastActive = active
    if S and (not selKey or not S.items[selKey]) then
        selKey = S.active or S.order[#S.order]
    end
    trackUp(S)
    if UI.card then
        UI.card(S) -- the roll card (RLC_UI_Card.lua): shown with the window closed too
    end
    if UI.wishWindow then
        UI.wishWindow(S) -- the Ask for wishlists window (RLC_UI_Raid.lua), likewise
    end
    local step = myStep(S)
    if mmButton then
        mmButton.SetGlow(step ~= nil and not step.soft)
    end
    if not f:IsShown() then
        glowOnly(nil)
        return
    end
    applyOpacity() -- again on every redraw: a skin addon may dress the window after it opened
    -- An optional step stays on its own tab: elsewhere the page keeps its
    -- own hint, and no tab glows for something that can wait.
    if step and step.soft and step.tab ~= current then
        step = nil
    end
    -- The step's button, or its item's row when another item is selected,
    -- or its tab when another tab is shown. Never a tab the player does not
    -- see: a raider's want and roll are on the roll card.
    local target
    rowGlowKey = nil
    if step and step.tab ~= current then
        target = shown[step.tab] and tabs[step.tab] or nil
    elseif step and step.key and step.key ~= selKey then
        rowGlowKey = step.key
    elseif step then
        target = STEP_BUTTON[step.id]
    end
    glowOnly(target)
    if notice and GetTime() >= notice.untilT then
        notice = nil
    end
    if notice then
        local color = notice.info == "joke" and "|cffff3333" or notice.info and "|cffffffff" or "|cffff8800"
        nextText:SetText(color .. notice.text .. "|r")
        if notice.info == "joke" then
            nextBox:SetBackdropBorderColor(1, 0.2, 0.2, 1)
        elseif notice.info then
            nextBox:SetBackdropBorderColor(0.4, 0.35, 0.25, 1)
        else
            nextBox:SetBackdropBorderColor(1, 0.3, 0.1, 1)
        end
    elseif step then
        local where = step.tab ~= current and (shown[step.tab] and TAB_NAME[step.tab] .. " tab" or lootAt())
        -- Gold in the text itself: a UI skin recolours the font, not escapes.
        nextText:SetText("|cffffd100" .. step.text .. "|r" .. (where and ("  |cffffffff(" .. where .. ")|r") or ""))
        nextBox:SetBackdropBorderColor(1, 0.82, 0, 0.9) -- a gold edge while something waits on you
    else
        -- An item up for interest or rolls says so on every tab, not the
        -- tab's own "waiting for a boss" line.
        local up = S and S.phase ~= "ended" and S.active and S.items[S.active]
        local tip = up and UP_TIPS[up.state] or TAB_TIPS[current]
        nextText:SetText(tip and ("|cffaaaaaa" .. tip(S) .. "|r") or "")
        nextBox:SetBackdropBorderColor(0.4, 0.35, 0.25, 1)
    end
    -- The session's status lives in the title, so the tab row has room.
    -- An ended raid is not named: the Raid tab says no raid is running.
    if S and S.phase ~= "ended" then
        f:SetTitle("Raid Loot Controller - " .. (S.title or "") .. " - " .. (PHASE_TEXT[S.phase] or ""))
    else
        f:SetTitle("Raid Loot Controller")
    end
    local draw = UI.refresh[current]
    if draw then -- nil only if that page's file failed to load, which has thrown its own error
        draw(S)
    end
    flyoutSync()
end

-- Coalesced to once per frame: a snapshot applies dozens of ops at once.
function NS.Refresh()
    if not pendingRefresh then
        pendingRefresh = true
        C_Timer.After(0, refreshNow)
    end
end

local restored = false
function NS.Show()
    if not restored then
        restored = true
        restoreWindow()
    end
    f:Show()
    showPage(current)
end

function NS.Toggle()
    if f:IsShown() then
        f:Hide()
    else
        NS.Show()
    end
end

-- ---- minimap button ------------------------------------------------------------------
-- Left-click opens the window, right-click opens the Catalogue, drag to move
-- it round the minimap edge. /rlc minimap hides or shows it. Same shape as
-- the WoWClearance button, which is measured working on this client.
-- The icon is the CurseForge logo at 64x64 (RaidLootController.tga, made
-- from docs/logo.png), also the .toc's IconTexture.
local ICON = "Interface\\AddOns\\RaidLootController\\RaidLootController"

-- The standard minimap-button library, when another addon (a button
-- bag) has loaded it. RLC ships no libraries, but such collectors
-- wrap any other button with a "custom button" notice in place of our
-- tooltip. So with the library present the button is registered through
-- it (the WoWClearance pattern), and the kit button is the fallback.
local function dbIcon()
    local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
    local lib = LibStub and LibStub("LibDBIcon-1.0", true)
    return LDB and lib, LDB
end

-- The library reads and writes position and hidden state in this table.
-- It stays empty, so both map onto RLC's own saved fields (and follow the
-- demo's swapped NS.DB).
local iconDB = setmetatable({}, {
    __index = function(_, k)
        if k == "minimapPos" then
            return NS.DB.minimapAngle or 145
        elseif k == "hide" then
            return NS.DB.minimapButton == false
        end
    end,
    __newindex = function(_, k, v)
        if k == "minimapPos" and type(v) == "number" then
            NS.DB.minimapAngle = v
        elseif k == "hide" then
            NS.DB.minimapButton = not v
        end
    end,
})

local function onMinimapClick(_, button)
    if button == "RightButton" then
        current = "catalog"
        NS.Show()
    else
        NS.Toggle()
    end
end

local function onMinimapEnter(self)
    local lines, S = {}, NS.S()
    if S and S.phase ~= "ended" then
        lines[1] = (S.title or "") .. " - " .. (PHASE_TEXT[S.phase] or "")
        local item = S.active and S.items[S.active]
        if item then
            lines[2] = "Up now: " .. NS.LinkOf(item.itemString)
        end
    end
    NS.Kit.MinimapTooltip(
        self,
        "Raid Loot Controller",
        "ff8800",
        lines,
        "Left-click: open  |  Right-click: catalogue  |  Drag: move"
    )
end

local function createMinimapButton()
    -- Not created at all when hidden: parenting a frame to the minimap is
    -- itself what some minimap replacements react badly to.
    if mmButton or NS.DB.minimapButton == false then
        return
    end
    local lib, LDB = dbIcon()
    if lib then
        local obj = LDB:GetDataObjectByName("RaidLootController")
            or LDB:NewDataObject("RaidLootController", {
                type = "launcher",
                label = "Raid Loot Controller",
                icon = ICON,
                OnClick = onMinimapClick,
                OnEnter = onMinimapEnter,
                OnLeave = GameTooltip_Hide,
            })
        lib:Register("RaidLootController", obj, iconDB)
        mmButton = lib:GetMinimapButton("RaidLootController")
    end
    if not mmButton then
        mmButton = NS.Kit.MinimapButton({
            name = "RaidLootControllerMinimapButton",
            icon = ICON, -- the logo, same as the .toc icon
            db = NS.DB,
            key = "minimapAngle",
            angle = 145, -- WoWClearance's sits at 190: keep them apart
            onClick = onMinimapClick,
            onEnter = onMinimapEnter,
        })
    end
    AddGlow(mmButton, "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    NS.Refresh() -- sets its glow
end

function NS.SetMinimapButton(show)
    NS.DB.minimapButton = show
    if show then
        createMinimapButton()
    end
    local lib = dbIcon()
    if lib and lib:GetMinimapButton("RaidLootController") then
        if show then
            lib:Show("RaidLootController")
        else
            lib:Hide("RaidLootController")
        end
    elseif mmButton then
        mmButton:SetShown(show)
    end
end

NS.On("PLAYER_LOGIN", createMinimapButton)
-- The minimap button pulses while this player has a next step (refreshNow),
-- so a player who closed the window still sees it. A boss fight greys
-- Call roll, and the leader gets New raid on joining a raid.
NS.On("ENCOUNTER_START", NS.Refresh)
NS.On("ENCOUNTER_END", NS.Refresh)
NS.On("PARTY_LEADER_CHANGED", NS.Refresh)
