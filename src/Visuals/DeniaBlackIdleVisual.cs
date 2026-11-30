using System.Collections.Generic;

namespace Denia;

/// <summary>黑态战斗待机显示（支持视频模式与原生 Skeleton2D 分层代码动画切换）。</summary>
public partial class DeniaBlackIdleVisual : DeniaCodeRigIdleVisual
{
    public const float ReferenceHeight = 536f;
    public override float LayoutHeight => ReferenceHeight;
    protected override string CodeRigScenePath => "res://scenes/code_anim/denia_dark_rig.tscn";
    protected override string CodeRigNodeName => "DarkCodeRig";
    protected override (float Base, float Amp) SparkPulseRange => (0.34f, 0.16f);
    protected override IReadOnlyList<(string NodePath, float Base, float Amp, float Speed, float Phase)> BloomPulses =>
    [
        ("AmbientVFX/HaloBloom/Sprite", 0.42f, 0.10f, 1.85f, 0f),
        ("AmbientVFX/ClavicleBloom/Sprite", 0.52f, 0.12f, 2.25f, 0.8f),
    ];
}
