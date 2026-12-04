using Godot;
using HarmonyLib;
using MegaCrit.Sts2.Core.Nodes.RestSite;
using MegaCrit.Sts2.Core.Nodes.Rooms;
using MegaCrit.Sts2.Core.Runs;

namespace Denia;

/// <summary>
/// 火堆立绘：代码动画模式加载坐姿泡泡骨骼 `denia_rest_site_rig.tscn`（支持三幕主题循环与熄火过渡）；
/// 关闭代码动画时回退静态定帧立绘。
/// </summary>
[HarmonyPatch(typeof(NRestSiteRoom), nameof(NRestSiteRoom._Ready))]
public static class DeniaRestSitePatch
{
    private const string PortraitPath = "res://images/packed/character_select/denia_pink_idle_portrait.png";
    private const float TargetHeight = 520f;
    private const float RestRigDesignHeight = 900f;

    private static readonly AccessTools.FieldRef<NRestSiteRoom, IRunState?> RunStateRef =
        AccessTools.FieldRefAccess<NRestSiteRoom, IRunState?>("_runState");

    [HarmonyPostfix]
    private static void Postfix(NRestSiteRoom __instance)
    {
        IRunState? runState = null;
        try { runState = RunStateRef(__instance); } catch { }
        bool useRig = DeniaModConfig.UseCodeAnimation;

        for (int i = 0; i < __instance.Characters.Count; i++)
        {
            var ch = __instance.Characters[i];
            if (ch?.Player?.Character is not Denia) continue;

            if (useRig && ch.GetNodeOrNull<DeniaRestSiteRigVisual>("DeniaRestSiteRig") == null)
            {
                var rig = new DeniaRestSiteRigVisual { Name = "DeniaRestSiteRig" };
                if (rig.Initialize(runState))
                {
                    HideSpineChildren(ch);
                    float s = TargetHeight / RestRigDesignHeight;
                    bool flipX = i % 2 == 1;
                    rig.Position = new Vector2(0f, 22f);
                    rig.Scale = new Vector2(flipX ? -s : s, s);
                    ch.AddChild(rig);
                    continue;
                }
                rig.QueueFree();
            }

            if (ch.GetNodeOrNull<Sprite2D>("DeniaRestSprite") != null) continue;
            Texture2D? tex;
            try { tex = ResourceLoader.Load<Texture2D>(PortraitPath); }
            catch { continue; }
            if (tex == null) continue;

            float h = tex.GetHeight();
            if (h <= 0f) continue;
            float scale = TargetHeight / h;

            HideSpineChildren(ch);
            var sprite = new Sprite2D
            {
                Name = "DeniaRestSprite",
                Texture = tex,
                Centered = true,
                Position = new Vector2(0f, -TargetHeight * 0.45f),
                Scale = new Vector2(scale, scale),
                FlipH = i % 2 == 1
            };
            ch.AddChild(sprite);
        }
    }

    private static void HideSpineChildren(NRestSiteCharacter ch)
    {
        foreach (var child in ch.GetChildren())
        {
            if (child is Node2D n2d && n2d.GetClass() == "SpineSprite")
                n2d.Visible = false;
        }
    }
}
