local workshop = KaamoWorkshop
local session = game.type("GoF2Remake.Data.Session")
local localization = game.type("GoF2Remake.Data.Localization")
local item_info = game.type("GoF2Remake.UI.ItemInfo")
local button_type = game.type("UnityEngine.UIElements.Button")

local dialogue = {
    [38001] = {
        role = { "主武器技师", "Primary weapons technician" },
        intro = {
            "卡莫的机库还有空位。你要多装一门主炮，我可以给你的火控再接一副挂架。",
            "There's room in Kaamo's hangar. If you want another gun up front, I can wire a new mount into your fire control."
        },
        complete = {
            "新挂架已经接进火控了。回机库装上炮，出了卡莫再试射。",
            "The new mount is tied into your fire control. Fit a gun in the hangar and try it once you're clear of Kaamo."
        }
    },
    [38002] = {
        role = { "炮塔技师", "Turret technician" },
        intro = {
            "想让船尾少挨点打？我能加个炮塔座。炮塔你自己挑，我负责让它转得开。",
            "Tired of taking hits from behind? I can fit another turret ring. You pick the turret. I'll give it room to turn."
        },
        complete = {
            "炮塔座装牢了，回转也没问题。去挑门炮塔，下回让海盗再来试试。",
            "The ring's bolted down and turns cleanly. Fit a turret and let the next pirate try your tail."
        }
    },
    [38003] = {
        role = { "副武器技师", "Secondary weapons technician" },
        intro = {
            "导弹、鱼雷、水雷。你习惯用哪一种都行。我可以再给你留一条独立的发射线路。",
            "Missiles, torpedoes, mines. Whatever you prefer to carry, I can give it a launch circuit of its own."
        },
        complete = {
            "新发射线路接好了，我单独做了标记。回机库装上你顺手的副武器就行。",
            "The new launch circuit is wired and labeled. Fit whichever secondary weapon you prefer back in the hangar."
        }
    }
}

local function line(lines)
    return workshop.text(lines[1], lines[2])
end

local function mechanic_offer(chat)
    return chat and KaamoMechanics and KaamoMechanics.offer(chat.Agent)
end

local function offer_name(offer)
    return workshop.text(offer.zh, offer.en)
end

local function confirm_slot(panel, chat, menu, offer)
    if game.field(panel, "chat") ~= chat then return end
    menu:PlayRelease()
    local quote = workshop.quote(offer.id)
    if not quote.canBuy then
        menu:ShowToast(quote.reason, false)
        return
    end
    local ship = session.ShipIndex
    local mods = session.ShipMods
    local name = item_info.ShipName(ship)
    local price = item_info.Credits(quote.price)
    local slot = offer_name(offer)
    local prompt = workshop.text(
        "花费" .. price .. "为「" .. name .. "」加装 1 个" .. slot .. "？",
        "Add one " .. slot:lower() .. " to the " .. name .. " for " .. price .. "?")
    menu:ShowDialog(prompt, function()
        if game.field(panel, "chat") ~= chat or session.ShipMods ~= mods then
            menu:ShowToast(workshop.text("飞船或对话已变，请重新确认", "Ship or conversation changed. Review the offer again."), false)
            return
        end
        local bought, message = workshop.purchase(offer.id, quote.price, ship, quote.level)
        if not bought then
            menu:ShowToast(message, false)
            return
        end
        game.setField(chat, "Text", line(dialogue[offer.id].complete))
        game.call(panel, "AfterDeal", chat)
    end, false)
end

game.patch("GoF2Remake.Data.LoungeChat", "Start", function(original, chat)
    local offer = mechanic_offer(chat)
    if not offer then return original(chat) end
    game.setField(chat, "Text", line(dialogue[offer.id].intro))
    game.setField(chat, "closing", true)
    game.call(chat, "SetChoices")
end)

-- Only the short names stay over the figures. The drawer has a separate role line.
game.patch("GoF2Remake.UI.LoungePanel", "RefreshMarks", function(original, panel)
    original(panel)
    local level = game.field(panel, "level")
    local rows = game.field(panel, "rows")
    for index = 0, rows.Count - 1 do
        local offer = KaamoMechanics.offer(level:VisitorAgent(index))
        if offer then
            local titles = rows[index]:ElementAt(0)
            titles:ElementAt(1).text = line(dialogue[offer.id].role)
        end
    end
end)

game.patch("GoF2Remake.UI.LoungePanel", "ShowChat", function(original, panel)
    original(panel)
    if not workshop.available() then return end
    local chat = game.field(panel, "chat")
    local offer = mechanic_offer(chat)
    if not offer then return end

    local role = line(dialogue[offer.id].role)
    game.field(panel, "chatSub").text = localization.Get(406 + chat.Agent.race) .. " · " .. role
    local menu = game.field(panel, "menu")
    local choices = game.field(panel, "choices")
    local choice_buttons = game.field(panel, "choiceButtons")
    local quote = workshop.quote(offer.id)
    local button = button_type.__new(function() confirm_slot(panel, chat, menu, offer) end)
    local price = quote.price > 0 and (" · " .. item_info.Credits(quote.price)) or ""
    local reason = quote.canBuy and "" or (" · " .. quote.reason)
    button.text = offer_name(offer) .. "  " .. quote.level .. "/" .. quote.cap .. price .. reason
    button:AddToClassList("station-button")
    button:AddToClassList("chat-choice")
    button:AddToClassList("gof-semibold")
    choices:Insert(0, button)
    choice_buttons:Insert(0, button)
    menu:Focus(button)
end)
