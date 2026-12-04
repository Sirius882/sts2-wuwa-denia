using System;
using System.Collections.Generic;
using Godot;
using MegaCrit.Sts2.Core.Saves;
using MegaCrit.Sts2.Core.Settings;

namespace Denia;

/// <summary>双形态共用的 Skeleton2D 分层代码待机驱动（rig 装载、随机眨眼与粒子光晕脉动）。</summary>
public abstract partial class DeniaCodeRigIdleVisual : DeniaFlowIdleVisual
{
    private readonly record struct PulseBinding(ShaderMaterial Material, float Base, float Amp, float Speed, float Phase);

    protected abstract string CodeRigScenePath { get; }
    protected abstract string CodeRigNodeName { get; }
    protected virtual float CodeRigDesignHeight => 1080f;
    protected virtual double IdleLoopDuration => 4.0;
    protected virtual (float Base, float Amp) SparkPulseRange => (0.92f, 0.34f);
    protected virtual IReadOnlyList<(string NodePath, float Base, float Amp, float Speed, float Phase)> BloomPulses => [];

    private float RigScale => LayoutHeight / CodeRigDesignHeight;

    private Node2D? _rigRoot;
    private AnimationPlayer? _animPlayer;
    private Node2D? _eyesOpen;
    private Node2D? _eyesClosed;
    private readonly List<PulseBinding> _pulseMats = new();
    private bool _rigUnavailable;
    private bool _codeRequested;

    private double _fxClock;
    private double _blinkWait;
    private double _blinkHold;
    private bool _pendingDoubleBlink;

    private bool _isLowHealth;
    private bool _isRelaxed;
    private bool _isDead;
    private bool _oneShotActive;
    private string _activeOneShot = string.Empty;

    protected override bool HasCodeRig => true;
    protected override bool UsingCodeRig => _codeRequested && !_rigUnavailable && _rigRoot != null && GodotObject.IsInstanceValid(_rigRoot);
    protected override double CodePlaybackDuration => IdleLoopDuration;

    internal bool IsPlayingHurtAnim => UsingCodeRig && _oneShotActive && _activeOneShot == "hurt"
        && _animPlayer != null && GodotObject.IsInstanceValid(_animPlayer) && _animPlayer.IsPlaying();

    internal bool IsPlayingIdleAnim => UsingCodeRig && !_isDead && !_oneShotActive;

    private bool HasAnim(string name) => _animPlayer != null && GodotObject.IsInstanceValid(_animPlayer) && _animPlayer.HasAnimation(name);

    private string ResolveRestLoopAnimation()
    {
        if (_isRelaxed && HasAnim("relaxed_loop"))
            return "relaxed_loop";
        if (_isLowHealth && HasAnim("low_health_loop"))
            return "low_health_loop";
        return "idle_loop";
    }

    private static float GetActionSpeedScale(bool isDeath = false)
    {
        try
        {
            if (SaveManager.Instance?.PrefsSave?.FastMode == FastModeType.Fast)
                return isDeath ? 1.55f : 2.6f;
        }
        catch { }
        return 1f;
    }

    private void ClearExpressionOverlays()
    {
        SetEyesClosed(false);
        if (_rigRoot == null || !GodotObject.IsInstanceValid(_rigRoot))
            return;
        foreach (var nodeName in new[] { "VisualLayers/eyes_hurt", "VisualLayers/eyes_low", "VisualLayers/eyes_focus" })
        {
            if (_rigRoot.GetNodeOrNull<Node2D>(nodeName) is { } n && GodotObject.IsInstanceValid(n))
                n.Visible = false;
        }
    }

    internal void SetLowHealth(bool low)
    {
        if (_isLowHealth == low)
            return;
        _isLowHealth = low;
        if (!UsingCodeRig || _isDead || _oneShotActive || _animPlayer == null || !GodotObject.IsInstanceValid(_animPlayer))
            return;
        string target = ResolveRestLoopAnimation();
        if (_animPlayer.CurrentAnimation != target || !_animPlayer.IsPlaying())
        {
            _animPlayer.SpeedScale = 1f;
            _animPlayer.Play(target, 0.28);
            ResetBlinkState();
        }
    }

    internal void SetRelaxed(bool relaxed)
    {
        if (_isRelaxed == relaxed)
            return;
        _isRelaxed = relaxed;
        if (!UsingCodeRig || _isDead || _oneShotActive || _animPlayer == null || !GodotObject.IsInstanceValid(_animPlayer))
            return;
        string target = ResolveRestLoopAnimation();
        if (_animPlayer.CurrentAnimation != target || !_animPlayer.IsPlaying())
        {
            _animPlayer.SpeedScale = 1f;
            _animPlayer.Play(target, 0.28);
            ResetBlinkState();
        }
    }

    internal void PlayOneShotTrigger(string animName)
    {
        if (!UsingCodeRig || _isDead)
            return;
        EnsureCodeRigLoaded();
        if (_animPlayer == null || !GodotObject.IsInstanceValid(_animPlayer) || !HasAnim(animName))
            return;

        bool wasSame = _animPlayer.CurrentAnimation == animName && _animPlayer.IsPlaying();
        _oneShotActive = true;
        _activeOneShot = animName;
        SetEyesClosed(false);
        _animPlayer.SpeedScale = GetActionSpeedScale(isDeath: false);
        double blend = animName == "hurt" ? 0.06 : 0.10;
        _animPlayer.Play(animName, wasSame ? 0.0 : blend);
        if (wasSame)
        {
            _animPlayer.Seek(0.0, true);
            _animPlayer.Advance(0.0);
        }
    }

    internal void PlayDeathAnim()
    {
        if (!UsingCodeRig)
            return;
        EnsureCodeRigLoaded();
        _isDead = true;
        _oneShotActive = false;
        _activeOneShot = string.Empty;
        if (_animPlayer == null || !GodotObject.IsInstanceValid(_animPlayer) || !HasAnim("die"))
            return;

        ClearExpressionOverlays();
        _animPlayer.SpeedScale = GetActionSpeedScale(isDeath: true);
        _animPlayer.Play("die", 0.12);
    }

    internal void ReviveToIdle()
    {
        _isDead = false;
        _oneShotActive = false;
        _activeOneShot = string.Empty;
        _isRelaxed = false;
        if (!UsingCodeRig || _animPlayer == null || !GodotObject.IsInstanceValid(_animPlayer))
            return;
        ClearExpressionOverlays();
        ResetBlinkState();
        _animPlayer.SpeedScale = 1f;
        _animPlayer.Play(ResolveRestLoopAnimation(), 0.25);
    }

    protected override void SetCodePlayback(bool enable)
    {
        _codeRequested = enable;
        if (!enable)
        {
            if (_rigRoot != null && GodotObject.IsInstanceValid(_rigRoot))
                _rigRoot.Visible = false;
            _animPlayer?.Pause();
            return;
        }

        EnsureCodeRigLoaded();
        if (_rigRoot == null || !GodotObject.IsInstanceValid(_rigRoot))
            return;

        _rigRoot.Visible = true;
        UpdateCodeFacing(Flip);
        if (_isDead && HasAnim("die"))
        {
            _animPlayer!.Play("die", 0.0);
            _animPlayer.Seek(_animPlayer.GetAnimation("die").Length, true);
            _animPlayer.Pause();
            return;
        }

        ResetBlinkState();
        if (_animPlayer != null && GodotObject.IsInstanceValid(_animPlayer))
        {
            string rest = ResolveRestLoopAnimation();
            if (_animPlayer.CurrentAnimation != rest || !_animPlayer.IsPlaying())
            {
                _animPlayer.SpeedScale = 1f;
                _animPlayer.Play(rest);
            }
        }
    }

    private void EnsureCodeRigLoaded()
    {
        if (_rigUnavailable || (_rigRoot != null && GodotObject.IsInstanceValid(_rigRoot)))
            return;

        try
        {
            var packed = ResourceLoader.Load<PackedScene>(CodeRigScenePath);
            if (packed == null)
            {
                _rigUnavailable = true;
                GD.PrintErr($"[{GetType().Name}] Missing code rig scene: {CodeRigScenePath}");
                return;
            }

            if (packed.Instantiate() is not Node2D rig)
            {
                _rigUnavailable = true;
                GD.PrintErr($"[{GetType().Name}] Invalid code rig root type: {CodeRigScenePath}");
                return;
            }

            rig.Name = CodeRigNodeName;
            rig.Scale = new Vector2(RigScale, RigScale);
            AddChild(rig);
            _rigRoot = rig;

            _animPlayer = rig.GetNodeOrNull<AnimationPlayer>("AnimationPlayer");
            _eyesOpen = rig.GetNodeOrNull<Node2D>("VisualLayers/eyes_open");
            _eyesClosed = rig.GetNodeOrNull<Node2D>("VisualLayers/eyes_closed");

            _pulseMats.Clear();
            foreach (var bloom in BloomPulses)
            {
                if (rig.GetNodeOrNull<Sprite2D>(bloom.NodePath) is { Material: ShaderMaterial mat } spr)
                {
                    var uniqueMat = mat.Duplicate() as ShaderMaterial ?? mat;
                    spr.Material = uniqueMat;
                    _pulseMats.Add(new PulseBinding(uniqueMat, bloom.Base, bloom.Amp, bloom.Speed, bloom.Phase));
                }
            }

            var vfx = rig.GetNodeOrNull<Node2D>("AmbientVFX");
            if (vfx != null)
            {
                int idx = 0;
                foreach (var child in vfx.GetChildren())
                {
                    if (child is Sprite2D spr && spr.Name.ToString().StartsWith("Spark", StringComparison.Ordinal)
                        && spr.Material is ShaderMaterial mat)
                    {
                        var uniqueMat = mat.Duplicate() as ShaderMaterial ?? mat;
                        spr.Material = uniqueMat;
                        var (sBase, sAmp) = SparkPulseRange;
                        _pulseMats.Add(new PulseBinding(uniqueMat, sBase, sAmp, 1.75f + (idx % 5) * 0.33f, idx * 1.37f));
                        idx++;
                    }
                }
            }
        }
        catch (Exception ex)
        {
            _rigUnavailable = true;
            GD.PrintErr($"[{GetType().Name}] Failed to initialize code rig: {ex.Message}");
        }
    }

    protected override void UpdateCodeFacing(bool flip)
    {
        if (_rigRoot != null && GodotObject.IsInstanceValid(_rigRoot))
            _rigRoot.Scale = new Vector2(flip ? -RigScale : RigScale, RigScale);
    }

    protected override void SetCodeOpacity(float alpha)
    {
        if (_rigRoot != null && GodotObject.IsInstanceValid(_rigRoot))
            _rigRoot.Modulate = new Color(1f, 1f, 1f, alpha);
    }

    protected override void SeekCode(double seconds)
    {
        if (_animPlayer == null || !GodotObject.IsInstanceValid(_animPlayer))
            return;
        if (_previewOverrideAnim != null && HasAnim(_previewOverrideAnim))
        {
            if (_animPlayer.CurrentAnimation != _previewOverrideAnim)
                _animPlayer.Play(_previewOverrideAnim, 0.0);
            double pdur = Math.Max(0.01, _animPlayer.CurrentAnimationLength);
            double pt = _previewOverrideAnim.EndsWith("_loop", StringComparison.Ordinal)
                ? ((seconds % pdur) + pdur) % pdur
                : Math.Clamp(seconds, 0.0, pdur);
            _animPlayer.Seek(pt, true);
            _animPlayer.Advance(0.0);
            _fxClock = seconds;
            ApplyGlowPulse();
            return;
        }
        if (!_oneShotActive && !_isDead)
        {
            string rest = ResolveRestLoopAnimation();
            if (_animPlayer.CurrentAnimation != rest)
                _animPlayer.Play(rest);
        }
        double target = seconds % IdleLoopDuration;
        if (!_animPlayer.IsPlaying() || Math.Abs(_animPlayer.CurrentAnimationPosition - target) > 0.05)
            _animPlayer.Seek(target, true);
        _fxClock = seconds;
        ApplyGlowPulse();
    }

    private string? _previewOverrideAnim;

    internal double ConfigurePreviewAnimation(string animName)
    {
        EnsureCodeRigLoaded();
        _codeRequested = true;
        if (_rigRoot != null && GodotObject.IsInstanceValid(_rigRoot))
            _rigRoot.Visible = true;
        if (_animPlayer == null || !GodotObject.IsInstanceValid(_animPlayer) || !HasAnim(animName))
            return IdleLoopDuration;
        _previewOverrideAnim = animName;
        ClearExpressionOverlays();
        _animPlayer.Play(animName, 0.0);
        _animPlayer.Seek(0.0, true);
        _animPlayer.Advance(0.0);
        _animPlayer.Pause();
        return Math.Max(0.25, _animPlayer.GetAnimation(animName).Length);
    }

    internal override void TickCodeRig(double delta)
    {
        if (!UsingCodeRig || delta <= 0)
            return;

        _fxClock += delta;
        ApplyGlowPulse();

        if (_animPlayer == null || !GodotObject.IsInstanceValid(_animPlayer))
            return;

        if (_previewOverrideAnim != null)
            return;

        if (_isDead)
            return;

        if (_oneShotActive)
        {
            if (!_animPlayer.IsPlaying())
            {
                _oneShotActive = false;
                _activeOneShot = string.Empty;
                _animPlayer.SpeedScale = 1f;
                ClearExpressionOverlays();
                ResetBlinkState();
                _animPlayer.Play(ResolveRestLoopAnimation(), 0.22);
            }
            return;
        }

        string rest = ResolveRestLoopAnimation();
        if (_animPlayer.CurrentAnimation != rest || !_animPlayer.IsPlaying())
        {
            _animPlayer.SpeedScale = 1f;
            _animPlayer.Play(rest, 0.25);
        }

        TickBlink(delta);
    }

    private void ResetBlinkState()
    {
        SetEyesClosed(false);
        _blinkHold = 0;
        _pendingDoubleBlink = false;
        _blinkWait = 2.4 + Random.Shared.NextDouble() * 2.2;
    }

    private void TickBlink(double delta)
    {
        if (_blinkHold > 0)
        {
            _blinkHold -= delta;
            if (_blinkHold <= 0)
            {
                SetEyesClosed(false);
                if (_pendingDoubleBlink)
                {
                    _pendingDoubleBlink = false;
                    _blinkWait = 0.16;
                }
                else
                {
                    _blinkWait = 2.8 + Random.Shared.NextDouble() * 2.4;
                }
            }
            return;
        }

        _blinkWait -= delta;
        if (_blinkWait <= 0)
        {
            SetEyesClosed(true);
            _blinkHold = 0.11;
            _pendingDoubleBlink = Random.Shared.NextDouble() < 0.22;
        }
    }

    private void SetEyesClosed(bool closed)
    {
        if (_eyesOpen != null && GodotObject.IsInstanceValid(_eyesOpen))
            _eyesOpen.Visible = !closed;
        if (_eyesClosed != null && GodotObject.IsInstanceValid(_eyesClosed))
            _eyesClosed.Visible = closed;
        if (_rigRoot != null && GodotObject.IsInstanceValid(_rigRoot)
            && _rigRoot.GetNodeOrNull<Node2D>("VisualLayers/eyes_low") is { } eyesLow
            && GodotObject.IsInstanceValid(eyesLow))
        {
            eyesLow.Visible = !closed && _isLowHealth && !_isDead && !_oneShotActive && _previewOverrideAnim == null;
        }
    }

    private void ApplyGlowPulse()
    {
        foreach (var item in _pulseMats)
        {
            float p = item.Base + item.Amp * MathF.Sin((float)(_fxClock * item.Speed) + item.Phase);
            item.Material.SetShaderParameter("pulse", p);
        }
    }
}
