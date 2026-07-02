#!/bin/bash
# ============================================================
# sos-generator.sh — ImperfectWork 崩溃求助生成器
#
# 自动收集最近 N 条改动记录 + 环境信息 + 错误日志
# 生成一段可直接复制粘贴发送的求助文本
#
# 用法:
#   ./sos-generator.sh "订单模块崩了，下单返回500"
#   ./sos-generator.sh --last 10
#   ./sos-generator.sh --clipboard
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AUDIT_LOGGER="$SCRIPT_DIR/audit-logger.sh"
ENV_DETECT="$SCRIPT_DIR/env-detect.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../../../../.." && pwd)"
DATA_DIR="$PROJECT_ROOT/.imperfect-work"
LOG_FILE="$DATA_DIR/audit-trail.jsonl"

mkdir -p "$DATA_DIR"

# ---- 参数 ----
PROBLEM="${1:-未知问题}"
LAST_N="5"
COPY_CLIPBOARD=false

while [ $# -gt 0 ]; do
    case "$1" in
        --last|-n) LAST_N="$2"; shift 2 ;;
        --clipboard|-c) COPY_CLIPBOARD=true; shift ;;
        *) PROBLEM="$1"; shift ;;
    esac
done

# ---- 收集信息 ----

# 1. 环境信息
HOSTNAME=$(hostname 2>/dev/null || echo "unknown")
ENV_INFO=$("$ENV_DETECT" --json 2>/dev/null || echo '{"environment":"DEV"}')
ENV=$(echo "$ENV_INFO" | grep '"environment"' | sed 's/.*"\([^"]*\)".*/\1/' || echo "DEV")

# 2. 最近改动记录
RECENT_CHANGES=""
if [ -f "$LOG_FILE" ] && command -v jq &>/dev/null; then
    RECENT_CHANGES=$(tac "$LOG_FILE" | head -"$LAST_N" | while IFS= read -r line; do
        AUDIT_ID=$(echo "$line" | jq -r '.audit_id')
        TS=$(echo "$line" | jq -r '.timestamp' | cut -c1-16)
        OP=$(echo "$line" | jq -r '.operator.name')
        SUM=$(echo "$line" | jq -r '.summary')
        echo "  · [$TS] $OP — $SUM"
    done)
elif [ -f "$LOG_FILE" ]; then
    RECENT_CHANGES=$(tac "$LOG_FILE" | head -"$LAST_N" | sed 's/^/  · /')
else
    RECENT_CHANGES="  （暂无审计记录）"
fi

# 3. 最近的错误日志（如果有）
ERROR_LOG=""
if [ -f "$PROJECT_ROOT/logs/error.log" ]; then
    ERROR_LOG=$(tail -20 "$PROJECT_ROOT/logs/error.log" 2>/dev/null || echo "")
elif [ -f "$PROJECT_ROOT/storage/logs/laravel.log" ]; then
    ERROR_LOG=$(tail -20 "$PROJECT_ROOT/storage/logs/laravel.log" 2>/dev/null || echo "")
fi

# ---- 生成求助模板 ----
generate() {
    cat <<EOF

╔═══════════════════════════════════════════════════╗
║              🆘 SOS 快速求助                       ║
╠═══════════════════════════════════════════════════╣
║                                                   ║
║  【问题描述】                                      ║
║  $PROBLEM                                         ║
║                                                   ║
║  【当前环境】${ENV}  ·  ${HOSTNAME}                   ║
║  【生成时间】$(date '+%Y-%m-%d %H:%M')                       ║
║                                                   ║
║  【最近 ${LAST_N} 次改动】                               ║
${RECENT_CHANGES}
║                                                   ║
║  【报错信息】                                      ║
║  (请粘贴完整错误日志或截图)                         ║
║                                                   ║
║  【期望结果】                                      ║
║  (正常情况下应该怎样)                               ║
║                                                   ║
║  【实际结果】                                      ║
║  (现在实际发生了什么)                               ║
║                                                   ║
║  --- 以下内容可直接复制发送求助 ---                 ║
║                                                   ║
╚═══════════════════════════════════════════════════╝

--- 复制粘贴分割线 ---

【SOS】$PROBLEM
环境: $ENV | 主机: $HOSTNAME | 时间: $(date '+%Y-%m-%d %H:%M')

最近 $LAST_N 次改动:
${RECENT_CHANGES}

报错日志:
${ERROR_LOG:-（请手动粘贴错误信息）}

求助对象: ________
联系方式: ________
EOF
}

# ---- 输出 ----
SOS_TEXT=$(generate)

echo "$SOS_TEXT"

if $COPY_CLIPBOARD; then
    if command -v xclip &>/dev/null; then
        echo "$SOS_TEXT" | xclip -selection clipboard 2>/dev/null && echo "(已复制到剪贴板)" || true
    elif command -v pbcopy &>/dev/null; then
        echo "$SOS_TEXT" | pbcopy 2>/dev/null && echo "(已复制到剪贴板)" || true
    fi
fi

# 同时写入审计日志
"$AUDIT_LOGGER" log "[SOS求助] $PROBLEM" "$ENV" "SOS" "$USER" "线上故障" 2>/dev/null || true
