#!/usr/bin/env python3
"""
拆分 CODEBUDDY.md 大章节到子文档,主文件保留索引。

设计:
- 子文档边界: 标题行(`^## ...`)为章节起,下个 `^## ` 为终
- 5 个子文档: mvn-state-management / drift-local-storage / mvn-ssot /
  material3-design / recent-decisions
- 主文件: 删除这 5 个章节,在末尾追加新的"子文档索引"表格
- 子文档顶部: H1 + `> 从 CODEBUDDY.md 分包` 标注
- 边界: 章节前的 `---` 分隔行一并剥到子文档

可重复运行(幂等): 第二次跑会覆盖生成的子文档。
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
MAIN = ROOT / "CODEBUDDY.md"
DOCS = ROOT / "docs"

# (子文档文件名, 章节 H2 标题行精确匹配串(中英标点严格一致), 子文档 H1 标题,
#  一句话描述, 是否插入 H2 "详细规范" 过渡(默认 True;recent-decisions 用 False))
# 注意:实际章节标题是中文全角括号/全角逗号(见源文件),不要改成半角
SECTIONS = [
    (
        "mvn-state-management.md",
        "## MVN 状态管理模式",
        "MVN 状态管理模式",
        "View ↔ ViewModel 单向依赖 / sealed class state / 三方法规则 / 禁止项 / Provider 生命周期",
        True,
    ),
    (
        "drift-local-storage.md",
        "## 本地存储（Drift 关系型 SQLite）",
        "本地存储（Drift 关系型 SQLite）",
        "Drift 跨端依赖 / AppDatabase 初始化 / 4 张表 + 索引 / DAO 三件套",
        True,
    ),
    (
        "mvn-ssot.md",
        "## MVN SSOT 唯一数据源（Drift 驱动 UI）",
        "MVN SSOT 唯一数据源（Drift 驱动 UI）",
        "Drift 单一数据流 / Notifier 写法约束 / 标准模板 / 消息发送乐观更新 / Domain Model 三件套",
        True,
    ),
    (
        "material3-design.md",
        "## Material 3 设计规范（强制）",
        "Material 3 设计规范（强制）",
        "颜色 / 形状 / 间距 / 字体令牌 / 组件选型 / Dialog 内边距 / 4dp 网格 / 列表项 / 弹窗状态保留",
        True,
    ),
    (
        "recent-decisions.md",
        "## 今日沉淀（推荐实践，Phase 7）",
        "今日沉淀（推荐实践，Phase 7）",
        "SSOT 升级路径 / Push 路由分工 / PresenceStore 模式 / 集成测试规范 / messages_dao 分页 + FTS5 / ServerClock 调试",
        False,  # 6 个并列 ### 条目,无 H2 上下文,跳过 H2 过渡
    ),
]


def split_section(text: str, header_line: str) -> str | None:
    """
    从 text 抽取以 `header_line` 开头(精确字符串匹配,保留末尾换行符)、
    下个 `^## ` 之前的内容(不含下一个章节)。
    返回剥出的内容(包含 H2 标题行)。未找到返回 None。
    """
    lines = text.splitlines(keepends=True)
    start = None
    section_re = re.compile(r"^## ")
    for i, line in enumerate(lines):
        # 行可能以 \n 结尾,header_line 不带 \n
        if line.rstrip("\n") == header_line:
            start = i
            break
    if start is None:
        return None
    end = len(lines)
    for j in range(start + 1, len(lines)):
        if section_re.match(lines[j]):
            end = j
            break
    # 章节前的 `---` 分隔行带上(向上回溯一个)
    while start > 0 and lines[start - 1].strip() == "---":
        start -= 1
    return "".join(lines[start:end])


def render_subdoc(title: str, body: str, *, with_h2_separator: bool = True) -> str:
    """
    加 H1 标题 + 来源标注,并删掉原 body 里的 H2 行(避免 H1/H2 标题重复)。
    body 第一行形如 `## <title>\\n`,需要去掉。

    - with_h2_separator=True: 插入 H2 "详细规范" 过渡,让原 H3 小节保持原层级
      (适用于 mvn-state-management / drift-local-storage / mvn-ssot / material3-design)
    - with_h2_separator=False: 直接在 H1 下放原 H3 小节(层级升 1)
      (适用于 recent-decisions,内容是 6 个并列编号条目,无 H2 上下文)
    """
    # 去掉 body 开头的 H2 行(`## <title>`)
    body_lines = body.splitlines(keepends=True)
    if body_lines and body_lines[0].startswith("## "):
        body_lines = body_lines[1:]
        # 同时去掉紧随的换行
        while body_lines and body_lines[0].strip() == "":
            body_lines.pop(0)
    body = "".join(body_lines)

    h2_sep = "## 详细规范\n\n" if with_h2_separator else ""

    return (
        f"# {title}\n\n"
        f"> 从 [CODEBUDDY.md](../CODEBUDDY.md) 分包,详细规范见本文档。\n\n"
        f"{h2_sep}"
        f"{body}"
    )


def build_index_table() -> str:
    """主文件末尾追加的索引章节。"""
    rows = [
        "| 子文档 | 描述 |",
        "|--------|------|",
    ]
    for filename, _, _, desc, _ in SECTIONS:
        rows.append(f"| [`docs/{filename}`](docs/{filename}) | {desc} |")
    return (
        "\n---\n\n"
        "## 子文档索引\n\n"
        "> 详细规范已分包,主文件只保留项目级概览与约束。\n\n"
        + "\n".join(rows)
        + "\n"
    )


def main() -> int:
    if not MAIN.exists():
        print(f"ERR: {MAIN} 不存在", file=sys.stderr)
        return 1
    text = MAIN.read_text(encoding="utf-8")

    # 1. 抽取所有章节
    extracted = {}
    for filename, header_line, title, _, with_h2 in SECTIONS:
        body = split_section(text, header_line)
        if body is None:
            print(f"ERR: 未找到章节 {header_line}", file=sys.stderr)
            return 1
        extracted[filename] = render_subdoc(title, body, with_h2_separator=with_h2)
        print(f"  · 抽取 {filename} ({len(body.splitlines())} lines)")

    # 2. 从主文件移除这些章节
    for filename, header_line, _, _, _ in SECTIONS:
        body = split_section(text, header_line)
        text = text.replace(body, "")

    # 3. 主文件末尾追加索引(去掉尾部多余空行/---,避免重复)
    text = re.sub(r'\n*(?:---\n*)*\Z', '\n', text)
    text = text.rstrip() + build_index_table()

    # 4. 写主文件
    MAIN.write_text(text, encoding="utf-8")
    main_lines = len(text.splitlines())
    print(f"  · 主文件: {MAIN.name} ({main_lines} lines)")

    # 5. 写子文档
    DOCS.mkdir(parents=True, exist_ok=True)
    for filename, content in extracted.items():
        path = DOCS / filename
        path.write_text(content, encoding="utf-8")
        print(f"  · 写入 {path.relative_to(ROOT)}")

    print("OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
