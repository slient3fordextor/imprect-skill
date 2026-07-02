# ImperfectWork — 不完美工作流程

> **核心理念：不消灭混乱，而是在混乱中建立最小可用的秩序锚点。**

小型企业的现实：需求靠口头传、文档没人维护、参数满天飞、多人共用账号。追求完美流程必然失败。

这套技能的目标：用最低的额外成本，确保——
- 出了事能查到原因
- 改错了能回滚
- 接手的人能看懂

---

## 快速开始

### 安装

本项目已配置为 Qoder 技能，克隆后即可使用：

```bash
git clone <repo-url>
cd ImperfectWork-skill
```

### 一句话记录变更（最常用）

```bash
./.qoder/skills/imperfect-work/scripts/quick-log.sh "订单金额上限改10万，老板电话说的"
```

自动完成：模块识别 → 动机推断 → 环境检测 → 写入审计日志。**不需要填任何表格。**

### 查看改了什么

```bash
# 查看订单模块最近 10 条记录
./.qoder/skills/imperfect-work/scripts/audit-logger.sh query --module 订单 --last 10

# 查看最近 1 小时订单模块改了几次
./.qoder/skills/imperfect-work/scripts/audit-logger.sh stats 订单 1
```

### 系统崩了，快速求助

```bash
./.qoder/skills/imperfect-work/scripts/sos-generator.sh "下单接口返回500"
```

自动收集最近 5 条改动记录 + 环境信息，生成可直接复制发送的求助文本。

### 检查当前环境

```bash
./.qoder/skills/imperfect-work/scripts/env-detect.sh
```

---

## 五大维度

| 维度 | 解决的问题 | 核心机制 |
|------|----------|---------|
| 一、需求变更管理 | 需求乱改、谁背锅 | 记录"变更动机"、4点规则（16:00后归入明日待办） |
| 二、传参错乱防御 | 参数满天飞、类型不对 | 5层消毒管道、来源追踪、禁止静默吞错 |
| 三、文档一致性 | 文档和代码对不上 | 唯一真理源、矛盾清单、模糊词预警 |
| 四、黑匣子记录 | 不知道谁改了什么 | 操作四要素、环境染色、回滚锚点 |
| 五、人性化设计 | 流程太麻烦没人用 | 极简记录、情绪缓冲带、SOS求助 |

---

## 架构

```
用户输入
   │
   ▼
流程守护者（意图识别 + 频率监控）
   │
   ├── 需求评审员    → 新功能方案评审、技术栈分析
   ├── 变更记录员    → 记录变更动机、版本锚点
   ├── 参数消毒员    → 入参消毒、来源追踪
   ├── 文档守卫      → 真理源管理、冲突检测
   └── 黑匣子记录员  → 全时后台审计日志

工具层：
   ├── audit-logger.sh  ← 记录 / 查询 / 回滚 / 统计
   ├── quick-log.sh     ← ⭐ 一句话极简记录
   ├── env-detect.sh    ← 环境自动检测
   └── sos-generator.sh ← 崩溃求助生成
```

---

## 项目结构

```
ImperfectWork-skill/
├── README.md
└── .qoder/
    ├── skills/imperfect-work/
    │   ├── SKILL.md           ← 主技能定义（AI 自动加载）
    │   ├── checklist.md       ← 操作模板与检查清单
    │   ├── reference.md       ← 技术参考手册
    │   └── scripts/           ← 可执行脚本
    │       ├── audit-logger.sh
    │       ├── quick-log.sh
    │       ├── env-detect.sh
    │       └── sos-generator.sh
    └── agents/imperfect-work/ ← 6 个专项 Agent
        ├── workflow-guardian.md      ← 总调度中心
        ├── requirement-reviewer.md   ← 需求评审员
        ├── change-logger.md          ← 变更记录员
        ├── param-sanitizer.md        ← 参数消毒员
        ├── doc-guardian.md           ← 文档守卫
        └── blackbox-recorder.md      ← 黑匣子记录员
```

---

## 脚本速查

| 脚本 | 用法 | 说明 |
|------|------|------|
| `quick-log.sh` | `./scripts/quick-log.sh "一句话"` | 极简记录，自动解析 |
| `audit-logger.sh log` | `./scripts/audit-logger.sh log "描述" [环境] [模块] [人] [动机]` | 记录变更 |
| `audit-logger.sh query` | `./scripts/audit-logger.sh query --module 订单 --last 5` | 查询历史 |
| `audit-logger.sh rollback` | `./scripts/audit-logger.sh rollback 订单 config/order.json` | 创建回滚锚点 |
| `audit-logger.sh stats` | `./scripts/audit-logger.sh stats 订单 1` | 改动频率统计 |
| `env-detect.sh` | `./scripts/env-detect.sh` 或 `--json` | 环境自动检测 |
| `sos-generator.sh` | `./scripts/sos-generator.sh "问题描述" --last 5` | 生成求助模板 |

---

## 适用场景

- ✅ 小型企业（5-20 人团队）
- ✅ 需求靠口头传、文档没人维护
- ✅ 多人共用服务器账号
- ✅ 经常出现"不知道谁改了什么"
- ✅ 老板随时拍脑门改需求

**不适用**：已有完善 CI/CD 和项目管理流程的大型团队。

---

## 设计原则

- **防御性**：不假设流程会正常运行，每一步都有兜底
- **可追溯性**：任何改动都能查到"谁、何时、为什么"
- **容错性**：崩了能回滚，参数错能消毒
- **极简成本**：所有模板和命令可直接复制粘贴使用
