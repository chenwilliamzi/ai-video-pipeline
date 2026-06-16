#!/usr/bin/env python3
"""视频片段生成 - 逐镜调用MiniMax Hailuo生成视频片段"""

import argparse
import json
import os
import sys
import subprocess
import time

# MiniMax脚本路径（可通过环境变量覆盖）
_MINIMAX_SCRIPTS = os.environ.get(
    "MINIMAX_SCRIPTS_DIR",
    "/root/.codebuddy/skills/skill_2052764137292271616/scripts"
)
MINIMAX_VIDEO_SCRIPT = os.path.join(_MINIMAX_SCRIPTS, "minimax_video.py")


def create_video_segments(scenes_path, output_dir, api_key=None, model="T2V-01-Director"):
    """逐镜生成视频片段"""
    with open(scenes_path, "r", encoding="utf-8") as f:
        scenes_data = json.load(f)

    scenes = scenes_data.get("scenes", [])
    if not scenes:
        print("[ERROR] 无分镜数据", file=sys.stderr)
        return False

    os.makedirs(output_dir, exist_ok=True)

    env = os.environ.copy()
    if api_key:
        env["MINIMAX_API_KEY"] = api_key

    success_count = 0
    segment_info = []

    for scene in scenes:
        scene_id = scene.get("id", 0)
        duration = scene.get("duration", 6)
        prompt = scene.get("image_prompt", scene.get("visual_description", ""))
        camera = scene.get("camera_movement", "")

        # 构建视频生成prompt
        video_prompt = f"{prompt}, {camera}" if camera else prompt

        output_file = os.path.join(output_dir, f"segment_{scene_id:02d}.mp4")

        if os.path.exists(output_file) and os.path.getsize(output_file) > 0:
            print(f"[INFO] 分镜 {scene_id} 视频已存在，跳过")
            segment_info.append({"scene_id": scene_id, "path": output_file, "duration": duration})
            success_count += 1
            continue

        print(f"[INFO] 生成分镜 {scene_id} 视频: {video_prompt[:80]}...")

        cmd = [
            "python3", MINIMAX_VIDEO_SCRIPT,
            "--prompt", video_prompt,
            "--output", output_file,
            "--model", model,
            "--duration", str(min(duration, 10)),
        ]

        try:
            result = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=600)
            if result.returncode == 0 and os.path.exists(output_file):
                segment_info.append({"scene_id": scene_id, "path": output_file, "duration": duration})
                success_count += 1
                print(f"[INFO] 分镜 {scene_id} 视频生成成功")
            else:
                print(f"[WARN] 分镜 {scene_id} 视频生成失败: {result.stderr[:200]}")
                segment_info.append({"scene_id": scene_id, "path": None, "status": "failed"})
        except subprocess.TimeoutExpired:
            print(f"[WARN] 分镜 {scene_id} 视频生成超时")
            segment_info.append({"scene_id": scene_id, "path": None, "status": "timeout"})
        except Exception as e:
            print(f"[WARN] 分镜 {scene_id} 视频生成异常: {e}")
            segment_info.append({"scene_id": scene_id, "path": None, "status": "error", "error": str(e)})

        # 间隔，避免API限流
        time.sleep(3)

    # 保存片段信息
    info_file = os.path.join(output_dir, "segments_info.json")
    with open(info_file, "w", encoding="utf-8") as f:
        json.dump(segment_info, f, ensure_ascii=False, indent=2)

    print(f"[INFO] 视频片段生成完成: {success_count}/{len(scenes)}")
    return success_count > 0


def main():
    parser = argparse.ArgumentParser(description="生成视频片段")
    parser.add_argument("--input", required=True, help="分镜JSON路径")
    parser.add_argument("--output", required=True, help="视频片段输出目录")
    parser.add_argument("--api-key", default=None, help="MiniMax API Key")
    parser.add_argument("--model", default="T2V-01-Director", help="视频生成模型")

    args = parser.parse_args()
    success = create_video_segments(args.input, args.output, args.api_key, args.model)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
