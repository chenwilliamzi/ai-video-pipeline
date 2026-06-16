#!/usr/bin/env python3
"""分镜生成脚本 - 使用LLM将文案拆分为视频分镜"""

import argparse
import json
import os
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)

# 复用text-rewriter的LLM客户端（同层级目录结构）
REWRITER_DIR = os.path.join(os.path.dirname(SCRIPT_DIR), "text-rewriter")
sys.path.insert(0, REWRITER_DIR)

from llm_client import LLMClient

SCENE_SYSTEM_PROMPT = """你是一个专业的短视频分镜设计师。请将给定的文案拆分为视频分镜脚本。

分镜设计原则：
1. 每个分镜 3-8 秒
2. 动静结合，避免连续静态镜头
3. 开头3秒必须有强钩子
4. 画面描述需包含：构图、光线、色调、主体
5. 镜头运动只允许以下类型：slow_zoom_in, slow_zoom_out, pan_left, pan_right, static, tilt_up, tracking
6. 每个分镜的narration应该是一句完整的旁白
7. 画面描述要具体，能够直接用于AI视频生成
8. image_prompt需要是英文，描述简洁但有画面感，适合AI图片/视频生成

请用以下JSON格式输出：
{
  "total_duration": 预计总时长(秒),
  "scenes": [
    {
      "id": 1,
      "duration": 5,
      "narration": "旁白文字",
      "visual_description": "中文画面描述：构图、光线、主体、色调",
      "camera_movement": "镜头运动类型",
      "image_prompt": "English prompt for AI image/video generation, cinematic, detailed"
    }
  ]
}"""


def generate_scenes(rewritten_path, output_path, api_key=None, scenes_per_minute=10):
    """生成分镜脚本"""
    with open(rewritten_path, "r", encoding="utf-8") as f:
        rewritten = json.load(f)

    text = rewritten.get("rewritten_text", "")
    video_id = rewritten.get("video_id", "unknown")
    word_count = len(text)

    if not text.strip():
        print("[ERROR] 改写文案为空", file=sys.stderr)
        return False

    # 估算视频时长（中文约4字/秒的语速）
    estimated_duration = max(word_count / 4, 15)
    num_scenes = max(int(estimated_duration / 60 * scenes_per_minute), 3)

    print(f"[INFO] 文案长度: {word_count} 字, 预计时长: {estimated_duration:.0f} 秒")
    print(f"[INFO] 计划生成 {num_scenes} 个分镜")

    client = LLMClient(api_key=api_key)

    messages = [
        {"role": "system", "content": SCENE_SYSTEM_PROMPT},
        {"role": "user", "content": f"请将以下文案拆分为约{num_scenes}个分镜：\n\n{text}"},
    ]

    print("[INFO] 调用DeepSeek API生成分镜...")
    result = client.chat_json(messages, temperature=0.6)

    scenes_data = {
        "video_id": video_id,
        "total_duration": result.get("total_duration", int(estimated_duration)),
        "scenes": result.get("scenes", []),
    }

    # 验证和补充
    for i, scene in enumerate(scenes_data["scenes"]):
        scene["id"] = i + 1
        if "image_prompt" not in scene:
            scene["image_prompt"] = f"Cinematic shot, {scene.get('visual_description', '')}, 16:9"
        if "camera_movement" not in scene:
            scene["camera_movement"] = "slow_zoom_in"
        if "duration" not in scene:
            scene["duration"] = 5

    os.makedirs(os.path.dirname(output_path), exist_ok=True)
    with open(output_path, "w", encoding="utf-8") as f:
        json.dump(scenes_data, f, ensure_ascii=False, indent=2)

    print(f"[INFO] 分镜生成完成: {len(scenes_data['scenes'])} 个分镜")
    print(f"[INFO] 输出: {output_path}")
    return True


def main():
    parser = argparse.ArgumentParser(description="生成分镜脚本")
    parser.add_argument("--input", required=True, help="改写文案JSON路径")
    parser.add_argument("--output", required=True, help="输出路径")
    parser.add_argument("--api-key", default=None, help="DeepSeek API Key")
    parser.add_argument("--scenes-per-minute", type=int, default=10, help="每分钟分镜数")

    args = parser.parse_args()
    success = generate_scenes(args.input, args.output, args.api_key, args.scenes_per_minute)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
