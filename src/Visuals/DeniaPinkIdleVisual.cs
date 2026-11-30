using System.Collections.Generic;

namespace Denia;

/// <summary>粉态战斗待机显示（支持视频模式与原生 Skeleton2D 分层代码动画切换）。</summary>
public partial class DeniaPinkIdleVisual : DeniaCodeRigIdleVisual
{
    public const float ReferenceHeight = 552f;
    public override float LayoutHeight => ReferenceHeight;
    protected override string CodeRigScenePath => "res://scenes/code_anim/denia_pink_rig.tscn";
    protected override string CodeRigNodeName => "PinkCodeRig";
    protected override IReadOnlyList<(string NodePath, float Base, float Amp, float Speed, float Phase)> BloomPulses =>
        [("AmbientVFX/StaffOrbBloom/Sprite", 0.88f, 0.17f, 2.15f, 0f)];
}
