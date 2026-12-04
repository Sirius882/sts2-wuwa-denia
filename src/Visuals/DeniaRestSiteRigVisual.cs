#nullable enable
using Godot;
using MegaCrit.Sts2.Core.Models.Acts;
using MegaCrit.Sts2.Core.Runs;

namespace Denia;

/// <summary>
/// Controls Denia's articulated sitting Rest Site rig (`denia_rest_site_rig.tscn`),
/// matching vanilla Overgrowth/Hive/Glory campfire loops and toggling shader rim light cleanly.
/// </summary>
public sealed partial class DeniaRestSiteRigVisual : Node2D
{
    public const string RigScenePath = "res://scenes/code_anim/denia_rest_site_rig.tscn";

    private Node2D? _rigRoot;
    private Node2D? _visualLayers;
    private Node2D? _ambientVfx;
    private AnimationPlayer? _animPlayer;
    private Tween? _lightTween;
    private float _lightOn = 1f;
    private bool _initialized;

    public string CurrentLoopAnimation { get; private set; } = "overgrowth_loop";

    public static string ResolveActLoop(IRunState? runState)
    {
        return runState?.Act switch
        {
            Glory => "glory_loop",
            Hive => "hive_loop",
            _ => "overgrowth_loop",
        };
    }

    public bool Initialize(IRunState? runState)
    {
        if (_initialized)
            return _rigRoot != null && GodotObject.IsInstanceValid(_rigRoot);
        _initialized = true;

        var packed = ResourceLoader.Load<PackedScene>(RigScenePath);
        if (packed == null)
            return false;

        _rigRoot = packed.Instantiate<Node2D>();
        if (_rigRoot == null)
            return false;

        AddChild(_rigRoot);
        _visualLayers = _rigRoot.GetNodeOrNull<Node2D>("VisualLayers");
        _ambientVfx = _rigRoot.GetNodeOrNull<Node2D>("AmbientVFX");
        _animPlayer = _rigRoot.GetNodeOrNull<AnimationPlayer>("AnimationPlayer");

        CurrentLoopAnimation = ResolveActLoop(runState);
        if (_animPlayer != null && GodotObject.IsInstanceValid(_animPlayer))
        {
            if (!_animPlayer.HasAnimation(CurrentLoopAnimation))
                CurrentLoopAnimation = "overgrowth_loop";
            _animPlayer.Play(CurrentLoopAnimation, 0.0);
        }

        ApplyLightParameter(1f);
        return true;
    }

    public override void _Process(double delta)
    {
        if (_animPlayer != null && GodotObject.IsInstanceValid(_animPlayer)
            && !_animPlayer.IsPlaying() && _animPlayer.HasAnimation(CurrentLoopAnimation))
        {
            _animPlayer.Play(CurrentLoopAnimation, 0.0);
        }
    }

    public void SetFireLight(bool on, double transitionSeconds = 0.28)
    {
        float target = on ? 1f : 0f;
        if (Mathf.IsEqualApprox(_lightOn, target))
            return;

        if (_lightTween != null && GodotObject.IsInstanceValid(_lightTween))
            _lightTween.Kill();

        if (!IsInsideTree() || transitionSeconds <= 0.01)
        {
            ApplyLightParameter(target);
            return;
        }

        _lightTween = CreateTween();
        _lightTween.TweenMethod(Callable.From<float>(ApplyLightParameter), _lightOn, target, transitionSeconds)
            .SetTrans(Tween.TransitionType.Sine)
            .SetEase(Tween.EaseType.InOut);
    }

    private void ApplyLightParameter(float val)
    {
        _lightOn = Mathf.Clamp(val, 0f, 1f);
        if (_visualLayers != null && GodotObject.IsInstanceValid(_visualLayers))
        {
            foreach (Node child in _visualLayers.GetChildren())
            {
                if (child.GetNodeOrNull<Sprite2D>("Sprite")?.Material is ShaderMaterial mat)
                    mat.SetShaderParameter("light_on", _lightOn);
            }
        }
        if (_ambientVfx != null && GodotObject.IsInstanceValid(_ambientVfx))
        {
            _ambientVfx.Modulate = new Color(
                Mathf.Lerp(0.55f, 1f, _lightOn),
                Mathf.Lerp(0.58f, 1f, _lightOn),
                Mathf.Lerp(0.72f, 1f, _lightOn),
                Mathf.Lerp(0.30f, 1f, _lightOn));
        }
    }
}
