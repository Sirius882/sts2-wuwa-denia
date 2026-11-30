namespace Denia;

/// <summary>黑态单段攻击视频显示。</summary>
public partial class DeniaDarkAttackVisual : DeniaSingleHitVisual
{
    public const float IdleScale = 0.4575f;
    public override float LayoutHeight => DeniaBlackIdleVisual.ReferenceHeight * IdleScale;
    public override double DamageTime => 0;
}
