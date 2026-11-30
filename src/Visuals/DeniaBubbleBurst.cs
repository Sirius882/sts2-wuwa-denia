using Godot;

namespace Denia;

/// <summary>HTML点击效果的两态泡泡／星芒；速度从原60Hz逐帧位移改为按秒积分。</summary>
public partial class DeniaBubbleBurst : Node2D
{
    private readonly Vector2[] _starts = new Vector2[10], _velocities = new Vector2[10];
    private readonly float[] _radii = new float[10], _lifetimes = new float[10];
    private static readonly Vector2[] PinkStar = [new(0, -1.5f), new(0.35f, -0.35f), new(1.5f, 0), new(0.35f, 0.35f),
        new(0, 1.5f), new(-0.35f, 0.35f), new(-1.5f, 0), new(-0.35f, -0.35f)];
    private static readonly Vector2[] StarShape = MakeStarShape();
    internal const string EnergyIconPath = "res://images/ui/combat/denia_energy_icon_big.png";
    private Texture2D? _energyIcon;

    public bool IsBlack { get; init; }
    public float PlaybackSpeed { get; init; } = 1;
    public double Elapsed { get; private set; }

    public override void _Ready()
    {
        _energyIcon = GD.Load<Texture2D>(EnergyIconPath);
        var random = new RandomNumberGenerator();
        random.Randomize(); // 私有表现随机数，不借用战斗RNG。
        for (int i = 0; i < 10; i++)
        {
            float angle = Mathf.Tau * i / 10 + random.Randf() * 0.35f;
            float speed = IsBlack ? 0.8f + random.Randf() * 2 : 0.9f + random.Randf() * 2.1f;
            float spread = IsBlack ? 16 : 20;
            _starts[i] = new Vector2(random.Randf() - 0.5f, random.Randf() - 0.5f) * spread;
            _velocities[i] = new Vector2(Mathf.Cos(angle) * speed, Mathf.Sin(angle) * speed - (IsBlack ? 0.4f : 0.5f)) * 60;
            _radii[i] = 3.5f + random.Randf() * (IsBlack ? 6 : 7);
            _lifetimes[i] = 1 + random.Randf() * (IsBlack ? 0.45f : 0.5f);
        }
    }

    public override void _Process(double delta)
    {
        Elapsed += delta * PlaybackSpeed;
        if (Elapsed >= 1.5) QueueFree();
        else QueueRedraw();
    }

    public override void _Draw()
    {
        for (int i = 0; i < 10; i++)
        {
            float ratio = 1 - (float)Elapsed / _lifetimes[i];
            if (ratio <= 0) continue;
            Vector2 p = _starts[i] + _velocities[i] * (float)Elapsed;
            float radius = _radii[i];
            if (i % 2 == 0)
            {
                radius *= IsBlack ? 1.1f - ratio * 0.2f : 1.15f - ratio * 0.25f;
                DrawEnergyIcon(this, _energyIcon, p, radius, ratio);
            }
            else if (IsBlack)
            {
                DrawFourPointStar(this, p, radius * 0.9f * ratio,
                    new Color("7ce0ff"), Colors.White, ratio);
            }
            else
            {
                DrawPinkStar(this, p, radius, ratio);
            }
        }
    }

    internal static void DrawEnergyIcon(Node2D canvas, Texture2D? texture, Vector2 center, float radius, float opacity)
    {
        if (texture == null) return;
        Vector2 size = texture.GetSize();
        size *= 2 * radius / Mathf.Max(size.X, size.Y);
        canvas.DrawTextureRect(texture, new Rect2(center - size / 2, size), false, new Color(1, 1, 1, opacity));
    }

    internal static void DrawPinkStar(Node2D canvas, Vector2 center, float radius, float opacity)
    {
        // 在单位星形上三角剖分，避免寿命末端缩小／平移后的顶点退化。
        // 绘制变换保留原位置、大小和透明度，随后恢复以免影响下个泡泡。
        canvas.DrawSetTransform(center, 0, Vector2.One * (radius * 0.75f * opacity));
        canvas.DrawColoredPolygon(PinkStar, new Color(1, 225 / 255f, 252 / 255f, opacity));
        canvas.DrawSetTransform(Vector2.Zero);
    }

    internal static void DrawFourPointStar(CanvasItem canvas, Vector2 pos, float size, Color color, Color core, float alpha)
    {
        if (alpha <= 0.02f) return;
        var points = new Vector2[StarShape.Length];
        for (int i = 0; i < points.Length; i++) points[i] = pos + StarShape[i] * size;
        color.A *= Mathf.Clamp(alpha, 0, 1);
        core.A *= Mathf.Clamp(alpha, 0, 1);
        canvas.DrawColoredPolygon(points, color);
        canvas.DrawCircle(pos, size * 0.24f, core, true, -1, true);
    }

    private static Vector2[] MakeStarShape()
    {
        var points = new Vector2[32];
        Vector2 start = new(0, -1.35f), control = new(0.16f, -0.16f), end = new(1.35f, 0);
        for (int side = 0; side < 4; side++)
        for (int i = 0; i < 8; i++)
        {
            float f = i / 8f;
            points[side * 8 + i] = (start * (1 - f) * (1 - f) + control * 2 * (1 - f) * f + end * f * f)
                .Rotated(side * Mathf.Pi * 0.5f);
        }
        return points;
    }
}
