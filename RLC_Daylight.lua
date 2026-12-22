-- RLC_Daylight.lua: when DaylightUI is installed, the window, its flyout, the roll card, the
-- copy window, the Yes/No box, Import raids and the Ask for wishlists popup adopt its look
-- (through its public API only). Turn it off with
-- /rlc daylight (saved as RaidLootControllerDB.daylightLook); that takes a
-- /reload to switch back. Without DaylightUI this file does nothing.
local DUI = rawget(_G, "DaylightUI")
local API = DUI and DUI.API
if not API or API.major ~= 1 then
    if API then -- a DaylightUI this file was not written for: say so once
        print("|cffff8800RaidLoot:|r this DaylightUI version is not supported yet, so the window keeps its own look.")
    end
    return
end

local _, NS = ...
local me = API.For("RaidLootController")

-- The real saved table, never NS.DB: /rlc demo swaps that for a fake one.
local function enabled()
    return not (RaidLootControllerDB and RaidLootControllerDB.daylightLook == false)
end

local kit -- Daylight's Kit, handed over when the skin runs
local pending = {}
local swept = {}

-- Our own boxes draw a backdrop of their own: clear it, then use the inset look.
-- Not the Next box: its border colour says what kind of line it holds.
local function sweep(root)
    for _, child in ipairs({ root:GetChildren() }) do
        if child ~= NS.UI.nextBox and child.GetBackdrop and child:GetBackdrop() then
            child:SetBackdrop(nil)
            kit.Inset(child)
        end
        sweep(child)
    end
end

local function dress(frame)
    if not kit or not enabled() then
        return
    end
    if not swept[frame] then
        swept[frame] = true
        sweep(frame)
    end
    kit.Auto(frame, { shownOnly = true, skip = { [NS.UI.nextBox or frame] = true } })
end

-- Rows and Help entries are made as pages fill, so dress again after each
-- redraw (one pass per frame at most).
local function schedule(frame)
    if not kit or not frame or pending[frame] then
        return
    end
    pending[frame] = true
    C_Timer.After(0, function()
        pending[frame] = nil
        dress(frame)
    end)
end

local function skinMain()
    local f = _G.RaidLootControllerFrame
    if not f then
        return false
    end
    kit.Window(f)
    f:HookScript("OnShow", function()
        schedule(f)
    end)
    dress(f)

    local fly = _G.RaidLootControllerFlyout
    if fly then
        fly:SetBackdrop(nil)
        kit.Panel(fly)
        fly:HookScript("OnShow", function()
            schedule(fly)
        end)
    end

    -- The Yes/No box, made at load: dressed like the flyout.
    local confirm = _G.RaidLootControllerConfirm
    if confirm then
        confirm:SetBackdrop(nil)
        kit.Panel(confirm)
        confirm:HookScript("OnShow", function()
            schedule(confirm)
        end)
    end

    -- Import raids and the Ask for wishlists popup are made on first use;
    -- their builders call this.
    NS.UI.dressWindow = function(w)
        if enabled() then
            kit.Window(w)
            w:HookScript("OnShow", function()
                schedule(w)
            end)
            schedule(w)
        end
    end

    -- The roll card keeps its own shell (its edge is the item's quality
    -- colour); only its buttons, X and timer bar take the look.
    -- Named, not found by Kit.Auto: the card is hidden when the skin runs.
    local card = NS.UI.cardFrame
    if card and card.buttons then
        for _, b in ipairs(card.buttons) do
            kit.Button(b)
        end
        kit.Close(card.closeBtn)
    end

    -- The copy window is made on first use by NS.Kit.ShowCopy.
    local showCopy = NS.Kit.ShowCopy
    NS.Kit.ShowCopy = function(...)
        local copy = showCopy(...)
        if copy and not copy.daylightSkinned and enabled() then
            copy.daylightSkinned = true
            kit.Window(copy)
        end
        schedule(copy)
        return copy
    end

    local refresh = NS.Refresh
    NS.Refresh = function(...)
        refresh(...)
        schedule(f)
    end
    me.On("StyleChanged", function()
        schedule(f)
    end)
end

me.RegisterSkin("RaidLootController", function(Kit)
    if not enabled() or kit then
        return
    end
    kit = Kit
    if skinMain() == false then
        kit = nil
        return false
    end
end)

-- /rlc daylight: the option, listed on the Commands page beside "minimap".
local at = #NS.Commands + 1
for i, c in ipairs(NS.Commands) do
    if c.cmd == "minimap" then
        at = i + 1
    end
end
table.insert(NS.Commands, at, {
    section = "Everyone",
    cmd = "daylight",
    text = "DaylightUI look for the window (needs DaylightUI). Switching it off takes a /reload.",
    state = enabled,
    fn = function()
        RaidLootControllerDB.daylightLook = not enabled()
        if enabled() and not kit then
            NS.Print("DaylightUI look on after /reload.")
        elseif enabled() then
            NS.Print("DaylightUI look on.")
            schedule(_G.RaidLootControllerFrame)
        else
            NS.Print("DaylightUI look off after /reload.")
        end
    end,
})
