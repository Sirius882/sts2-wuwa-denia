#nullable enable
using System.Threading.Tasks;
using HarmonyLib;
using MegaCrit.Sts2.Core.Combat;
using MegaCrit.Sts2.Core.Entities.Cards;
using MegaCrit.Sts2.Core.Entities.Creatures;
using MegaCrit.Sts2.Core.Hooks;
using MegaCrit.Sts2.Core.Models;
using MegaCrit.Sts2.Core.Nodes.Combat;
using MegaCrit.Sts2.Core.Nodes.RestSite;
using MegaCrit.Sts2.Core.Runs;

namespace Denia;

/// <summary>
/// 判定技能与能力牌是否应触发粉色达妮娅施法动作：
/// 贴合原版规则：能力牌与非纯加格挡技能牌触发 Cast/PowerUp，纯加格挡防御牌不抬手。
/// </summary>
internal static class DeniaSkillCastRule
{
    internal static bool IsPureBlockSkill(CardModel card)
    {
        if (card.Type != CardType.Skill)
            return false;

        if (card is DeniaDefend
            or DeniaBorrowMe
            or DeniaBubbleMachine
            or DeniaSoTired
            or DeniaDetermination)
        {
            return true;
        }

        // 调试测试牌不自动触发 Cast，留给具体选项自己播。
        if (card is DeniaAnimationTest)
            return true;

        // 兜底识别：只针对自身且明确标为 GainsBlock、无额外目标/非格挡动态变量的通用防御牌。
        if (card.GainsBlock && card.TargetType == TargetType.Self)
        {
            foreach (var v in card.DynamicVars.Values)
            {
                if (v is not MegaCrit.Sts2.Core.Localization.DynamicVars.BlockVar)
                    return false;
            }
            return true;
        }

        return false;
    }

    internal static bool ShouldTriggerCast(CardModel? card)
    {
        if (card == null)
            return false;
        if (card.Type == CardType.Power)
            return true;
        if (card.Type == CardType.Skill)
            return !IsPureBlockSkill(card);
        return false;
    }
}

/// <summary>HP 跨过 25% 阈值时即时同步粉色代码动画的 low_health_loop 状态。</summary>
[HarmonyPatch(typeof(Hook), nameof(Hook.AfterCurrentHpChanged))]
public static class DeniaLowHealthVisualPatch
{
    public static void Postfix(ref Task __result, IRunState runState, ICombatState? combatState, Creature creature, decimal delta)
    {
        _ = runState;
        _ = combatState;
        _ = delta;
        if (creature?.Player?.Character is not Denia)
            return;

        __result = AfterChangedAsync(__result, creature);
    }

    private static async Task AfterChangedAsync(Task original, Creature creature)
    {
        await (original ?? Task.CompletedTask);
        try
        {
            if (DeniaModConfig.UseCodeAnimation)
                DeniaFormPatch.SyncPinkLowHealth(creature);
        }
        catch { }
    }
}

/// <summary>让 NCreature.AnimShake 与 CreatureCmd.Heal 识别粉色代码动画的 hurt / idle / low_health 状态。</summary>
[HarmonyPatch(typeof(NCreatureVisuals), nameof(NCreatureVisuals.IsPlayingHurtAnimation))]
public static class DeniaIsPlayingHurtPatch
{
    public static void Postfix(NCreatureVisuals __instance, ref bool __result)
    {
        if (__result)
            return;
        try
        {
            if (DeniaModConfig.UseCodeAnimation && DeniaFormPatch.IsPinkPlayingHurt(__instance))
                __result = true;
        }
        catch { }
    }
}

[HarmonyPatch(typeof(NCreatureVisuals), nameof(NCreatureVisuals.IsPlayingIdleAnimation))]
public static class DeniaIsPlayingIdlePatch
{
    public static void Postfix(NCreatureVisuals __instance, ref bool __result)
    {
        if (__result)
            return;
        try
        {
            if (DeniaModConfig.UseCodeAnimation && DeniaFormPatch.IsPinkPlayingIdle(__instance))
                __result = true;
        }
        catch { }
    }
}

/// <summary>营火熄灭时同步熄灭粉色达妮娅 RestSite 代码骨骼的火光 Rim 与微光粒。</summary>
[HarmonyPatch(typeof(NRestSiteCharacter), nameof(NRestSiteCharacter.HideFlameGlow))]
public static class DeniaRestSiteHideFlamePatch
{
    public static void Postfix(NRestSiteCharacter __instance)
    {
        try
        {
            var rig = __instance.GetNodeOrNull<DeniaRestSiteRigVisual>("DeniaRestSiteRig");
            rig?.SetFireLight(false);
        }
        catch { }
    }
}
