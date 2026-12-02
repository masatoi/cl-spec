# 法則・要求・証拠に関する cl-spec 実装調査

調査対象は cl-spec 1.0.0 の作業開始時点 `497f136b365004f988708724942f62ac4b04ebea`。
上流 `main` の `f06a4edaa57489fff84e8753291f68016fe698a5` はこの変更を取り込んだ
PR #227 のマージコミットで、両者のファイルツリーに差分はなかった。cl-mcp はこの環境で
ASDF が解決した `cl-ai-project/cl-mcp` の `066fd838488c5aca7e40eb2b349194a176c0b311`
を参照した。公開名と挙動は `main.lisp` のエクスポート、実装および Rove テストで照合した。
[cl-spec 調査時のソース](https://github.com/masatoi/cl-spec/tree/497f136b365004f988708724942f62ac4b04ebea)
[上流 PR #227](https://github.com/masatoi/cl-spec/pull/227)
[公開 API の定義](../main.lisp)

## 五つの抽象化の充足度

| 項目 | 判定 | 実装上の根拠と利用例 |
|---|---|---|
| Naming | 実装済み | `defspec`、`defproperty`、`defspec-function`、`defgenerator` に種別ごとの名前空間がある。CL パッケージの異なる同名シンボルを区別できる。`semantic-data` で名前と `:about` の逆引きを発見できる。`find-*` で登録実体、`*-data` で構造化された定義を読む。 [registry](../src/registry.lisp) [introspection のテスト](../tests/introspection-test.lisp) |
| Parameterization | Common Lisp の標準機能で充足 | `defproperty` の本文で、比較関数、演算、射影を引数に取る通常の関数を呼べる。マクロで複数のプロパティ宣言を生成し、レキシカル環境の関数を使える。サンプルのドメインは既存の名前付き spec に置ける。CLOS の `property` を組み立てる経路もある。どの引数で法則を適用したかを機械的に追う部分は Requirement の課題に属する。 [マクロ実装](../src/dsl.lisp) [property の定義とテスト](../src/property.lisp) [テスト](../tests/property-test.lisp) |
| Composition | 部分的に対応 | `defspec` の `and`、`or`、`not` と名前参照は値の条件を合成する。CL 関数で述語を組み合わせ、`check-contracts :names` で実行集合を構成できる。名前付きの検証義務を再帰的に展開し、適用条件・観測範囲を保ったまま重複を整理する機能は不足している。 [Semantic IR](../src/ir.lisp) [正規化](../src/normalize.lisp) [CI 実行器](../src/contract-runner.lisp) |
| Requirement | 不足 | `:about` は著者が登録した関連、`:kind` は分類、`:tags` は検索用。`check-contracts :names '((:property missing))` は指定された名前の欠落を検出する。対象から必要仕様を導出する宣言がなければ、一覧に書かれなかった必須仕様の欠落は検出できない。 [検索と登録](../src/registry.lisp) [欠落セレクタのテスト](../tests/contract-runner-test.lisp) |
| Verification | 部分的に対応 | `check-call`、`check-fixture`、`check-function`、`run-property`、`check-contracts` で実行し、`evidence-summary`、`assess-evidence` で保存済みの単一結果を評価できる。生成結果の定義ダイジェスト、反例 artifacts、定義変更を調べる再実行の経路がある。要求の現行構成・適用・宣言された法則依存と証拠を照合する機能は不足している。 [証拠ガイド](guides/evidence-sufficiency.md) [再実行と互換性](compatibility.md) [判定テスト](../tests/evidence-test.lisp) |

## 宣言、登録、実行の境界

| 公開入口 | 内部の表現と実行経路 | 実例と検証 |
|---|---|---|
| `defspec` | DSL を CLOS の `spec` に正規化し、原形と宣言位置を保存して `register-spec`。名前付き参照は `reference-spec` で保持し、必要になった時点で Registry から解決する。`spec-data` は `spec-kind`、属性、子 IR、参照先名を公開する。 | `examples/structured-data.lisp` の名前付きレコードおよびタグ付き和。 [定義](../src/dsl.lisp#L105) [解決](../src/resolve.lisp) [例](../examples/structured-data.lisp) [IR 投影テスト](../tests/introspection-test.lisp) |
| `defproperty` | 正規化済み引数 spec、コンパイル済み述語、本文、元フォーム、分類などを同じ `property` に保持。通常の引数スキーマは引数 spec の独立生成タプル。`:about`、`:kind`、`:tags`、`:trials`、`:shrink` を先頭オプションとして処理する。`run-property`、`run-properties`、`replay-property` がオブジェクトを実行する。 | `specs.lisp` の自己プロパティを既存ランナーで生成・再実行する。 [定義と展開](../src/dsl.lisp#L1078) [実行](../src/property-runner.lisp) [自己検証](../tests/self-properties-test.lisp) |
| `defspec-function` | 対象を再定義せずに `function-spec` を登録。引数形式、`:pre`、共通またはケースごとの戻り値・期待エラー、`:post`、`:post-values`、状態観測を格納する。`check-function` は契約から内部プロパティを作り、共通ランナーに渡す。 | `remaining-balance` の資金十分・不足ケースで異なる結果を要求する。 [定義](../src/function-spec-definition.lisp) [実行](../src/function-spec.lisp#L1616) [例と解説](guides/function-spec-cases-walkthrough.md) |
| `defgenerator` | 既存の `custom-generator` に引数なしの draw 関数、任意の `:shrink`、宣言フォームを格納。`defspec` の `:generator`、関数契約の `:args-generator`、fixture recipe の spec が名前を参照する。関数契約の明示的な全引数生成では、対象を呼ぶ前に引数スキーマを検査する。 | 正しい入力の依存関係を先に構成してから契約に与えられる。 [定義](../src/dsl.lisp#L1170) [生成器のクラス](../src/generator-definition.lisp) [全引数生成のテスト](../tests/contract-runner-test.lisp#L242) |
| `check-call` | 生の引数列を受け取り、バインドと型検証、`:pre`、キャプチャ、ケース選択、対象呼び出し、結果検証を同じ単一試行評価器で行う。`call-check-data` が結果を投影する。fixture のセットアップと片付けを伴う一回の検証には `check-fixture` を使う。 | ケースを一つの具体的な入力で再現できる。 [定義](../src/function-spec.lisp#L1836) [例](../README.md#checking-one-concrete-invocation) [直接証拠のテスト](../tests/evidence-direct-test.lisp) |
| `check-contracts` | 明示した種別・名前、パッケージ、タグ、または全件を選択。生成実行を seed ごとに行い、指定した具体例も `check-call` で実行。スイートの判定には実行成功、測定済みの checked trial、宣言された各ケースの checked trial、具体例の成功が必要。明示的な v1 ポリシーで生成検証の条件を追加できる。 | CI で `:names '((:property some-law) (:function-spec operation))` を指定し、`:entries` と `:problems` を読む。 [実装](../src/contract-runner.lisp) [利用ガイド](guides/contract-runner.md) [テスト](../tests/contract-runner-test.lisp) |

`cl-spec/definitions` は ASDF の package-inferred サブシステム。宣言マクロ、登録と検索、
公開クラスおよび定義検証を公開する。実行器は `cl-spec`、既定の生成・縮小実装は
`cl-spec/check-it`、実行時の関数ラッパーは `cl-spec/instrument` にある。登録の軽量な経路を
明示的に作った #202 の境界は、法則・要求の宣言にも適用できる。 [definitions](../definitions.lisp)
[ASDF](../cl-spec.asd) [起動確認](../ci/definitions-smoke.lisp)
[分離コミット](https://github.com/masatoi/cl-spec/commit/839abfa0c3bdb14066f5cb3cac9a283af2c3e896)

Registry の既定実装は種別ごとの `eq` ハッシュテーブルを持つ。`make-hash-table-registry` で
ローカル Registry を作り、`*registry*` の束縛または公開 API の Registry 引数で指定できる。
プロパティの一件の登録は、古い `:about`・タグ索引を外して新しい索引を更新するところまで
同じロックで処理する。種別の名前一覧と逆引きは、シンボル名とホームパッケージ名でソートされる。
CLOS の Registry プロトコルには独立実装を検証する自己仕様がある。`validate-definition` と
`definition-validation-slots` は構築・変更・登録の検証と、参加スロットを元に戻す処理を提供する。
[Registry](../src/registry.lisp) [定義検証](../src/definition-validation.lisp)
[Registry 適合テスト](../tests/registry-conformance-test.lisp)
[更新の失敗と復元](../tests/definition-validation-test.lisp)

`property-data` は式と分類の両方を保存する。`semantic-data` は `:spec`、`:function-spec`、
`:property`、`:properties-about` から定義名だけを返し、`properties-for` と `properties-with-tag` は
索引に直接登録された関係を返す。`:kind` は `property-data` から読める著者による分類であり、
分類から本文の意味は導出されない。適用先、等価性の基準、観測する状態、並行性の有無などを
消さずに追跡するには、これらの索引に加えて構造化された適用関係が必要になる。
[イントロスペクション](../src/introspection.lisp#L225) [名前と関連の区別のテスト](../tests/introspection-test.lisp#L244)

## 状態を扱う既存の構成要素

- `:capture` は `:pre` を通過した後、ケース選択前に各フォームの主値を束縛する。
  著者が独立したスナップショットを作る必要がある。`:state-post` は期待した戻り値または
  エラーが成立した後に評価される。拒否が期待されるケースで残高が保たれたかなどを調べられる。
  [共有評価器](../src/function-spec.lisp#L932) [状態観測の決済に近い例](../examples/stateful-withdraw.lisp)
- `:modifies` と状態 observer は、登録済みの射影・スナップショット・差分処理を通じて、
  宣言されたキー範囲外の更新を検出する。observer の版と宣言を明示できる。契約は定義時に
  解決した observer を保持するため、observer の再登録を既存契約に取り込むには契約も作り直す。
  [状態フレームガイド](guides/state-frames.md) [observer の定義](../src/state-frame-definition.lisp)
  [ダイジェストと範囲のテスト](../tests/state-frame-test.lisp)
- `:fixture` は版付き recipe と `:fresh` / `:around`、`:setup` / `:cleanup` を持つ。
  通常試行と縮小候補に毎回状態を用意し、後処理まで保つ。fixture の結果と反例 artifact は
  v2 で、実行を再構成できる。標準の状態観測契約で fixture を省略した場合は、保存結果からの
  再実行、縮小、反例の永続化に制約がある。 [ライフサイクル](../src/fixture-execution.lisp)
  [実行例](../examples/reproducible-withdraw.lisp) [縮小と再実行のテスト](../tests/fixture-generation-test.lisp)
- `defstate-machine` はコマンド列を入力に取る `property` を登録し、モデルと対象を各試行で新規に
  構築する。操作の適用可能性、各ステップの観測一致、不変条件を調べる。`check-state-machine` で
  具体列を一回検査でき、生成・縮小・artifacts は既存の property 経路を通る。複数回の呼び出しや
  状態機械による検証にも、要求から実行可能なプロパティを参照する形を使える。
  [実装](../src/state-machine.lisp) [実例](guides/state-machine-walkthrough.md)
  [分離と不変条件のテスト](../tests/state-machine-test.lisp)

## 証拠評価と鮮度

`evidence-summary` は保存済みの測定から `:execution-status`、`:subject`、測定の可用性、
既知のギャップ、制約を返す。`assess-evidence` は保存済みの結果オブジェクトに対して
`(:policy-version 1 :requirements (...))` を適用する。語彙は `:min-checked-trials`、
`:all-declared-cases`、`:requested-trials-completed`。途中のエラーや拒否や縮小候補を checked
に加えず、収集されていない測定を `:not-collected` とする。測定済みの 0、未知、適用対象外、
実行時の違反を区別できる。基準を満たす測定値と実行失敗が同時に起こり得るため、呼び出し側で
実行状態も読む必要がある。証拠の投影と評価に Registry 検索や対象の再実行は発生しない。
`check-contracts` の結果 plist には既に計算した assessment が含まれる。ポリシーを変えて再評価
する公開入口は結果オブジェクトを受け取る。 [実装](../src/evidence.lisp)
[トライアル計数](../src/trial-report.lisp) [証拠の設計決定](superpowers/specs/2026-09-26-evidence-sufficiency-design.md)
[未知と 0 のテスト](../tests/evidence-test.lisp) [固定された測定のテスト](../tests/evidence-run-test.lisp)

`definition-digest` は `(values digest complete-p omissions)` を返す。名前による検索には
`:entity-kind :spec`、`:property` または `:function-spec` が必要で、実体の designator も使える。
`definition-description` は宣言データ、順序付きの子、`(KIND . NAME)` の参照、完全性を返す。
グラフ収集器は子をたどり、Registry 参照のうち `:spec` と `:generator` を解決する。したがって、
引数 spec から推移的な spec や登録済み generator に到達した場合、それらの宣言が変われば
ダイジェストも変わる。関数契約のケース、capture、state-post、fixture recipe と hooks の宣言、
`:modifies` と observer の版・宣言も対象になる。プロパティの本文、元フォーム、引数スキーマ、
タグ、分類、対象名などは含まれる。任意の本文中の関数呼び出しや `:about` から関数の実装への
依存をたどる処理はない。 [宣言プロトコル](../src/definition-description.lisp)
[依存グラフ](../src/schema.lisp#L455) [関数契約の依存](../src/function-spec.lisp#L1279)
[推移的依存のテスト](../tests/schema-test.lisp#L410)

ソースからの load と FASL load で可読データの共有具合が変わっても、非循環部分を内容で比較する
`fnv1a64-v2` が使われる。既存の v1 artifact と fixture 結果を比較する経路は legacy v1 を選ぶ。
未解決参照、保存されたソースの欠落、未知の拡張型、未 intern シンボル、関数や不透明な値、資源
上限超過では、完全性とダイジェストが得られず `:digest-omissions` に理由が残る。参照グラフは
既訪問の定義を再利用し、循環だけを不完全と判定する挙動ではない。これは法則集合で循環を
構成エラーとして報告する場合に異なる意味を持つ。 [v2 の導入コミット](https://github.com/masatoi/cl-spec/commit/8a969ad)
[正規化ハッシュ](../src/schema.lisp#L301) [完全性のテスト](../tests/digest-details-test.lisp)

`complete-p` は追跡対象の宣言がそろっていることを表す。ダイジェストが除外する範囲は
`:target-implementation`、`:helper-implementations`、`:captured-state`、`:external-state`、
`:source-location`、`:backend`。補助関数の再定義、クロージャ内の値、DB 内容などを一律に
追跡できる仕組みはない。関数の同一性や意味の等価性、外部環境の同一性もこの値からは
分からない。`:target-revision` は生成チェックのオプションで利用者が指定するラベルで、
未収集時の実行結果では `:unknown`。既存実装はリポジトリや関数本体からそのリビジョンを
算出しない。生成結果は実行準備時、直接結果は一回の評価前に定義情報を記録するため、後の
Registry 更新で過去の測定値や定義の識別が書き替わらない。
[ダイジェストの公開メタデータ](../src/schema.lisp#L592) [実行準備と来歴](../src/property-runner.lisp#L430)
[初期方針の決定](superpowers/specs/2026-09-13-agent-facing-schema-design.md)

クリーンな個別 REPL で、専用 Registry に `(:about baseline-helper)` と `(:kind :domain-sample)` を
持つプロパティを登録した。整数 1 を引く `defgenerator` とそれを参照する `defspec` を使い、
seed 42・3 試行で `plusp` に委譲する本文を実行した。結果は `:passed`、最低 4 checked trials の
ポリシー評価は `:insufficient`。同名補助関数を `minusp` に切り替えると現行の実行が `:failed`
になった一方、プロパティの定義ダイジェストは一致した。参照先 generator を整数 2 を返す宣言に
変更するとダイジェストが変わり、保存済みの結果が返すダイジェストは初回のままだった。
関連する既存の Rove テストも cl-mcp の `run-tests` で 9 件実行し、全件通過した。

この結果から、法則の補助関数を使い回す場合は、法則に申告された版の照合と、登録済み定義の
ダイジェスト照合の両方に意味がある。法則集合・適用パラメータ・観測範囲の一致は、どの検証義務に
証拠を付けるかを識別する。型検査、単一の実行時観測、有限回の生成試行、著者による追跡関係、
数学的な普遍命題の証明は、それぞれ異なる根拠を提供する。

## cl-mcp との接続

調査時のアダプタは、同じ worker にロードされた `CL-SPEC` パッケージから `find-symbol` と
`fdefinition` で公開 API を取得する。`spec-list` は登録種別・タグ、`spec-symbol` は直接の
`:about` 関係、`spec-describe` は定義の構造化投影を読む。`spec-check` は既存ランナー、
`spec-check-input` は具体引数または recipe、`spec-check-batch` は契約・プロパティの複数選択を
扱う。`spec-check-batch` の集約はアダプタ側の実装で、公開 API 取得表に `CHECK-CONTRACTS` は
含まれていない。Lisp 側の schema と MCP JSON を分け、対応する schema の `core_record` /
`core_result` を運ぶ。定義と対象の違い、機能の不在と空一覧、失敗と検証範囲の不足をそれぞれ
表現する。要求に基づく依存関係が機械可読な Lisp API で公開されれば、同じ発見・投影の仕組みを
将来利用できる。 [API 検出と schema](https://github.com/cl-ai-project/cl-mcp/blob/066fd838488c5aca7e40eb2b349194a176c0b311/src/spec-adapter-core.lisp)
[ツール定義](https://github.com/cl-ai-project/cl-mcp/blob/066fd838488c5aca7e40eb2b349194a176c0b311/src/tools/spec-tools.lisp)
[判定と未検証項目](https://github.com/cl-ai-project/cl-mcp/blob/066fd838488c5aca7e40eb2b349194a176c0b311/src/spec-adapter-report.lisp)
