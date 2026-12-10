local transport = RemoteTransport

local perks = {
    kaamoVipOptionHelp = {
        "\n持卡会员可使用远程运输服务。飞行或停靠时可寄存，停靠后可取回。每批消耗 1 个能量元。",
        "\nMembers can use Remote Transport Service. Send cargo in flight or while docked, and retrieve it while docked. Each shipment costs 1 Energy Cell."
    },
    kaamoVipText = {
        "\n\n卡莫会为 VIP 会员转运货物。航行中可以把货物寄往俱乐部仓库。取回时，由停靠空间站的泊位信标校准。每批消耗 1 个能量元。",
        "\n\nKaamo handles remote freight for VIP members. Send cargo to the club while in flight. For retrieval, the dock's berth beacon guides the transfer. Each shipment costs 1 Energy Cell."
    },
    kaamoVipRow = { " · 远程运输服务", " · Remote Transport Service" },
    kaamoVipBought = {
        "\n\n远程运输服务现已开通。停靠时可在机库寄存和取回。飞行中的寄存在「行动」菜单。",
        "\n\nYour remote transport service is active. Send or retrieve cargo from the hangar, or use the Actions menu to send cargo in flight."
    }
}

game.patch("GoF2Remake.Data.Localization", "Extra", function(original, key, fallback)
    local native = original(key, fallback)
    local perk = perks[key]
    if not perk or not transport.single_player() then return native end
    return native .. transport.text(perk[1], perk[2])
end, "string, string")
