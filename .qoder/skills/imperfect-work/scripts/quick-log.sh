#!/bin/bash
# ============================================================
# quick-log.sh — ImperfectWork 一句话极简记录入口
#
# 设计目标：对抗"模板疲劳"，用户只需一句话即可完成记录
# AI 自动解析意图、填充元信息、写入审计日志
#
# 用法:
#   ./quick-log.sh "订单金额改10万，老板说的"
#   ./quick-log.sh --interactive
#   ./quick-log.sh --voice "语音转文字内容"
# ============================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AUDIT_LOGGER="$SCRIPT_DIR/audit-logger.sh"
ENV_DETECT="$SCRIPT_DIR/env-detect.sh"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../../../../.." && pwd)"
DATA_DIR="$PROJECT_ROOT/.imperfect-work"

mkdir -p "$DATA_DIR"

# ---- 自动获取信息 ----
HOSTNAME=$(hostname 2>/dev/null || echo "unknown")
WHO="${USER:-unknown}"

# 自动检测环境（静默模式）
ENV=$("$ENV_DETECT" --json 2>/dev/null | grep '"environment"' | sed 's/.*"\([^"]*\)".*/\1/' || echo "DEV")
[ -z "$ENV" ] && ENV="DEV"

# ---- 解析一句话意图 ----
parse_one_liner() {
    local input="$1"
    local module=""
    local action=""
    local motivation=""

    # 关键词 → 模块映射
    if echo "$input" | grep -qiE '订单|order'; then
        module="订单"
    elif echo "$input" | grep -qiE '用户|登录|注册|user|login'; then
        module="用户"
    elif echo "$input" | grep -qiE '支付|pay|金额|价格|price'; then
        module="支付"
    elif echo "$input" | grep -qiE '商品|product|库存|inventory'; then
        module="商品"
    elif echo "$input" | grep -qiE '优惠券|coupon|营销|活动'; then
        module="营销"
    elif echo "$input" | grep -qiE '配置|config|参数|param'; then
        module="配置"
    elif echo "$input" | grep -qiE '文档|doc|需求|spec'; then
        module="文档"
    elif echo "$input" | grep -qiE '接口|api|接口文档'; then
        module="接口"
    else
        # 尝试提取第一个有意义的词作为模块名
        module=$(echo "$input" | sed 's/[[:space:]].*//' | head -c 20)
    fi

    # 动机识别
    if echo "$input" | grep -qiE '老板|王总|李总|领导'; then
        motivation="老板要求"
    elif echo "$input" | grep -qiE '客户|用户反馈|用户说'; then
        motivation="客户要求"
    elif echo "$input" | grep -qiE '线上|崩了|故障|报错|bug|修复'; then
        motivation="线上故障"
    elif echo "$input" | grep -qiE '第三方|接口变更|上游'; then
        motivation="第三方变更"
    else
        motivation="未指定"
    fi

    # 动作类型
    if echo "$input" | grep -qiE '改|调整|修改|改成|改为|变更'; then
        action="参数修改"
    elif echo "$input" | grep -qiE '新增|添加|加上|加一个|做一个'; then
        action="新增功能"
    elif echo "$input" | grep -qiE '删除|去掉|移除|不用了'; then
        action="删除/下线"
    elif echo "$input" | grep -qiE '修|bug|fix|问题'; then
        action="Bug修复"
    else
        action="变更"
    fi

    echo "$module|$action|$motivation"
}

# ---- 交互模式：引导用户确认 ----
interactive_mode() {
    echo "═══════════════════════════════════════"
    echo "  ImperfectWork 极简记录"
    echo "═══════════════════════════════════════"
    echo ""
    read -p "一句话描述你做了什么: " INPUT

    if [ -z "$INPUT" ]; then
        echo "已取消。"
        exit 0
    fi

    PARSED=$(parse_one_liner "$INPUT")
    MODULE=$(echo "$PARSED" | cut -d'|' -f1)
    ACTION=$(echo "$PARSED" | cut -d'|' -f2)
    MOTIVATION=$(echo "$PARSED" | cut -d'|' -f3)

    echo ""
    echo "我解析到以下信息:"
    echo "  模块:   $MODULE"
    echo "  动作:   $ACTION"
    echo "  动机:   $MOTIVATION"
    echo "  环境:   $ENV"
    echo "  操作人: $WHO@$HOSTNAME"
    echo ""

    read -p "确认记录？(Y/n) " CONFIRM
    if [ "$CONFIRM" = "n" ] || [ "$CONFIRM" = "N" ]; then
        echo "已取消。你可以手动指定:"
        echo "  $0 \"描述\" [模块] [动机]"
        exit 0
    fi

    "$AUDIT_LOGGER" log "$INPUT" "$ENV" "$MODULE" "$WHO" "$MOTIVATION"
    echo ""
    echo "✅ 已记录。"
    echo "   查询历史: $AUDIT_LOGGER query --module $MODULE --last 3"
}

# ---- 主逻辑 ----
case "${1:-}" in
    --interactive|-i)
        interactive_mode
        ;;

    --voice|-v)
        # 语音转文字后的内容（直接记录，跳过交互确认）
        INPUT="${2:-}"
        if [ -z "$INPUT" ]; then
            echo "用法: $0 --voice \"语音内容\""
            exit 1
        fi
        PARSED=$(parse_one_liner "$INPUT")
        MODULE=$(echo "$PARSED" | cut -d'|' -f1)
        MOTIVATION=$(echo "$PARSED" | cut -d'|' -f3)
        "$AUDIT_LOGGER" log "$INPUT" "$ENV" "$MODULE" "$WHO" "$MOTIVATION"
        echo "✅ 语音记录已写入。"
        ;;

    --help|-h)
        cat <<EOF
ImperfectWork 极简记录入口

用法:
  $0 "一句话描述"                  ← 最常用的方式
  $0 --interactive                ← 交互式引导
  $0 --voice "语音转文字内容"      ← 语音输入模式

示例:
  $0 "订单金额上限改10万，老板电话说的"
  $0 "用户登录加了短信验证码，客户要求的"
  $0 "修复了支付超时15分钟的bug"
  $0 --interactive

自动解析能力:
  ✓ 模块识别（订单/用户/支付/商品/配置...）
  ✓ 动机推断（老板/客户/线上故障/第三方...）
  ✓ 环境自动检测（从 .env / hostname / git分支）
  ✓ 操作人自动获取
EOF
        ;;

    *)
        # 默认：一句话直接记录模式
        INPUT="${1:-}"
        if [ -z "$INPUT" ]; then
            interactive_mode
            exit 0
        fi

        shift 2>/dev/null || true
        MODULE_OVERRIDE="${1:-}"
        MOTIVATION_OVERRIDE="${2:-}"

        PARSED=$(parse_one_liner "$INPUT")

        if [ -n "$MODULE_OVERRIDE" ]; then
            MODULE="$MODULE_OVERRIDE"
        else
            MODULE=$(echo "$PARSED" | cut -d'|' -f1)
        fi

        if [ -n "$MOTIVATION_OVERRIDE" ]; then
            MOTIVATION="$MOTIVATION_OVERRIDE"
        else
            MOTIVATION=$(echo "$PARSED" | cut -d'|' -f3)
        fi

        # 简短显示解析结果
        echo "📝 $MODULE | $ENV | $MOTIVATION → $INPUT"

        # 写入审计日志
        "$AUDIT_LOGGER" log "$INPUT" "$ENV" "$MODULE" "$WHO" "$MOTIVATION"
        ;;
esac
