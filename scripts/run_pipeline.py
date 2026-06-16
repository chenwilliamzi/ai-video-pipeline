#!/usr/bin/env python3
"""短视频自动化流水线统一入口 - 链接到编排器"""

import sys
import os

# 直接调用编排器
ORCHESTRATOR = "/workspace/skills/video-pipeline-orc/run_pipeline.py"

if __name__ == "__main__":
    # 转发所有参数
    import subprocess
    cmd = ["python3", ORCHESTRATOR] + sys.argv[1:]
    result = subprocess.run(cmd)
    sys.exit(result.returncode)
