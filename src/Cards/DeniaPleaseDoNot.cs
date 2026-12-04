using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using BaseLib.Abstracts;
using MegaCrit.Sts2.Core.Commands;
using MegaCrit.Sts2.Core.Entities.Cards;
using MegaCrit.Sts2.Core.GameActions.Multiplayer;
using MegaCrit.Sts2.Core.Models;

namespace Denia;

[BaseLib.Utils.Pool(typeof(DeniaCardPool))]
public sealed class DeniaPleaseDoNot : DeniaCard, ITranscendenceCard
{
    protected override bool? RequiresBlackForm => false;

    public override string PortraitPath =>
        "res://images/packed/card_portraits/denia/card_face_please_do_not.png";

    public DeniaPleaseDoNot()
        : base(0, CardType.Skill, CardRarity.Basic, TargetType.Self) { }

    public override List<(string, string)>? Localization => new CardLoc(Title: "请您不要···",
            Description: "只能在[color=#9A6A18]粉色形态[/color]打出。\n切换到[color=#9A6A18]黑色形态[/color]{IfUpgraded:show:，获得1黯核|}。");

    protected override async Task OnPlay(PlayerChoiceContext ctx, CardPlay play)
    {
        if (!DeniaFormHelper.IsPink(Owner.Creature))
            return;

        await DeniaFormHelper.SwitchToBlack(Owner.Creature, Owner.Creature, this);
        if (IsUpgraded)
            await DeniaResourceState.GainDarkCore(Owner.Creature, 1, Owner.Creature, this);
    }

    protected override void OnUpgrade() { }

    public CardModel GetTranscendenceTransformedCard() => ModelDb.Card<DeniaImBack>();
}
