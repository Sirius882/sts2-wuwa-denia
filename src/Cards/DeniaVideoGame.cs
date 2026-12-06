#nullable enable
using System.Collections.Generic;
using System.Threading.Tasks;
using BaseLib.Abstracts;
using MegaCrit.Sts2.Core.Commands;
using MegaCrit.Sts2.Core.Entities.Cards;
using MegaCrit.Sts2.Core.GameActions.Multiplayer;
using MegaCrit.Sts2.Core.HoverTips;

namespace Denia;

/// <summary>电玩 — Rare Power, 2e. On first Fusion Burst detonation each turn, add 1 拉海洛方块(+) to Hand.</summary>
public sealed class DeniaVideoGame : DeniaCard
{
    public override string PortraitPath =>
        "res://images/packed/card_portraits/denia/card_face_video_game.png";

    public DeniaVideoGame()
        : base(2, CardType.Power, CardRarity.Rare, TargetType.Self) { }

    protected override IEnumerable<IHoverTip> ExtraHoverTips
    {
        get
        {
            foreach (var tip in base.ExtraHoverTips)
                yield return tip;

            yield return HoverTipFactory.FromCard<DeniaLahaiRoiCube>(IsUpgraded);
        }
    }

    public override List<(string, string)>? Localization => new CardLoc(
        Title: "电玩",
        Description: "每回合首次[color=#9A6A18]聚爆[/color][color=#9A6A18]引爆[/color]时，向手牌中加入1张{IfUpgraded:show:“拉海洛方块+”|“拉海洛方块”}。");

    protected override async Task OnPlay(PlayerChoiceContext ctx, CardPlay play)
    {
        if (IsUpgraded)
            await PowerCmd.Apply<DeniaVideoGamePlusPower>(ctx, Owner.Creature, 1, Owner.Creature, this);
        else
            await PowerCmd.Apply<DeniaVideoGamePower>(ctx, Owner.Creature, 1, Owner.Creature, this);
    }

    protected override void OnUpgrade() { }
}
