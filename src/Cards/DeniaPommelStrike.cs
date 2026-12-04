#nullable enable
using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using AemeathWw.Scripts.Api;
using BaseLib.Abstracts;
using BaseLib.Utils;
using MegaCrit.Sts2.Core.Commands;
using MegaCrit.Sts2.Core.Entities.Cards;
using MegaCrit.Sts2.Core.GameActions.Multiplayer;
using MegaCrit.Sts2.Core.Localization.DynamicVars;
using MegaCrit.Sts2.Core.ValueProps;
using TuneStrain;

namespace Denia;

[Pool(typeof(DeniaCardPool))]
public sealed class DeniaPommelStrike : DeniaCard
{
    public override int CurrentVirtualMatterCost => 4;

    public override IEnumerable<CardKeyword> CanonicalKeywords =>
        new[] { TuneStrainKeywords.TuneStrainResponse };

    protected override IEnumerable<DynamicVar> CanonicalVars =>
        new DynamicVar[] { new DamageVar(12m, ValueProp.Move) };

    public override string PortraitPath =>
        "res://images/packed/card_portraits/denia/card_face_pommel_strike.jpg";

    public DeniaPommelStrike()
        : base(1, CardType.Attack, CardRarity.Common, TargetType.AnyEnemy) { }

    public override List<(string, string)>? Localization => new CardLoc(Title: "剑柄打击",
            Description: "造成{Damage:diff()}点伤害。{IfUpgraded:show:附加1集谐·偏移，并将1张0费的最初的谎言置入手牌。|若此牌打出前目标已有集谐·偏移，再附加1集谐·偏移。}\n虚质强化：最后再造成10点伤害一次。");

    protected override async Task OnPlay(PlayerChoiceContext ctx, CardPlay play)
    {
        ArgumentNullException.ThrowIfNull(play.Target);

        bool hadBias = TuneStrainState.GetBias(play.Target) > 0;
        bool vmEnhanced = await TrySpendVirtualMatter(play);

        await DamageCmd.Attack(DynamicVars.Damage.BaseValue)
            .FromCard(this, play)
            .Targeting(play.Target)
            .WithHitFx("vfx/vfx_attack_slash")
            .Execute(ctx);

        if (IsUpgraded || hadBias)
            await TuneStrainState.TryAddBias(play.Target, 1, Owner.Creature, this);

        if (IsUpgraded && Owner.Creature.CombatState is { } combatState)
        {
            var firstLie = combatState.CreateCard<DeniaFirstLie>(Owner);
            firstLie.EnergyCost.SetThisCombat(0, reduceOnly: true);
            await CardPileCmd.AddGeneratedCardToCombat(firstLie, PileType.Hand, Owner);
        }

        if (vmEnhanced)
        {
            await DamageCmd.Attack(10m)
                .FromCard(this, play)
                .Targeting(play.Target)
                .WithHitFx("vfx/vfx_attack_slash")
                .Execute(ctx);
        }
    }

    protected override void OnUpgrade()
    {
        DynamicVars.Damage.UpgradeValueBy(-4m);
    }
}
