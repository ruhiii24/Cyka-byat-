# GodFeel

**Lightweight drag-and-drop game feel toolkit for Godot. Add impact, screen shake, hit-stop, and juice in seconds.**

* **Engine:** Godot 4.7+ (Standard & .NET/C#; Forward+, Mobile, Compatibility; 2D, 3D & UI)
* **License:** MIT
* **Live Playground & Docs:** <https://godfeel.pages.dev>

## Features

* **Drag-and-Drop `GodFeelPlayer` Node:** Stack `GodFeelFeedback` resources or assign a `GodFeelPreset` (`.tres`) on any `Node2D`, `Node3D`, or `Control` node, with parallel/sequential playback, cooldowns, intensity scaling, and an in-editor **Test Feel** / **Reset** Inspector bar.
* **12 Built-In Feedback Families:**
  * `GFShake2D` & `GFShake3D` (trauma-based `FastNoiseLite` shake with zero-drift follow-camera offsets)
  * `GFHitStop` (stackable real-time `Engine.time_scale` freeze frames safe against overlapping hits and freed nodes)
  * `GFPunchScale` (2D / 3D / UI squash-and-stretch with optional auto-centered pivot)
  * `GFPunchPosition` & `GFPunchRotation` (directional knockback and angular jolt with baseline/delta restoration)
  * `GFHitFlash` (modulate blink or 2D/3D shader flash)
  * `GFScreenFX` (lazy `CanvasLayer` flash, damage vignette, and chromatic aberration)
  * `GFAudio`, `GFParticles`, `GFHaptics`, `GFCameraZoom`, `GFCameraFOV`, `GFPropertyTween`, and `GFCallback`
* **One-Line API & C# Interop:** Call `GodFeel.*` from GDScript or `GodFeelSharp.*` from Godot .NET C#.
* **Built-In Presets:** `light_hit`, `heavy_hit`, `ui_pop`, and `explosion` under `addons/godfeel/presets/`.

## Quick Start

1. Copy `addons/godfeel/` into your project's `addons/` folder.
2. Enable **GodFeel** under **Project -> Project Settings -> Plugins**.
3. Add a `GodFeelPlayer` child node (or call `GodFeel` directly):

```gdscript
# One-line GDScript calls
GodFeel.shake_2d(0.6)
GodFeel.hit_stop(0.05, 0.05)
GodFeel.punch_scale(target, Vector2(1.25, 0.8), 0.15)
GodFeel.play_preset(&"heavy_hit", enemy, 1.0, Vector3.RIGHT)

```Godot .NET (C#) helper
# One-line C# calls
GodFeelSharp.Shake2D(this, 0.6f);
GodFeelSharp.HitStop(this, 0.05f, 0.05f);
GodFeelSharp.PlayPreset(this, "heavy_hit", enemy);