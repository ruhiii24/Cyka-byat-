// What: A lightweight C# translator for Unity developers using Godot .NET.

// Why: Standard Godot users never even notice this file (Standard Godot ignores .cs files cleanly with zero warnings),
// while Godot .NET C# developers get clean, typo-proof methods like GodFeelSharp.Shake2D(this, 0.6f)
// and GodFeelSharp.PlayPreset(this, "heavy_hit", enemy) instead of awkward string calls!

// Drawback: Since C# static helpers don't inherit from Node, callers pass this (any active Node in the scene tree)
// so the helper can locate the /root/GodFeel Autoload safely.

using Godot;

namespace GodFeel;

/// <summary>
/// Lightweight C# interop wrapper for the GodFeel GDScript Autoload singleton.
/// Provides strongly-typed access for Godot .NET (C#) projects migrating from Unity Feel.
/// </summary>
public static class GodFeelSharp
{
  private static readonly NodePath AutoloadPath = new("/root/GodFeel");

  private static Node? ResolveManager(Node caller)
  {
    if (caller == null || !GodotObject.IsInstanceValid(caller) || !caller.IsInsideTree())
    {
      return null;
    }
    return caller.GetTree().Root.GetNodeOrNull(AutoloadPath);
  }

  /// <summary>Triggers trauma-based 2D camera shake.</summary>
  public static void Shake2D(
    Node caller,
    float trauma = 0.5f,
    Camera2D? camera = null,
    Vector2? maxOffset = null,
    float maxRoll = 0.08f,
    float decay = 1.8f)
  {
    Node? mgr = ResolveManager(caller);
    if (mgr == null) return;
    mgr.Call(
      "shake_2d",
      trauma,
      camera is not null ? Variant.From(camera) : default,
      maxOffset ?? new Vector2(18f, 18f),
      maxRoll,
      decay
    );
  }

  /// <summary>Triggers trauma-based 3D camera shake.</summary>
  public static void Shake3D(
    Node caller,
    float trauma = 0.5f,
    Camera3D? camera = null,
    Vector3? maxOffset = null,
    Vector3? maxRotation = null,
    float decay = 1.8f)
  {
    Node? mgr = ResolveManager(caller);
    if (mgr == null) return;
    mgr.Call(
      "shake_3d",
      trauma,
      camera is not null ? Variant.From(camera) : default,
      maxOffset ?? new Vector3(0.25f, 0.25f, 0.1f),
      maxRotation ?? new Vector3(0.05f, 0.05f, 0.08f),
      decay
    );
  }

  /// <summary>Triggers a safe, stackable unscaled hit-stop freeze frame.</summary>
  public static void HitStop(
    Node caller,
    float duration = 0.05f,
    float targetTimeScale = 0.05f,
    float restoreDuration = 0.0f)
  {
    Node? mgr = ResolveManager(caller);
    if (mgr == null) return;
    mgr.Call("hit_stop", duration, targetTimeScale, restoreDuration);
  }

  /// <summary>Punches scale on any Node2D or Control with safe baseline restoration.</summary>
  public static void PunchScale2D(
    Node target,
    Vector2? punch = null,
    float duration = 0.15f,
    bool autoCenterPivot = true)
  {
    Node? mgr = ResolveManager(target);
    if (mgr == null) return;
    mgr.Call("punch_scale", target, punch ?? new Vector2(1.25f, 0.8f), duration, autoCenterPivot);
  }

  /// <summary>Punches scale on any Node3D with safe baseline restoration.</summary>
  public static void PunchScale3D(
    Node3D target,
    Vector3? punch = null,
    float duration = 0.15f)
  {
    Node? mgr = ResolveManager(target);
    if (mgr == null) return;
    mgr.Call("punch_scale", target, punch ?? new Vector3(1.25f, 0.8f, 1.25f), duration, true);
  }

  /// <summary>Kicks position on any 2D/3D/Control node with zero drift.</summary>
  public static void PunchPosition(Node target, Vector3 offset, float duration = 0.15f)
  {
    Node? mgr = ResolveManager(target);
    if (mgr == null) return;
    mgr.Call("punch_position", target, offset, duration);
  }

  /// <summary>Jolts rotation on any 2D/3D/Control node with zero drift.</summary>
  public static void PunchRotation(
    Node target,
    float angleDegrees = 12f,
    float duration = 0.15f,
    Vector3? axis = null)
  {
    Node? mgr = ResolveManager(target);
    if (mgr == null) return;
    mgr.Call("punch_rotation", target, angleDegrees, duration, axis ?? Vector3.Back);
  }

  /// <summary>Flashes a 2D/UI CanvasItem and restores its exact baseline modulate color.</summary>
  public static void HitFlash(Node target, Color? flashColor = null, float duration = 0.1f)
  {
    Node? mgr = ResolveManager(target);
    if (mgr == null) return;
    mgr.Call("hit_flash", target, flashColor ?? new Color(3f, 3f, 3f, 1f), duration);
  }

  /// <summary>Triggers a full-screen color flash overlay.</summary>
  public static void ScreenFlash(Node caller, Color? flashColor = null, float duration = 0.15f)
  {
    Node? mgr = ResolveManager(caller);
    if (mgr == null) return;
    mgr.Call("screen_flash", flashColor ?? new Color(1f, 1f, 1f, 0.35f), duration);
  }

  /// <summary>Triggers a screen-edge damage vignette pulse.</summary>
  public static void ScreenVignette(
    Node caller,
    Color? color = null,
    float intensity = 0.6f,
    float duration = 0.35f)
  {
    Node? mgr = ResolveManager(caller);
    if (mgr == null) return;
    mgr.Call("screen_vignette", color ?? new Color(0.85f, 0.05f, 0.05f, 0.6f), intensity, duration);
  }

  /// <summary>Triggers a screen chromatic aberration pulse.</summary>
  public static void ScreenChromatic(Node caller, float intensity = 0.8f, float duration = 0.2f)
  {
    Node? mgr = ResolveManager(caller);
    if (mgr == null) return;
    mgr.Call("screen_chromatic", intensity, duration);
  }

  /// <summary>Plays a registered or built-in GodFeelPreset (.tres) by name or path.</summary>
  public static void PlayPreset(
    Node caller,
    string presetId,
    Node? target = null,
    float intensity = 1.0f,
    Vector3? direction = null)
  {
    Node? mgr = ResolveManager(caller);
    if (mgr == null) return;
    mgr.Call(
      "play_preset",
      new StringName(presetId),
      target is not null ? Variant.From(target) : default,
      intensity,
      direction ?? Vector3.Zero
    );
  }

  /// <summary>Triggers dual-motor gamepad vibration.</summary>
  public static void Rumble(
    Node caller,
    float weakMagnitude = 0.4f,
    float strongMagnitude = 0.7f,
    float duration = 0.15f,
    int deviceId = 0)
  {
    Node? mgr = ResolveManager(caller);
    if (mgr == null) return;
    mgr.Call("rumble", weakMagnitude, strongMagnitude, duration, deviceId);
  }

  /// <summary>Plays a GodFeelPlayer node directly from C#.</summary>
  public static void PlayNode(
    Node godFeelPlayer,
    float intensity = 1.0f,
    Vector3? direction = null,
    Node? targetOverride = null)
  {
    if (godFeelPlayer == null || !GodotObject.IsInstanceValid(godFeelPlayer)) return;
    godFeelPlayer.Call(
      "play",
      intensity,
      direction ?? Vector3.Zero,
      targetOverride is not null ? Variant.From(targetOverride) : default
    );
  }
}