using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using BaseLib.Abstracts;
using BaseLib.Utils;
using MegaCrit.Sts2.Core.Commands;
using MegaCrit.Sts2.Core.Entities.Cards;
using MegaCrit.Sts2.Core.GameActions.Multiplayer;
using MegaCrit.Sts2.Core.Localization.DynamicVars;
using MegaCrit.Sts2.Core.Models.Powers;
using MegaCrit.Sts2.Core.ValueProps;

namespace Denia;

/// <summary>松针岩绒卷 — Uncommon Skill, 1e. 3(6) vuln, draw 1(2). VM强化: +2 str.</summary>
[Pool(typeof(DeniaCardPool))]
public sealed class DeniaPineNeedleRockFloss : DeniaCard
{
    public override int CurrentVirtualMatterCost => 4;

    public override string PortraitPath =>
        "res://images/packed/card_portraits/denia/card_face_pine_needle_rock_floss.png";

    public DeniaPineNeedleRockFloss()
        : base(1, CardType.Skill, CardRarity.Uncommon, TargetType.AnyEnemy) { }

    public override List<(string, string)>? Localization => new CardLoc(Title: "松针岩绒卷",
            Description: "对目标附加{IfUpgraded:show:6|3}层[color=#9A6A18]易伤[/color]，抽{IfUpgraded:show:2|1}张牌。\n虚质强化：获得2点[color=#9A6A18]力量[/color]。");

    protected override async Task OnPlay(PlayerChoiceContext ctx, CardPlay play)
    {
        ArgumentNullException.ThrowIfNull(play.Target);

        int vulnAmount = IsUpgraded ? 6 : 3;
        await PowerCmd.Apply<VulnerablePower>(ctx, play.Target, vulnAmount, Owner.Creature, this);
        await CardPileCmd.Draw(ctx, IsUpgraded ? 2 : 1, Owner);

        if (await TrySpendVirtualMatter(play))
            await PowerCmd.Apply<StrengthPower>(ctx, Owner.Creature, 2, Owner.Creature, this);
    }

    protected override void OnUpgrade() { }
}
