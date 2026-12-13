-- PukeyCheats: F1 menu, F2 always sober, F3 reveal glasses, F4 bust opponent, F5 infinite coins, F6 sober once, F7 pick lowest, F8 auto pick, Left/Right pick glass, F9 mark/unmark glass, F10 clear marks, PgUp/PgDn change value (Shift = 10)
local alwaysSober = false
local infiniteCoins = false
local autoPick = false
local alcoholValue = 50      -- alcohol value written to the glasses (5 to 99)
local ALCOHOL_MIN, ALCOHOL_MAX = 5, 99

local function log(msg) print("[PukeyCheats] " .. msg .. "\n") end

local function each(className, fn)
    for _, obj in ipairs(FindAllOf(className) or {}) do
        if obj:IsValid() then
            local ok, err = pcall(fn, obj)
            if not ok then log(className .. " error: " .. tostring(err)) end
        end
    end
end

local function withStatus(className, fn)
    each(className, function(drinker)
        local status = drinker.DrinkerStatus
        if status:IsValid() then fn(status) end
    end)
end

local function sober()
    withStatus("BCS_Drinker_Player", function(s)
        if s.AlcoholCurrent > 0 then s:SetCurrentAlcohol(0, true) end
    end)
end


-- Finds the free glass with the least alcohol, then selects and confirms it through the game's selection system.
local function pickLowest()
    local selection
    each("BCS_ActorSelectionSubsystem", function(sub) selection = sub end)
    if not selection then log("Pick: selection system not found") return end
    if not selection:IsSelectionEnabled() then log("Pick: not your turn to select") return end

    local best, bestValue
    each("BP_Glass_C", function(glass)
        local drink = glass.DrinkData
        if drink:IsValid() and not glass.SelectedBy:IsValid() and not glass.IsSelected then
            local value = drink.Alcohol * glass.EffectToDrink.Multiplier
            if not bestValue or value < bestValue then best, bestValue = glass, value end
        end
    end)
    if not best then log("Pick: no free glass") return end

    selection:SetSelectedActor(best)
    log("Selected glass with value " .. tostring(bestValue))

    -- First try: run the same handler as the player's interact key.
    each("BP_PlayerController_MainGame_C", function(controller)
        controller:InpActEvt_IA_Interact_K2Node_EnhancedInputActionEvent_0({}, 0.0, 0.0, nil)
    end)

    -- Backup: if the glass is still waiting a moment later, select it directly.
    ExecuteWithDelay(800, function()
        ExecuteInGameThread(function()
            if not (best:IsValid() and selection:IsValid()) then return end
            if best.SelectedBy:IsValid() or best.IsSelected or not selection:IsSelectionEnabled() then
                log("Pick: confirmed by interact")
                return
            end
            each("BCS_Drinker_Player", function(player)
                log("Pick: interact did nothing, selecting the glass directly")
                best:Select(player)
            end)
        end)
    end)
end

-- Glass selector: only glasses you mark get the chosen alcohol value; unmarked glasses are never touched.
local cursor = 1
local marks = {}      -- glass address -> glass
local originals = {}  -- drink address -> alcohol value before we changed it

local function addr(obj) return tostring(obj:GetAddress()) end
local function fmt(v) return type(v) == "number" and string.format("%g", v) or tostring(v) end

-- Free glasses in a stable left-to-right order.
local function glassList()
    local list = {}
    each("BP_Glass_C", function(glass)
        local drink = glass.DrinkData
        if drink:IsValid() and not glass.SelectedBy:IsValid() and not glass.IsSelected then
            list[#list + 1] = glass
        end
    end)
    table.sort(list, function(a, b)
        local la, lb = a:K2_GetActorLocation(), b:K2_GetActorLocation()
        if la.Y ~= lb.Y then return la.Y < lb.Y end
        return la.X < lb.X
    end)
    return list
end

-- Highlights the cursor glass the same way the game highlights a hovered one (never confirms it).
local function highlightCursor()
    local glass = glassList()[cursor]
    if not glass then return end
    each("BCS_ActorSelectionSubsystem", function(sub)
        if sub:IsSelectionEnabled() then sub:SetSelectedActor(glass) end
    end)
end

local function moveCursor(delta)
    local list = glassList()
    if #list == 0 then log("Selector: no free glass") return end
    cursor = ((cursor - 1 + delta) % #list) + 1
    highlightCursor()
    log("Selector: glass " .. cursor .. " of " .. #list)
end

-- Puts a drink's original alcohol back, unless another marked glass still uses the same drink data.
local function restore(drink)
    local key = addr(drink)
    for _, g in pairs(marks) do
        if g:IsValid() and g.DrinkData:IsValid() and addr(g.DrinkData) == key then return end
    end
    if originals[key] ~= nil then
        drink.Alcohol = originals[key]
        originals[key] = nil
    end
end

local function toggleMark()
    local glass = glassList()[cursor]
    if not glass then log("Mark: no glass under the selector") return end
    local key, drink = addr(glass), glass.DrinkData
    if marks[key] then
        marks[key] = nil
        restore(drink)
        log("Glass " .. cursor .. " unmarked")
    else
        local dkey = addr(drink)
        if originals[dkey] == nil then originals[dkey] = drink.Alcohol end
        marks[key] = glass
        drink.Alcohol = alcoholValue
        log("Glass " .. cursor .. " set to " .. alcoholValue)
    end
end

local function clearMarks()
    local old = marks
    marks = {}
    for _, g in pairs(old) do
        if g:IsValid() and g.DrinkData:IsValid() then restore(g.DrinkData) end
    end
    log("All marks cleared")
end

-- Keeps marked glasses at the chosen value and forgets glasses that no longer exist.
local function applyMarks()
    for key, g in pairs(marks) do
        if g:IsValid() and g.DrinkData:IsValid() then
            g.DrinkData.Alcohol = alcoholValue
        else
            marks[key] = nil
        end
    end
end

local function glassText()
    local list = glassList()
    if #list == 0 then return "No free glasses" end
    if cursor > #list then cursor = #list end
    local counts = {}
    for _, g in ipairs(list) do
        local k = addr(g.DrinkData)
        counts[k] = (counts[k] or 0) + 1
    end
    local lines = {}
    for i, g in ipairs(list) do
        local d = g.DrinkData
        lines[#lines + 1] = (i == cursor and ">  " or "    ") .. "Glass " .. i .. "    " .. fmt(d.Alcohol)
            .. (marks[addr(g)] and "    † HIGH" or "")
            .. (counts[addr(d)] > 1 and "    (shared)" or "")
    end
    return table.concat(lines, "\n")
end

-- On-screen menu (F5), styled after the game: plum panel, pink and lilac frame, white italic text.
local menu, toggleRow, coinRow, autoRow, alcoRow, glassRow

local function new(path, outer)
    return StaticConstructObject(StaticFindObject(path), outer)
end

-- Colours are picked in sRGB (as seen on screen) and converted to linear for Unreal.
local function rgb(r, g, b, a)
    local function lin(c) return (c / 255) ^ 2.2 end
    return {R = lin(r), G = lin(g), B = lin(b), A = a or 1}
end

local PINK, LILAC, PLUM = rgb(240, 98, 140), rgb(170, 140, 170), rgb(24, 12, 26, 0.94)
local WHITE, ROSE = rgb(255, 255, 255), rgb(255, 170, 195)

local function gameFont()
    for _, pattern in ipairs({"DialogueText", "WB_MainGame_Board_Drink"}) do
        for _, t in ipairs(FindAllOf("TextBlock") or {}) do
            if t:IsValid() and t:GetFullName():find(pattern) then return t.Font end
        end
    end
    log("Game font not found, using default")
end

local function box(tree, colour, pad)
    local border = new("/Script/UMG.Border", tree)
    border:SetBrushColor(colour)
    border:SetPadding({Left = pad, Top = pad, Right = pad, Bottom = pad})
    return border
end

local function row(tree, list, font, text, size, colour)
    local t = new("/Script/UMG.TextBlock", tree)
    if font then t:SetFont(font) end
    local own = t.Font
    own.Size = size
    t:SetFont(own)
    t:SetColorAndOpacity({SpecifiedColor = colour, ColorUseRule = 0})
    t:SetShadowOffset({X = 2, Y = 2})
    t:SetShadowColorAndOpacity(rgb(0, 0, 0, 0.8))
    t:SetText(FText(text))
    list:AddChildToVerticalBox(t)
    return t
end

local function refresh()
    if toggleRow and toggleRow:IsValid() then
        toggleRow:SetText(FText("F2    Always sober" .. (alwaysSober and "    † ON" or "")))
        toggleRow:SetColorAndOpacity({SpecifiedColor = alwaysSober and PINK or WHITE, ColorUseRule = 0})
    end
    if coinRow and coinRow:IsValid() then
        coinRow:SetText(FText("F5    Infinite coins" .. (infiniteCoins and "    † ON" or "")))
        coinRow:SetColorAndOpacity({SpecifiedColor = infiniteCoins and PINK or WHITE, ColorUseRule = 0})
    end
    if alcoRow and alcoRow:IsValid() then
        alcoRow:SetText(FText("PgUp/PgDn    Glass alcohol:  " .. alcoholValue))
    end
    if glassRow and glassRow:IsValid() then
        glassRow:SetText(FText(glassText()))
    end
    if autoRow and autoRow:IsValid() then
        autoRow:SetText(FText("F8    Auto pick" .. (autoPick and "    † ON" or "")))
        autoRow:SetColorAndOpacity({SpecifiedColor = autoPick and PINK or WHITE, ColorUseRule = 0})
    end
end

local function openMenu()
    menu = new("/Script/UMG.UserWidget", FindFirstOf("GameInstance"))
    local tree = new("/Script/UMG.WidgetTree", menu)
    menu.WidgetTree = tree

    local outer, gap, line = box(tree, PINK, 3), box(tree, PLUM, 7), box(tree, LILAC, 1)
    local inner = box(tree, PLUM, 22)
    local list = new("/Script/UMG.VerticalBox", tree)
    -- The canvas slot auto-sizes, so the frame always fits its text.
    local canvas = new("/Script/UMG.CanvasPanel", tree)
    tree.RootWidget = canvas
    local slot = canvas:AddChildToCanvas(outer)
    slot:SetAutoSize(true)
    slot:SetPosition({X = 32, Y = 32})
    outer:SetContent(gap)
    gap:SetContent(line)
    line:SetContent(inner)
    inner:SetContent(list)

    local font = gameFont()
    row(tree, list, font, "†  CHEATS  †", 34, PINK)
    row(tree, list, font, " ", 10, WHITE)
    toggleRow = row(tree, list, font, "", 24, WHITE)
    row(tree, list, font, "F3    Reveal glasses", 24, WHITE)
    row(tree, list, font, "F4    Bust opponent", 24, WHITE)
    coinRow = row(tree, list, font, "", 24, WHITE)
    row(tree, list, font, "F6    Sober up", 24, WHITE)
    row(tree, list, font, "F7    Pick lowest glass", 24, WHITE)
    autoRow = row(tree, list, font, "", 24, WHITE)
    alcoRow = row(tree, list, font, "", 24, WHITE)
    row(tree, list, font, "Left/Right    Select glass", 24, WHITE)
    row(tree, list, font, "F9    Mark / unmark glass", 24, WHITE)
    row(tree, list, font, "F10    Clear all marks", 24, WHITE)
    glassRow = row(tree, list, font, "", 20, ROSE)
    row(tree, list, font, " ", 10, WHITE)
    row(tree, list, font, "F1    Close", 18, ROSE)
    row(tree, list, font, " ", 10, WHITE)
    row(tree, list, font, "Made by glitchythemodder_90474", 15, LILAC)
    row(tree, list, font, "on Discord", 15, LILAC)
    refresh()

    menu:AddToViewport(1000)
    menu:SetVisibility(3) -- visible, but never blocks mouse clicks
end

RegisterKeyBind(Key.F1, function()
    ExecuteInGameThread(function()
        if menu and menu:IsValid() and menu:IsInViewport() then
            menu:RemoveFromParent()
        else
            local ok, err = pcall(openMenu)
            if not ok then log("Menu error: " .. tostring(err)) end
        end
    end)
end)

RegisterKeyBind(Key.F2, function()
    alwaysSober = not alwaysSober
    log("Always sober: " .. (alwaysSober and "ON" or "OFF"))
    ExecuteInGameThread(refresh)
end)

LoopAsync(250, function()
    if alwaysSober then ExecuteInGameThread(sober) end
    return false
end)

RegisterKeyBind(Key.F3, function()
    ExecuteInGameThread(function()
        each("BCS_Glass", function(glass) glass:OpenToPlayer(false, nil) end)
        log("Glasses revealed")
    end)
end)

RegisterKeyBind(Key.F4, function()
    ExecuteInGameThread(function()
        withStatus("BCS_Drinker_Bartender", function(s)
            s:SetCurrentAlcohol(s.AlcoholMax + 1, true)
            s:Bust()
        end)
        log("Opponent bust")
    end)
end)

RegisterKeyBind(Key.F6, function()
    ExecuteInGameThread(sober)
    log("Sobered up")
end)

RegisterKeyBind(Key.F5, function()
    infiniteCoins = not infiniteCoins
    log("Infinite coins: " .. (infiniteCoins and "ON" or "OFF"))
    ExecuteInGameThread(refresh)
end)

LoopAsync(500, function()
    if infiniteCoins then
        ExecuteInGameThread(function()
            each("BCS_PlayerProgressSubsystem", function(progress)
                if progress.CurrentCoins < 999999 then progress:SetCoin(999999) end
            end)
        end)
    end
    return false
end)

RegisterKeyBind(Key.F7, function()
    ExecuteInGameThread(pickLowest)
end)

RegisterKeyBind(Key.F8, function()
    autoPick = not autoPick
    log("Auto pick: " .. (autoPick and "ON" or "OFF"))
    ExecuteInGameThread(refresh)
end)

local function changeAlcohol(delta)
    alcoholValue = math.max(ALCOHOL_MIN, math.min(ALCOHOL_MAX, alcoholValue + delta))
    log("Glass alcohol value: " .. alcoholValue)
    ExecuteInGameThread(function() applyMarks() refresh() end)
end

RegisterKeyBind(Key.PAGE_UP, function() changeAlcohol(1) end)
RegisterKeyBind(Key.PAGE_DOWN, function() changeAlcohol(-1) end)
RegisterKeyBind(Key.PAGE_UP, {ModifierKey.SHIFT}, function() changeAlcohol(10) end)
RegisterKeyBind(Key.PAGE_DOWN, {ModifierKey.SHIFT}, function() changeAlcohol(-10) end)

RegisterKeyBind(Key.LEFT_ARROW, function()
    ExecuteInGameThread(function() moveCursor(-1) refresh() end)
end)
RegisterKeyBind(Key.RIGHT_ARROW, function()
    ExecuteInGameThread(function() moveCursor(1) refresh() end)
end)
RegisterKeyBind(Key.F9, function()
    ExecuteInGameThread(function() toggleMark() refresh() end)
end)
RegisterKeyBind(Key.F10, function()
    ExecuteInGameThread(function() clearMarks() refresh() end)
end)

LoopAsync(500, function()
    ExecuteInGameThread(function()
        applyMarks()
        if menu and menu:IsValid() and menu:IsInViewport() then refresh() end
    end)
    return false
end)

LoopAsync(3000, function()
    if autoPick then ExecuteInGameThread(pickLowest) end
    return false
end)

log("Loaded")
