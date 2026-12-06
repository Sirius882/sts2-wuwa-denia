#nullable enable
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using BaseLib.Abstracts;
using MegaCrit.Sts2.Core.CardSelection;
using MegaCrit.Sts2.Core.Commands;
using MegaCrit.Sts2.Core.Entities.Cards;
using MegaCrit.Sts2.Core.GameActions.Multiplayer;
using MegaCrit.Sts2.Core.Localization;

namespace Denia;

/// <summary>光与暗 — Rare Skill, 0e, Exhaust. Exhaust up to 2 hand cards (+1 Energy each), draw 2; Upg: draw 3 first.</summary>
public sealed class DeniaLightAndDark : DeniaCard
{
    public override IEnumerable<CardKeyword> CanonicalKeywords => new[] { CardKeyword.Exhaust };

    public override string PortraitPath =>
        "res://images/packed/card_portraits/denia/card_face_light_and_dark.jpg";

    public DeniaLightAndDark()
        : base(0, CardType.Skill, CardRarity.Rare, TargetType.Self) { }

    public override List<(string, string)>? Localization => new CardLoc(
        Title: "光与暗",
        Description: "{IfUpgraded:show:抽3张牌。选择至多2张手牌消耗，每消耗1张获得1能量。|选择至多2张手牌消耗，每消耗1张获得1能量。抽2张牌。}");

    protected override async Task OnPlay(PlayerChoiceContext ctx, CardPlay play)
    {
        if (IsUpgraded)
        {
            await CardPileCmd.Draw(ctx, 3, Owner);
            await ExhaustHandForEnergyAsync(ctx);
            return;
        }

        await ExhaustHandForEnergyAsync(ctx);
        await CardPileCmd.Draw(ctx, 2, Owner);
    }

    private async Task ExhaustHandForEnergyAsync(PlayerChoiceContext ctx)
    {
        var hand = PileType.Hand.GetPile(Owner);
        if (!hand.Cards.Any(c => c != this))
            return;

        var prefs = new CardSelectorPrefs(new LocString("card_selection", "TO_EXHAUST"), 0, 2);
        var selected = await CardSelectCmd.FromHand(ctx, Owner, prefs, c => c != this, this);
        if (selected == null)
            return;

        int exhausted = 0;
        foreach (var card in selected.ToList())
        {
            await CardCmd.Exhaust(ctx, card);
            exhausted++;
        }

        if (exhausted > 0)
            await PlayerCmd.GainEnergy(exhausted, Owner);
    }

    protected override void OnUpgrade() { }
}
