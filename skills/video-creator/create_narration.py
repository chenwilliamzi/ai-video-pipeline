#!/usr/bin/env python3
"""旁白生成 - 使用MiniMax TTS生成旁白音频"""

import argparse
import json
import os
import sys
import subprocess

# MiniMax脚本路径（可通过环境变量覆盖）
_MINIMAX_SCRIPTS = os.environ.get(
    "MINIMAX_SCRIPTS_DIR",
    "/root/.codebuddy/skills/skill_2052764137292271616/scripts"
)
MINIMAX_TTS_SCRIPT = os.path.join(_MINIMAX_SCRIPTS, "minimax_tts.py")


def create_narration(scenes_path, output_dir, api_key=None, voice="male-qn-qingse"):
    """为每个分镜生成旁白音频"""
    with open(scenes_path, "r", encoding="utf-8") as f:
        scenes_data = json.load(f)

    scenes = scenes_data.get("scenes", [])
    if not scenes:
        print("[ERROR] 无分镜数据", file=sys.stderr)
        return False

    audio_dir = os.path.join(output_dir, "narration")
    os.makedirs(audio_dir, exist_ok=True)

    env = os.environ.copy()
    if api_key:
        env["MINIMAX_API_KEY"] = api_key

    narration_files = []

    for scene in scenes:
        scene_id = scene.get("id", 0)
        narration_text = scene.get("narration", "")

        if not narration_text:
            print(f"[WARN] 分镜 {scene_id} 无旁白，跳过")
            continue

        output_file = os.path.join(audio_dir, f"narration_{scene_id:02d}.mp3")

        if os.path.exists(output_file) and os.path.getsize(output_file) > 0:
            print(f"[INFO] 分镜 {scene_id} 旁白已存在，跳过")
            narration_files.append({"scene_id": scene_id, "path": output_file})
            continue

        print(f"[INFO] 生成分镜 {scene_id} 旁白: {narration_text[:50]}...")

        cmd = [
            "python3", MINIMAX_TTS_SCRIPT,
            "--text", narration_text,
            "--output", output_file,
            "--voice", voice,
        ]

        try:
            result = subprocess.run(cmd, env=env, capture_output=True, text=True, timeout=60)
            if result.returncode == 0 and os.path.exists(output_file):
                narration_files.append({"scene_id": scene_id, "path": output_file})
                print(f"[INFO] 分镜 {scene_id} 旁白生成成功")
            else:
                print(f"[WARN] 分镜 {scene_id} 旁白生成失败: {result.stderr[:200]}")
        except Exception as e:
            print(f"[WARN] 分镜 {scene_id} 旁白生成异常: {e}")

    # 拼接所有旁白为完整音频
    if narration_files:
        narration_list_file = os.path.join(audio_dir, "narration_list.txt")
        with open(narration_list_file, "w") as f:
            for nf in narration_files:
                if nf["path"] and os.path.exists(nf["path"]):
                    f.write(f"file '{nf['path']}'\n")

        full_narration = os.path.join(output_dir, "narration.mp3")
        concat_cmd = [
            "ffmpeg", "-y", "-f", "concat", "-safe", "0",
            "-i", narration_list_file, "-c", "copy", full_narration,
        ]
        try:
            subprocess.run(concat_cmd, capture_output=True, text=True, timeout=30)
            print(f"[INFO] 完整旁白已合成: {full_narration}")
        except Exception as e:
            print(f"[WARN] 旁白拼接失败: {e}")

    print(f"[INFO] 旁白生成完成: {len(narration_files)} 个片段")
    return len(narration_files) > 0


def main():
    parser = argparse.ArgumentParser(description="生成旁白音频")
    parser.add_argument("--input", required=True, help="分镜JSON路径")
    parser.add_argument("--output", required=True, help="音频输出目录")
    parser.add_argument("--api-key", default=None, help="MiniMax API Key")
    parser.add_argument("--voice", default="male-qn-qingse", help="TTS语音ID")

    args = parser.parse_args()
    success = create_narration(args.input, args.output, args.api_key, args.voice)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
