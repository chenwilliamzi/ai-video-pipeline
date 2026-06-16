#!/usr/bin/env python3
"""LLM API统一客户端 - 支持DeepSeek/通义千问等OpenAI兼容API"""

import json
import os
import sys
import urllib.request
import urllib.error


class LLMClient:
    """OpenAI兼容API客户端"""

    def __init__(self, api_key=None, api_base=None, model=None):
        self.api_key = api_key or os.environ.get("DEEPSEEK_API_KEY", "")
        self.api_base = (api_base or os.environ.get("DEEPSEEK_API_BASE", "https://api.deepseek.com/v1")).rstrip("/")
        self.model = model or os.environ.get("DEEPSEEK_MODEL", "deepseek-chat")

        if not self.api_key:
            raise ValueError("未设置API Key。请设置 DEEPSEEK_API_KEY 环境变量或传入 api_key 参数")

    def chat(self, messages, temperature=0.7, max_tokens=4096, response_format=None):
        """调用Chat API"""
        url = f"{self.api_base}/chat/completions"

        payload = {
            "model": self.model,
            "messages": messages,
            "temperature": temperature,
            "max_tokens": max_tokens,
        }

        if response_format:
            payload["response_format"] = response_format

        data = json.dumps(payload).encode("utf-8")
        req = urllib.request.Request(url, data=data, method="POST")
        req.add_header("Content-Type", "application/json")
        req.add_header("Authorization", f"Bearer {self.api_key}")

        try:
            with urllib.request.urlopen(req, timeout=120) as resp:
                result = json.loads(resp.read().decode("utf-8"))
            return result["choices"][0]["message"]["content"]
        except urllib.error.HTTPError as e:
            error_body = e.read().decode("utf-8") if e.fp else ""
            print(f"[ERROR] API调用失败 ({e.code}): {error_body}", file=sys.stderr)
            raise
        except Exception as e:
            print(f"[ERROR] API调用异常: {e}", file=sys.stderr)
            raise

    def chat_json(self, messages, temperature=0.7):
        """调用Chat API并解析JSON响应"""
        content = self.chat(
            messages,
            temperature=temperature,
            response_format={"type": "json_object"},
        )
        try:
            return json.loads(content)
        except json.JSONDecodeError:
            # 尝试从文本中提取JSON
            import re
            json_match = re.search(r'\{.*\}', content, re.DOTALL)
            if json_match:
                return json.loads(json_match.group())
            raise ValueError(f"无法解析API响应为JSON: {content[:200]}")


if __name__ == "__main__":
    # 简单测试
    client = LLMClient()
    response = client.chat([{"role": "user", "content": "你好，请用一句话介绍DeepSeek"}])
    print(response)
