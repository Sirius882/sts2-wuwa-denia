#nullable enable
using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using AemeathWw.Scripts;
using BaseLib.Abstracts;
using MegaCrit.Sts2.Core.Combat;
using MegaCrit.Sts2.Core.Commands;
using MegaCrit.Sts2.Core.Entities.Cards;
using MegaCrit.Sts2.Core.Entities.Creatures;
using MegaCrit.Sts2.Core.Entities.Powers;
using MegaCrit.Sts2.Core.GameActions.Multiplayer;
using MegaCrit.Sts2.Core.Models;

namespace Denia;

/// <summary>电玩持续能力：每回合首次聚爆引爆时向手牌加入 Amount 张拉海洛方块（或+）。</summary>
public abstract class DeniaVideoGamePowerBase : CustomPowerModel, IOnAutoBurstPower
{
    private bool _triggeredThisTurn;

    protected virtual bool UpgradeGenerated => false;

    public override PowerType Type => PowerType.Buff;
    public override PowerStackType StackType => PowerStackType.Counter;
    protected override bool IsVisibleInternal => true;

    public override string? CustomPackedIconPath => "res://images/ui/powers/denia_video_game_power.png";
    public override string? CustomBigIconPath => CustomPackedIconPath;

    public async Task OnAutoBurst(Creature target, Creature? applier, CardModel? source)
    {
        if (_triggeredThisTurn || Amount <= 0)
            return;

        if ((applier is { IsPlayer: true } ? applier : source?.Owner?.Creature) != Owner)
            return;

        if (Owner.Player is not { } player || Owner.CombatState is not { } combatState)
            return;

        _triggeredThisTurn = true;
        Flash();

        for (int i = 0; i < Amount; i++)
        {
            var cube = combatState.CreateCard<DeniaLahaiRoiCube>(player);
            if (UpgradeGenerated)
                CardCmd.Upgrade(cube);
            await CardPileCmd.AddGeneratedCardToCombat(cube, PileType.Hand, player);
        }
    }

    public override Task AfterSideTurnStart(CombatSide side, IReadOnlyList<Creature> participants, ICombatState combatState)
    {
        if (side == CombatSide.Player && participants.Contains(Owner))
            _triggeredThisTurn = false;
        return Task.CompletedTask;
    }
}

public sealed class DeniaVideoGamePower : DeniaVideoGamePowerBase
{
    public override List<(string, string)>? Localization => new PowerLoc(
        Title: "电玩",
        Description: "每回合首次聚爆引爆时，向手牌中加入拉海洛方块。",
        SmartDescription: "每回合首次聚爆引爆时，向手牌中加入{Amount}张拉海洛方块。");
}

public sealed class DeniaVideoGamePlusPower : DeniaVideoGamePowerBase
{
    protected override bool UpgradeGenerated => true;

    public override List<(string, string)>? Localization => new PowerLoc(
        Title: "电玩+",
        Description: "每回合首次聚爆引爆时，向手牌中加入拉海洛方块+。",
        SmartDescription: "每回合首次聚爆引爆时，向手牌中加入{Amount}张拉海洛方块+。");
}
