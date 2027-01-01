# packages/contracts/core

跨端核心契约（Codex 写入范围，`CX-002` 负责落地）。

约定目录：

```text
schemas/   # JSON Schema draft 2020-12：规则 DSL、校验报告、谱体、字音、数据集版本等
samples/   # 样例 JSON 与 index.json（声明 schema、期望结论 valid/invalid）
```

`samples/index.json` 结构：

```json
{
  "cases": [
    { "id": "valid-jueju", "schema": "validation-report", "file": "validation-report.valid.json", "expect": "valid" },
    { "id": "pending-duoyin", "schema": "validation-report", "file": "validation-report.pending.json", "expect": "valid" }
  ]
}
```

- `schema` 对应 `schemas/<schema>.schema.json`（不含 `.schema.json` 后缀）；
- `expect` 为 `valid`（默认）或 `invalid`（负例，期望被 schema 拒绝）；
- `pnpm check:contracts` 会编译全部 schema 并逐条验证样例。
