#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = [
#   "Pillow>=10.0",
#   "cairosvg>=2.7",
# ]
# ///
"""
Nebula 应用图标一次性生成器。

源：`assets/icons/source/nebula_icon.svg`（主稿）+ `nebula_icon_foreground.svg`（Adaptive Icon 前景）。

覆盖：
  · iOS      `ios/Runner/Assets.xcassets/AppIcon.appiconset/`
  · macOS    `macos/Runner/Assets.xcassets/AppIcon.appiconset/`
  · Android  `android/app/src/main/res/`
              + Android Adaptive Icon（mipmap-anydpi-v26 + drawable）
  · iOS LaunchScreen logo（透明 PNG） — `ios/Runner/Assets.xcassets/LaunchImage.imageset/`

用法：
    python3 tools/generate_app_icon.py            # 一次性覆盖全部
    python3 tools/generate_app_icon.py --check    # 自检（不写盘）

约定：
    · 主稿渲染 1024×1024 后用 Pillow `LANCZOS` 重采样到目标尺寸，
      比直接 `output_width` 子像素抗锯齿更稳。
    · macOS/iOS 单端 png 不带透明度，按 Contents.json 一一对应。
    · Android Legacy mipmap-* 走「完整背景 + 全图形」路径
      （与 iOS/macOS 一致）；Adaptive Icon 改用 `ic_launcher_foreground.png`
      （透明）+ 静态 background drawable。
    · 文件名严格匹配各端现有 `Contents.json` /
      `mipmap-*` 目录约定，不创任何新文件名。

详见 `docs/recent-decisions.md` 与 `CODEBUDDY.md`「ICON 设计源」备注。
"""

from __future__ import annotations

import argparse
import io
import shutil
import sys
from pathlib import Path
from typing import Iterable

try:
    import cairosvg
except ImportError as e:  # pragma: no cover
    sys.stderr.write(
        "缺少依赖 cairosvg。请先在虚拟环境安装：\n"
        "  python3 -m venv .venv && .venv/bin/pip install Pillow cairosvg\n"
    )
    raise SystemExit(1) from e

try:
    from PIL import Image
except ImportError as e:  # pragma: no cover
    sys.stderr.write("缺少依赖 Pillow。\n")
    raise SystemExit(1) from e

# ── 路径 ──
PROJECT_ROOT = Path(__file__).resolve().parent.parent
SOURCE = PROJECT_ROOT / "assets" / "icons" / "source" / "nebula_icon.svg"
FG_SOURCE = (
    PROJECT_ROOT / "assets" / "icons" / "source" / "nebula_icon_foreground.svg"
)

IOS_DIR = PROJECT_ROOT / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
MAC_DIR = (
    PROJECT_ROOT / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
)
IOS_LAUNCH_DIR = (
    PROJECT_ROOT / "ios" / "Runner" / "Assets.xcassets" / "LaunchImage.imageset"
)
ANDROID_RES = PROJECT_ROOT / "android" / "app" / "src" / "main" / "res"


# ── 工具 ──
def render_master(svg_path: Path, size: int = 1024) -> bytes:
    """SVG → RGBA PNG (bytes)。"""
    buf = io.BytesIO()
    cairosvg.svg2png(
        url=str(svg_path),
        write_to=buf,
        output_width=size,
        output_height=size,
        background_color="transparent",
    )
    return buf.getvalue()


def resize_png(png_bytes: bytes, size: int) -> bytes:
    """Pillow LANCZOS 高质量重采样。"""
    with Image.open(io.BytesIO(png_bytes)) as im:
        if im.mode != "RGBA":
            im = im.convert("RGBA")
        im = im.resize((size, size), Image.Resampling.LANCZOS)
        out = io.BytesIO()
        im.save(out, format="PNG", optimize=True)
        return out.getvalue()


def composited_on_squircle(master_png: bytes, size: int) -> bytes:
    """把 master 平铺为 squircle 实色底（Android legacy 用）。"""
    bg = Image.new("RGBA", (size, size), (0x1A, 0x15, 0x45, 0xFF))
    with Image.open(io.BytesIO(master_png)) as fg:
        fg = fg.convert("RGBA").resize((size, size), Image.Resampling.LANCZOS)
        bg.alpha_composite(fg)
    out = io.BytesIO()
    bg.save(out, format="PNG", optimize=True)
    return out.getvalue()


def flatten_white_bg(master_png: bytes, size: int) -> bytes:
    """iOS / macOS 端扁平化（iOS 不接受透明度，macOS 桌面同）。"""
    white = Image.new("RGBA", (size, size), (255, 255, 255, 255))
    with Image.open(io.BytesIO(master_png)) as fg:
        fg = fg.convert("RGBA").resize((size, size), Image.Resampling.LANCZOS)
        # 在白底上 alpha 合成，再丢弃 alpha
        white.alpha_composite(fg)
        white = white.convert("RGB")
    out = io.BytesIO()
    white.save(out, format="PNG", optimize=True)
    return out.getvalue()


def write(out_path: Path, data: bytes, *, check: bool) -> None:
    if check:
        if not out_path.exists():
            print(f"  [missing] {out_path.relative_to(PROJECT_ROOT)}")
            return
        if out_path.stat().st_size == 0:
            print(f"  [empty]   {out_path.relative_to(PROJECT_ROOT)}")
            return
        print(f"  [ok]      {out_path.relative_to(PROJECT_ROOT)} ({len(data)} B)")
        return
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(data)


# ── 平台定义 ──
# 与 `Contents.json` 严格对齐。
IOS_TARGETS: list[tuple[str, int]] = [
    ("Icon-App-20x20@1x.png", 20),
    ("Icon-App-20x20@2x.png", 40),
    ("Icon-App-20x20@3x.png", 60),
    ("Icon-App-29x29@1x.png", 29),
    ("Icon-App-29x29@2x.png", 58),
    ("Icon-App-29x29@3x.png", 87),
    ("Icon-App-40x40@1x.png", 40),
    ("Icon-App-40x40@2x.png", 80),
    ("Icon-App-40x40@3x.png", 120),
    ("Icon-App-60x60@2x.png", 120),
    ("Icon-App-60x60@3x.png", 180),
    ("Icon-App-76x76@1x.png", 76),
    ("Icon-App-76x76@2x.png", 152),
    ("Icon-App-83.5x83.5@2x.png", 167),
    ("Icon-App-1024x1024@1x.png", 1024),
]

MAC_TARGETS: list[tuple[str, int]] = [
    ("app_icon_16.png", 16),
    ("app_icon_32.png", 32),
    ("app_icon_64.png", 64),
    ("app_icon_128.png", 128),
    ("app_icon_256.png", 256),
    ("app_icon_512.png", 512),
    ("app_icon_1024.png", 1024),
]

# Android legacy (旧版 launcher)
ANDROID_DENSITY = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}

# Android Adaptive Icon foreground（透明 + 居中图形），按 xxxhdpi 432×432 为基准
ANDROID_FG_DENSITY = {
    "mdpi": 108,
    "hdpi": 162,
    "xhdpi": 216,
    "xxhdpi": 324,
    "xxxhdpi": 432,
}

# iOS LaunchScreen 居中 logo（透明 PNG），与 storyboard 引用名 `LaunchImage` 配套
IOS_LAUNCH_TARGETS: list[tuple[str, int]] = [
    ("LaunchImage.png", 168),
    ("LaunchImage@2x.png", 336),
    ("LaunchImage@3x.png", 504),
]  # 1x/2x/3x，正方形画布（nebula icon foreground 自身是 1:1）


# ── 平台执行 ──
def gen_ios(master: bytes, *, check: bool) -> None:
    print("iOS AppIcon.appiconset ...")
    for name, size in IOS_TARGETS:
        data = flatten_white_bg(master, size)
        write(IOS_DIR / name, data, check=check)


def gen_ios_launch(fg_master: bytes, *, check: bool) -> None:
    """iOS LaunchScreen 居中 logo（透明 PNG，替换原 1x1 占位）。

    与 `LaunchScreen.storyboard` 的 imageView 引用名 `LaunchImage` 配套；
    透明背景让 storyboard 的 backgroundColor 直接成为最终视觉底色。
    """
    print("iOS LaunchImage.imageset ...")
    for name, size in IOS_LAUNCH_TARGETS:
        data = resize_png(fg_master, size)
        write(IOS_LAUNCH_DIR / name, data, check=check)


def gen_macos(master: bytes, *, check: bool) -> None:
    print("macOS AppIcon.appiconset ...")
    for name, size in MAC_TARGETS:
        data = flatten_white_bg(master, size)
        write(MAC_DIR / name, data, check=check)


def gen_android_legacy(master: bytes, *, check: bool) -> None:
    print("Android legacy mipmap-* ...")
    for density, px in ANDROID_DENSITY.items():
        # squircle 已含在 master 内，直接重采样即可
        data = resize_png(master, px)
        write(
            ANDROID_RES / f"mipmap-{density}" / "ic_launcher.png",
            data,
            check=check,
        )
        # 同时补 round 变体（与正方形用同一像素图，蒙版在 launcher 处理）
        write(
            ANDROID_RES / f"mipmap-{density}" / "ic_launcher_round.png",
            data,
            check=check,
        )


def gen_android_adaptive(fg_master: bytes, *, check: bool) -> None:
    print("Android Adaptive Icon (v26+) ...")

    # 1) ic_launcher.xml + ic_launcher_round.xml — v26+ 引用前景 + 背景 drawable
    v26 = ANDROID_RES / "mipmap-anydpi-v26"
    # monochrome 必须指向独立的单色矢量 drawable，不能复用彩色 foreground
    # （彩色渐变会被 Themed Icon 系统蒙版裁掉背景，视觉割裂）。
    launcher_xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background"/>
    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>
    <!-- Android 13+ Themed Icon：系统按主题色蒙版本 drawable 后再着色。
         必须使用单色矢量（@drawable/ic_launcher_monochrome），不可用
         @mipmap/ic_launcher_foreground（彩色渐变会被系统裁掉背景）。 -->
    <monochrome android:drawable="@drawable/ic_launcher_monochrome"/>
</adaptive-icon>
"""
    write(v26 / "ic_launcher.xml", launcher_xml.encode("utf-8"), check=check)
    write(v26 / "ic_launcher_round.xml", launcher_xml.encode("utf-8"), check=check)

    # 1b) ic_launcher_monochrome.xml — Android 13+ Themed Icon 专用单色矢量。
    # 几何参数与 `nebula_icon_foreground.svg` 同源（视口 432×432、orbit
    # rx=140 ry=64 stroke=34、旋转 ±26°、中心 bloom），但全部统一白色，
    # 由系统在 Themed Icon 模式下按主题色蒙版后着色。
    monochrome_xml = """<?xml version="1.0" encoding="utf-8"?>
<!--
  Nebula 单色图标（Android 13+ Themed Icon / monochrome mask）。

  几何参数与 `assets/icons/source/nebula_icon_foreground.svg` 同源
  （视口 432×432、orbit rx=140 ry=64 stroke=34、旋转 ±26°、中心 bloom），
  但全部元素统一为白色填充/描边，让系统按主题色蒙版后再着色，避免在
  Themed Icon 模式下出现彩色 foreground 被裁掉背景的视觉割裂。

  与 `ic_launcher_foreground.png`（彩色）形成「彩色 vs 主题色」双适配：
  · 普通 launcher：使用 ic_launcher_foreground（彩色 + 渐变）
  · Themed Icon（Android 13+ 系统启用）：系统用本 drawable 按主题色蒙版

  由 `tools/generate_app_icon.py` 同步生成（避免人工维护）。
-->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="432"
    android:viewportHeight="432">

    <group android:translateX="216" android:translateY="216">

        <!-- 靛蓝紫轨道（−26°）单色线稿 -->
        <group android:rotation="-26">
            <path
                android:strokeColor="#FFFFFF"
                android:strokeWidth="34"
                android:strokeLineCap="round"
                android:fillColor="#00000000"
                android:pathData="M -140,0 a 140,64 0 1,0 280,0 a 140,64 0 1,0 -280,0" />
        </group>

        <!-- 极光青绿轨道（+26°）单色线稿 -->
        <group android:rotation="26">
            <path
                android:strokeColor="#FFFFFF"
                android:strokeWidth="34"
                android:strokeLineCap="round"
                android:fillColor="#00000000"
                android:pathData="M -140,0 a 140,64 0 1,0 280,0 a 140,64 0 1,0 -280,0" />
        </group>

        <!-- 中心 bloom（单色同心圆，对应彩色版的 bloomGrad 中心高光） -->
        <path
            android:fillColor="#FFFFFF"
            android:pathData="M 0,-76 a 76,76 0 1,0 0.0001,0 z" />
        <!-- 内圈小高光核心 -->
        <path
            android:fillColor="#FFFFFF"
            android:pathData="M 0,-7 a 7,7 0 1,0 0.0001,0 z" />

    </group>
</vector>
"""
    drawable = ANDROID_RES / "drawable"
    write(drawable / "ic_launcher_monochrome.xml", monochrome_xml.encode("utf-8"), check=check)

    # 2) 背景 drawable：渐变（暗色极光底色）
    #    用 gradient xml 而非 PNG，省体积、可主题化。
    bg_xml = """<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android"
       android:shape="rectangle">
    <gradient
        android:type="linear"
        android:angle="135"
        android:startColor="#1A1545"
        android:centerColor="#241B5F"
        android:endColor="#2E2578"/>
</shape>
"""
    drawable = ANDROID_RES / "drawable"
    drawable_v24 = ANDROID_RES / "drawable-v24"
    write(drawable / "ic_launcher_background.xml", bg_xml.encode("utf-8"), check=check)
    write(
        drawable_v24 / "ic_launcher_background.xml",
        bg_xml.encode("utf-8"),
        check=check,
    )

    # 3) 各密度 foreground mipmap (透明 PNG)
    for density, px in ANDROID_FG_DENSITY.items():
        data = resize_png(fg_master, px)
        write(
            ANDROID_RES / f"mipmap-{density}" / "ic_launcher_foreground.png",
            data,
            check=check,
        )


# ── 入口 ──
def main(argv: Iterable[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--check",
        action="store_true",
        help="只校验文件存在与大小，不写盘",
    )
    args = parser.parse_args(list(argv) if argv is not None else None)

    if not SOURCE.exists():
        sys.stderr.write(f"找不到源 SVG：{SOURCE}\n")
        return 1
    if not FG_SOURCE.exists():
        sys.stderr.write(f"找不到 adaptive 前景 SVG：{FG_SOURCE}\n")
        return 1

    print(f"渲染主稿 {SOURCE.name} → 1024×1024 ...")
    master = render_master(SOURCE, 1024)
    print(f"渲染前景 {FG_SOURCE.name} → 432×432 ...")
    fg_master = render_master(FG_SOURCE, 432)

    gen_ios(master, check=args.check)
    gen_ios_launch(fg_master, check=args.check)
    gen_macos(master, check=args.check)
    gen_android_legacy(master, check=args.check)
    gen_android_adaptive(fg_master, check=args.check)

    print("完成。" if not args.check else "自检完成。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
