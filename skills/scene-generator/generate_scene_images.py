#!/usr/bin/env python3
"""分镜图片生成 - 使用MiniMax Image API生成分镜参考图"""

import argparse
import json
import os
import sys

# MiniMax脚本路径（可通过环境变量覆盖）
_MINIMAX_SCRIPTS = os.environ.get(
    "MINIMAX_SCRIPTS_DIR",
    "/root/.codebuddy/skills/skill_2052764137292271616/scripts"
)
MINIMAX_IMAGE_SCRIPT = os.path.join(_MINIMAX_SCRIPTS, "minimax_image.py")


def generate_scene_images(scenes_path, output_dir, api_key=None):
    """为每个分镜生成参考图片"""
    with open(scenes_path, "r", encoding="utf-8") as f:
        scenes_data = json.load(f)

    scenes = scenes_data.get("scenes", [])
    if not scenes:
        print("[ERROR] 无分镜数据", file=sys.stderr)
        return False

    os.makedirs(output_dir, exist_ok=True)

    # 设置环境变量
    env = os.environ.copy()
    if api_key:
        env["MINIMAX_API_KEY"] = api_key

    success_count = 0
    for scene in scenes:
        scene_id = scene.get("id", 0)
        prompt = scene.get("image_prompt", scene.get("visual_description", ""))

        if not prompt:
            print(f"[WARN] 分镜 {scene_id} 无图片描述，跳过")
            continue

        output_file = os.path.join(output_dir, f"scene_{scene_id:02d}.png")

        if os.path.exists(output_file) and os.path.getsize(output_file) > 0:
            print(f"[INFO] 分镜 {scene_id} 图片已存在，跳过")
            scene["image_path"] = output_file
            success_count += 1
            continue

        print(f"[INFO] 生成分镜 {scene_id} 图片: {prompt[:80]}...")

        # 调用MiniMax图片生成脚本
        import subprocess
        cmd = [
            "python3", MINIMAX_IMAGE_SCRIPT,
            "--prompt", prompt,
            "--output", output_file,
            "--aspect-ratio", "16:9",
        ]

        try:
            result = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=60)
            if result.returncode == 0 and os.path.exists(output_file):
                scene["image_path"] = output_file
                success_count += 1
                print(f"[INFO] 分镜 {scene_id} 图片生成成功")
            else:
                print(f"[WARN] 分镜 {scene_id} 图片生成失败: {result.stderr[:200]}")
        except Exception as e:
            print(f"[WARN] 分镜 {scene_id} 图片生成异常: {e}")

    # 保存更新后的scenes.json（包含image_path）
    with open(scenes_path, "w", encoding="utf-8") as f:
        json.dump(scenes_data, f, ensure_ascii=False, indent=2)

    print(f"[INFO] 分镜图片生成完成: {success_count}/{len(scenes)}")
    return success_count > 0


def main():
    parser = argparse.ArgumentParser(description="生成分镜参考图片")
    parser.add_argument("--input", required=True, help="分镜JSON路径")
    parser.add_argument("--output", required=True, help="图片输出目录")
    parser.add_argument("--api-key", default=None, help="MiniMax API Key")

    args = parser.parse_args()
    success = generate_scene_images(args.input, args.output, args.api_key)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
