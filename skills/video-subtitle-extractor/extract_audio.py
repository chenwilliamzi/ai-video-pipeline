#!/usr/bin/env python3
"""从视频中提取音频"""

import argparse
import os
import subprocess
import sys


def extract_audio(video_path, output_path, sample_rate=16000):
    """使用ffmpeg从视频中提取音频"""
    if not os.path.exists(video_path):
        print(f"[ERROR] 视频文件不存在: {video_path}", file=sys.stderr)
        return False

    os.makedirs(os.path.dirname(output_path), exist_ok=True)

    cmd = [
        "ffmpeg", "-y",
        "-i", video_path,
        "-vn",              # 不要视频
        "-acodec", "pcm_s16le",  # WAV格式
        "-ar", str(sample_rate),  # 采样率
        "-ac", "1",          # 单声道
        output_path,
    ]

    print(f"[INFO] 提取音频: {video_path} -> {output_path}")
    result = subprocess.run(cmd, capture_output=True, text=True, timeout=120)

    if result.returncode != 0:
        print(f"[ERROR] ffmpeg提取音频失败: {result.stderr}", file=sys.stderr)
        return False

    print(f"[INFO] 音频提取完成: {output_path}")
    return True


def main():
    parser = argparse.ArgumentParser(description="从视频提取音频")
    parser.add_argument("--input", required=True, help="视频文件路径")
    parser.add_argument("--output", required=True, help="输出音频路径")
    parser.add_argument("--sample-rate", type=int, default=16000, help="采样率")

    args = parser.parse_args()
    success = extract_audio(args.input, args.output, args.sample_rate)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
