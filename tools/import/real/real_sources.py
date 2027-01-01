"""Audit metadata and deterministic registry/review updates for DS-017 sources."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import subprocess
import sys
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[3]
DEFAULT_UPSTREAM_ROOT = Path(os.environ.get("GELV_UPSTREAM_ROOT", "upstream"))
DEFAULT_REGISTRY = ROOT / "data" / "sources" / "registry.json"
DEFAULT_REVIEW = ROOT / "data" / "sources" / "review.json"
DEFAULT_SCOPE = ROOT / "release" / "scope.json"
REVIEW_DATE = "2026-12-30"
REVIEWER = "DSH-AI-draft"


REAL_SOURCES: dict[str, dict[str, Any]] = {
    "shici_puppylab": {
        "name": "michaelliao/shici.puppylab.org",
        "local_dir": "shici.puppylab.org",
        "url": "https://github.com/michaelliao/shici.puppylab.org",
        "license_id": "Apache-2.0",
        "license_name": "Apache License 2.0",
        "license_url": "https://www.apache.org/licenses/LICENSE-2.0",
        "license_status": "clear",
        "license_scope": "根目录 LICENSE 为 Apache License 2.0 全文；README 明确允许复制、修改、传播诗词内容和程序源码。",
        "license_files": ["LICENSE"],
        "upstream_source": "michaelliao/shici.puppylab.org 本地只读 clone；web/src/main/resources/text 下按朝代/作者/篇名组织的文本文件。",
        "content_types": ["诗", "词", "曲", "诗文"],
        "roles": ["真实诗词作品库", "例句与书证"],
        "acquisition_mode": "git_snapshot",
        "scraping_status": "not_scraping",
        "use": "诗词库：直接读取项目内现有 text 文件，按朝代分层抽样 33 条。",
        "extracted": ["web/src/main/resources/text/*/*/*.txt"],
        "review_decision": "approved_for_release",
        "review_basis": "Apache-2.0 LICENSE 全文与本地 clone commit 已核实；符合诗词库用途。",
        "blockers": [],
        "risks": [
            "单篇文本仍需逐篇校对。",
            "覆盖至近现代，发布全量时须逐篇核验当代作品权属。",
            "本次仅抽取每朝代前 3 首，不代表完整语料。"
        ],
        "release_allowed": True,
        "release_gate": "保留 Apache-2.0 LICENSE、版权/修改声明和 commit；全量发布前完成逐篇校对与当代作品筛查。",
        "quarantine_required": False,
        "snapshot_basis": "upstream/shici.puppylab.org 本地只读 clone 已核实 commit。",
    },
    "chinese_poetry_analyzer": {
        "name": "flystar233/chinese-poetry-analyzer（本地真实快照）",
        "local_dir": "chinese-poetry-analyzer",
        "url": "https://github.com/flystar233/chinese-poetry-analyzer",
        "license_id": "MIT",
        "license_name": "MIT（README 声明，无独立 LICENSE 文件）",
        "license_url": "https://opensource.org/licenses/MIT",
        "license_status": "clear",
        "license_scope": "README「开源协议」声明 MIT；仓库未发现独立 LICENSE 文件，建议上游补 LICENSE 副本；本次仅提取结构谱式 CSV，不使用百度百科词牌介绍。",
        "license_files": [],
        "upstream_source": "flystar233/chinese-poetry-analyzer data/cipai*.csv、tone_patterns_all_pages.csv、yunjiao.csv；README 称基于钦定词谱、词林正韵、中华新韵，另有百度百科介绍采集（本导入不使用介绍）。",
        "content_types": ["词牌名", "平仄谱式", "分段字数", "韵脚位置"],
        "roles": ["真实词谱库", "词牌/格体规则来源候选"],
        "acquisition_mode": "git_snapshot",
        "scraping_status": "unknown",
        "use": "词谱库：解析 cipai_with_statistics_qdcp.csv 与 yunjiao.csv 为 spectrum schema。",
        "extracted": [
            "data/cipai_with_statistics_qdcp.csv",
            "data/yunjiao.csv",
            "data/tone_patterns_all_pages.csv"
        ],
        "review_decision": "approved_for_release",
        "review_basis": "README 明确声明 MIT 且本地 commit 已核实；按任务规则批准候选发布。",
        "blockers": ["README 声明 MIT，但仓库无独立 LICENSE 文件；建议上游补 LICENSE 副本"],
        "risks": [
            "仅有 README 声明，缺独立 LICENSE 副本。",
            "谱式 CSV 的上游抽取/校对过程未逐文件留痕。",
            "仓库含百度百科词牌介绍采集脚本；本导入明确不使用介绍文件。"
        ],
        "release_allowed": True,
        "release_gate": "保留 README MIT 声明与 commit；建议上游补 LICENSE；仅发布结构谱式，不发布百度百科介绍，正式发布前人工校勘。",
        "quarantine_required": False,
        "snapshot_basis": "upstream/chinese-poetry-analyzer 本地只读 clone 已核实 commit。",
    },
    "shici_yunwei": {
        "name": "crbanana1/shici-yunwei（本地真实快照，混合上游）",
        "local_dir": "shici-yunwei",
        "url": "https://github.com/crbanana1/shici-yunwei",
        "license_id": None,
        "license_name": "仓库自身未声明许可证；致谢列明混合上游",
        "license_url": None,
        "license_status": "missing",
        "license_scope": "仓库无 LICENSE；README 致谢列出 chinese-poetry(MIT)、Werneror/Poetry、ytenx、charlesix59、OpenCC、pinyin-data，具体韵表汇编权和再分发权未确认。",
        "license_files": [],
        "upstream_source": "shici-yunwei public/data/rhymes.json.gz；混合来源含 chinese-poetry、Werneror/Poetry、BYVoid/ytenx、charlesix59/chinese_word_rhyme、OpenCC、mozillazg/pinyin-data。",
        "content_types": ["平水韵", "词林正韵", "广韵", "中华新韵"],
        "roles": ["韵表库候选（隔离）"],
        "acquisition_mode": "git_snapshot",
        "scraping_status": "not_scraping",
        "use": "韵表研究：提取 4 套韵书用于分析和人工审查，禁止发布。",
        "extracted": ["public/data/rhymes.json.gz"],
        "review_decision": "blocked",
        "review_basis": "仓库自身无许可证且韵表来自多上游混合汇编，不能确认整包可再分发。",
        "blockers": [
            "仓库无 LICENSE",
            "混合上游授权链未逐套核实",
            "不得进入 data/release/**"
        ],
        "risks": [
            "charlesix59 等上游自身已有许可风险。",
            "韵表校勘和版本未固定为权威底本。",
            "仅适合隔离研究与人工比对。"
        ],
        "release_allowed": False,
        "release_gate": "阻塞：需逐套韵书确认上游底本与许可并取得可再分发授权。",
        "quarantine_required": True,
        "snapshot_basis": "upstream/shici-yunwei 本地只读 clone 已核实 commit；仅隔离使用。",
    },
    "allusion_resource_database": {
        "name": "古汉语典故资源库",
        "local_dir": "Ancient-Chinese-Allusion-Resource-Database",
        "url": "https://github.com/KaijieMo-kj/Ancient-Chinese-Allusion-Resource-Database",
        "license_id": "MIT",
        "license_name": "MIT（README 声明，无独立 LICENSE 文件）",
        "license_url": "https://opensource.org/licenses/MIT",
        "license_status": "clear",
        "license_scope": "README 中英文均明确声明数据集使用 MIT License；仓库未发现独立 LICENSE 文件，建议上游补 LICENSE 副本。",
        "license_files": [],
        "upstream_source": "本地 clone Allusion_Knowledge_Base/core_structure_09.jsonl；README 说明知识库由典故辞书构建，含 1,494 条典源记录，正式研究使用应引用 2024《中文信息学报》论文。",
        "content_types": ["典故", "典源", "释义", "例句", "典形词"],
        "roles": ["典故知识库", "例句与书证"],
        "acquisition_mode": "git_snapshot",
        "scraping_status": "not_scraping",
        "use": "典故库：解析 core_structure_09.jsonl 全部 1,494 条记录并去除 HTML 标记。",
        "extracted": ["Allusion_Knowledge_Base/core_structure_09.jsonl"],
        "review_decision": "approved_for_release",
        "review_basis": "README 中英文明确声明 MIT 且本地 clone commit 已核实；按任务规则批准候选发布。",
        "blockers": ["README 声明 MIT，但仓库无独立 LICENSE 文件；建议上游补 LICENSE 副本"],
        "risks": [
            "仅有 README 声明，缺独立 LICENSE 文件。",
            "README 说明知识库由典故辞书构建，逐条辞书上游未公开。",
            "学术使用需引用 README 所列论文。"
        ],
        "release_allowed": True,
        "release_gate": "保留 README MIT 声明、commit 和论文引用；建议上游补 LICENSE；正式发布前逐条抽查辞书上游。",
        "quarantine_required": False,
        "snapshot_basis": "upstream/Ancient-Chinese-Allusion-Resource-Database 本地只读 clone 已核实 commit。",
    },
    "yiyi_dictionary": {
        "name": "HumSunTT/yiyi-dictionary（本地真实快照）",
        "local_dir": "yiyi-dictionary",
        "url": "https://github.com/HumSunTT/yiyi-dictionary",
        "license_id": "MIT",
        "license_name": "MIT License",
        "license_url": "https://opensource.org/licenses/MIT",
        "license_status": "clear",
        "license_scope": "仓库根 LICENSE 为 MIT（Copyright 2026 易译）；database/yi_yi_db.zip 中 yi_yi.db 随仓库分发。",
        "license_files": ["LICENSE"],
        "upstream_source": "本地 clone database/yi_yi_db.zip 内 yi_yi.db；提取 ancient_dict 表（古汉语词典），不导入 english_dict/chinese_dict、history、vocabulary。",
        "content_types": ["古汉语词条", "拼音", "释义", "例句", "词频"],
        "roles": ["词语释义库", "古义与例句候选"],
        "acquisition_mode": "git_snapshot",
        "scraping_status": "not_scraping",
        "use": "词语释义库：解压 SQLite 并取 ancient_dict 前 500 条，说明表结构与字段。",
        "extracted": ["database/yi_yi_db.zip -> yi_yi.db -> ancient_dict"],
        "review_decision": "approved_for_release",
        "review_basis": "仓库根 MIT LICENSE 与本地 clone commit 已核实；按任务规则批准候选发布。",
        "blockers": [],
        "risks": [
            "README 未逐项说明古汉语词典的原始辞书来源。",
            "数据库同时含英语/中英词典和用户历史表；本导入只取 ancient_dict。",
            "释义/例句仍需人工校勘。"
        ],
        "release_allowed": True,
        "release_gate": "保留 MIT LICENSE、版权声明和 commit；仅发布 ancient_dict 抽样；正式发布前核对辞书上游并人工校勘。",
        "quarantine_required": False,
        "snapshot_basis": "upstream/yiyi-dictionary 本地只读 clone 已核实 commit。",
    },
    "iris2hu_ancient_chinese_sense_annotation": {
        "name": "iris2hu/ancient_chinese_sense_annotation",
        "local_dir": "ancient_chinese_sense_annotation",
        "url": "https://github.com/iris2hu/ancient_chinese_sense_annotation",
        "license_id": None,
        "license_name": "README 未见明确许可证；BNU 研究语料，需引用论文",
        "license_url": None,
        "license_status": "missing",
        "license_scope": "仓库无 LICENSE；README 说明语料来自语料库在线/CCL，使用需引用 2021 CCL 论文，未授予再分发或商用许可。",
        "license_files": [],
        "upstream_source": "本地 clone 两个 xlsx（0826/1113）；语料来源于国家语委语料库在线与 CCL 古代汉语语料库，BNU 中文信息处理研究所整理。",
        "content_types": ["多义词义项", "词义标注", "例句", "词性/读音"],
        "roles": ["词义标注研究候选（隔离）"],
        "acquisition_mode": "git_snapshot",
        "scraping_status": "not_scraping",
        "use": "词义标注研究：从两版 xlsx 各取多义项词前 10 个词的义项与至多 3 条例句，禁止发布。",
        "extracted": [
            "0826_icip_ancient_chinese_annotation_corpus.xlsx",
            "1113_icip_ancient_chinese_annotation_corpus.xlsx"
        ],
        "review_decision": "blocked",
        "review_basis": "无许可证且语料来自受约束的上游语料库，只能隔离研究，不得进入发布包。",
        "blockers": [
            "仓库无明确许可证",
            "上游语料库在线/CCL 使用条款未核清",
            "需显式引用论文并取得再分发授权"
        ],
        "risks": [
            "BNU 研究语料不等于开放再分发数据。",
            "例句可能受上游语料库条款约束。",
            "必须引用 Shu et al. 2021 论文，且不得直接发布。"
        ],
        "release_allowed": False,
        "release_gate": "阻塞：取得作者/BNU 书面再分发许可并完成上游语料条款审查后才能复核。",
        "quarantine_required": True,
        "snapshot_basis": "upstream/ancient_chinese_sense_annotation 本地只读 clone 已核实 commit；隔离研究。",
    },
    "chinese_classics": {
        "name": "jingnanqizi/chinese-classics（本地真实快照，NOASSERTION）",
        "local_dir": "chinese-classics",
        "url": "https://github.com/jingnanqizi/chinese-classics",
        "license_id": "NOASSERTION",
        "license_name": "GitHub license=NOASSERTION；仓库为分来源/逐条目授权",
        "license_url": None,
        "license_status": "unverified",
        "license_scope": "顶层 LICENSE.txt 仅说明各条目授权见正文末尾、原文多公有领域、现代整理按各自声明；各子目录和条目授权混合（含 MIT、CC_、research_only 等），无统一再分发许可。",
        "license_files": ["LICENSE.txt", "*/LICENSE.txt"],
        "upstream_source": "本地 clone chengyu/ 与 shangxi/ Markdown 展示层；SOURCES.md 列 niutrans_parallel、sinology_datasets、shiji_kb、wikisource、public_domain_books 等混合来源。",
        "content_types": ["成语典故", "诗词赏析", "名句", "作者", "意象", "蒙学", "诗话", "对联"],
        "roles": ["古典文献候选（隔离）"],
        "acquisition_mode": "git_snapshot",
        "scraping_status": "unknown",
        "use": "古典文献研究：从 chengyu、shangxi 各取前 20 条含授权行的证据样例，禁止发布。",
        "extracted": ["chengyu/*.md", "shangxi/*.md", "*/LICENSE.txt", "SOURCES.md"],
        "review_decision": "blocked",
        "review_basis": "仓库整体 NOASSERTION、现代整理层和逐条目授权混合，不能证明整仓或抽样条目均可发布。",
        "blockers": [
            "仓库整体许可 NOASSERTION",
            "逐条目/子目录授权混合且部分为 research_only",
            "现代整理层权属需人工逐条审查"
        ],
        "risks": [
            "条目授权行含 MIT / CC_ 等混合表述，CC_ 版本不明。",
            "部分现代整理/赏析内容可能有独立著作权。",
            "只能隔离参考，不得进入 data/release/**。"
        ],
        "release_allowed": False,
        "release_gate": "阻塞：逐条确认授权并取得统一可再分发许可后才能复核。",
        "quarantine_required": True,
        "snapshot_basis": "upstream/chinese-classics 本地只读 clone 已核实 commit；隔离研究。",
    },
    "discocc": {
        "name": "DiscoCC（待用户提供 URL/论文入口）",
        "local_dir": None,
        "url": None,
        "url_note": "GitHub/HuggingFace 搜索未找到同名公开仓库；待用户提供 URL 或论文入口，不编造来源。",
        "license_id": None,
        "license_name": "未确认（来源入口未提供）",
        "license_url": None,
        "license_status": "missing",
        "license_scope": "未获得仓库、论文或数据许可信息，无法审查。",
        "license_files": [],
        "upstream_source": "待用户提供 URL/论文入口。",
        "content_types": ["标注语料（候选）"],
        "roles": ["标注语料库候选（待确认）"],
        "acquisition_mode": "unresolved",
        "scraping_status": "unknown",
        "use": "仅登记待确认，不导入任何数据。",
        "extracted": [],
        "review_decision": "blocked",
        "review_basis": "未找到公开仓库/论文入口，无法确认数据内容和许可证。",
        "blockers": [
            "待用户提供 URL 或论文入口",
            "未获得任何数据或许可证据",
            "禁止进入夹具或发布包"
        ],
        "risks": ["来源不存在可核验入口；不得臆造元数据或数据。"],
        "release_allowed": False,
        "release_gate": "阻塞：等待用户提供可核验 URL/论文入口后重新登记。",
        "quarantine_required": True,
        "snapshot_basis": "无本地 clone，快照未固定。",
    },
}


def canonical_json_bytes(value: Any) -> bytes:
    text = json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    return text.encode("utf-8")


def sha256_bytes(value: bytes) -> str:
    return hashlib.sha256(value).hexdigest()


def git_commit(repo: Path) -> str:
    result = subprocess.run(
        ["git", "-C", str(repo), "rev-parse", "HEAD"],
        check=True,
        capture_output=True,
        text=True,
        encoding="utf-8",
    )
    return result.stdout.strip()


def load_json(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8"))


def _registry_entry(spec: dict[str, Any], commit: str | None) -> dict[str, Any]:
    source_id = spec["source_id"]
    fixed = commit is not None
    entry: dict[str, Any] = {
        "source_id": source_id,
        "name": spec["name"],
        "entry_kind": "dataset" if spec["local_dir"] else "candidate",
        "url": spec["url"],
        "snapshot": {
            "commit": commit,
            "version": commit or "unfixed",
            "fixed": fixed,
            "basis": spec["snapshot_basis"],
        },
        "license": {
            "id": spec["license_id"],
            "name": spec["license_name"],
            "url": spec["license_url"],
            "status": spec["license_status"],
            "scope_note": spec["license_scope"],
        },
        "license_evidence": {
            "files": spec["license_files"],
            "summary": spec["license_scope"],
        },
        "upstream_source": spec["upstream_source"],
        "content_types": spec["content_types"],
        "roles": spec["roles"],
        "use": spec["use"],
        "extracted": spec["extracted"],
        "acquisition_mode": spec["acquisition_mode"],
        "scraping_status": spec["scraping_status"],
        "review": {
            "status": (
                "conditionally_approved"
                if spec["review_decision"] == "approved_for_release"
                else (
                    "blocked_pending_source"
                    if source_id == "discocc"
                    else "prohibited"
                )
            ),
            "conclusion": spec["review_basis"] + "；signed_by_human=false，未人工签字。",
            "reviewed_at": REVIEW_DATE,
            "reviewed_by": REVIEWER,
        },
        "risks": spec["risks"],
        "release_allowed": spec["release_allowed"],
        "release_gate": spec["release_gate"],
        "quarantine_required": spec["quarantine_required"],
    }
    if spec["url"] is None:
        entry["url_note"] = spec.get("url_note")
    if spec["local_dir"]:
        entry["local_clone"] = {
            "path": f"upstream/{spec['local_dir']}",
            "remote_url": spec["url"],
            "commit": commit,
            "license_files": spec["license_files"],
            "read_only_reference": True,
        }
    return entry


def build_audited_files(
    upstream_root: Path = DEFAULT_UPSTREAM_ROOT,
    registry_path: Path = DEFAULT_REGISTRY,
    review_path: Path = DEFAULT_REVIEW,
    scope_path: Path = DEFAULT_SCOPE,
) -> dict[str, bytes]:
    registry = load_json(registry_path)
    review = load_json(review_path)

    commits: dict[str, str | None] = {}
    for source_id, spec in REAL_SOURCES.items():
        local_dir = spec["local_dir"]
        commits[source_id] = (
            git_commit(upstream_root / local_dir) if local_dir else None
        )

    registry_entries = registry["sources"]
    registry_by_id = {entry["source_id"]: entry for entry in registry_entries}
    for source_id, spec in REAL_SOURCES.items():
        new_entry = _registry_entry(
            {**spec, "source_id": source_id}, commits[source_id]
        )
        if source_id in registry_by_id:
            registry_entries[registry_entries.index(registry_by_id[source_id])] = (
                new_entry
            )
        else:
            registry_entries.append(new_entry)
            registry_by_id[source_id] = new_entry
    registry["updated_at"] = REVIEW_DATE
    registry_bytes = canonical_json_bytes(registry)

    review_by_id = {entry["source_id"]: entry for entry in review["entries"]}
    for source_id, spec in REAL_SOURCES.items():
        commit = commits[source_id]
        snapshot = (
            f"local-clone-commit:{commit}"
            if commit
            else None
        )
        entry = {
            "source_id": source_id,
            "license_id": spec["license_id"],
            "decision": spec["review_decision"],
            "basis": spec["review_basis"],
            "blockers": list(spec["blockers"]),
            "snapshot": snapshot,
            "signed_by_human": False,
            "reviewed_at": REVIEW_DATE,
            "reviewed_by": REVIEWER,
        }
        if source_id in review_by_id:
            review["entries"][review["entries"].index(review_by_id[source_id])] = entry
        else:
            review["entries"].append(entry)
            review_by_id[source_id] = entry

    counts = {
        "registry_entries": len(registry["sources"]),
        "approved_for_release": sum(
            1 for item in review["entries"] if item["decision"] == "approved_for_release"
        ),
        "pending_human_review": sum(
            1 for item in review["entries"] if item["decision"] == "pending_human_review"
        ),
        "blocked": sum(
            1 for item in review["entries"] if item["decision"] == "blocked"
        ),
        "signed_by_human": 0,
    }
    review["registry_sha256"] = sha256_bytes(registry_bytes)
    if scope_path.exists():
        review["scope_sha256"] = hashlib.sha256(scope_path.read_bytes()).hexdigest()
    review["review_id"] = "ds017-real-source-audit-ai-draft"
    review["reviewed_at"] = REVIEW_DATE
    review["reviewed_by"] = REVIEWER
    review["signed_by_human"] = False
    review["release_status"] = "candidate_fixture_and_approved_real_sources_unsigned"
    review["release_ready"] = False
    review["summary"] = {
        **counts,
        "candidate_fixture_only_allowed": True,
        "strict_release_allowed": False,
    }
    review.setdefault("network_evidence", {})["local_upstream_audit"] = {
        "root": "upstream",
        "network_fetch_performed": False,
        "cloned_repositories": [
            {"source_id": source_id, "commit": commit}
            for source_id, commit in commits.items()
            if commit
        ],
        "not_found": [
            {
                "name": "DiscoCC",
                "status": "pending_user_url_or_paper",
                "note": "GitHub/HuggingFace 未找到同名公开仓库。",
            }
        ],
    }
    review_bytes = canonical_json_bytes(review)
    return {
        str(registry_path): registry_bytes,
        str(review_path): review_bytes,
    }


def main(argv: list[str] | None = None) -> int:
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")

    parser = argparse.ArgumentParser(description="更新 DS-017 真实数据源登记与许可审查。")
    parser.add_argument("--upstream-root", type=Path, default=DEFAULT_UPSTREAM_ROOT)
    parser.add_argument("--registry", type=Path, default=DEFAULT_REGISTRY)
    parser.add_argument("--review", type=Path, default=DEFAULT_REVIEW)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args(argv)

    files = build_audited_files(
        args.upstream_root.resolve(),
        args.registry.resolve(),
        args.review.resolve(),
    )
    if args.check:
        for path_string, expected in files.items():
            path = Path(path_string)
            if not path.exists() or path.read_bytes() != expected:
                print(f"审计文件与重建结果不一致: {path}", file=sys.stderr)
                return 1
        print("真实来源审计文件检查通过")
        return 0
    for path_string, content in files.items():
        Path(path_string).write_bytes(content)
    review = json.loads(files[str(args.review.resolve())].decode("utf-8"))
    print(
        f"真实来源审计更新完成: entries={review['summary']['registry_entries']} "
        f"approved={review['summary']['approved_for_release']} "
        f"pending={review['summary']['pending_human_review']} "
        f"blocked={review['summary']['blocked']} signed=0"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
