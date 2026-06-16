#!/usr/bin/env python3
"""BGM生成 - 使用MiniMax Music API生成背景音乐"""

import argparse
import os
import sys
import subprocess

# MiniMax脚本路径（可通过环境变量覆盖）
_MINIMAX_SCRIPTS = os.environ.get(
    "MINIMAX_SCRIPTS_DIR",
    "/root/.codebuddy/skills/skill_2052764137292271616/scripts"
)
MINIMAX_MUSIC_SCRIPT = os.path.join(_MINIMAX_SCRIPTS, "minimax_music.py")


def create_bgm(output_path, style="tech corporate ambient", api_key=None, duration=30):
    """生成背景音乐"""
    os.makedirs(os.path.dirname(output_path), exist_ok=True)

    if os.path.exists(output_path) and os.path.getsize(output_path) > 0:
        print(f"[INFO] BGM已存在，跳过: {output_path}")
        return True

    env = os.environ.copy()
    if api_key:
        env["MINIMAX_API_KEY"] = api_key

    print(f"[INFO] 生成BGM: style={style}")

    cmd = [
        "python3", MINIMAX_MUSIC_SCRIPT,
        "--prompt", style,
        "--output", output_path,
        "--duration", str(duration),
    ]

    try:
        result = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=120)
        if result.returncode == 0 and os.path.exists(output_path):
            print(f"[INFO] BGM生成成功: {output_path}")
            return True
        else:
            print(f"[WARN] BGM生成失败: {result.stderr[:200]}")
            return False
    except Exception as e:
        print(f"[WARN] BGM生成异常: {e}")
        return False


def main():
    parser = argparse.ArgumentParser(description="生成背景音乐")
    parser.add_argument("--style", default="tech corporate ambient", help="音乐风格描述")
    parser.add_argument("--output", required=True, help="输出路径")
    parser.add_argument("--api-key", default=None, help="MiniMax API Key")
    parser.add_argument("--duration", type=int, default=30, help="音乐时长(秒)")

    args = parser.parse_args()
    success = create_bgm(args.output, args.style, args.api_key, args.duration)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
