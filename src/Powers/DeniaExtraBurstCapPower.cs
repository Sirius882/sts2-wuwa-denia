using System.Collections.Generic;
using BaseLib.Abstracts;
using MegaCrit.Sts2.Core.Entities.Powers;
using MegaCrit.Sts2.Core.Models;

namespace Denia;

/// <summary>从远方: 附加聚爆上限额外+ExtraCap；已满40则改为熔解ExtraMelt次。</summary>
public class DeniaExtraBurstCapPower : CustomPowerModel
{
    public virtual int ExtraCap => 3;
    public virtual int ExtraMelt => 1;
    public virtual int ExtraAmount => ExtraCap;
    public override PowerType Type => PowerType.Buff;
    public override PowerStackType StackType => PowerStackType.Single;
    protected override bool IsVisibleInternal => true;

    public override string? CustomPackedIconPath => "res://images/ui/powers/denia_extra_burst_cap_power.png";
    public override string? CustomBigIconPath => "res://images/ui/powers/denia_extra_burst_cap_power.png";

    public override List<(string, string)>? Localization =>
        new PowerLoc(
        Title: "从远方",
        Description: "附加聚爆上限时额外附加3层。若目标聚爆上限已满40，改为熔解1次。不可叠加，可以覆盖方式升级。",
        SmartDescription: "附加聚爆上限时额外附加3层。若目标聚爆上限已满40，改为熔解1次。不可叠加，可以覆盖方式升级。");
}

public sealed class DeniaExtraBurstCapEnhancedPower : DeniaExtraBurstCapPower
{
    public override int ExtraCap => 4;
    public override int ExtraMelt => 2;

    public override List<(string, string)>? Localization => new PowerLoc(
        Title: "从远方",
        Description: "附加聚爆上限时额外附加4层。若目标聚爆上限已满40，改为熔解2次。不可叠加，可以覆盖方式升级。",
        SmartDescription: "附加聚爆上限时额外附加4层。若目标聚爆上限已满40，改为熔解2次。不可叠加，可以覆盖方式升级。");
}

public sealed class DeniaExtraBurstCapUpgradedEnhancedPower : DeniaExtraBurstCapPower
{
    public override int ExtraCap => 5;
    public override int ExtraMelt => 3;

    public override List<(string, string)>? Localization => new PowerLoc(
        Title: "从远方",
        Description: "附加聚爆上限时额外附加5层。若目标聚爆上限已满40，改为熔解3次。不可叠加。",
        SmartDescription: "附加聚爆上限时额外附加5层。若目标聚爆上限已满40，改为熔解3次。不可叠加。");
}
