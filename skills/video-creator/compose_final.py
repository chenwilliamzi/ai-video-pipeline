#!/usr/bin/env python3
"""视频合成 - 使用ffmpeg拼接视频片段+音频+字幕"""

import argparse
import json
import os
import sys
import subprocess


def compose_final_video(segments_dir, audio_dir, scenes_path, output_path, aspect_ratio="9:16"):
    """合成最终视频"""
    # 读取分镜信息
    with open(scenes_path, "r", encoding="utf-8") as f:
        scenes_data = json.load(f)

    scenes = scenes_data.get("scenes", [])

    # 读取片段信息
    segments_info_path = os.path.join(segments_dir, "segments_info.json")
    if os.path.exists(segments_info_path):
        with open(segments_info_path, "r", encoding="utf-8") as f:
            segments_info = json.load(f)
    else:
        # 自动扫描
        segments_info = []
        for f in sorted(os.listdir(segments_dir)):
            if f.endswith(".mp4") and f.startswith("segment_"):
                scene_id = int(f.replace("segment_", "").replace(".mp4", ""))
                segments_info.append({
                    "scene_id": scene_id,
                    "path": os.path.join(segments_dir, f),
                })

    # 过滤有效的视频片段
    valid_segments = [s for s in segments_info if s.get("path") and os.path.exists(s["path"])]
    if not valid_segments:
        print("[ERROR] 无有效视频片段", file=sys.stderr)
        return False

    print(f"[INFO] 有效视频片段: {len(valid_segments)}")

    os.makedirs(os.path.dirname(output_path), exist_ok=True)

    # Step 1: 拼接视频片段
    concat_file = os.path.join(os.path.dirname(output_path), "concat_list.txt")
    with open(concat_file, "w") as f:
        for seg in valid_segments:
            f.write(f"file '{seg['path']}'\n")

    concat_video = os.path.join(os.path.dirname(output_path), "concat_video.mp4")
    print("[INFO] 拼接视频片段...")

    # BUG-6修复：9:16画面比例在重新编码时生效
    need_reencode = aspect_ratio == "9:16"
    vf_args = ["-vf", "pad=ih*9/16:ih:(ow-iw)/2:0:black"] if need_reencode else []

    if not need_reencode:
        concat_cmd = ["ffmpeg", "-y", "-f", "concat", "-safe", "0",
                      "-i", concat_file, "-c", "copy", concat_video]
    else:
        concat_cmd = ["ffmpeg", "-y", "-f", "concat", "-safe", "0",
                      "-i", concat_file, *vf_args,
                      "-c:v", "libx264", "-c:a", "aac",
                      "-movflags", "+faststart", concat_video]

    result = subprocess.run(concat_cmd, capture_output=True, text=True, timeout=300)
    if result.returncode != 0 and not need_reencode:
        # copy模式失败，重新编码
        print("[INFO] copy模式拼接失败，尝试重新编码...")
        concat_cmd = ["ffmpeg", "-y", "-f", "concat", "-safe", "0",
                      "-i", concat_file, *vf_args,
                      "-c:v", "libx264", "-c:a", "aac",
                      "-movflags", "+faststart", concat_video]
        result = subprocess.run(concat_cmd, capture_output=True, text=True, timeout=300)
        if result.returncode != 0:
            print(f"[ERROR] 视频拼接失败: {result.stderr[:300]}", file=sys.stderr)
            return False
    elif result.returncode != 0:
        print(f"[ERROR] 视频拼接失败: {result.stderr[:300]}", file=sys.stderr)
        return False

    # Step 2: 混合音频
    narration_path = os.path.join(audio_dir, "narration.mp3")
    bgm_path = os.path.join(audio_dir, "bgm.mp3")

    has_narration = os.path.exists(narration_path)
    has_bgm = os.path.exists(bgm_path)

    if has_narration or has_bgm:
        print("[INFO] 混合音频...")

        # 构建ffmpeg输入和滤镜
        inputs = ["-i", concat_video]
        filter_parts = []
        audio_idx = 1

        if has_narration:
            inputs.extend(["-i", narration_path])
            filter_parts.append(f"[{audio_idx}:a]aresample=44100[narr];")
            audio_idx += 1

        if has_bgm:
            # BUG-7修复：-stream_loop 必须在 -i 之前
            inputs.extend(["-stream_loop", "-1", "-i", bgm_path])
            filter_parts.append(f"[{audio_idx}:a]aresample=44100,volume=0.3[bgm];")
            audio_idx += 1

        # 混音
        if has_narration and has_bgm:
            filter_parts.append("[narr][bgm]amix=inputs=2:duration=longest:dropout_transition=3[aout]")
            audio_map = ["-map", "0:v", "-map", "[aout]"]
        elif has_narration:
            filter_parts.append("[narr]acopy[aout]")
            audio_map = ["-map", "0:v", "-map", "[aout]"]
        else:
            filter_parts.append("[bgm]acopy[aout]")
            audio_map = ["-map", "0:v", "-map", "[aout]"]

        filter_complex = "".join(filter_parts)

        mix_cmd = [
            "ffmpeg", "-y",
            *inputs,
            "-filter_complex", filter_complex,
            *audio_map,
            "-c:v", "copy",
            "-c:a", "aac",
            "-shortest",
            "-movflags", "+faststart",
            output_path,
        ]

        result = subprocess.run(mix_cmd, capture_output=True, text=True, timeout=300)
        if result.returncode != 0:
            print(f"[WARN] 音频混合失败，使用无音频版本: {result.stderr[:200]}")
            os.rename(concat_video, output_path)
    else:
        os.rename(concat_video, output_path)

    # Step 3: 生成SRT字幕
    generate_srt(scenes, os.path.join(os.path.dirname(output_path), "subtitles.srt"))

    # 清理临时文件
    for f in [concat_video, concat_file]:
        if os.path.exists(f):
            try:
                os.remove(f)
            except Exception:
                pass

    if os.path.exists(output_path):
        size_mb = os.path.getsize(output_path) / (1024 * 1024)
        print(f"[SUCCESS] 最终视频已生成: {output_path} ({size_mb:.1f} MB)")
        return True
    else:
        print("[ERROR] 最终视频生成失败", file=sys.stderr)
        return False


def generate_srt(scenes, output_path):
    """生成SRT字幕文件"""
    srt_content = []
    current_time = 0.0

    for scene in scenes:
        duration = scene.get("duration", 5)
        narration = scene.get("narration", "")

        if not narration:
            current_time += duration
            continue

        start_time = current_time
        end_time = current_time + duration

        start_str = format_srt_time(start_time)
        end_str = format_srt_time(end_time)

        srt_content.append(f"{len(srt_content) + 1}")
        srt_content.append(f"{start_str} --> {end_str}")
        srt_content.append(narration)
        srt_content.append("")

        current_time += duration

    with open(output_path, "w", encoding="utf-8") as f:
        f.write("\n".join(srt_content))

    print(f"[INFO] 字幕文件已生成: {output_path}")


def format_srt_time(seconds):
    """格式化SRT时间"""
    h = int(seconds // 3600)
    m = int((seconds % 3600) // 60)
    s = int(seconds % 60)
    ms = int((seconds % 1) * 1000)
    return f"{h:02d}:{m:02d}:{s:02d},{ms:03d}"


def main():
    parser = argparse.ArgumentParser(description="合成最终视频")
    parser.add_argument("--segments", required=True, help="视频片段目录")
    parser.add_argument("--audio", required=True, help="音频目录")
    parser.add_argument("--scenes", required=True, help="分镜JSON路径")
    parser.add_argument("--output", required=True, help="最终视频输出路径")
    parser.add_argument("--aspect-ratio", default="9:16", help="画面比例")

    args = parser.parse_args()
    success = compose_final_video(args.segments, args.audio, args.scenes, args.output, args.aspect_ratio)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
