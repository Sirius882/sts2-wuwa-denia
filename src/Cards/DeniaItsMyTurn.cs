using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using AemeathWw.Scripts;
using BaseLib.Abstracts;
using BaseLib.Utils;
using MegaCrit.Sts2.Core.Commands;
using MegaCrit.Sts2.Core.Entities.Cards;
using MegaCrit.Sts2.Core.GameActions.Multiplayer;
using MegaCrit.Sts2.Core.Localization.DynamicVars;
using MegaCrit.Sts2.Core.Models;
using MegaCrit.Sts2.Core.ValueProps;
using TuneStrain;

namespace Denia;

/// <summary>到我的回合啦 — Rare Attack.</summary>
[Pool(typeof(DeniaCardPool))]
public sealed class DeniaItsMyTurn : DeniaCard
{
    public override int CurrentDarkCoreCost => 1;

    public override IEnumerable<CardKeyword> CanonicalKeywords =>
        new[] { TuneStrainKeywords.TuneStrainResponse };

    protected override IEnumerable<DynamicVar> CanonicalVars =>
        new[] { new DamageVar(13m, ValueProp.Move) };

    public override string PortraitPath =>
        "res://images/packed/card_portraits/denia/card_face_its_my_turn.png";

    public DeniaItsMyTurn()
        : base(1, CardType.Attack, CardRarity.Rare, TargetType.AnyEnemy) { }

    public override List<(string, string)>? Localization => new CardLoc(Title: "到我的回合啦",
            Description: "造成{Damage:diff()}点伤害，附加{IfUpgraded:show:12|8}层聚爆，抽{IfUpgraded:show:3|2}张牌。若处于黑色形态，切换到粉色形态。\n黯核强化：可以选择不切换到粉色形态（选择切换则不消耗黯核）。");

    protected override async Task OnPlay(PlayerChoiceContext ctx, CardPlay play)
    {
        ArgumentNullException.ThrowIfNull(play.Target);
        await DamageCmd.Attack(DynamicVars.Damage.BaseValue).FromCard(this, play).Targeting(play.Target).Execute(ctx);
        if (!play.Target.IsDead)
            await AemeathFusionBurstState.TryAddFusionBurst(play.Target, IsUpgraded ? 12 : 8, Owner.Creature, this);
        await CardPileCmd.Draw(ctx, IsUpgraded ? 3 : 2, Owner);
        if (DeniaFormHelper.IsBlack(Owner.Creature))
        {
            if (!play.IsAutoPlay && DeniaResourceState.GetDarkCore(Owner.Creature) >= CurrentDarkCoreCost
                && await ChooseStayBlackAsync(ctx)
                && await TrySpendDarkCore(play))
                return;

            await DeniaFormHelper.SwitchToPink(Owner.Creature, Owner.Creature, this);
        }
    }

    private async Task<bool> ChooseStayBlackAsync(PlayerChoiceContext ctx)
    {
        CardModel[] choices =
        {
            ModelDb.Card<DeniaItsMyTurnSwitchChoice>().ToMutable(),
            ModelDb.Card<DeniaItsMyTurnStayBlackChoice>().ToMutable(),
        };
        foreach (var choice in choices)
            choice.Owner = Owner;
        return await CardSelectCmd.FromChooseACardScreen(ctx, choices, Owner) is DeniaItsMyTurnStayBlackChoice;
    }

    protected override void OnUpgrade() {
        DynamicVars.Damage.UpgradeValueBy(3m);
    }
}
