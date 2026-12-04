using System.Collections.Generic;
using System.Linq;
using System.Threading.Tasks;
using AemeathWw.Scripts;
using BaseLib.Abstracts;
using MegaCrit.Sts2.Core.Combat;
using MegaCrit.Sts2.Core.Commands;
using MegaCrit.Sts2.Core.Entities.Creatures;
using MegaCrit.Sts2.Core.Entities.Powers;
using MegaCrit.Sts2.Core.GameActions.Multiplayer;
using MegaCrit.Sts2.Core.Models;

namespace Denia;

public sealed class DeniaInspectionReportPower : CustomPowerModel, IOnResonanceBreakPower
{
    private bool _drawnThisTurn;

    public override PowerType Type => PowerType.Buff;
    public override PowerStackType StackType => PowerStackType.Single;
    public override string? CustomPackedIconPath => "res://images/ui/powers/denia_crush_power.png";
    public override string? CustomBigIconPath => CustomPackedIconPath;
    public override List<(string, string)>? Localization => new PowerLoc(
        Title: "检验报告RA2499-G",
        Description: "每回合首次由自身造成谐度破坏时，抽1张牌。",
        SmartDescription: "每回合首次由自身造成谐度破坏时，抽1张牌。");

    public async Task OnResonanceBreak(Creature target, Creature applier, CardModel source, bool isUnconditional)
    {
        if (applier != Owner || Owner.Player is not { } player || _drawnThisTurn)
            return;

        _drawnThisTurn = true;
        Flash();
        await CardPileCmd.Draw(new BlockingPlayerChoiceContext(), 1, player);
    }

    public override Task AfterSideTurnStart(CombatSide side, IReadOnlyList<Creature> participants, ICombatState combatState)
    {
        if (side == CombatSide.Player && participants.Contains(Owner))
            _drawnThisTurn = false;
        return Task.CompletedTask;
    }
}
