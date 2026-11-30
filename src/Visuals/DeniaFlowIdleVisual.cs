using System;
using Godot;

namespace Denia;

/// <summary>两态共用的战斗视频时钟、显隐与音频同步绑定。</summary>
public abstract partial class DeniaFlowIdleVisual : Node2D
{
    public abstract float LayoutHeight { get; }
    protected virtual bool Loop => true;
    protected bool Flip;
    private DeniaBattleVideo? _video;
    private bool _requestedVideo;
    private bool _videoUnavailable;
    internal string? VideoClip { get; init; }
    internal bool LoadVideoOnReady { get; init; } = true;
    internal bool VideoPlaybackRequested => _requestedVideo;
    internal bool UsingVideo => _video != null && _requestedVideo && !_videoUnavailable;
    protected virtual bool HasCodeRig => false;
    protected virtual bool UsingCodeRig => false;
    protected virtual double CodePlaybackDuration => 0;
    internal bool HasBody => UsingVideo || UsingCodeRig;
    internal double PlaybackDuration => UsingVideo ? _video!.Duration : (UsingCodeRig ? CodePlaybackDuration : 0);
    protected double[]? VideoImpacts => _video?.Impacts;
    private AudioStreamPlayer? _videoAudio;
    private AudioStream? _playingStream;
    private float _videoAudioSpeed = 1;
    private double _lastAudioClock;
    internal AudioStream? GetVideoAudio(bool reversed = false) => UsingVideo ? _video!.GetAudio(reversed) : null;
    private double _clock;

    public double Clock => _clock;
    public bool Initialized { get; private set; }

    public override void _Ready()
    {
        SetVideoPlayback(LoadVideoOnReady && VideoClip != null);
        Initialized = true;
    }

    internal void SetVideoPlayback(bool enable)
    {
        if (Initialized && _requestedVideo == enable) return;
        _requestedVideo = enable;
        if (!enable) StopVideoAudio();
        if (enable && VideoClip != null && _video == null && !_videoUnavailable)
        {
            _video = DeniaBattleVideo.TryOpen(VideoClip, LayoutHeight);
            if (_video != null) AddChild(_video.Sprite);
            else _videoUnavailable = true;
        }
        if (_video != null) _video.Sprite.Visible = enable;
        SetCodePlayback(!enable);
        SetFacing(Flip);
        Seek(_clock);
    }

    public virtual void SetFacing(bool flip)
    {
        Flip = flip;
        if (UsingVideo) _video!.SetFacing(flip);
        if (UsingCodeRig) UpdateCodeFacing(flip);
    }

    protected void SetBodyOpacity(float alpha)
    {
        if (_video != null) _video.Sprite.Modulate = new Color(1, 1, 1, alpha);
        if (UsingCodeRig) SetCodeOpacity(alpha);
    }

    public void Seek(double seconds)
    {
        if (!double.IsFinite(seconds)) throw new ArgumentOutOfRangeException(nameof(seconds));
        if (!UsingVideo && !UsingCodeRig)
        {
            _clock = 0;
            return;
        }
        double duration = PlaybackDuration;
        _clock = duration <= 0 ? 0
            : Loop ? ((seconds % duration) + duration) % duration : Math.Clamp(seconds, 0, duration);
        if (UsingVideo)
        {
            try { _video!.Seek(_clock, Flip); }
            catch (Exception exception)
            {
                GD.PrintErr($"[DeniaBattleVideo] {VideoClip}: {exception.Message}");
                StopVideoAudio();
                _videoUnavailable = true;
            }
        }
        else if (UsingCodeRig)
        {
            SeekCode(_clock);
        }
    }

    public override void _Process(double delta)
    {
        if (!IsVisibleInTree())
        {
            StopVideoAudio();
            return;
        }
        if (UsingVideo)
        {
            Seek(_clock + delta);
            SyncVideoAudio(GetVideoAudio(), _clock, 1, false);
        }
        else
        {
            StopVideoAudio();
            if (UsingCodeRig) TickCodeRig(delta);
        }
    }

    protected virtual void SetCodePlayback(bool enable) { }
    protected virtual void UpdateCodeFacing(bool flip) { }
    protected virtual void SeekCode(double seconds) { }
    protected virtual void SetCodeOpacity(float alpha) { }
    internal virtual void TickCodeRig(double delta) { }

    internal void SyncVideoAudio(AudioStream? stream, double clock, float speed, bool held)
    {
        if (stream == null)
        {
            StopVideoAudio();
            return;
        }
        if (_videoAudio == null)
        {
            _videoAudio = new AudioStreamPlayer { Name = "VideoAudio", Bus = "SFX" };
            AddChild(_videoAudio);
        }
        if (!ReferenceEquals(_playingStream, stream) || clock < _lastAudioClock)
        {
            _playingStream = stream;
            _videoAudio.Stream = stream;
            _videoAudioSpeed = speed;
            _videoAudio.PitchScale = speed;
            _videoAudio.Play((float)clock);
        }
        if (_videoAudio.Playing)
        {
            // Correct drift after a slow render frame and pause the soundtrack while a damage callback holds the picture.
            double position = _videoAudio.GetPlaybackPosition();
            if (Math.Abs(position - clock) > 0.075 * _videoAudioSpeed)
                _videoAudio.Seek((float)clock);
            _videoAudio.StreamPaused = held;
        }
        _lastAudioClock = clock;
    }

    protected void StopVideoAudio()
    {
        if (_videoAudio == null || !GodotObject.IsInstanceValid(_videoAudio)) return;
        _videoAudio.Stop();
        _playingStream = null;
    }

    public override void _Notification(int what)
    {
        if (what == NotificationPredelete) _video?.Dispose();
    }
}
