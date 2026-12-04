using AemeathWw.Scripts.Api;
using TuneStrain;
using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using BaseLib.Abstracts;
using BaseLib.Utils;
using MegaCrit.Sts2.Core.Commands;
using MegaCrit.Sts2.Core.Entities.Cards;
using MegaCrit.Sts2.Core.GameActions.Multiplayer;
using MegaCrit.Sts2.Core.Localization.DynamicVars;
using MegaCrit.Sts2.Core.ValueProps;

namespace Denia;

/// <summary>寒地星苔团 — Rare Attack, X cost, single enemy. VM强化: y damage, consuming all VM at y>=1.</summary>
[Pool(typeof(DeniaCardPool))]
public sealed class DeniaFrozenStarMossCake : DeniaCard
{
    protected override bool HasEnergyCostX => true;


    public override string PortraitPath =>
        "res://images/packed/card_portraits/denia/card_face_frozen_star_moss_cake.png";

    public override int CurrentVirtualMatterCost
    {
        get
        {
            if (!TryGetOwner(out var owner)) return 0;
            int virtualMatter = DeniaResourceState.GetVirtualMatter(owner!.Creature);
            return virtualMatter > 0 ? virtualMatter : 0;
        }
    }

    public DeniaFrozenStarMossCake()
        : base(0, CardType.Attack, CardRarity.Rare, TargetType.AnyEnemy) { }

    public override List<(string, string)>? Localization => new CardLoc(Title: "寒地星苔团",
            Description: "附加x点集谐·偏移，无条件谐度破坏x次，然后失去{IfUpgraded:show:x/2（向下取整）|x}点能量。\n虚质强化（消耗所有剩余虚质）：再造成y点伤害。");

    protected override async Task OnPlay(PlayerChoiceContext ctx, CardPlay play)
    {
        ArgumentNullException.ThrowIfNull(play.Target);
        int x = ResolveEnergyXValue();
        int vmBefore = DeniaResourceState.GetVirtualMatter(Owner.Creature);
        bool enhanced = await TrySpendVirtualMatter(play);
        await TuneStrainState.TryAddBias(play.Target, x, Owner.Creature, this);
        for (int i = 0; i < x && !play.Target.IsDead; i++)
            await AemeathMechanicsApi.TriggerUnconditionalResonanceBreak(play.Target, Owner.Creature, this);
        int energyLoss = IsUpgraded ? x / 2 : x;
        if (energyLoss > 0)
            await PlayerCmd.LoseEnergy(energyLoss, Owner);
        if (enhanced && vmBefore > 0 && !play.Target.IsDead)
            await DamageCmd.Attack(vmBefore)
                .FromCard(this, play).Targeting(play.Target).Execute(ctx);
    }

    protected override void OnUpgrade()
    {

    }
}
