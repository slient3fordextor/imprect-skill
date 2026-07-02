#!/bin/bash
# ============================================================
# env-detect.sh — ImperfectWork 环境自动检测
# 用法: source ./env-detect.sh  或  ./env-detect.sh
# 输出: 当前环境标识 (DEV|TEST|DEMO|PROD) 以及判断依据
# ============================================================

set -euo pipefail

# 配置：可在项目根目录 .imperfect-work/env-map.conf 覆盖默认映射
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../../../../.." && pwd)"
ENV_CONF="$PROJECT_ROOT/.imperfect-work/env-map.conf"
DATA_DIR="$PROJECT_ROOT/.imperfect-work"
ENV_CACHE="$DATA_DIR/.last-env"

# 确保数据目录存在
mkdir -p "$DATA_DIR"

# 默认环境（可被后面规则覆盖）
DETECTED_ENV="DEV"
DETECT_REASON="无法自动判断，默认设为 DEV"

# ---- 判断规则（自上而下，先匹配先生效）----

# 规则1：读取用户上次手动确认的环境（缓存优先）
if [ -f "$ENV_CACHE" ]; then
    CACHED_ENV=$(cat "$ENV_CACHE" 2>/dev/null || echo "")
    CACHE_TIME=$(stat -c %Y "$ENV_CACHE" 2>/dev/null || echo 0)
    NOW=$(date +%s)
    # 缓存有效期 2 小时
    if [ -n "$CACHED_ENV" ] && [ $((NOW - CACHE_TIME)) -lt 7200 ]; then
        DETECTED_ENV="$CACHED_ENV"
        DETECT_REASON="用户手动确认（缓存有效，$(date -d @$CACHE_TIME '+%H:%M') 设置）"
    fi
fi

# 规则2：检查 .env 文件中的 APP_ENV
if [ -f "$PROJECT_ROOT/.env" ]; then
    ENV_LINE=$(grep -i '^APP_ENV=' "$PROJECT_ROOT/.env" 2>/dev/null | head -1 || echo "")
    if [ -n "$ENV_LINE" ]; then
        case "${ENV_LINE##*=}" in
            production|prod|PROD)     DETECTED_ENV="PROD"; DETECT_REASON=".env APP_ENV=production" ;;
            staging|demo|DEMO)       DETECTED_ENV="DEMO"; DETECT_REASON=".env APP_ENV=demo" ;;
            testing|test|TEST)       DETECTED_ENV="TEST"; DETECT_REASON=".env APP_ENV=test"  ;;
            development|dev|DEV|local) DETECTED_ENV="DEV"; DETECT_REASON=".env APP_ENV=dev"  ;;
        esac
    fi
fi

# 规则3：根据 hostname 判断
HOSTNAME=$(hostname 2>/dev/null || echo "unknown")
case "$HOSTNAME" in
    *prod*|*production*)  DETECTED_ENV="PROD"; DETECT_REASON="hostname 包含 prod ($HOSTNAME)" ;;
    *demo*|*staging*)     DETECTED_ENV="DEMO"; DETECT_REASON="hostname 包含 demo ($HOSTNAME)" ;;
    *test*|*testing*)     DETECTED_ENV="TEST"; DETECT_REASON="hostname 包含 test ($HOSTNAME)" ;;
esac

# 规则4：根据当前 git 分支判断
if command -v git &>/dev/null && [ -d "$PROJECT_ROOT/.git" ]; then
    BRANCH=$(git -C "$PROJECT_ROOT" branch --show-current 2>/dev/null || echo "")
    case "$BRANCH" in
        main|master|release*)
            # main/master 分支需要额外判断：检查远程是否生产分支
            if git -C "$PROJECT_ROOT" remote get-url origin 2>/dev/null | grep -qi 'prod'; then
                DETECTED_ENV="PROD"; DETECT_REASON="git 分支为 $BRANCH（生产仓库）"
            else
                DETECTED_ENV="DEV"; DETECT_REASON="git 分支为 $BRANCH（默认开发）"
            fi
            ;;
        develop|dev|feature/*|fix/*)
            DETECTED_ENV="DEV"; DETECT_REASON="git 分支为 $BRANCH" ;;
        test|testing|qa)
            DETECTED_ENV="TEST"; DETECT_REASON="git 分支为 $BRANCH" ;;
        demo|staging)
            DETECTED_ENV="DEMO"; DETECT_REASON="git 分支为 $BRANCH" ;;
    esac
fi

# 规则5：自定义配置覆盖（用户可在 env-map.conf 中写死环境）
if [ -f "$ENV_CONF" ]; then
    MAP_ENV=$(grep -v '^#' "$ENV_CONF" | grep -v '^$' | head -1 | awk -F'=' '{print $2}' || echo "")
    if [ -n "$MAP_ENV" ]; then
        DETECTED_ENV="${MAP_ENV^^}"  # 统一转大写
        DETECT_REASON="自定义配置 env-map.conf 指定为 $MAP_ENV"
    fi
fi

# ---- 输出结果 ----

# 安全警告
case "$DETECTED_ENV" in
    PROD) WARNING="⚠️  当前为生产环境！任何操作前请二次确认。" ;;
    DEMO) WARNING="⚠️  当前为演示环境！严禁在此环境调试代码或修改配置。" ;;
    TEST) WARNING="ℹ️  当前为测试环境，数据可随时重置。" ;;
    DEV)  WARNING="ℹ️  当前为开发环境，随意折腾。" ;;
esac

if [ "${1:-}" = "--json" ]; then
    cat <<EOF
{
  "environment": "$DETECTED_ENV",
  "reason": "$DETECT_REASON",
  "hostname": "$HOSTNAME",
  "warning": "$WARNING",
  "timestamp": "$(date -Iseconds)"
}
EOF
else
    echo "═══════════════════════════════════════"
    echo "  环境检测结果"
    echo "═══════════════════════════════════════"
    echo "  当前环境: $DETECTED_ENV"
    echo "  判断依据: $DETECT_REASON"
    echo "  主机名:   $HOSTNAME"
    echo "  $WARNING"
    echo "═══════════════════════════════════════"
fi

# 写入缓存
echo "$DETECTED_ENV" > "$ENV_CACHE"

# 返回环境标识
echo "$DETECTED_ENV" > "$DATA_DIR/.current-env"
