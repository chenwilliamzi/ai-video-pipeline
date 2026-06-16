#!/usr/bin/env python3
"""AI文案改写脚本 - 使用DeepSeek API"""

import argparse
import json
import os
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCRIPT_DIR)

from llm_client import LLMClient

# 改写风格Prompt模板
STYLE_PROMPTS = {
    "conversational": """你是一个短视频文案专家。请将以下原始文案改写为口语化、亲切自然的短视频文案。

要求：
1. 语气亲切，像和朋友聊天一样
2. 开头3秒必须有强钩子（悬念/反差/数据）
3. 语言简洁有力，每句话都有信息量
4. 适合30-60秒短视频
5. 避免书面语和官方腔
6. 口语化但不过度网络化

同时请提供：
- 3个吸引人的标题建议
- 5个适合的标签

请用以下JSON格式输出：
{
  "rewritten_text": "改写后的文案",
  "title_suggestions": ["标题1", "标题2", "标题3"],
  "tags": ["标签1", "标签2", ...]
}""",

    "professional": """你是一个专业的内容创作者。请将以下原始文案改写为专业、有深度的短视频文案。

要求：
1. 语气专业但不枯燥，有权威感
2. 观点清晰，论据充分
3. 适合30-60秒短视频
4. 数据和事实优先
5. 逻辑性强，层层递进

同时请提供3个标题建议和5个标签。请用JSON格式输出，格式同上。""",

    "storytelling": """你是一个故事化内容创作专家。请将以下原始文案改写为有悬念、有故事感的短视频文案。

要求：
1. 用故事或场景开头，制造悬念
2. 情绪起伏，先制造冲突再给解决方案
3. 适合30-60秒短视频
4. 结尾有反转或升华
5. 语言画面感强

同时请提供3个标题建议和5个标签。请用JSON格式输出，格式同上。""",

    "provocative": """你是一个观点鲜明的内容创作者。请将以下原始文案改写为立场明确、引发讨论的短视频文案。

要求：
1. 开头直接抛出反直觉观点
2. 立场鲜明，不模棱两可
3. 适合30-60秒短视频
4. 语气坚定有力
5. 容易引发评论和转发

同时请提供3个标题建议和5个标签。请用JSON格式输出，格式同上。""",
}


def rewrite_text(transcript_path, output_path, style="conversational", api_key=None):
    """改写文案"""
    # 读取原始文案
    with open(transcript_path, "r", encoding="utf-8") as f:
        transcript = json.load(f)

    original_text = transcript.get("full_text", "")
    video_id = transcript.get("video_id", "unknown")

    if not original_text:
        # 尝试从segments拼接
        segments = transcript.get("segments", [])
        original_text = " ".join(s.get("text", "") for s in segments)

    if not original_text.strip():
        print("[ERROR] 原始文案为空", file=sys.stderr)
        return False

    print(f"[INFO] 原始文案长度: {len(original_text)} 字")
    print(f"[INFO] 改写风格: {style}")

    # 调用LLM
    client = LLMClient(api_key=api_key)
    style_prompt = STYLE_PROMPTS.get(style, STYLE_PROMPTS["conversational"])

    messages = [
        {"role": "system", "content": style_prompt},
        {"role": "user", "content": f"原始文案：\n{original_text}"},
    ]

    print("[INFO] 调用DeepSeek API改写文案...")
    result = client.chat_json(messages, temperature=0.7)

    # 构建输出
    rewritten = {
        "video_id": video_id,
        "original_text": original_text,
        "rewritten_text": result.get("rewritten_text", ""),
        "style": style,
        "model": client.model,
        "title_suggestions": result.get("title_suggestions", []),
        "tags": result.get("tags", []),
        "word_count": len(result.get("rewritten_text", "")),
    }

    os.makedirs(os.path.dirname(output_path), exist_ok=True)
    with open(output_path, "w", encoding="utf-8") as f:
        json.dump(rewritten, f, ensure_ascii=False, indent=2)

    print(f"[INFO] 改写完成，新文案长度: {rewritten['word_count']} 字")
    print(f"[INFO] 输出: {output_path}")
    return True


def main():
    parser = argparse.ArgumentParser(description="AI文案改写")
    parser.add_argument("--input", required=True, help="转录JSON路径")
    parser.add_argument("--output", required=True, help="输出路径")
    parser.add_argument("--style", default="conversational",
                        choices=["conversational", "professional", "storytelling", "provocative"],
                        help="改写风格")
    parser.add_argument("--api-key", default=None, help="DeepSeek API Key")

    args = parser.parse_args()
    success = rewrite_text(args.input, args.output, args.style, args.api_key)
    sys.exit(0 if success else 1)


if __name__ == "__main__":
    main()
