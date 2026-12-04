using System.Collections.Generic;
using System.Threading.Tasks;
using BaseLib.Abstracts;
using BaseLib.Utils;
using MegaCrit.Sts2.Core.Commands;
using MegaCrit.Sts2.Core.Entities.Cards;
using MegaCrit.Sts2.Core.GameActions.Multiplayer;

namespace Denia;

[Pool(typeof(DeniaCardPool))]
public sealed class DeniaInspectionReportRa2499G : DeniaCard
{
    public override string PortraitPath => "res://images/packed/card_portraits/denia/card_face_inspection_report_ra2499_g.png";
    public DeniaInspectionReportRa2499G() : base(1, CardType.Power, CardRarity.Common, TargetType.Self) { }
    public override List<(string, string)>? Localization => new CardLoc(Title: "检验报告RA2499-G",
        Description: "本场战斗中，每回合首次由自身造成[color=#9A6A18]谐度破坏[/color]时，抽1张牌。");
    protected override async Task OnPlay(PlayerChoiceContext ctx, CardPlay play)
    {
        if (Owner.Creature.GetPower<DeniaInspectionReportPower>() == null)
            await PowerCmd.Apply<DeniaInspectionReportPower>(ctx, Owner.Creature, 1, Owner.Creature, this);
    }
    protected override void OnUpgrade() => EnergyCost.UpgradeBy(-1);
}
