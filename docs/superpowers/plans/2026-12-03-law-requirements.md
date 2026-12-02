# Law Requirements Implementation Plan

> **For agentic workers:** Use incremental Rove checks for each task.

**Goal** 既存の検証器で実行できる再利用可能な法則を、対象の要求と証拠に接続する。

**Architecture** 既存の Registry に宣言を保つ。グラフ解決と証拠の照合を別モジュールに
置き、実行と証拠ポリシーの評価は既存プロトコルを使う。

**Tech Stack** Common Lisp、ASDF、Rove、cl-mcp。

**Spec** [法則の合成と要求の検証証拠](../specs/2026-12-03-law-requirements-design.md)

## Global Constraints

既存 API と結果形式を維持する。コアは check-it、cl-mcp、Coalton に依存しない。

## Tasks

- [x] 先行実装と現行 API を調査し、バージョンと判断根拠を記録する。
- [x] 既存 API で純粋法則と決済例を作り、試行ごとの状態構築と変異検出を確認する。
- [x] `tests/law-requirements-test.lisp` にグラフ、明示対応、登録の整合性をテストする。
- [x] `src/registry.lisp` と `src/law-requirements.lisp` で宣言と解決を実装する。
- [x] 同じ Rove suite に実行、証拠の評価、宣言の変更と未知の依存のテストを追加する。
- [x] `src/requirement-check.lisp` から既存の suite と evidence を呼び出し、
  `main.lisp` と `schema-info` で公開する。
- [x] ガイド、変異結果、実装前後の評価を記録する。cl-mcp の個別テストと
  クリーンプロセスの全テストを実行する。
