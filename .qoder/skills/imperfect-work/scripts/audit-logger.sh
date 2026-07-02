#!/bin/bash
# ============================================================
# audit-logger.sh — ImperfectWork 审计日志核心
#
# 用法:
#   ./audit-logger.sh log "订单金额上限改为10万，老板电话说的" --env DEV --who 张三
#   ./audit-logger.sh query --module 订单 --last 5
#   ./audit-logger.sh rollback --module 订单
#   ./audit-logger.sh stats --module 订单 --hours 1
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../../../../.." && pwd)"
DATA_DIR="$PROJECT_ROOT/.imperfect-work"
LOG_FILE="$DATA_DIR/audit-trail.jsonl"
ROLLBACK_DIR="$DATA_DIR/rollback-anchors"

mkdir -p "$DATA_DIR" "$ROLLBACK_DIR"

# ---- 自动获取的元信息 ----
HOSTNAME=$(hostname 2>/dev/null || echo "unknown")
WHO="${USER:-unknown}"
TIMESTAMP=$(date -Iseconds)
TIMESTAMP_SHORT=$(date '+%Y%m%d_%H%M%S')

# ---- 子命令分发 ----
CMD="${1:-help}"

case "$CMD" in

# ============================================================
# log — 记录一条变更（极简模式）
# ============================================================
log)
    shift
    SUMMARY="${1:-}"
    ENV="${2:-}"
    MODULE="${3:-}"
    WHO_ARG="${4:-$WHO}"
    MOTIVATION="${5:-未指定}"

    if [ -z "$SUMMARY" ]; then
        echo "用法: $0 log \"变更描述\" [环境] [模块] [操作人] [动机]"
        echo "示例: $0 log \"订单金额上限改为10万\" DEV 订单 张三 老板电话要求"
        exit 1
    fi

    # 自动推断环境（如果未提供）
    if [ -z "$ENV" ] || [ "$ENV" = "--auto" ]; then
        if [ -f "$DATA_DIR/.current-env" ]; then
            ENV=$(cat "$DATA_DIR/.current-env")
        else
            ENV="DEV"
        fi
    fi
    ENV="${ENV^^}"

    # 生成审计ID
    AUDIT_ID="AUD-$(date '+%Y%m%d')-$(printf '%06d' $((RANDOM % 1000000)))"

    # 写入审计日志
    cat >> "$LOG_FILE" <<EOF
{"audit_id":"$AUDIT_ID","timestamp":"$TIMESTAMP","operator":{"name":"$WHO_ARG","device":"$HOSTNAME"},"environment":"$ENV","module":"$MODULE","summary":"$SUMMARY","motivation":"$MOTIVATION","action_type":"change"}
EOF

    echo "[BLACKBOX] $TIMESTAMP_SHORT | $WHO_ARG@$HOSTNAME | $ENV | $SUMMARY → logged ($AUDIT_ID)"
    ;;

# ============================================================
# assess — 变更安全评估（分级警告算法）
# ============================================================
assess)
    shift
    ASSESS_ENV="${1:-DEV}"; ASSESS_ENV="${ASSESS_ENV^^}"
    ASSESS_LINES="${2:-10}"
    ASSESS_TYPE="${3:-param}"  # config|param|logic|refactor|db|api|hotfix

    # 时间基础等级
    HOUR=$(date +%H)
    MINUTE=$(date +%M)
    DOW=$(date +%u)  # 1=周一, 5=周五
    NOW_MINUTES=$((10#$HOUR * 60 + 10#$MINUTE))

    TIME_LEVEL=0
    if [ "$ASSESS_TYPE" = "hotfix" ]; then
        TIME_LEVEL="🚨"
    elif [ "$DOW" -ge 6 ]; then
        TIME_LEVEL=6  # 周末
    elif [ "$NOW_MINUTES" -ge 1050 ]; then  # 17:30 = 1050min
        TIME_LEVEL=4
        [ "$DOW" -eq 5 ] && TIME_LEVEL=5  # 周五叠加
    elif [ "$NOW_MINUTES" -ge 960 ]; then   # 16:00 = 960min
        TIME_LEVEL=2
        [ "$DOW" -eq 5 ] && TIME_LEVEL=3  # 周五叠加
    fi

    # 变更规模修正
    SCALE_MOD=0
    case "$ASSESS_TYPE" in
        config) SCALE_MOD=-1 ;;
        param)  SCALE_MOD=0 ;;
        logic)  SCALE_MOD=1 ;;
        refactor) SCALE_MOD=2 ;;
        db|api) SCALE_MOD=2 ;;
    esac

    # 环境修正
    ENV_MOD=0
    case "$ASSESS_ENV" in
        DEV)  ENV_MOD=-2 ;;
        TEST) ENV_MOD=-1 ;;
        DEMO) ENV_MOD=0 ;;
        PROD) ENV_MOD=1 ;;
    esac

    # 最终等级
    if [ "$TIME_LEVEL" = "🚨" ]; then
        FINAL="🚨"
        FINAL_NUM=99
        DESC="紧急放行 — 线上故障不限时，事后补录"
    else
        FINAL_NUM=$((TIME_LEVEL + SCALE_MOD + ENV_MOD))
        [ "$FINAL_NUM" -lt 0 ] && FINAL_NUM=0

        if [ "$FINAL_NUM" -le 1 ]; then
            FINAL="🟢"
            DESC="安全 — 正常处理"
        elif [ "$FINAL_NUM" -le 3 ]; then
            FINAL="🟡"
            DESC="注意 — 建议创建回滚锚点，可继续"
        elif [ "$FINAL_NUM" -le 5 ]; then
            FINAL="🟠"
            DESC="警告 — 强制创建回滚锚点，确认后继续"
        else
            FINAL="🔴"
            DESC="危险 — 强烈建议推迟，但你可选择继续"
        fi
    fi

    # 输出
    cat <<EOF
═══════════════════════════════════════
  变更安全评估
═══════════════════════════════════════
  时间基础: ${TIME_LEVEL} 级
  规模修正: ${SCALE_MOD:+${SCALE_MOD}} 级
  环境修正: ${ENV_MOD:+${ENV_MOD}} 级
  ────────────────────────────────────
  最终等级: ${FINAL} (${FINAL_NUM})
  ${DESC}
═══════════════════════════════════════
EOF
    ;;

# ============================================================
# query — 查询审计记录
# ============================================================
query)
    shift
    FILTER_MODULE=""
    FILTER_LAST="10"
    FILTER_ENV=""
    FILTER_HOURS=""

    while [ $# -gt 0 ]; do
        case "$1" in
            --module|-m)  FILTER_MODULE="$2"; shift 2 ;;
            --last|-n)    FILTER_LAST="$2"; shift 2 ;;
            --env|-e)     FILTER_ENV="$2"; shift 2 ;;
            --hours|-h)   FILTER_HOURS="$2"; shift 2 ;;
            *) shift ;;
        esac
    done

    if [ ! -f "$LOG_FILE" ]; then
        echo "(暂无审计记录)"
        exit 0
    fi

    # 使用 jq 过滤（如果可用），否则用 grep
    if command -v jq &>/dev/null; then
        JQ_FILTER="."
        [ -n "$FILTER_MODULE" ] && JQ_FILTER="$JQ_FILTER | select(.module==\"$FILTER_MODULE\")"
        [ -n "$FILTER_ENV" ]    && JQ_FILTER="$JQ_FILTER | select(.environment==\"$FILTER_ENV\")"

        echo "═══════════════════════════════════════"
        echo "  审计回溯报告"
        [ -n "$FILTER_MODULE" ] && echo "  模块: $FILTER_MODULE"
        [ -n "$FILTER_ENV" ]    && echo "  环境: $FILTER_ENV"
        [ -n "$FILTER_HOURS" ]  && echo "  时间范围: 最近 ${FILTER_HOURS} 小时"
        echo "═══════════════════════════════════════"
        echo ""

        COUNT=0
        tac "$LOG_FILE" | while IFS= read -r line; do
            if [ -n "$FILTER_MODULE" ] && ! echo "$line" | jq -e ".module==\"$FILTER_MODULE\"" >/dev/null 2>&1; then continue; fi
            if [ -n "$FILTER_ENV" ]    && ! echo "$line" | jq -e ".environment==\"$FILTER_ENV\"" >/dev/null 2>&1; then continue; fi

            AUDIT_ID=$(echo "$line" | jq -r '.audit_id')
            TS=$(echo "$line" | jq -r '.timestamp')
            OP=$(echo "$line" | jq -r '.operator.name')
            DEV=$(echo "$line" | jq -r '.operator.device')
            ENV_LINE=$(echo "$line" | jq -r '.environment')
            MOD=$(echo "$line" | jq -r '.module')
            SUM=$(echo "$line" | jq -r '.summary')
            MOT=$(echo "$line" | jq -r '.motivation')

            echo "#$((COUNT+1)) | ${TS:0:16} | $OP ($DEV) | $ENV_LINE"
            echo "    $SUM"
            [ "$MOT" != "null" ] && [ "$MOT" != "" ] && echo "    动机: $MOT"
            echo ""

            COUNT=$((COUNT+1))
            [ $COUNT -ge "$FILTER_LAST" ] && break
        done

        TOTAL=$(wc -l < "$LOG_FILE")
        echo "───────────────────────────────────────"
        echo "  共 $TOTAL 条记录，显示最近 $COUNT 条"
        echo "═══════════════════════════════════════"

    else
        # 无 jq 时的简单版查询
        echo "═══════════════════════════════════════"
        echo "  审计回溯报告（简易模式，安装 jq 获得更好体验）"
        echo "═══════════════════════════════════════"
        echo ""
        tac "$LOG_FILE" | head -"$FILTER_LAST"
    fi
    ;;

# ============================================================
# rollback — 创建回滚锚点（备份当前状态）
# ============================================================
rollback)
    shift
    MODULE="${1:-unknown}"
    TARGET="${2:-}"

    if [ -z "$TARGET" ]; then
        echo "用法: $0 rollback <模块名> <文件或目录路径>"
        echo "示例: $0 rollback 订单 config/order.json"
        exit 1
    fi

    ANCHOR_DIR="$ROLLBACK_DIR/${TIMESTAMP_SHORT}_${MODULE}"
    mkdir -p "$ANCHOR_DIR"

    if [ -f "$PROJECT_ROOT/$TARGET" ]; then
        cp "$PROJECT_ROOT/$TARGET" "$ANCHOR_DIR/"
        echo "[ROLLBACK] 锚点已创建: $ANCHOR_DIR/"
        echo "[ROLLBACK] 备份文件: $TARGET"
        echo "[ROLLBACK] 回滚命令: cp $ANCHOR_DIR/$(basename "$TARGET") $PROJECT_ROOT/$TARGET"
    elif [ -d "$PROJECT_ROOT/$TARGET" ]; then
        cp -r "$PROJECT_ROOT/$TARGET" "$ANCHOR_DIR/"
        echo "[ROLLBACK] 锚点已创建: $ANCHOR_DIR/"
        echo "[ROLLBACK] 备份目录: $TARGET"
        echo "[ROLLBACK] 回滚命令: cp -r $ANCHOR_DIR/$(basename "$TARGET")/* $PROJECT_ROOT/$TARGET/"
    else
        echo "[ROLLBACK] ⚠️  路径不存在: $PROJECT_ROOT/$TARGET"
        echo "[ROLLBACK] 仅记录意图，未创建备份。"
    fi

    # 同时写入审计日志
    cat >> "$LOG_FILE" <<EOF
{"audit_id":"RA-$TIMESTAMP_SHORT","timestamp":"$TIMESTAMP","operator":{"name":"$WHO","device":"$HOSTNAME"},"environment":"$(cat "$DATA_DIR/.current-env" 2>/dev/null || echo DEV)","module":"$MODULE","summary":"创建回滚锚点 → $TARGET","motivation":"自动备份","action_type":"rollback_anchor","anchor_path":"$ANCHOR_DIR"}
EOF
    ;;

# ============================================================
# stats — 改动频率统计
# ============================================================
stats)
    shift
    FILTER_MODULE="${1:-}"
    FILTER_HOURS="${2:-1}"

    if [ ! -f "$LOG_FILE" ]; then
        echo '{"module":"'"$FILTER_MODULE"'","changes_last_hour":0,"status":"OK"}'
        exit 0
    fi

    # 计算最近 N 小时的变更次数
    if command -v jq &>/dev/null; then
        CUTOFF=$(date -d "$FILTER_HOURS hours ago" -Iseconds 2>/dev/null || date -Iseconds)
        COUNT=$(tac "$LOG_FILE" | while IFS= read -r line; do
            TS=$(echo "$line" | jq -r '.timestamp')
            # 简单字符串比较（ISO 格式支持）
            if [ "$TS" \< "$CUTOFF" ]; then break; fi
            if [ -n "$FILTER_MODULE" ]; then
                MOD=$(echo "$line" | jq -r '.module')
                [ "$MOD" = "$FILTER_MODULE" ] && echo "1"
            else
                echo "1"
            fi
        done | wc -l)

        echo "{\"module\":\"$FILTER_MODULE\",\"changes_last_${FILTER_HOURS}h\":$COUNT,\"status\":\"$([ $COUNT -ge 3 ] && echo WARN || echo OK)\"}"
    else
        echo "{\"module\":\"$FILTER_MODULE\",\"changes_last_${FILTER_HOURS}h\":\"unknown\",\"status\":\"NO_JQ\"}"
    fi
    ;;

# ============================================================
# help
# ============================================================
help|*)
    cat <<EOF
ImperfectWork 审计日志工具

用法:
  $0 log "描述" [环境] [模块] [操作人] [动机]
    极简记录模式，只写一句话即可
    示例: $0 log "订单金额上限改为10万" DEV 订单 张三 "老板电话要求"

  $0 assess [环境] [行数] [类型]
    变更安全评估（分级警告）
    类型: config|param|logic|refactor|db|api|hotfix
    示例: $0 assess PROD 200 refactor

  $0 query [--module 模块名] [--last N] [--env 环境] [--hours N]
    查询审计记录
    示例: $0 query --module 订单 --last 5

  $0 rollback <模块名> <文件路径>
    创建回滚锚点
    示例: $0 rollback 订单 config/order.json

  $0 stats [模块名] [最近N小时]
    查看改动频率
    示例: $0 stats 订单 1

存储位置: $LOG_FILE
EOF
    ;;
esac
