using System;
using System.Collections.Generic;
using Godot;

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

    protected override bool HasCodeRig => true;
    protected override bool UsingCodeRig => _codeRequested && !_rigUnavailable && _rigRoot != null && GodotObject.IsInstanceValid(_rigRoot);
    protected override double CodePlaybackDuration => IdleLoopDuration;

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
        ResetBlinkState();
        if (_animPlayer != null && GodotObject.IsInstanceValid(_animPlayer))
        {
            if (_animPlayer.CurrentAnimation != "idle_loop" || !_animPlayer.IsPlaying())
                _animPlayer.Play("idle_loop");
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
        if (_animPlayer.CurrentAnimation != "idle_loop")
            _animPlayer.Play("idle_loop");
        double target = seconds % IdleLoopDuration;
        if (!_animPlayer.IsPlaying() || Math.Abs(_animPlayer.CurrentAnimationPosition - target) > 0.05)
            _animPlayer.Seek(target, true);
        _fxClock = seconds;
        ApplyGlowPulse();
    }

    internal override void TickCodeRig(double delta)
    {
        if (!UsingCodeRig || delta <= 0)
            return;

        if (_animPlayer != null && GodotObject.IsInstanceValid(_animPlayer) && !_animPlayer.IsPlaying())
            _animPlayer.Play("idle_loop");

        _fxClock += delta;
        TickBlink(delta);
        ApplyGlowPulse();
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
