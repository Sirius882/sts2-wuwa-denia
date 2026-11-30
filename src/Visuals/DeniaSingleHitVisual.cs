using System;
using System.Threading.Tasks;
using Godot;

namespace Denia;

/// <summary>单段及多段攻击共用的播放、命中等待与中断恢复。</summary>
public abstract partial class DeniaSingleHitVisual : DeniaFlowIdleVisual
{
    protected override bool Loop => false;
    public abstract double DamageTime { get; }
    public virtual int ImpactCount => 1;
    public virtual double GetImpactTime(int index) => DamageTime;
    internal int PlaybackImpactCount => VideoImpacts is { Length: > 0 } impacts ? impacts.Length : ImpactCount;
    internal int DamageImpactCount => PlaybackImpactCount;
    internal double GetPlaybackImpactTime(int index) => VideoImpacts is { Length: > 0 } impacts
        ? impacts[index] : GetImpactTime(index);
    public bool Playing { get; private set; }
    private float _speed = 1;
    private bool _holdAtImpact;
    public bool CanBeInterrupted => !Playing || !_holdAtImpact || _heldImpact >= _impacts.Length;
    private TaskCompletionSource[] _impacts = [];
    private int _heldImpact;
    public double TotalDuration => PlaybackDuration;
    public Task Impact => ImpactAt(0);
    public Task ImpactAt(int index) => index >= 0 && index < _impacts.Length ? _impacts[index].Task : Task.CompletedTask;
    public event Action? Finished;

    public void Play(float speed, bool holdAtImpact = false)
    {
        if (!float.IsFinite(speed) || speed <= 0) throw new ArgumentOutOfRangeException(nameof(speed));
        foreach (var impact in _impacts) impact.TrySetResult();
        _impacts = new TaskCompletionSource[DamageImpactCount];
        for (int i = 0; i < _impacts.Length; i++) _impacts[i] = new TaskCompletionSource();
        StopVideoAudio();
        _heldImpact = 0;
        _holdAtImpact = holdAtImpact;
        _speed = speed;
        SetBodyOpacity(1);
        Seek(0);
        Playing = true;
        Show();
        SetProcess(true);
    }

    public void ReleaseImpact(Task? expected = null)
    {
        if (_heldImpact < _impacts.Length && (expected == null || ReferenceEquals(expected, _impacts[_heldImpact].Task)))
            _heldImpact++;
    }

    public void ReleaseRemainingImpacts(Task expectedFirst)
    {
        if (ReferenceEquals(expectedFirst, Impact)) _holdAtImpact = false;
    }

    public void Stop()
    {
        StopVideoAudio();
        _holdAtImpact = false;
        foreach (var impact in _impacts) impact.TrySetResult();
        Playing = false;
        SetBodyOpacity(1);
        Hide();
        SetProcess(false);
    }

    public override void _Process(double delta)
    {
        if (!Playing || !IsVisibleInTree())
        {
            StopVideoAudio();
            return;
        }
        if (!UsingVideo)
        {
            Stop();
            Finished?.Invoke();
            return;
        }
        double next = Clock + delta * _speed;
        var first = Impact;
        Seek(_holdAtImpact && _heldImpact < _impacts.Length ? Math.Min(next, GetPlaybackImpactTime(_heldImpact)) : next);
        for (int i = 0; i < _impacts.Length && ReferenceEquals(first, Impact); i++)
            if (Clock >= GetPlaybackImpactTime(i)) _impacts[i].TrySetResult();
        if (!Playing || !ReferenceEquals(first, Impact)) return;
        bool held = _holdAtImpact && _heldImpact < _impacts.Length && Clock >= GetPlaybackImpactTime(_heldImpact);
        if (Clock < PlaybackDuration)
        {
            SyncVideoAudio(GetVideoAudio(), Clock, _speed, held);
            return;
        }
        Stop();
        Finished?.Invoke();
    }

    public override void _ExitTree() => Stop();
}
