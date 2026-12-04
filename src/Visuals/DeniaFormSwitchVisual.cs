using System;
using Godot;

namespace Denia;

/// <summary>
/// 达妮娅双形态切换演出宿主（Brainstorm A · 双面渊镜 v2）：
/// 粉→黑（1.48s）：裂镜渊水吞没粉形态 → 裂爪弧掠拖拽 → 黑形态破浪冲出；
/// 黑→粉（1.42s）：裂爪化炫光彩泡沉镜牵手倒影红手套 → 粉形态跃出彩泡喷泉空中外部轨迹接杖。
/// 使用脚底原点（0, 0）与 544px 逻辑缩放，不阻断战斗、可被攻击/技能/受击/死亡即时打断。
/// </summary>
internal partial class DeniaFormSwitchVisual : Node2D
{
    private const string VfxScenePath = "res://scenes/code_anim/denia_form_switch_vfx.tscn";
    private const string PinkRigScenePath = "res://scenes/code_anim/denia_pink_rig.tscn";
    private const string DarkRigScenePath = "res://scenes/code_anim/denia_dark_rig.tscn";
    private const float ReferenceLayoutHeight = 544f;
    private const float DesignHeight = 1080f;
    private const float BaseVfxScale = ReferenceLayoutHeight / DesignHeight;
    private const float PinkRigInternalScale = 544f / 552f;
    private const float DarkRigInternalScale = 544f / 536f;

    internal const double PinkToDarkDuration = 1.48;
    internal const double DarkToPinkDuration = 1.42;

    internal float LayoutHeight => ReferenceLayoutHeight;
    internal bool Initialized { get; private set; }
    internal bool IsPlaying { get; private set; }
    internal bool TargetIsBlack { get; private set; }
    internal double Elapsed { get; private set; }
    internal double Duration { get; private set; }

    private static PackedScene? _vfxSceneCache;
    private static PackedScene? _pinkRigCache;
    private static PackedScene? _darkRigCache;

    private Node2D? _vfxRoot;
    private AnimationPlayer? _vfxAp;
    private Node2D? _swPink;
    private Node2D? _swDark;
    private Node2D? _rfPink;
    private Node2D? _rfDark;
    private AnimationPlayer? _pinkAp;
    private AnimationPlayer? _darkAp;
    private AnimationPlayer? _refPinkAp;
    private AnimationPlayer? _refDarkAp;
    private Node2D? _swirlFx;
    private bool _flip;
    private float _speedScale = 1f;
    private Action? _onFinished;

    private static PackedScene? LoadCachedScene(ref PackedScene? slot, string path)
    {
        if (slot != null && GodotObject.IsInstanceValid(slot))
            return slot;
        if (!ResourceLoader.Exists(path))
            return null;
        slot = ResourceLoader.Load<PackedScene>(path, null, ResourceLoader.CacheMode.Reuse);
        return slot;
    }

    public override void _Ready()
    {
        EnsureBuilt();
    }

    internal bool EnsureBuilt()
    {
        if (Initialized)
            return true;

        var vfxPs = LoadCachedScene(ref _vfxSceneCache, VfxScenePath);
        var pinkPs = LoadCachedScene(ref _pinkRigCache, PinkRigScenePath);
        var darkPs = LoadCachedScene(ref _darkRigCache, DarkRigScenePath);
        if (vfxPs == null || pinkPs == null || darkPs == null)
            return false;

        _vfxRoot = vfxPs.Instantiate<Node2D>();
        if (_vfxRoot == null)
            return false;

        // Keep _vfxRoot scale strictly positive so Control SubmergeClip (`clip_contents`) never breaks when mirrored.
        _vfxRoot.Scale = new Vector2(BaseVfxScale, BaseVfxScale);
        AddChild(_vfxRoot);

        _vfxAp = _vfxRoot.GetNodeOrNull<AnimationPlayer>("SwitchAnimationPlayer");
        var pinkSlot = _vfxRoot.GetNodeOrNull<Node2D>("SubmergeClip/RigAnchor/SwitchPinkSlot");
        var darkSlot = _vfxRoot.GetNodeOrNull<Node2D>("SubmergeClip/RigAnchor/SwitchDarkSlot");
        var refPivot = _vfxRoot.GetNodeOrNull<Node2D>("MirrorReflectMask/ReflectPivot");
        _swirlFx = _vfxRoot.GetNodeOrNull<Node2D>("SwirlFX");

        if (_vfxAp == null || pinkSlot == null || darkSlot == null || refPivot == null)
            return false;

        _swPink = pinkPs.Instantiate<Node2D>();
        _swDark = darkPs.Instantiate<Node2D>();
        _rfPink = pinkPs.Instantiate<Node2D>();
        _rfDark = darkPs.Instantiate<Node2D>();
        if (_swPink == null || _swDark == null || _rfPink == null || _rfDark == null)
            return false;

        pinkSlot.AddChild(_swPink);
        darkSlot.AddChild(_swDark);
        refPivot.AddChild(_rfPink);
        refPivot.AddChild(_rfDark);

        _pinkAp = _swPink.GetNodeOrNull<AnimationPlayer>("AnimationPlayer");
        _darkAp = _swDark.GetNodeOrNull<AnimationPlayer>("AnimationPlayer");
        _refPinkAp = _rfPink.GetNodeOrNull<AnimationPlayer>("AnimationPlayer");
        _refDarkAp = _rfDark.GetNodeOrNull<AnimationPlayer>("AnimationPlayer");

        if (_pinkAp == null || _darkAp == null || _refPinkAp == null || _refDarkAp == null)
            return false;

        // Verify expected form switch tracks exist cleanly in mounted rigs & VFX container.
        if (!_vfxAp.HasAnimation("pink_to_dark") || !_vfxAp.HasAnimation("dark_to_pink")
            || !_pinkAp.HasAnimation("switch_to_dark") || !_pinkAp.HasAnimation("switch_to_pink") || !_pinkAp.HasAnimation("switch_reflect_pink")
            || !_darkAp.HasAnimation("switch_to_dark") || !_darkAp.HasAnimation("switch_to_pink") || !_darkAp.HasAnimation("switch_reflect_dark"))
        {
            return false;
        }

        ApplyFacingToRigs();
        HideAll();
        Initialized = true;
        return true;
    }

    internal void SetFacing(bool flip)
    {
        if (_flip == flip && Initialized)
            return;
        _flip = flip;
        if (Initialized)
            ApplyFacingToRigs();
    }

    private void ApplyFacingToRigs()
    {
        float sign = _flip ? -1f : 1f;
        if (_swPink != null) _swPink.Scale = new Vector2(sign * PinkRigInternalScale, PinkRigInternalScale);
        if (_rfPink != null) _rfPink.Scale = new Vector2(sign * PinkRigInternalScale, PinkRigInternalScale);
        if (_swDark != null) _swDark.Scale = new Vector2(sign * DarkRigInternalScale, DarkRigInternalScale);
        if (_rfDark != null) _rfDark.Scale = new Vector2(sign * DarkRigInternalScale, DarkRigInternalScale);
        if (_swirlFx != null) _swirlFx.Scale = new Vector2(sign, 1f);
    }

    internal bool Play(bool toBlack, float speedScale = 1f, Action? onFinished = null)
    {
        if (!EnsureBuilt())
            return false;

        StopPlayers();
        TargetIsBlack = toBlack;
        Duration = toBlack ? PinkToDarkDuration : DarkToPinkDuration;
        Elapsed = 0;
        _speedScale = Mathf.Max(0.1f, speedScale);
        _onFinished = onFinished;
        IsPlaying = true;
        Visible = true;

        _swPink!.Visible = true;
        _swDark!.Visible = true;
        _rfDark!.Visible = toBlack;
        _rfPink!.Visible = !toBlack;

        string vfxAnim = toBlack ? "pink_to_dark" : "dark_to_pink";
        string rigAnim = toBlack ? "switch_to_dark" : "switch_to_pink";
        string refAnim = toBlack ? "switch_reflect_dark" : "switch_reflect_pink";
        AnimationPlayer activeRefAp = toBlack ? _refDarkAp! : _refPinkAp!;

        _vfxAp!.Play(vfxAnim);
        _pinkAp!.Play(rigAnim);
        _darkAp!.Play(rigAnim);
        activeRefAp.Play(refAnim);

        SeekSynced(0);
        _vfxAp.Pause();
        _pinkAp.Pause();
        _darkAp.Pause();
        activeRefAp.Pause();
        return true;
    }

    internal bool Advance(double delta)
    {
        if (!IsPlaying)
            return false;

        Elapsed += Math.Max(0, delta) * _speedScale;
        double clamped = Math.Min(Elapsed, Duration);
        SeekSynced(clamped);

        if (Elapsed >= Duration)
        {
            Finish(invokeCallback: true);
            return false;
        }
        return true;
    }

    internal void Cancel()
    {
        if (!IsPlaying && !Visible)
            return;
        Finish(invokeCallback: false);
    }

    private void SeekSynced(double t)
    {
        if (_vfxAp == null || _pinkAp == null || _darkAp == null)
            return;
        _vfxAp.Seek(t, true);
        _pinkAp.Seek(t, true);
        _darkAp.Seek(t, true);
        if (TargetIsBlack)
            _refDarkAp?.Seek(t, true);
        else
            _refPinkAp?.Seek(t, true);
    }

    private void Finish(bool invokeCallback)
    {
        var cb = _onFinished;
        _onFinished = null;
        IsPlaying = false;
        StopPlayers();
        HideAll();
        if (invokeCallback)
            cb?.Invoke();
    }

    private void StopPlayers()
    {
        _vfxAp?.Stop();
        _pinkAp?.Stop();
        _darkAp?.Stop();
        _refPinkAp?.Stop();
        _refDarkAp?.Stop();
    }

    private void HideAll()
    {
        Visible = false;
        if (_swPink != null) _swPink.Visible = false;
        if (_swDark != null) _swDark.Visible = false;
        if (_rfPink != null) _rfPink.Visible = false;
        if (_rfDark != null) _rfDark.Visible = false;
    }
}
