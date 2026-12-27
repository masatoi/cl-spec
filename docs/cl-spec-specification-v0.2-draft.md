# cl-spec 仕様書

**Common Lisp LLM-Oriented Specification & Property Testing Framework**

- 文書バージョン: 0.2-draft
- ステータス: MVP vertical slice実装済み・仕様詳細化中
- LLM向け整理日: 2026-09-09
- 実装状況の根拠: `AGENTS.md`および対応ソースの静的確認。実行環境の対応は別途確認する。
- 本文書はプロジェクトの継続的な設計成果物としてメンテナンスする。

## 改訂履歴

### 0.2-draft

2026-09-09の文書整理：

- §0に読み方、実装状況、実装済みAPIの入口、LLMの判断規則を追加。
- 既存の§1〜§71は参照番号を維持し、機能ごとの位置付けを明示。
- 概念例と現在利用可能なAPIを区別し、開発ループとreplayの説明を補正。
- §72にLLM利用の受け入れ要件、§73に未決定事項と検証方法を集約。
- 本改訂は文書の更新であり、新しいAPIや実行上の保証を実装するものではない。

- Schemata / Malliの内部architecture調査を反映。
- DSL中心からSemantic IR中心のarchitectureへ明確化。
- validator / explainer / generatorをIRから生成するcompiler modelを採用。
- registryをglobal hash-table固定ではなくprotocol化。
- structured explainをprimary representationへ変更。
- Schemataはdependency/forkせず独立実装する方針を明記。
- check-itはbackendとして隔離し、internal APIへの依存を避ける。
- vertical sliceおよび実装順序を更新。

---

# 0. LLM向けの読み方と現在の利用範囲

## 0.1 文書の規約

本書は設計仕様と実装状況を併記する。次のラベルを独立に読む。

| ラベル | 意味 |
|---|---|
| **設計方針** | 採用する責務分離・設計原則。APIの実装済みを意味しない |
| **実装済み** | 整理日時点のソースに実装がある。全環境・全入力での動作保証ではない |
| **一部実装** | 基盤または一部APIのみ存在する。利用範囲は§0.2と当該節で確認する |
| **未実装** | MVPの予定機能。公開symbolがあってもstubの場合がある |
| **将来構想** | MVPの利用可能機能に含めない |
| **要件（現状は未保証）** | 実装・運用が満たすべき条件。現在のrunnerが保証するとは解釈しない |
| **未決定** | 構文・挙動・責務等の設計判断が残る。LLMが推測してAPIを作らない |

本文の「概念」「想定」「候補」「例えば」で示すコード・JSON・クラス定義は、
そのまま実行可能なAPI仕様ではない。節全体が実装済みでも、概念例の全フィールドを
現在の返却値に期待してはならない。正確な呼び出しは対象revisionの公開APIと照合する。

本文の要件と実装が異なる場合、実装の現状と仕様上の要求を別々に報告する。
一方を根拠にもう一方を無断で変更しない。新しい要件の受け入れ条件は§72、
未決定の詳細は§73に記録する。

既存の§番号は、ソース・テスト・他文書からの参照を維持するため変更しない。

## 0.2 実装状況表

この表は1.4.1の実装状況を示す。公開版ごとの差分は[変更履歴](../CHANGELOG.md)を参照する。
2026-09-13（main `502a6f2`）に作り、その後に入った機能の行を足している。
各機能の正確な意味は、表が指す節と§73.5以降のimplementation addendumを参照する。
直近の現状整理と残課題の優先順位は§73.5を参照する。

| 機能 | 状況 | 現在の利用範囲・制限 |
|---|---|---|
| Semantic IR・normalization・hash-table registry | 実装済み | §7〜9、§37。追加registry backendは将来構想 |
| validation・structured explain | 実装済み | `validp`、`validate`、`explain-data`、`explain` |
| Spec・Propertyのデータ取得 | 実装済み | `spec-data`、`property-data`、`function-spec-data` |
| symbolに関連する登録名の取得 | 実装済み | `semantic-data`。本文・signature・methodsの一括取得ではない |
| check-it generator backend | 実装済み | `generator-for`、`sample`。生成可能範囲はvalidationの対応範囲より狭い |
| フィールド付き構造化spec | 実装済み | `plist`・`alist`・`hash-table`・`object-of`・`tagged-by`。`object-of`の生成は`(:generator NAME)`、タグ付きunionは`sample :branch`に対応（§9.2〜9.5） |
| 同種マップspec | 実装済み | `hash-table-of`・`alist-of`。全キーをK、全値をVで検査し、`:test`・`:min-count`・`:max-count`を取る。キー違反と値違反は`:entry-path`で区別し、生成はキーを`:test`で区別して引く。キーの引き直しは生成予算を消費する（§9.6） |
| AND合成の生成 | 実装済み | 生成元を一つ選び、残余の連言を共有予算のbounded filterで課す。既定`1000 × N`、枯渇は`generation-budget-exhausted`で報告する（§10、§73.4、§73.5 addendum） |
| Property定義・実行 | 実装済み | `defproperty`、`run-property`、`run-properties`。宣言の構造・重複・予算は登録前に検査する（§4） |
| seed・replay・shrinking | 実装済み | 同一実行条件が前提。整数seedの実装対応は現在SBCLのみ |
| Function Spec | 実装済み（最小範囲） | `defspec-function`、`check-function`、`function-spec-data`、`check-call`。必須・optional・key・rest引数、主値または固定個数の多値。全引数を生成する`(:args-generator NAME)`にも対応。§17〜19、§73.1 D1 |
| 一回限りの具象呼び出し検査 | 実装済み | `check-call`と`call-check-result`／`call-check-data`。generator・trial loop・shrinking・replayを使わず、呼び出し側が渡したraw引数リストを既存のsingle-trial経路で検査する。生引数の不正は`invalid-call-arguments`、`:pre`拒否は`:rejected`の結果。coreのみで動作しcheck-itを要求しない（§17.4） |
| 名前付き条件別Function Spec | 実装済み | `defspec-function`の`:cases`。入力条件ごとに`:returns`か`:signals`（文書が決めていない場合は両方を持つ`:either`）を要求し、exclusiveに選択する。ケース別reportは`function-check-result-case-report`。ケース付きinstrumentationは非対応（§17.2） |
| Custom generator DSL | 実装済み（最小範囲） | `defgenerator`（引数なしのみ）と`defspec`の`(:generator NAME)`節。パラメータ付きgeneratorは未対応、`defgenerator-for`は提供しない。生成値はspecに照らして再検証しない。ANDの生成元選択は§10・§73.4に従い、競合するcustom generator指定が一つだけならそれを優先してAND全体のvalidatorでfilterし、複数なら`generator-unavailable`とする。AND全体へのgenerator指定は可能 |
| 名前付き条件 | 実装済み | `:pre`・`:post`・`:post-values`・`:state-post`の形式に`((KEYWORD [DOCSTRING]) FORM)`で名前と説明を付ける。評価と失敗同一性は変えず、`function-spec-data`の`:condition-names`と`describe-function`に現れる（§17.5） |
| 事前観測・終了後の状態制約 | 実装済み | `defspec-function`の`:capture`と`:state-post`。`:fixture`を持たない状態観測契約は、縮小・過去の結果からのreplay・反例artifactとしての保存・instrumentationの対象外（§17.3） |
| Fixture | 実装済み（`:isolation :fresh` / `:around`） | `defspec-function`の`:fixture`と`check-fixture`。recipeを生成・縮小し、試行ごとにsetup／cleanupで新しい状態を作る。fixtureを持つ契約は縮小され、結果と反例artifactはschema version 2になる。呼び出し側のラッパーでトランザクションを適用できる（§73.5） |
| 反例artifactと直接再検査 | 実装済み | `make-counterexample-artifact`、`serialize-counterexample-artifact`／`deserialize-counterexample-artifact`（reader を使わない有界codec）、`recheck-counterexample`。再生成によるreplayとは別の操作（§57、§73.5 addendum: counterexample artifacts） |
| 検証の十分性評価 | 実装済み | `evidence-summary`、`assess-evidence`。`:passed`と、方針を満たした`:satisfied`を区別する（Evidence sufficiency addendum） |
| Coverage | 実装済み（宣言から導ける範囲） | `coverage-schema`、`coverage-data`。plistのフィールドは両モードで計測する。`:observe`では必須位置引数に直接宣言した`(range integer ...)`の境界と符号も計測する。`:exercise`の生成計画はplistに限る。計測していない次元は未測定として扱う（[入力カバレッジ](guides/coverage.md)） |
| 法則と要求 | 実装済み | `deflaw`、`deflaw-set`、`defrequirements`で宣言し、`check-requirements`で要求と検証結果を照合する。[ガイド](guides/law-requirements.md) |
| 人間向けdescribeビュー | 実装済み（テキスト） | `describe-spec`、`describe-property`、`describe-function`、`describe-requirements`。構造化データの投影で、検査を実行しない。 |
| Markdown仕様カタログ | 実装済み | `export-specification`で登録済みの宣言と参照関係を出力する。保存済みの結果や要求の検証記録を付加できる。[ガイド](guides/law-requirements.md#export-a-markdown-catalog) |
| Instrumentation | 実装済み | 独立system、`:input` / `:output` / `:post`。`instrumentation-status`で導入状態と宣言の鮮度を、`refresh-instrumentation`で再構築を扱う（Instrumentation freshness addendum） |
| cl-mcp adapter | cl-mcp側に実装 | 本リポジトリには無い。`spec-list`・`spec-symbol`・`spec-describe`・`spec-check`。公開名や想定tool名の存在を利用可能の根拠にしない |
| 状態隔離 | 一部実装 | `:fixture`の`:isolation :fresh`と§41の状態機械は、試行ごとに定義者が新しいメモリ内状態を用意する |
| timeout | threaded SBCLとcheck-itで実装済み | 生成run、trial、fixture cleanupの時間制限（§48） |
| trust強制 | 要件（現状は未保証） | §40、§45、§60、§72。メタデータだけで強制されない |
| 状態機械Property | 実装済み（逐次実行、メモリ内の新しい状態） | `defstate-machine`、`run-property`、`check-state-machine`。コマンド列の生成・縮小・直接再現（§41） |
| 関数契約による誤実装の検出 | 実装済み（純粋関数） | 任意システム`cl-spec/mutation`で利用者が用意した実装を同じ契約で比較する（§43） |
| 外部mutation engineとの連携・Coalton | 将来構想 | §43、§53〜55 |

現在のstubは `not-implemented` を通知する。LLMはこれを対象関数の契約違反や、
Propertyの反例として扱ってはならない。

## 0.3 目的別の参照先

| 作業 | 読む節 |
|---|---|
| 既存関数を変更する | §0.4、§27〜31、§72 |
| SpecやPropertyを書く | §5〜6、§9〜19、§33、§45〜46、§51〜52 |
| 失敗を調べる | §14〜16、§21〜22、§47〜48、§57 |
| frameworkを実装する | §7〜12、§37〜39、§50、§67〜70、§73 |
| MCPで公開する | §26〜28、§38、§49、§60、§72.6 |
| 将来の機能を検討する | §23〜24、§36、§41〜44、§53〜55、§58 |

## 0.4 LLMによる変更手順

1. 対象revision、Lisp実装、ロード済みsystem、対象packageとsymbolを確認する。
2. Spec・Propertyを定義するsystemをロードする。未ロードと未登録を混同しない。
3. `semantic-data`で登録名を取得し、`spec-data`・`property-data`で必要な本文を読む。
   ソース・signature・呼び出し関係はcl-mcp側から取得する。
4. 関連Propertyと通常テストを選び、変更前の結果を記録する。
   `:about`による直接関連だけでは変更影響を網羅しない。
5. 実装を変更し、ファイルへ保存し、再ロード・コンパイルする。
   REPLだけの定義で完了としない。
6. 通常テスト、関連Property、保存済み反例の再検査を行う。
   完了前にはプロジェクトが要求する範囲のテストを実行する。
7. 失敗、実行エラー、未実行、検証不足を区別し、修正または不足の報告へ進む。
8. 変更内容、検査した契約、実行件数、結果、未検証範囲を報告する。
   Propertyの成功は、生成・検査した範囲についての証拠である。

元の要求が契約変更を含まない限り、失敗を解消するためにSpecを弱めたり、
Propertyを削除したり、入力domainや試行予算を縮小したりしない。
契約変更が必要な場合は、その理由と差分を実装変更と区別して示す。

## 0.5 実装済みAPIの最小利用例

次は既に対象プロジェクトとそのSpec/Property定義をロード済みのREPLで使う呼び出し例。
`target`には既存の対象symbolを渡す。登録内容の作成例は§67を参照する。

```lisp
(asdf:load-system "cl-spec/check-it")

(defun inspect-and-check-target (target)
  "Return registered metadata, property definitions and check results for TARGET."
  (let* ((routing (cl-spec:semantic-data target))
         (names (getf routing :properties-about)))
    (values routing
            (mapcar #'cl-spec:property-data names)
            (cl-spec:run-properties names :profile :normal))))
```

`names`が空なら結果も空であり、「検査成功」ではなく「選択されたPropertyがない」。
この例はAPIの接続を示すだけで、§0.4の変更手順全体を自動化しない。

既存Propertyの個別実行と再生成：

```lisp
;; PROPERTY-NAMEは登録済みPropertyのsymbol。
(let ((result (cl-spec:run-property property-name :profile :normal :seed 18372918)))
  (values (cl-spec:property-result-status result)
          (cl-spec:property-result-trials result)
          (cl-spec:replay-property property-name result)))
```

`run-property`のキーワードは `:profile`、`:seed`、`:options`、`:registry`。
時間制限は `:options` 内で指定する（§48）。replayの制限は§15を参照する。

関数の契約の取得と検査：

```lisp
;; TARGETは(defspec-function target ...)が登録済みのsymbol。
(cl-spec:function-spec-data target)   ; どの入力を受け、どの出力を返すべきか

(let ((result (cl-spec:check-function target :trials 200)))
  (values (cl-spec:property-result-status result)          ; :passed/:failed/:skipped/:error
          (cl-spec:function-check-result-rejected result)   ; :preが棄却した生成入力の件数
          (cl-spec:function-check-result-failure-reason result)
          (cl-spec:property-result-shrunk-counterexample result)))
```

`:skipped`は「関数を一度も呼んでいない」であって成功ではない。`:pre`が全入力を
棄却した場合と、`:trials`が0の場合の両方でこれになる。実際に検査された件数は
「試行数 − 棄却数」であり、これが0の実行は`:passed`ではなく`:skipped`として
報告されるので、`:passed`かつ0という状態は存在しない。詳細は§17〜19。

generatorを書く前に、手元の具体的な値で契約を一度だけ検査する：

```lisp
;; ACCOUNTとAMOUNTは呼び出し側が用意した実オブジェクト。
(let ((result (cl-spec:check-call 'target (list account amount))))
  (values (cl-spec:call-check-result-status result)         ; :passed/:failed/:error/:rejected
          (cl-spec:call-check-result-failure-phase result)  ; 例 :state-post、通常はNIL
          (cl-spec:call-check-data result)))                ; v1 structured record
```

`check-call`は生成・shrinking・replayを行わず、raw引数を既存のsingle-trial経路で
検査する。targetは入力が呼び出しに到達したときだけ正確に1回呼ばれる。生引数の
不正は`invalid-call-arguments`、`:pre`拒否は`:rejected`の結果として報告される。
詳細は§17.4。

---

## 1. 概要

### 1.1 目的

本プロジェクトは、Common Lispの既存・新規コードベースに対して、

- 機械可読な仕様記述
- 実行時契約検証
- Property-Based Testing
- テストデータ自動生成
- 反例のshrinking
- LLM向けsemantic metadata
- MCP等を通じた外部inspection

を統合的に提供するフレームワークを構築する。

主な利用者として人間だけでなくLLM coding agentを明示的に想定する。

中心となる思想は以下である。

> 実装コードとは別に、そのコードが満たすべき性質を機械可読かつ実行可能な仕様として記述し、LLMが仕様を理解・検証・反例取得に利用できるようにする。

静的型システムをCommon Lispに導入すること自体は目的としない。

代わりに、

- Common Lisp型宣言
- predicate
- CLOS
- function contracts
- property tests
- runtime introspection
- compiler diagnostics

を組み合わせ、「誤ったプログラムを高速に反証できる環境」を構築する。

Property-Based Testingの低レベルバックエンドには `check-it` を利用する。

`check-it` はgenerator DSL、ユーザー定義generator、mapped/chained generator、shrinking等を提供するため、本フレームワークではこれらを再実装せず利用する。`check-it` 自体は汎用テストフレームワークではなく、既存テスト環境にrandomized testingを埋め込む用途を想定している。

---

# 2. プロジェクトの仮称

以下、本設計書では仮に

`cl-spec`

と呼ぶ。

実際の名称は別途決定する。

名前の候補：

- cl-spec
- cl-contract
- cl-properties
- lisp-spec
- semantic-spec
- cl-semantic-contracts

ただし `cl-spec` は既存ライブラリとの名前衝突を事前調査する必要がある。

---

# 3. 設計目標

## 3.1 第一目標：仕様をコードとして記述できる

例えば、

```lisp
(defspec positive-money
  (and integer
       (satisfies plusp)))

```

と記述することで、

`positive-money` が

- integerであり
- 正数である

という意味を機械的に取得できるようにする。

---

## 3.2 関数仕様を独立して記述できる

既存関数を再定義せず、

```lisp
(defspec-function transfer
  (:args
   (from account)
   (to account)
   (amount positive-money))
  (:returns transaction))

```

のように仕様を追加できる。

これは既存Common Lispプロジェクトへの段階的導入を可能にするため重要である。

仕様記述のために `defun` や `defmethod` を専用macroへ置き換えることを必須としない。

---

# 4. Propertyの記述

独立した性質を、

```lisp
(defproperty transfer-preserves-total-balance
    ((state state-spec)
     (from account-spec)
     (to account-spec)
     (amount positive-money))
  (:about transfer)
  (:kind :invariant)

  (= (total-balance state)
     (total-balance
      (transfer state from to amount))))

```

のように記述する。

`defproperty` は単なるテスト定義ではない。

以下の情報を登録する。

- property名
- 対象symbol
- 入力spec
- generator
- predicate本体
- property分類
- documentation
- source location
- tags
- execution configuration

---

## 4.1 DEFPROPERTYの確定構文

> **位置付け:** 実装済み。曖昧な宣言を受理して一部を無視する動作を廃止した。

```lisp
(defproperty name ((variable spec-form) ...)
  "任意のdocstring"
  (:about target-symbol ...)
  (:kind :classification)
  (:tags tag ...)
  (:trials (:smoke 10 :normal 100))
  (:shrink t)
  predicate-form ...)
```

- 名前はNIL・keyword以外のsymbol。
- 引数全体と各bindingは有限proper list。bindingは正確に2要素。
  変数は重複のない束縛可能symbolとし、NIL・T等の定数・keyword・非symbol・
  名前が`&`で始まるsymbolを拒否する。引数なしは許可する。
- 先頭のoptionは`:about`・`:kind`・`:tags`・`:trials`・`:shrink`だけ。
  各optionは1回までで、節自体も有限proper listでなければならない。
- `:kind`・`:trials`・`:shrink`は値を正確に1個取る。例えば`(:kind)`は拒否し、
  `(:kind nil)`は受理する。節自体の省略と明示的NILが異なる値になるという意味ではない。
  `:about`はsymbolの列、`:tags`はtag designatorの列を取り、どちらも空でよい。
- `:trials`は重複しないkeyword profileと非負整数予算のplist。空tableも許可する。
  0は明示的な0試行であり、backend defaultへ読み替えない。
- 本文は最低1形式必要。明示的なNILは偽を返す本文であり、空本文とは違う。
  全bodyが文字列1個ならdocstringではなく本文とする。
- 最初の非option形式で本文が始まり、それ以降はoptionに見えても通常のLispコードとして保持する。
  本文開始前の未知keyword節は拒否する。先頭にkeywordを関数位置として使う特殊なコードを
  意図する場合は`progn`等で明示的に本文を開始する。
- `:shrink`の値は登録時に評価する式のまま維持する。変数や式による指定を禁止しない。

違反はmacroexpansion時の`invalid-property-form`となる。
conditionには問題のformと理由を保持する。既存定義と逆引きindexを変更する前に拒否する。
formはoption節に限らず、名前・binding・本文全体の場合もある。
不正DSL形式のcondition reportは循環参照を表示し、表示する長さと深さを制限する。
`defspec`のoptionsと`defspec-function`のclausesも、走査前に有限proper listを要求する。
spec自体の文法は引き続きnormalizerが検査し、不正なspecには`invalid-spec-form`を通知する。

例えば`((x integer ignored))`や重複する`:trials`は、末尾・後続節を無視せず拒否する。
各option値の意味は従来どおりであり、分類keywordの有限な一覧やtagの新しい型制約は導入しない。
tagの逆引きはEQ比較である。文字列等を内容で照合する保証はなく、安定した照合にはsymbolを使う。
tagの型制限や正規化は§73.5のmetadata検証課題に含む。
`:trials`等の設定は必ず本文より前に置く。本文開始後の`(:trials ...)`は予算設定ではなく
関数呼出しであり、通常は未定義関数のエラーになる。この構文境界は変更しない。
この保証は`defproperty`の宣言parserについてであり、公開CLOS APIで直接作った任意の
`property`を包括的に検証する保証ではない（§73.5）。

# 5. 仕様とPropertyの位置付け

本フレームワークでは次を区別する。

## Spec

値・関数・構造についての局所的契約。

例：

```text
amount is positive
return value is transaction
account state is verified

```

## Property

複数の値、状態、実行前後の関係として表現される意味的性質。

例：

```text
decode(encode(x)) = x

```

```text
normalize(normalize(x)) = normalize(x)

```

```text
total balance before = total balance after

```

```text
failed operation does not modify state

```

---

# 6. Property分類

LLMがpropertyの意味を認識しやすいよう、propertyを分類する。

初期バージョンでは以下を標準化する。

```lisp
:invariant
:roundtrip
:idempotence
:monotonicity
:commutativity
:associativity
:identity
:state-transition
:failure-semantics
:equivalence
:serialization
:ordering
:resource
:custom

```

例：

```lisp
(defproperty normalize-idempotent
    ((x input-spec))
  (:about normalize)
  (:kind :idempotence)

  (equal
   (normalize x)
   (normalize (normalize x))))

```

分類は実行動作に必ずしも影響しない。

主用途は、

- documentation
- introspection
- LLM semantic hints
- filtering

である。

---

# 7. Semantic IR / Specデータモデル

> **位置付け:** 一部実装。Semantic IRは存在する。クラス階層は概念図であり、全候補の実装を意味しない。

`cl-spec` の中核はDSLではなく、正規化された **Semantic IR (Intermediate Representation)** である。

`defspec`、`defspec-function`、`defproperty` 等のmacroはsyntax sugarであり、最終的にはSemantic IR objectを生成・登録する。

Specは内部的にCLOS objectとして表現する。概念例：

```lisp
(defclass spec ()
  ((name
    :initarg :name
    :reader spec-name)

   (description
    :initarg :description
    :reader spec-description)

   (source-form
    :initarg :source-form
    :reader spec-source-form)

   (source-location
    :initarg :source-location
    :reader spec-source-location)

   (metadata
    :initarg :metadata
    :reader spec-metadata)))
```

派生クラスの初期案：

```text
SPEC
├── REFERENCE-SPEC
├── PREDICATE-SPEC
├── TYPE-SPEC
├── AND-SPEC
├── OR-SPEC
├── NOT-SPEC
├── MEMBER-SPEC
├── RANGE-SPEC
├── COLLECTION-SPEC
│   ├── LIST-OF-SPEC
│   ├── VECTOR-OF-SPEC
│   └── TUPLE-SPEC
├── FIELD-SPEC
│   └── PLIST-SPEC
├── NULLABLE-SPEC
├── INSTANCE-OF-SPEC
└── CUSTOM-SPEC
```

重要な設計原則：

- Semantic IRはvalidation処理そのものではない。
- Semantic IRはvalidator、explainer、generator等へ変換される入力表現である。
- 元のS-expressionを可能な限り保持する。
- machine-readableな正規化表現を提供する。
- DSLを変更してもIRおよびpublic introspection APIを安定させる。

概念的には、

```text
DSL
 ↓
Normalization
 ↓
Semantic IR
 ├─→ Validator Compiler
 ├─→ Explainer Compiler
 ├─→ Generator Backend
 ├─→ Documentation / Serialization
 └─→ LLM Introspection
```

とする。

これはMalliに見られる「schemaを共通IRとしてvalidator・explainer・generator等へ変換する」設計を参考にする。一方、Common LispではCLOS、package-qualified symbol、condition system、MOP等を活かした独自のSemantic IRを定義する。

# 8. Registry architecture

> **位置付け:** 一部実装。protocolとhash-table backendは実装済み。他backendは将来構想。

registryを単一のglobal hash-tableとして固定しない。

初期実装ではhash-table backendを提供するが、public APIはprotocolとして定義する。

概念API：

```lisp
(registry-find-spec registry 'positive-money)
(registry-register-spec registry 'positive-money spec)
(registry-list-specs registry)

(registry-find-property registry 'transfer-preserves-total-balance)
(registry-properties-for registry 'transfer)
```

標準ではdynamic variableを通じてdefault registryを利用する。

```lisp
(find-spec 'positive-money)
(list-specs)
(properties-for 'transfer)
```

公開の入口で registry に NIL を渡すと、その時点の動的な `*registry*` を使う。
低レベルの `registry-*` 総称関数は、第1引数に明示された registry に dispatch する。
一覧と逆引きの結果は symbol 名の辞書順に並べ、同名なら home package 名で比較する。
`registry-register-property` は登録時の targets/tags を逆引きキーとして保持する。
呼び出し側が登録後にキーのリストを書き換えても、再登録で撤回するのは元のキーである。

registry protocolは渡された値をそのまま保存し、値の種類を検査しない。名前の規則は
protocolが課す。`registry-register-spec`は、NIL・keyword・Common Lispの型名を
`invalid-spec-form`で拒否する（DSLはその記号を常に型として読むため、登録しても名前で
参照できず、名前で引くと型を隠してしまう）。値の検査は公開の入口と読み出し側が行う。

- `register-spec`はspec objectだけを受け付け、DSL formやその他の値を`invalid-spec-form`で拒否する。
- 名前で解決する側（`validp`、`run-property`、`check-function`、custom generatorの参照など）は、
  登録された値が期待する種類でなければ、それぞれ`invalid-spec-form`・`invalid-property-form`・
  `invalid-function-spec-form`・`generator-unavailable`（`:unregistered-generator`）とする。
  未登録（`unknown-*`）とは区別する。
- 各`registry-*`総称関数にはTに対するmethodがあり、registryでない値には
  `invalid-argument`（argument `:registry`）を通知する。protocolを実装したかを調べる側は
  `registry-refusal-method-p`でこれらのmethodを除く。

初期backend候補：

```text
HASH-TABLE-REGISTRY
COMPOSITE-REGISTRY
READ-ONLY-REGISTRY
```

将来的には、

```text
DYNAMIC-REGISTRY
PERSISTENT-REGISTRY
PROJECT-REGISTRY
```

等を追加可能にする。

registryは少なくとも以下のindexを提供する。

```text
package-qualified symbol → spec
package-qualified symbol → function spec
property name → property definition
target symbol → property list
tag → property list
```

Package-qualified symbolをcanonical identifierとして使用する。

例えば：

```text
MY.APP::TRANSFER
MY.DOMAIN::POSITIVE-MONEY
```

LLM/MCP APIではpackage情報を必ず保持する。

registryをprotocol化する主な理由は以下である。

- test isolation
- ASDF reload時の差し替え
- 一時的なexperimental spec/property
- LLMが生成した候補spec/propertyの隔離
- trusted / experimental registryのcomposition

Malliのregistry abstractionを設計上の参考とするが、実装はCommon Lisp向けに独立して行う。

# 9. Spec composition

Specは組み合わせ可能でなければならない。

例：

```lisp
(defspec positive-integer
  (and integer
       (satisfies plusp)))

```

```lisp
(defspec optional-user
  (or null user))

```

```lisp
(defspec percentage
  (and real
       (range 0 100)))

```

初期primitive候補：

```text
type
satisfies
and
or
not
member
range
list-of
vector-of
cons-of
tuple
nullable
plist
alist
hash-table
hash-table-of
alist-of
object-of
tagged-by
instance-of

```

`cons-of` はMVPでは実装しない。§52のMVP対応リストにも含まれておらず、§7のIRクラス階層にも
対応ノードが無い。post-MVPとして扱い、`(tuple ...)` または `(list-of ...)` で代替する。

`list-of`と`vector-of`は要素specに続けて`:min-length`・`:max-length`・`:unique`を
keyword引数として受け取る。`:max-length`は`*`で無制限を表し、省略時は無制限、
`:min-length`の省略時は0、`:unique`の省略時はNILである。値は登録前に検査し、
`:min-length`が`:max-length`を超える場合や未知のoptionを拒否する。

`:unique`は要素をEQLで比較する。長さ違反は`:too-short`・`:too-long`、重複は
`:duplicate-element`として説明し、`:too-short`/`:too-long`は`:minimum-length`または
`:maximum-length`と`:actual-length`を、重複は2個目の要素の`:path`と最初の出現位置
`:first-index`を持つ。制約は生成にも反映し、長さは宣言範囲から抽選し、縮小は
`:min-length`を下回らない。長さは`:min-length`から最大で`check-it:*list-size*`だけ上の範囲で
抽選する（`:min-length`が`*list-size*`以上でも最小長に固定しない）。map のエントリ数も同じ規則で
`:min-count`から抽選する。`:unique`の生成は有限な要素domainから重複なしで抽選する。
有限な整数`range`は列挙せず直接samplingするため幅の上限はない。この場合も生成される
コレクション長は要素rangeの幅ではなく通常のsizeから抽選し、幅を長さへ流用しない。
「通常のsize」は無制約の`list-of`が長さを引く`check-it:*list-size*`であり、
`:unique`の有無によらず、同じ実行の他の引数の範囲が引き上げる`check-it:*size*`ではない。
端点が小数でもvalidationと同じく区間に含まれる整数を対象にし、整数が無ければ空domainとする。
`member`、
`boolean`/`null`、`nullable`、およびこれらの`or`は列挙し、その全体は1000要素までに限り、
超える場合は`generator-unavailable`を通知する。空の有限domainは「列挙不能」と区別し、
`:min-length`が0なら空コレクションを生成する。
縮小可能性の判定は要素domainの要素数も見て、実効的な最大長が`:min-length`以下なら
要素除去の余地なしとして報告する。要素単位の縮小はshrinkerがcallbackで報告した値だけを採用し、
propertyを通る値や要素specに違反する値をcounterexampleへ混入させない。
列挙できない要素、またはカスタムgeneratorが分布を持つ要素には`generator-unavailable`を
通知する（`nullable`・`or`の子にネストしたカスタムgeneratorも同じく分布を所有する）。`:max-length`が0のコレクションは要素specをcompileせず空コレクションを生成する。
無制約の`list-of`/`vector-of`のdigestと`spec-data`は変更しない（制約が宣言された
ノードだけが`:min-length`/`:max-length`/`:unique`を持つ）。

`defspec`の名前は、§4.1と同じくNIL・keyword以外のsymbolとする。加えて、
`t`や`string`のようなCOMMON-LISPパッケージの型名は拒否する。DSLはそのsymbolを常に
その型として読むため、登録したspecを参照できないからである。違反は
マクロ展開時の`invalid-spec-form`になる。

正規化は複合フォームの入れ子を1000段までに限る。それより深いフォームと、子として
自分自身を含むフォーム（CARを通る循環）は`invalid-spec-form`で拒否する。2つの枝が
同じ子フォームを共有するだけなら循環ではなく、受け付ける。

検証は、値の中で入れ子になった参照の検査を`*reference-depth-limit*`段（既定1000）までに
限る。参照を1段たどるたびに制御スタックを使うため、これより深い値は
`validation-depth-exceeded`（`cl-spec-error`）を通知する。述語、`object-of`のreader、`tagged-by`の
tag readerが始めた入れ子の検査で通知された場合も、外側の値を拒否せずにそのまま伝える。このとき値を受理も拒否もしない。`validp`がNILを返すと、検査していない値を
不正と呼ぶことになるからである。`explain-data`の誤りは入れ子の各datumが根からの`:path`を
持つので、深さdで失敗した値の説明はO(d²)の大きさになる。この上限がdを1000までに抑える。
`validp`と`explain-data`は一つの検査の中で同じメモを共有し、同じ順に値をたどるので、
上限の近くでも答えが食い違わない。

`function-spec`、`property`、`custom-generator`を低レベルのregistry関数で書き込むときも、
名前はNIL・keyword以外のsymbolに限り、違反は`invalid-argument`（引数`:name`）で拒否する。
registryプロトコルは渡された値をそのまま保存し、種類の違う値は読み出し時に拒否する。

可能な限りCommon Lispの型specifierに近い記法を採用する。

ただしCommon Lisp type languageと完全互換にすることは目標としない。

`check-it` もgenerator type specについてCommon Lisp type specと似た構文を採用しているが、同一ではない。

---

# 9.1 Validator / Explainer compiler

> **位置付け:** 一部実装。compiler APIは存在する。最適化・cacheの全要件を保証するものではない。

Semantic IRを実行時に毎回再帰interpretすることだけに依存せず、必要に応じて実行用functionへcompileする。

概念API：

```lisp
(compile-validator spec &key context)
(compile-explainer spec &key context)
```

例えば、

```lisp
(defspec positive-odd-integer
  (and integer
       (range 1 100)
       (satisfies oddp)))
```

から、概念的に、

```lisp
(lambda (value)
  (and (integerp value)
       (<= 1 value 100)
       (oddp value)))
```

に相当するvalidatorを生成できる。

compile方式の目的は以下である。

- validation hot pathのdispatch overhead低減
- spec objectとexecution engineの責務分離
- backend-specific optimization
- cache可能な実行artifact
- 同一IRから複数の実行・表示形式を生成可能にする

MVPでは単純なrecursive interpretationから開始してもよいが、public architectureはcompiler abstractionを前提とする。

---

# 9.2 フィールド付きplist spec

実装済みの記法：

```lisp
(defspec user-record
  (plist
    (:required (:id integer))
    (:optional (:nickname (nullable string)))
    (:closed t)))
```

`:required`・`:optional`・`:closed`はそれぞれ省略可能で、重複は拒否する。
フィールドは`(:keyword spec)`の2要素で、必須・任意をまたいでキーを重複できない。
`:closed`は明示的なbooleanを1つ取る。既定値NILでは未宣言キーを許可し、
Tでは拒否する。不正宣言は`invalid-spec-form`とし、登録前に拒否する。

値は有限のproper listで、keywordと値の組からなる。同一キーの重複、奇数長、
非keywordキー、dotted/circular listを拒否する。値がNILであることと欠落は区別し、
順序は問わない。`(plist)`は構造が正しいkeyword plistすべてを受理する。

`src/field-spec.lisp`に格納形式非依存の`field-definition`
（key・value-spec・required-p）と`field-spec`（fields・closed-p）を置く。
`plist-spec`がkeywordキーとplistの構造を扱う。子IRの列挙は宣言順である。
内部フィールドのkey表現をkeywordに限定せず、alist/hash-tableが独自の
キー比較規則を持てる境界とする。これらは§9.3で実装済み（共通の変換APIは提供しない）。
共通のfinite field list・field-definition要素・boolean closed flagはfield-specで検査し、
plist-specはkeywordと重複キーの制約を加える。初期化・再初期化の変更前に拒否する。

構造検査は子specの述語より前に行う。explainerのエラーkindは構造不正が
`:not-a-plist`、重複が`:duplicate-key`、必須キー欠落が`:missing-key`、
closedなspecの未宣言キーが`:unknown-key`。値の型違反等は既存のkindを使用する。
フィールドの`:path`はキーを含み、例の`:id`なら`(:id)`となる。
欠落時の`:actual NIL`は値NILの違反とはkindで区別する。
追加の`:field-path`は宣言されたフィールドを選択するキー列であり、Function Specの
failure identityに含める。未知キー・重複キーのエラー位置は入力由来の`:path`だけに置き、
そのキー自身を`:field-path`に含めない。これらが宣言フィールド内の入れ子で起きた場合は、
宣言された親キーだけをidentityに残す。通常のlist/vector要素indexもidentityに加えず、
別の宣言フィールドへの移動と、同じ構造違反を保った入力の縮小を区別する。

plistのexpected descriptorは`:kind`・`:closed`・`:fields`を含む。`:fields`の各要素は
`:key`・`:required`・子の`:expected`を持ち、ORの枝やANDのチェック項目でも
フィールド契約を識別できる。構造違反はANDのdescriptor重複除去で省略せず、kindとpathを表示する。
入力構造の検査で作った索引をフィールド照合と未知キー検出にも再利用する。

`spec-data`は`:closed`と`:fields`を返す。`:fields`の各要素は
`(:key KEY :required BOOLEAN :child-index INDEX)`で、`:children`の子IRを指す。
digestはsource-formだけでなく、この関連付け・closed flagと子specを含む。

check-it backendは必須キーを常に生成し、任意キーは各drawで独立に含めるか決める。
未知キーはopenなspecでも生成しない。縮小では任意キーの削除と値の縮小を行い、
必須キーを保持する。定数値・NILも扱う。任意フィールドを含め、全子specの生成器が
必要であり、未対応の子は`generator-unavailable`となる。空plist、必須フィールドが
定数またはcustom generatorのみのplistの縮小capabilityは`:none`。
任意キーの削除が可能なら`:available`とする。これは縮小成功の保証ではない。

フィールド間制約は既存の`and`・`satisfies`で表現する。
制約solverは導入しない。ANDは決定的な規則で生成元を一つ構築する。
既存の数値制約のfoldを維持し、それ以外は適格な連言一つを生成元とする。
必要な制約検査にはAND全体のvalidatorによる有限予算のfilterを用いる。
予算は一生成要求内のfilter間で共有し（同種マップのキーの引き直しも同じ要求の予算を
消費する。§9.6）、候補数・棄却数・生成済みのルート値の
件数・終了理由を報告する。予算切れは、この生成戦略が適用予算内に値を
得られなかったことを示すものであり、仕様の充足不能を意味しない。
生成元として競合する連言のcustom generator指定の扱いは§73.4に定める。
AND全体のvalidatorが呼ぶ述語とreaderは、検証対象の入力とそこから到達可能な
可変オブジェクトを変更してはならない。cl-specはその違反の検出も復元も行わない
（§73.5 addendumの「検証述語の非破壊性」）。

---

# 9.3 フィールド付きalist / hash-table spec

実装済みの記法：

```lisp
(defspec user-alist
  (alist
    (:test equal)
    (:required ("id" integer))
    (:optional ("nickname" (nullable string)))
    (:closed t)))

(defspec user-table
  (hash-table
    (:test equal)
    (:required ("id" integer))
    (:optional ("nickname" (nullable string)))
    (:closed t)))
```

`alist`と`hash-table`は§9.2の`plist`と同じ`:required`・`:optional`・`:closed`句を取る。
加えて`:test`句がキー比較を固定する。値は`eq`・`eql`・`equal`・`equalp`
（keywordでも通常のsymbolでもよい）で、省略時は`eql`。plistはkeywordをEQLで比較するため
`:test`句を受けず、`:test`を書いたplist宣言は拒否する。

`alist`の値はproper listで、各要素は`(KEY . VALUE)`のconsである。キーは`car`、値は`cdr`で、
`assoc`と同じ読み方をする。したがって`(:id . nil)`はキーが存在し値がNILであり、
キー欠落とは区別する。各要素がconsでない場合は`:bad-association`、listでない場合は
`:not-an-alist`、宣言した`:test`で重複するキーは`:duplicate-key`として拒否する。
重複の`:path`は2個目の出現位置を持つ。`:test`が`equal`か`equalp`のとき、その比較が
たどる構成要素を通って自分に戻るキーは、比較する前に`:cyclic-value`として拒否する。
そのような2つのキーの比較は終わらないためである（`equal`はcons、`equalp`はさらに
一般の配列の要素、hash tableのキーと値、構造体のslotをたどる）。

`hash-table`の値はhash tableであり、そのtestは宣言した`:test`と一致しなければならない。
一致しない場合は`:wrong-key-test`（`:actual-test`に実際のtest）として拒否する。
これにより「宣言したキー比較」と「値が実際に使う比較」が食い違わない。
キーの有無は`gethash`の第2返り値で判定するため、値NILとキー欠落を区別する。
closedなspecの未宣言キーは`:unknown-key`で、`maphash`の順序のまま報告する。
validation中に任意のキーを印字しない（利用者の`print-object`が通知・停止しうるため）。
`:unknown-key`はどのキーでも同じfailure shapeなので、順序が不定でもidentityは変わらない。

キーはkeywordに限らない。`field-definition`のkeyは任意のobjectで、宣言時のキー重複判定と
実行時の照合はどちらも`:test`を使う。既存の`field-spec`・`field-definition`をそのまま
土台にし、`keyed-field-spec`が`key-test`だけを加える。子IRの列挙は宣言順である。

構造検査は子specの述語より前に行う。フィールドの`:path`はキーを含み、
`:field-path`は宣言フィールドのキー列だけを持つ。したがってalist/hash-tableでも
Function Specのfailure identityがフィールド間の違反を区別できる。

`spec-data`は`:kind`・`:test`・`:closed`・`:fields`を返す。digestは`:test`を
含むため、同じフィールドでもalistとhash-table、`:test`の違いで異なる。
plistの`spec-data`とdigestは変更しない（`:test`句を持たないため）。

check-it backendはplistと同じく必須キーを常に生成し、任意キーを各drawで独立に選ぶ。
alistは`(KEY . VALUE)`を、hash-tableは宣言したtestのtableを生成する。
縮小は任意キーの削除と値の縮小を行い、必須キーと宣言したtestを保つ。
未対応の子specは`generator-unavailable`、空のspecや定数のみのspecの
縮小capabilityは`:none`。

フィールド間制約はplistと同じく既存の`and`・`satisfies`で表現する。
制約solverは導入せず、ANDは決定的な規則で生成元を一つ構築し、AND全体の
validatorによる有限予算のfilterで残りの連言を課す（§9.2、§73.4）。

---

# 9.4 フィールド付きobject spec（構造体・CLOS）

実装済みの記法：

```lisp
(defspec account-view
  (object-of account
    (:required (account-owner (object-of owner (:required (owner-id integer))))
               (account-balance integer))
    (:optional (account-note (nullable string)))))
```

`object-of`はクラス名（または構造体type名）のsymbolを1つ取り、続けて`:required`・
`:optional`句を取る。各entryは`(READER SPEC)`で、`READER`は値に適用する一引数関数を
名指すsymbolである。フィールドのkeyはreaderそのもので、`:path`・`:field-path`にも
reader名が入る。子IRの列挙は宣言順である。

値はまず宣言クラスのinstanceかどうかを検査し、違えば`:not-an-instance`を返す。
その後、各readerを値に適用して観測する。値がNILであることと、
`slot-value`が`unbound-slot`を通知するunbound slotは区別する。必須フィールドの
readerが`unbound-slot`を通知した場合は`:unbound-slot`、任意フィールドでは
「フィールド欠落」として扱う。readerが`unbound-slot`以外のconditionを通知した場合は
`:reader-errored`とし、`:condition-type`・`:condition-report`を持つ。`:condition-report`は
§21と同じ上限付きの表示で作り、表示自体が通知した場合はconditionの型名で代える。
conditionの表示は検査した値を含むことが多く、その値が循環していても、利用者の
`print-object`が通知・停止しても、検査は答えを返す。ただし
`undefined-function`（reader名の誤り）と`program-error`（引数個数の誤り）は
著者の誤りなので伝播させる。これは`predicate-spec`の扱いと同じ規則である。

`not`で否定した場合、`:reader-errored`だけでは不一致を確定できない。
必須フィールドの`:unbound-slot`や、別のフィールドで観測した値の型違反は、
読み取りエラーとは独立した不一致として扱う。任意フィールドの欠落は違反にならない。

`closed`は受理しない。readerで観測する限りクラスの未宣言slotは列挙できないため、
closednessは意味を持たない。宣言で`:closed`を書いた場合も、programmaticに
`:closed-p t`を渡した場合も`invalid-spec-form`とする。`:test`も受理しない（キー比較は
存在しない）。MOPによるslot列挙・initarg推論は行わない。

既存の`field-spec`・`field-definition`を土台にし、`object-spec`が`class-name`だけを
加える。readerの設計atorはsymbol（検証時に`fdefinition`で解決するので前方参照を許す）
または関数objectである。初期化・再初期化の変更前に、クラス名・reader設計ator・
readerの重複を検査する。

`spec-data`は`:kind`・`:class-name`・`:closed`・`:fields`を返す。digestは`:class`と
reader名を含むため、クラス・reader・requiredness・子specの違いで異なる。
expected descriptorは`:kind :object`・`:class`・`:fields`を持つ。

readerは観測だけを行い、instanceの構築方法は持たない。したがってcheck-it backendは
`object-of`の生成を`generator-unavailable`として拒否し、capabilityは
`:generation :unavailable`となる。instanceを生成したい場合は定義に
`(:generator NAME)`を付けて`defgenerator`で構築する。これが現時点で唯一の生成経路で、
constructorとinitargを知るのは著者だけだからである。

`defproperty` の引数が一つで、その引数specに `(:generator NAME)` を指定すると、
`defgenerator` の `:shrink` 節が引数値を受け取り、候補値を優先順に返す。
`defspec-function` の `:args-generator` は全引数リストを、`:fixture` の recipe は
recipe 値を縮小できる。複数引数の property、個別の `:args` 引数、field、collection の要素、
AND の連言に置いた custom generator の値は縮小中も固定される。
`backend-capabilities` は spec オブジェクトを単独の root とした場合の能力を返す。
property の引数構成に対応する能力は `property-data`、実行時の能力は `result-data` の
`:capabilities` で確認できる。

---

# 9.5 タグ付きunion（dispatch付きunion）

実装済みの記法：

```lisp
(defspec target-outcome-data
  (tagged-by :kind
    (:returned (plist (:required (:kind (member :returned)) (:values (list-of t)))
                      (:closed t)))
    (:signaled (plist (:required (:kind (member :signaled))
                                 (:condition-type t)
                                 (:condition-report (nullable string)))
                      (:closed t)))))
```

`tagged-by`はtag readerを1つ取り、続けて`(NAME SPEC)`のbranchを取る。
`NAME`は非NILのsymbolで、診断に返す分岐名であると同時に、readerが返したtagと
EQLで照合する値でもある。branch名とtag値がずれない。branch名は一意でなければならず、
branchは1つ以上必要である。SPECは通常のspec formで、子IRとして宣言順に並ぶ。

tag readerは、keywordなら値のplist entryを`getf`で読む。それ以外のsymbol/関数は
object readerと同じく一引数readerとして値に適用する。tagの読み取りに失敗した場合は
`:reader-errored`の`:tag-reader`に、そのkeywordまたは関数指定子を記録する。
`undefined-function`・`program-error`と`validation-depth-exceeded`は伝播させる。

keywordでの読み取りに失敗すれば、値が要求されたplistの形を満たさないと分かる。
従来どおり`(not (tagged-by :kind (:a t)))`は数値の42を受理する。
関数での読み取りに失敗した場合は、そのエラーだけでは`not`は成功しない。
tag readerが通知する`unbound-slot`も関数での読み取り失敗に含む。

意味論は「tagで分岐を選び、その分岐だけを検証する」である。tagがbranch名と一致すれば
そのbranchのSPECだけを検証し、返るエラーには`:branch NAME`を付ける。どのbranchにも
一致しなければ`:no-branch`とし、`:observed-tag`と`:known-tags`を持つ。`or`が
全branchのエラーを`:no-branch-matched`に並べるのに対し、tag付きunionは該当branchに
エラーを絞り、分岐名を機械可読に返す。表現力を増やすのではなく、`or`+`plist`で
書ける仕様を機械が扱いやすくする拡張である。unionが入れ子になっても、`:branch`は
最も内側の選択を保ち、`:branch-path`が囲むbranch名を外側から順に蓄積する
（fieldの`:field-path`と同じ規則）。

branch SPECは値全体を記述する。tagはunionが読み取るだけで注入しないため、
`:closed t`のplist branchでは`:kind`フィールドも宣言する。branch SPECがtagを
含まない場合、その値はunionの検証に失敗しうる（生成値も同じ）。

`spec-data`は`:tag-reader`と`:branches`（`(:name NAME :child-index INDEX)`）を返す。
digestはtag readerとbranch名の並びを含み、branch SPECは子IRとして覆われる。
expected descriptorは`:kind :tagged-union`・`:tag-reader`・`:branches`を持ち、
各branchが`:name`と子の`:expected`を持つ。

生成は全branchを`or-generator`で覆い、どのbranchも到達可能にする。加えて
`sample`は`:branch NAME`を受け取り、そのbranchだけを抽選する。
`tagged-union-branch`はbranch SPECを返し、`spec-data`と合わせてLLMが分岐を
選んで生成・検査できる。branch名が不正な場合は既知branchを添えて拒否する。

failure identityは`:branch`・`:branch-path`・`:known-tags`をspec由来のkeyとして保持し、
`:observed-tag`は入力由来なので保持しない。同じbranchの同じ違反は一致し、
別branchの違反やno-branchとは区別される。入れ子のunionでも内側のbranch選択が
`:branch`・`:branch-path`に残るため、内側の分岐違いは一致しない。

---

# 9.6 同種マップ spec

実装済みの記法：

```lisp
(defspec word-counts
  (hash-table-of string (range integer 0 *) :test equal :min-count 1))

(defspec headers
  (alist-of string (list-of string) :test equal :max-count 64))
```

`(hash-table-of K V &rest options)`と`(alist-of K V &rest options)`は、すべてのキーが
K、すべての値がVを満たすマップを表す。キーを宣言する§9.2・§9.3のフィールド付きspec
とは異なり、マップのキーはデータであって宣言されたフィールドではない。

optionsは`:test`（`eq`・`eql`・`equal`・`equalp`、省略時`eql`）、`:min-count`
（非負整数、省略時0）、`:max-count`（非負整数または`*`、省略時は無制限）である。
未知のoption、重複、奇数個のoptions、K・Vの欠落、`:min-count`が`:max-count`を超える
宣言は登録前に`invalid-spec-form`とする。直接構築したIRも同じ検査を受け、
`:test`は正規のkeywordとして保持する。

構造検査は子specより先に行い、§9.3と同じkindを使う（`:not-a-hash-table`、
`:wrong-key-test`、`:not-an-alist`、`:bad-association`、`:duplicate-key`、循環するキーの
`:cyclic-value`）。
構造不正なら1件だけ報告する。エントリ数の違反は`:too-few-entries`
（`:minimum-count`）・`:too-many-entries`（`:maximum-count`）で、どちらも
`:actual-count`を持つ。各エントリはまずキーをK、次に値をVで検査し、両方の違反を
報告する。`:path`はどちらも`(KEY . 親path)`である。キー違反か値違反かは
`:entry-path`が示し、マップの階層ごとに外側から`:key`または`:value`を並べる。
`:entry-path`はspec由来でfailure identityに含まれ、マップのキー自身は
`:field-path`にもidentityにも入らない。`alist-of`はlistの順、`hash-table-of`は
キー違反をすべて報告してから値違反を報告し、各群は`maphash`の順である。キーを印字して
並べ替えることはしない。異なるshapeで違反するエントリが複数あると、元のtableと縮小候補で
順序が入れ替わりうるが、その候補は別の失敗として捨てられ、別の失敗を縮小結果とする
ことはない。

`spec-data`は`:test`、既定値でないときの`:min-count`・`:max-count`、
`:key-child-index 0`・`:value-child-index 1`を返す。digestは`:test`とcount制約を含む。

check-it backendは、§9と同じく、エントリ数を
`[min-count, min(max-count, min-count + *list-size*)]`から引く。
`:max-count`が無制限なら上限は`min-count + *list-size*`である。例えば
`*list-size*`が20で`:min-count`が25なら、上限の指定がなければ25から45の範囲で抽選する。
Kがcustom generatorに分布を委ねていればその生成器から引く。そうでなく
有限domainを持てば（整数rangeまたは列挙可能）、宣言した`:test`で重複を除いた
domainから重複なしで抽選する。`alist-of`では`:test equal`・`:test equalp`で
構造検査が拒否する循環キーを比較前に除外する。残るdomainが`:min-count`未満なら
`generator-unavailable`とする。ただし`:test eq`では整数rangeと、数または文字を含む列挙domainを完全な
キー集合とみなさない（EQはEQLなコピーを区別する）ので、これらのキーは引き直す
経路で抽選する。それ以外はKの生成器から引き、`:test`で衝突するか`alist-of`の
構造検査がキーの循環を拒否したら引き直す。
キーの抽選中はcheck-itの`*size*`に求めるキー数の4倍を加えて広げ、値の生成には
周囲の`*size*`を使う。各枠の最初の抽選は
予算を消費せず、引き直しは1回ごとにgeneration requestの候補を1単位予約し、
重複または循環で拒否した引き直しを棄却として数える。`:min-count`を満たした後は、
8回続けてキーが拒否されるか予算が残っていなければ、予約せずに少ないエントリ数で確定する。
`:min-count`に届く前に予算が尽きれば`generation-budget-exhausted`となる。
`hash-table-of`は宣言したtestの新しいtable、`alist-of`は新しいlistを毎回返すが、
キーと値は子の生成器が返したオブジェクトであり、その独立性は生成器とfixtureの責務
である。対象関数が生成された`hash-table-of`の値を書き換えても、現在の反例の記録は
hash tableを同一性で保持するため検出しない（フィールド付き`hash-table`と同じ既存の
制約）。縮小はエントリ削除（`:min-count`まで）、値の縮小、引いたキーの縮小の順に行い、
子specに違反する候補、`:test`で衝突するキー、`alist-of`の構造検査が拒否する循環キーは採用しない。
check-itの文字列縮小器はcallbackへ文字のlistを渡すため、文字列のキーと値は
縮小されない（フィールド付きspecやlength制約付きコレクションの要素と同じ既存の
制約）。

反例artifactは、`alist-of`の値をキーと値がcodecで扱える型なら保存できる。
`hash-table-of`の値は`hash-table`と同じくcodecが扱わない。coverage schemaは
マップを`:unsupported-composite`として`:unexpanded`に記録する。宣言フィールドと
任意キーの混在は扱わない。`(and (hash-table ...) (hash-table-of ...))`で書けるのは、
固定フィールドの値も共通のK・V制約に従う場合に限る。

---

# 10. Generator生成

> **位置付け:** 一部実装。自動導出はbackendが対応するSpecに限る。

Specから可能な場合はgeneratorを自動導出する。

例：

```lisp
(defspec small-positive-integer
  (range integer 1 100))

```

↓

概念的に：

```lisp
(check-it:generator
  (integer 1 100))

```

## 自動生成可能なspec

初期段階では以下を対象とする。

```text
integer
integer range
character
string
member
or
list
tuple
simple structures

```

`integer`・`fixnum`・`rational`・`real`・`float`とその各形式、`character`・
`string`・`null`・`boolean`・`keyword`・`symbol`・`list`・`vector`に既定の型生成器がある。
`keyword`と`symbol`は固定の集合から選び、
`list`と`vector`は小さな整数を要素に持つ長さ0〜8の列を生成する。
`(type (integer lo hi))`と浮動小数点型の同形の区間指定も生成できる。`*`は無制限、
`(lo)`や`(hi)`はその端点を除外する。指定された浮動小数点形式に区間内の値がない場合は
`:empty-domain`とする。これらの区間はANDの数値foldにも反映する。
単独の`rational`と`real`は生成できる。複合型`(rational a b)`と`(real a b)`に
既定の生成器はない。実数区間は`(range real a b)`で指定し、有理数区間は
`(and (type rational) (range real a b))`で指定する。

`(range integer lo hi)`の端点が小数のときは、validationと同じく区間に含まれる整数を
生成する（下端は切り上げ、上端は切り捨てる）。例えば`(range integer 1/2 7/2)`は1・2・3を
生成する。片側が無制限の区間と、ANDの数値foldにも同じ規則を適用する。含まれる整数が無い
区間や、下端が上端を上回る区間は、何も受け付けないので`generator-unavailable`を通知する。

片側が無制限の区間（`(range integer 50 *)`、`(range real * -100)`など）は、有限の端点から
幅`r`以内の値を一様に引く。`S`を`max(|端点|, check-it:*size*)`とすると、4回に3回は`r`を
`S`・`2S`・`4S`・`8S`から等確率で選ぶ。残りの1回は大きい抽選で、`r`を2^1から2^14（16384）までの
2の累乗から等確率で選ぶ。このため端点が0に近くても、桁の大きい値を少しずつ引く。`8S`が
2^14以上の区間は、もともとそこまで届くので大きい抽選をしない。端点が0から遠くても値は端点
1つに潰れず、端点の大きさに比例して散らばる。0を含む区間は正負の両方を生成する。
端点のない`integer`・`fixnum`・`real`・`rational`・浮動小数点型は、`S`を`check-it:*size*`と
すると、4回に3回は0から`S`以内、残りの1回は同じ大きい抽選の幅以内の値を正負の両側から引く。
`S`が2^14以上なら大きい抽選をしない。
`rational`の分母は1から10に限り、分子だけを広げる。`fixnum`・`rational`・浮動小数点型
（`(type (single-float 100.0 *))`やANDの数値foldで得たものを含む）は、`check-it:*size*`の
代わりに固定値10を使い、その型で表せる範囲を超えない。
`check-it:*size*`は、同じ実行に含まれる両端が有限な整数区間や`:min-length`に合わせて広がる。
2^14は大きい抽選の幅の上限であり、生成値の上限ではない。値を確実に制限するには、その引数
自身に上限を書く。
2^14を超える値が必要な契約は、`(range integer 0 1000000)`のように上限を書く。両端が有限な
区間は全体から一様に引くため、小さい値は固定例で補う。
片側または両側が無制限の整数で見つかった反例は、区間内を0に向かう二分探索で縮小する。
失敗する領域が複数に分かれているときは、より小さい反例を飛び越すことがある。
両端が有限な実数の区間は、下端に
幅の`[0, 1)`倍を足して引く。有限な端点から正確な幅を求め、端点、幅または加算結果が
single-floatの範囲を超えうる場合はdouble-floatで生成する。幅の変換や有限な生成値の
計算で処理系が `floating-point-underflow` を通知した場合、その演算には正確な有理数を
用いる。生成値や縮小候補は比になることがある。double-floatの範囲を超える
有限の端点や幅は`:range-too-wide`の
`generator-unavailable`とする。`check-it:*size*`を引き上げるのは、両端が有限な
整数の区間だけである。片側が無制限の区間と実数の区間は引き上げないので、同じ実行の
他の引数が引く値の大きさを変えない。下端の負の無限大と上端の正の無限大は、有限値の
生成では無制限の端点`*`と同じに扱う。下端が正の無限大、または上端が負の無限大のとき、
整数区間は空である。実数区間がその無限大を含む場合は端点自身を生成する。下端が上端を
上回る区間は`:empty-domain`とする。UNIQUEの列挙では空の整数区間を要素数0として扱う。
実数区間は、無限大だけを受け付ける場合も含めてUNIQUEの列挙対象外である。

## ANDの生成元選択

`and`は決定的な規則で生成元を一つ構築する（§9.2、§73.4）。
型指定のないrangeも`real`を要求し、`(type nil)`は空の型を表す。入れ子や参照先を
foldするときにも両者を区別する。

- AND自身の`(:generator NAME)`があればそれを使い、新しいfilterは課さない。
- 競合する連言のcustom generator指定が一つだけなら、それを生成元とし、AND全体の
  validatorでfilterする。通常の生成元候補より優先する。
- 複数あれば`generator-unavailable`とする。AND全体へのgenerator指定が明示的な選択手段である。
- 無ければ対応する数値型・rangeのfoldを優先し、foldで尽くされない連言は有限予算の
  filterで課す。foldが完全ならfilterを省いてよい。
- 非数値型は構造化specの生成元選択を妨げない。例えば`(and (type list) (list-of integer))`は
  `list-of`を生成元とし、AND全体のvalidatorで`(type list)`も検査する。`list`・`vector`・
  `keyword`・`symbol`の既定の生成器は、他の生成元候補より後に試す。
- 適格な生成元が一つも構築できなければ`generator-unavailable`を通知する。構築時の
  未対応だけをskipし、malformed declaration・不正参照・任意の拡張エラーは伝播させる。
- 一度選んだ生成元は、棄却率や予算切れを理由に選び直さない。

生成器の構築は値を生成せず、custom generator本体・target・`satisfies`述語を実行しない。
述語や構造的制約を反映できない場合があるため、「生成可能」はANDのどの値も生成できることを
意味しない。capabilityの意味は§38.1のままである。

---

# 11. Custom generator

> **位置付け:** 実装済み（最小範囲）。以下の定義構文・関連付けは実装で確定した形である。
> `defgenerator`は空のlambda-listのみを受け付け、関連付けは`defspec`の`(:generator NAME)`節で行う。
> `defgenerator-for`は提供しない（下の二案のうち節を採用した）。生成値はspecに照らして再検証しない --
> specの外を引くgeneratorは、契約が拒む反例として見えるほうが、guardで隠すより正直である。

Domain objectについては自動生成できないケースが多い。

例えば、

```lisp
(defclass account ()
  ((balance ...)
   (currency ...)
   (state ...)))

```

だけでは、

```text
balance >= 0
supported currency only
verified account requires KYC

```

などは分からない。

そのため、

```lisp
(defgenerator account-generator ()
  ...)

```

を提供する。

Specへの関連付け：

```lisp
(defspec account-spec
  (instance-of account)
  (:generator account-generator))

```

または、

```lisp
(defgenerator-for account-spec
  ...)

```

とする。

---

# 12. Generator architecture

> **位置付け:** 一部実装。check-it backendとprotocolは存在する。他backendは将来構想。

Generator backendをSemantic IRから分離する。

Spec自身が`check-it` generatorを直接保持・生成することを必須としない。代わりに、backend-specificなgeneratorへcompileするprotocolを持つ。

概念protocol：

```lisp
(compile-generator backend spec &key context options)
(generate-value backend compiled-generator &key seed)
(run-generated-test backend property &key options)
```

`generator-for`は引数`:registry`（既定値は`*registry*`）で指定した登録先から、
最上位のspec、参照先、custom generatorを一貫して解決する。`:context`は有限の
plistとし、その浅いコピーの`:registry`を選択した登録先に設定して`compile-generator`に
渡す。呼び出し元のplistと、生成器本体から見える動的な`*registry*`は変更しない。

`run-generated-test`の`options`には非負整数の`:trials`を必ず指定する。
戻り値にも実際の生成試行数`:trials`が必須であり、status・観測・件数の整合性を検証する。
詳細なbackend outcome protocolは§14を参照する。

初期backend：

```text
CHECK-IT-BACKEND
```

将来的には、

```text
CUSTOM-EXHAUSTIVE-BACKEND
FUZZER-BACKEND
SMT-BACKEND
```

などを追加可能にする。

上位DSLおよびSemantic IRを `check-it` APIへ直接依存させない。特に `check-it` のinternal symbolを拡張する設計は避ける。

`check-it` は初期の実行backendとして採用し、random generationとshrinkingを委譲する。

Schemataにもschemaから`check-it` generatorを生成する先行例があるが、generator層は`check-it`内部APIへの密結合を含み、cl-specのbackend abstractionとは整合しない。そのためSchemataをgenerator基盤として直接利用しない。

# 13. Property execution

基本フロー：

```text
PROPERTY
   ↓
argument specs
   ↓
generator resolution
   ↓
check-it generator creation
   ↓
generated arguments
   ↓
property body
   ↓
PASS / FAIL / ERROR
   ↓
shrinking
   ↓
minimal counterexample

```

Property本体が、

```text
NIL

```

を返す場合をfailureとする。

想定外のエラーは成功に含めず、真偽値NILによる失敗と区別して記録する。
各試行は入力と結果を`trial-observation`として記録する。縮小候補についても同じ経路を使い、
NILによる失敗から例外への移動、および異なるcondition型への移動は拒否する。
通常のproperty本体の内部でどの式が偽になったかまでは判別しない。
warning・通常のsignal・期待するconditionまで一律に失敗とする意味ではない。
Function Specの必須error契約`:signals`は§17に従う。restartを含む拡張規則は未対応。

---

# 14. Property Result

> **位置付け:** 一部実装。構造化resultは存在する。概念クラス・JSONは現行schemaではない。

Property実行結果は単なるbooleanではなく構造化する。

```lisp
(defclass property-result ()
  ((status ...)
   (property ...)
   (trials ...)
   (seed ...)
   (profile ...)
   (counterexample ...)
   (shrunk-counterexample ...)
   (condition ...)
   (duration ...)
   (backend ...)))

```

`profile`は実際に選択したprofile名（例：`:normal`）を記録し、`trials`は実行済み試行数を記録する。
profile名だけでは数値の予算は固定されない。Propertyの`:trials`定義とbackend defaultも必要になる。
resultからのreplayは保存されたseedを使い、profileとoptionsを省略すると元の値を引き継ぐ。
statelessなPropertyの試行予算は選択したprofileと現在の定義から解決する（§15・§72.3）。

現在の`property-result`はstatus、property、trials、seed、profile、counterexample、
shrunk-counterexample、condition、elapsedを公開readerで提供する。
`:trials`は構築時の必須引数であり、非負整数を指定する。欠落を0と推測しない。
追加のreaderは次の通りで、Function Specの結果にも共通する。

- `property-result-failure-evidence`：最初に失敗した試行の観測。
- `property-result-shrunk-evidence`：採用された縮小候補の観測。無ければNIL。
- `property-result-shrunk-outcome`：失敗時は`:used`、`:none`、`:different-failure`。
- `property-result-failure-reason`、`property-result-failure-signature`、
  `property-result-explanation`：採用した観測の理由・署名・戻り値specの説明。
- `property-result-rejected`：生成試行のうち前提条件により棄却された件数。
- `property-result-entity-kind`：`:property`または`:function-spec`。

`trial-observation-*`のreaderからarguments、status、reason、signature、explanation、
condition、condition-report、value、arguments-mutated-pを取得できる。argumentsは
呼び出し前の入力、valueはその呼び出しの返り値である。conditionは実際の条件オブジェクトを
保持し、condition-reportは観測時点の表示文字列を保持する。表示処理が失敗しても証拠は失わない。
引数なしの失敗ではcounterexampleがNILでもfailure-evidenceは存在する。
statusの定義上の候補は`:passed`、`:failed`、`:error`、`:skipped`、`:pending`。
すべての候補を現在のbackendが返すとは限らない。§47のfailure categoryとは別の軸である。

概念的JSON：

```json
{
  "property": "MY.APP::TRANSFER-PRESERVES-TOTAL",
  "status": "failed",
  "kind": "invariant",
  "trials": 347,
  "seed": 18372918,
  "counterexample": {
    "balance": 1,
    "amount": 1
  },
  "minimal_counterexample": {
    "balance": 0,
    "amount": 1
  }
}

```

これはLLM利用に極めて重要である。

## Backend outcome protocol（実装済み）

`run-generated-test`はPROPERTY-RESULTオブジェクトではなく、次のplistを返す。
呼び出し時のoptionsにも`:trials`（非負整数の予算）が必須である。

```lisp
(:status :failed :trials 1 :rejected 0
 :failure <trial-observation>
 :shrunk-failure <trial-observation-or-nil>
 :shrunk-outcome :used)
```

`:status`と実際の生成件数`:trials`は常に必須。件数は予算以下で、`:passed`は予算全体を
消費した場合だけ返す。`:rejected`の省略値は0であり、縮小中の棄却を数えない。
`:failed`・`:error`には元の`:failure`と`:shrunk-outcome`が必須である。
`:used`の場合だけ`:shrunk-failure`を持ち、入力が元と異なり失敗署名が一致することを要求する。
statusとconditionは採用された観測を指す。失敗のない応答にfailureを付けてはならない。
欠落・矛盾した応答は`invalid-backend-result`として拒否する。旧形式のbackendはこのprotocolへ
移行する必要がある。`observe-trial`で評価し、返った観測をそのまま保存するのが基本経路となる。
失敗の観測は同じ`run-generated-test`呼び出し内で、対象propertyを評価して得たものに限る。
別実行からの流用や直接構築した観測は拒否する。この検証はbackendとのprotocol検証であり、
任意のLispコードを実行できるbackendに対するセキュリティ境界ではない。
生成0件、または全件棄却だった実行はrunnerが`:skipped`にする。

---

# 15. Reproducibility

すべてのtest runはseedを記録する。

API：

```lisp
(run-property
 'foo
 :seed 18372918)

```

または、

```lisp
(replay-property
 'foo
 result)

```

を提供する。

LLMが失敗を再現可能であることを必須条件とする。ただしseedだけで任意の環境・状態を再現する
とは保証しない。現在の整数seed対応はSBCLに限定され、未対応実装では`unsupported-seed`となる。

現在の`replay-property`は生成から再実行するAPIである。resultを渡すとseed・profile・optionsを
再利用する。statelessな再実行では明示した値を優先し、`:profile nil`は`:normal`を、
`:options nil`は空のオプションを指定する。fixture付きの再実行では設定変更をsetup前に
`:run-options-mismatch`で拒否する。resultはその実行全体を表すため、
別のproperty・contractのresultは`invalid-argument`（argument `:seed`、`invalid-argument-reason`に
どの定義のresultか）で拒否する。乱数列を意図して借りる場合は整数seedを渡す。
同じコード、Spec/Property、generator、profile定義、backend、Lisp実装、初期状態を前提とする。

保存した反例を修正後の実装へ直接入力する「反例の再検査」は、生成列のreplayとは別の操作である。
反例は`make-counterexample-artifact`で保存でき、`recheck-counterexample`は
statelessな引数またはfixture recipeを使って一回検査する。
詳細な再現情報と不一致時の扱いは§72.3を参照する。

---

# 16. Shrinking

shrinkingは `check-it` を利用する。

`check-it` は整数・list・composite generator等について反例の縮小を行う。mapped/chained generatorには制約があり、特に生成値に対する破壊的変更はshrinkingを壊す可能性があるため注意が必要である。

フレームワーク側ではpropertyに、

```lisp
(:shrink t)

```

または、

```lisp
(:shrink nil)

```

を指定可能にする。

実行前のcons・配列（文字列を含む）はコピーして証拠として保持する。対象には生成された
オブジェクト自体を渡し、EQなどの同一性に依存する挙動を変更しない。入力の破壊的変更を
検出した場合はarguments-mutated-pを記録し、変更されたgenerator cacheから縮小を続けない。
任意のCLOSオブジェクトや外部状態のcheckpointは提供しない。
コピーと構造比較は明示的な作業リストを使い、長いリストの長さに比例した制御スタックを使わない。
観測の実行元は実行ごとのidentity tokenで検証し、実行中の全観測を保持する表は持たない。

縮小候補はtargetを呼ぶ前に各引数specで検証する。guardが拒否する値や、文字列generatorの
内部表現である文字リストなど、引数domain外の値を反例として採用しない。
縮小中は元の試行の失敗署名と比較し、一致した候補だけを受理する。shrinkerが最後に返す値が
callbackへ渡した値と異なる場合があるため、最終返り値だけを証拠にはしない。
`:used`は実際に評価して受理した候補があることを表す。候補の入力変更やshrinker内部のerrorで
探索を停止しても、それ以前に採用した観測は保持する。`:different-failure`は異なる失敗や
identity不明、縮小時のerrorにより一致を確認できず、採用した縮小がないことを表す。
`:none`は縮小無効・引数なし・入力変更による停止・domain内の候補なしなどで、
観測済みの縮小を採用していないことを表す。
候補の試行と分類は一度の実行で行うが、通常のshrinking自体は対象を複数回呼ぶ。

本書の「最小反例」は、backendが探索して得た縮小済み反例を指す。
大域的な最小性を保証しない。縮小の完了・予算切れ・中断を区別し、元の失敗理由を保持する
要件は§72.4に定める。概念JSONの`minimal_counterexample`もこの意味で読む。

## 16.1 縮小レポート

新規の生成 run の `property-result-shrink-report` と `result-data` の
`:shrink-report` は、未収集なら `:not-collected`、収集済みなら必須キー
`:candidates`、`:budget`、`:termination` と省略可能な `:timed-out-candidates`
からなる plist を返す。
各キーは高々1回現れる。候補数と期限切れ候補数は非負整数で、後者は候補数以下とする。
`:budget` は0〜100000の整数または `:unbounded`。整数予算の場合、候補数は予算以下とする。
`:termination` は keyword で、backend 固有の値も使える。
`:budget-exhausted` は整数予算の場合に限り有効である。

check-it は custom・fixture の縮小と、探索を開始しなかった理由
（`:disabled`、`:no-shrinker`、`:not-a-target-failure`、
`:state-restoration-unavailable` など）を示す候補数0のレポートに整数予算を記録する。
fixture を使わない組み込み縮小の探索では `:trial-timeout` が指定された場合に限り
収集し、予算を `:unbounded` とする。全体の `:timeout` だけを指定した場合も含め、
`:trial-timeout` を指定しない組み込み縮小の探索では `:not-collected` を返す。

`:trial-timeout` を指定して探索した場合、試行期限により棄却して探索を続行できる候補を
`:timed-out-candidates` に記録する。該当候補が0件でもキーを含める。
探索を開始しなかった場合と `:trial-timeout` を指定しない探索ではこのキーを省く。
キーの欠落は期限切れ候補数の未計測を表す。

check-it では `:candidates` を通常試行数 `:trials` と別に数える。

- custom 縮小は評価対象とした候補を数え、重複や引数 schema、precondition による棄却も
  含める。探索が候補リストを proper list 構造と残予算の検査で拒否した場合は、残予算内で
  調べた候補数を加える。fixture の recipe shrinker を使うときは、check-it が返された
  recipe のリストを先に proper list 構造と当初の予算全体に照らして検査する。この段階で
  拒否すると候補数を増やさず `:shrinker-error` で停止する。通過したリストは残予算の
  検査に進む。
- 組み込み縮小は backend が入力全体の検査を始めた候補を数える。検査で target を呼ぶ前に
  拒否した候補も含める。検査開始前でも、試行期限で棄却して探索を続行できる候補は
  1件加える。generator 内部の prefilter による期限内の棄却は数えない。
  fixture の組み込み縮小は整数予算に達した時点で次の候補を数えずに停止する。

fixture の recipe が組み込みの tuple 縮小を使う場合、後の要素を縮小した後に
前の要素を再検討できる。探索全体で候補予算と run の期限を共有する。
同じ失敗を再現した新しい recipe から次の一巡を始める。
開始時の recipe に戻るか、以前に探索を始めた recipe に達したら再検討を終える。

反例 artifact は保存可能なレポートを同名の metadata に残す。新規の backend outcome なら
拒否される組み合わせでも、artifact に保存済みであれば履歴としてそのまま投影する。
旧 record にキーがない場合は `:not-collected` として投影する。

---

# 17. Function Spec

> **位置付け:** 実装済み（最小範囲）。必須・optional引数と主返り値を検査する。
> 対応範囲は§73.1のD1として確定した。

関数仕様は少なくとも、

```text
arguments
return value
relation between args and return
signals

```

を記述できるものとする。

D1（対応範囲）の決定：

| 項目 | MVPの扱い |
|---|---|
| lambda list | 必須引数と`&optional`・`&key`・`&rest`を受け付ける。その他のlambda-list keywordは拒否する。単独で書かれた場合だけでなく、`(&optional integer)`のように引数名の位置に現れた場合も拒否する |
| 引数名 | 束縛可能なsymbolのみ。定数（`t`、`pi`等）と、`:post`が戻り値に使う`RESULT`と同じsymbolは拒否する。述語はこれらの名前を並べたlambdaにコンパイルされるため |
| clauseの形 | 真リストのみ。`(:pre . y)`は`(and . y)`へ展開され、formですらなくなる |
| 多値 | `(:returns (values SPEC...))`で固定個数と各値を検査する。通常の`:returns SPEC`は主返り値のみ（0値ならNIL）。`:post-values (NAME...)`で各値を明示束縛する |
| `(:returns nil)` | 拒否する。型指定子`nil`は要素を持たない型なので、この契約は`nil`を含むあらゆる戻り値を違反として報告する。意図した型は`null`である |
| pre/postの評価順 | `:pre`は呼び出し前、引数のみを見る。`:post`は`:returns`の検査を通過したあと、引数と`result`を見る |
| 全引数generator | `(:args-generator NAME)`で登録済み`defgenerator`を指定可能。引数順のproper listを一回で生成し、個数と各specを検証した後に`:pre`を適用する |
| `result`の束縛 | 契約のpackageで`RESULT`が指すsymbolを主返り値に束縛する。`:post`と`:post-values`では、局所マクロやsymbol macroの展開で導入された変数参照も対象とする。別のpackageの同名変数を参照する場合や、引数名との衝突で区別できない場合は拒否する。`:pre`と`:capture`では、引数名を除き、記述した式に戻り値の名前が直接現れるかを検査する。マクロ展開で初めて現れる参照はこの検査の対象外である |
| 実行前の可変値の参照 | pre-stateを参照するDSLは未提供。観測には実行前のcons・配列のコピーを保存するが、任意の状態の復元は行わない |
| signals | `(:signals SPEC)`で、targetから外へ送出されるerrorがSPECを満たすことを要求する。正常復帰は失敗。`:returns`・`:post`とは併用不可 |
| 節の重複 | 拒否する |

対応しない形式は黙って無視せず、`invalid-function-spec-form`を送出して拒否する。
契約の一部だけを受理すると、検査していない主張について検証済みの結果を
報告することになる。この拒否はマクロ展開時に行われ、登録には到達しない。

同じ理由から、`function-spec`オブジェクト自体にも不変条件を課す。クラスと
`register-function-spec`は公開されているため、DSLを経由せずに契約を組み立てられる。

- clauseのformとコンパイル済み述語は、両方あるか両方ないかのいずれかである。
  formだけでは実行できない（§60が実行時`eval`を禁じている以上、formから述語は
  復元できない）ため、checkerは主張を無視したまま`:passed`を報告する。
  述語だけの場合は同じ失敗の裏返しで、述語は実行されるので入力は棄却され
  結果は判定されるのに、`function-spec-data`はその節が無いと報告する。
- 引数の名前は一意である。§14の反例は`{name value}`のplistであり、同じ名前を
  2度束縛したものはplistではない。`getf`は最初の値だけを返し、2つ目は
  復元できないので、失敗に対して報告された反例でその失敗を再現できない。
- 引数と戻り値のspec designatorは拒否せず正規化する。述語と違い
  `normalize-spec-form`で復元でき、正規化済みのspecはそのまま返るので、
  DSLの出力は素通りする。
- `:argument-generator`はgenerator名のsymbolまたは`nil`。`nil`は独立生成を表す。
  generatorの登録は実行時のregistryで解決し、前方定義を許す。
  `function-spec-argument-generator`はその名前を返し、`function-spec-argument-schema`は
  現在の引数specとgenerator名からtuple specを導出する。schemaは保存しないため、
  `reinitialize-instance`後にも古い引数宣言を使い続けない。

これらは`shared-initialize`で検査する。`make-instance`だけがslotを埋める
標準の経路ではなく、`reinitialize-instance`と`change-class`も同じslotに届く。
`initialize-instance`だけを覆う検査は、後者が拒否対象の状態をそのまま
書き戻すのを許してしまう。

例：

```lisp
(defspec-function ranged-random
  (:args
   (start integer)
   (end integer))

  (:pre
   (< start end))

  (:returns integer)

  (:post
   (and (>= result start)
        (< result end))))

```

Clojure specの `fdef` がargs、return、args/return間の関係を仕様として扱い、その仕様からgenerative testingを行う設計を参考にする。

---

## 17.1 必須expected-condition契約

`(:signals SPEC)`は一つの非NIL specを取り、targetから外へ送出されるerror conditionを
既存DSLで検査する。例えば`(:signals (and (type spec-violation) (satisfies detailed-error-p)))`。
ユーザー定義condition型は`type`または`instance-of`で明示し、裸のsymbolは登録specへの参照となる。
conditionのslot検査には名前付きの`satisfies`述語を用いる。

- `:pre`が入力を拒否した場合はtargetを呼ばず、従来どおりrejectedとして扱う。
- 期待specを満たすerrorなら試行成功。成功を失敗conditionとして保存しない。
- 正常復帰は`:failed / :missing-condition`。explanationには`:expected`を保存する。
- 不一致のerrorは`:error / :condition-spec`。実際のconditionと`explain-data`を保存する。
- `program-error`・`undefined-function`とそのsubclassは、`:signals`の有無や内容に
  関わらず`:error / :condition`として保持する。明示的にその型を指定しても成功にしない。
  不正な引数個数や存在しない関数の呼び出しを、広い期待specで検証済みにしないためである。
- `:signals`が無い契約でのその他のtarget errorも従来どおり`:error / :condition`。
- warning・非errorのsignalは通常のCLの動作を保ち、この契約を満たさない。
  target内部で処理されて外へ出ないerrorも対象外。
- specの解決・検査はtarget捕捉境界の外で行う。通常のvalidationと同様に、
  `not`は述語がNILを返した場合には成功する。述語やreader関数のエラー
  （`:predicate-errored`・`:reader-errored`）だけが不一致の根拠なら、否定を重ねても
  診断を保持し、元のtargetのconditionとともに`:error / :condition-spec`として報告する。
  コレクションの別の要素、必須キーの欠落、keywordによるplistの読み取り失敗（§9.5）
  などで独立に不一致が確定すれば、否定は成功する。`or`の否定には、すべての枝で
  独立に不一致が確定する必要がある。`:cyclic-value`の診断がある場合は否定でも拒否する。
  この規則は`:either`内の`:signals`にも適用する。未定義の述語・readerや引数個数の誤りは
  従来どおり伝播し、期待errorとして成功扱いしない。

`:returns`と`:post`（空節も含む）との併用、重複、空の`:signals`、明示NILは
`invalid-function-spec-form`で拒否する。`function-spec`の`:signal-spec`は正規化して保持し、
`function-spec-signal-spec`で読み出す。直接構築・再初期化でもreturn/postとの排他を検査し、
拒否した再初期化は元の状態へ戻す。`:signal-spec nil`は通常の返り値契約を表す。

`function-spec-data`は`:signals`にspec-dataまたはNILを投影する。
宣言digestは期待specと登録された参照先を含む。縮小では、正常復帰による欠落、
condition不一致、従来の返り値違反を別の失敗として扱う。不一致同士でもcondition型と
入力値由来の部分を除いたexplanation形状が一致する場合だけ縮小を採用する。

runtime instrumentationはこの契約に未対応。`instrument-function`は
`unsupported-instrumentation-target`（reason `:expected-condition-contract`）で拒否し、
fdefinitionを変更しない。capabilityのinstrumentationは`:unavailable`となる。
`:input`のみ・空scopeでも同じ制限を適用する。既存wrapperの契約を`:signals`へ変更した場合は
明示的に`uninstrument-function`で解除する。再初期化は捕捉済みの検査を変更せず、
拒否された再インストールも既存wrapperを保持する（§20のlifecycleと同じ）。

statusは正常復帰かerror outcomeかを区別する。契約不一致と契約自身の異常の区別には
`failure-reason`（`:condition-spec`と`:contract-error`）を使う。
欠落時の`:expected`ではAND・OR・NULLABLEも子specのdescriptorを保持する。

## 17.2 名前付きケース（入力条件ごとの期待outcome）

> **位置付け:** 実装済み。`defspec-function`の`:cases`と
> `function-check-result-case-report`として提供する。

共通`:pre`は契約が対象とする入力領域を限定する。ケース条件は、その領域内で
**要求する振る舞い**を選ぶ。`tagged-by`が値のタグでデータspecを選ぶのとは別の機能である。

```text
CASE      := (KEYWORD [DOCSTRING] (:when FORM) OUTCOME)
OUTCOME   := (:returns SPEC) [(:post FORM ...) | (:post-values (NAME ...) FORM ...)]
           | (:signals SPEC)
           | (:either (:returns SPEC) [POST] (:signals SPEC))
POST      := (:post FORM ...) | (:post-values (NAME ...) FORM ...)
```

- `:cases`は一つだけ、少なくとも一つのケースを含む。
- ケース名はkeywordで、同一契約内で一意。ケース名の直後に任意のdocstringを一つ置ける。
- 各ケースは`:when`を一つだけ持ち、formを一つ取る。`t`と`nil`は通常のformであり、
  `t`を暗黙の`:else`として扱わない。
- 各ケースは`:returns`・`:signals`・`:either`のいずれか一つを必須とする。`:returns`ケースでは
  既存の`:post`／`:post-values`を利用できるが、両者の排他性は契約レベルと同じく
  ケース内でも適用し、`:post-values`は固定`(values ...)`戻り値とpost述語を要求する。
  節の順序が2つの述語のどちらを残すかを決めることはない。`:signals`ケースでは
  初版は両者を許可せず、この判定は本体の真偽ではなく**節の出現**で行う。空の
  `(:post)`も書かれた節として拒否し、順序を入れ替えても結論は変わらない。
- `:either`は、文書が「返す」か「errorにする」かを決めていない入力に使う。`:returns`と
  `:signals`を順不同で一つずつ必須とし、返り値への`:post`か`:post-values`を任意で一つ含む。
  内側の各節の規則はケース直下と同じ。`:either`の横に`:returns`／`:signals`／`:post`／
  `:post-values`を書くことと、`:either`を契約レベルに書くことは拒否する。`:returns`と
  `:signals`をケース直下に並べる形も従来どおり拒否する。対象の呼び出しは一度だけで、
  値を返せば`:returns`と事後条件、errorなら`:signals`で判定する。`program-error`と
  `undefined-function`は常に`:condition`失敗である。検査が報告したerrorを許すために使わない。
- `:args`・`:args-generator`・共通`:pre`はトップレベルに置く。ケースごとの`:args`・
  `:args-generator`・`:pre`・入れ子の`:cases`・`:else`・優先順位は初版では追加しない。
- `:cases`とトップレベルの`:returns`／`:signals`／`:post`／`:post-values`は併用できない。
  共通outcomeの継承・上書きは導入しない。
- 未知の節、重複節、重複名、不正な形は登録前に`invalid-function-spec-form`で拒否する。

テスト側の固定例は `(check-function-with-examples designator examples &key trials seed options registry)`
で実行する。各行は `(宣言済みケース名 生の引数リスト)`。表を検査した後、各行を順に一度ずつ
`check-call` で判定する。指定されたケースを選択し、その outcome が通った場合に行は合格する。
ケース違いは `:case-mismatch` として失敗し、後続の行と通常の `check-function` 生成試行も実行する。
結果の `:examples` と `:example-count` は固定例、`:generated` と `:generated-trials` は
通常の検査結果と実際の生成試行数を表す。fixture のある契約でも固定例は呼出側の生の引数を使い、
生成側が recipe と hook を扱う。

選択は**exclusive**（ちょうど一つ一致）である。通常の一試行は
引数束縛 → 共通`:pre` → `:capture`（宣言があれば）→ ケース条件 →
一致件数の確定 → 対象の一度だけの呼び出し → 確定ケースのoutcomeでの判定、の順に進む。
ケース条件は宣言順に評価する。真の条件があっても次の条件を評価し、条件がerrorを
送出した時点で選択を中断する。
`:when`は引数・captureと通常のLisp束縛を参照できる。呼び出し後の`RESULT`と明示的な
返り値束縛への参照は、シンボルの同一性で判定して拒否する。先頭引数の所属packageで
`RESULT`が解決できないガードでは、宣言元のpackageで同名のシンボルを探す。省略引数の扱いと
suppliednessは既存call-layoutに従い、対象のデフォルト式を選択のために評価しない。
条件は一試行につき一度だけ評価し、診断やreportのために再評価せず、対象実行後に
選択し直さない。

一致ゼロ・複数一致・`:when`の評価中のerrorは、対象の失敗ではなく**契約側のケース選択
エラー**である。この場合、対象は呼ばれず、`:rejected`にも数えない。

| 項目 | 値 |
|---|---|
| status | `:error` |
| failure-reason | `:contract-error` |
| failure-phase | `:case-selection` |
| condition | `case-selection-error`（kind `:no-matching-case`／`:ambiguous-case`／`:case-guard-error`） |
| signature | `(:case-selection KIND)`、guard errorは`(:case-selection :case-guard-error NAME)` |
| explanation | `(:kind :case-selection-error :case-error KIND :function NAME :cases (...) :case NAME :condition-type T :condition-report S)` |

`:when`が`spec-violation`を送出した場合も初版は`:case-guard-error`とする。共通`:pre`が
`spec-violation`を棄却として扱う規則は`:pre`だけのものである。ケース選択エラーは
shrinkせず、対象のcounterexample artifactとして保存しない。

`failure-phase`は**フレームワークが発生段階を記録**して決める。conditionの型から
推測しない。選択そのものが失敗した試行だけが`:case-selection`を記録し、対象を呼んだ
観測はすべて`nil`である。したがって、対象自身が公開condition`case-selection-error`を
送出した場合も通常の対象失敗として扱い、shrinkとartifact保存を妨げない。

選択後の判定は既存のFunction Specと同じ規則で、確定ケースの`:returns`／`:signals`／
`:post`／`:post-values`に対して行う。ケースを通すために既存の判定を緩和しない。
期待errorが要求どおり送出された試行は、そのケースの`:passed`へ数える。
選択後に判定側（ケースのpost述語やoutcome specの述語）がerrorを送出した場合も
`:contract-error`のままとし、確定ケース名・捕捉済みの対象outcome・ケースで包んだ
失敗同一性`(:case NAME :contract-error TYPE)`・そのケースの`:error`件数を保持する。
これは対象が呼ばれた試行であり、`:never-called`へ現れない。

選択されたケース名は試行の証拠（`trial-observation-case`）に記録し、失敗の同一性へ含める:

```text
(:case NAME . 既存のsignature)
```

`failure-identities-match-p`はケース名を比較したうえで、内側に既存の比較規則を適用する。
ケース名が異なる失敗は、同じ戻り値違反・同じcondition型でも同じ失敗として扱わない。
ケースを持たない既存契約のsignatureは変更しない。

`check-function`の結果と`result-data`は`:case-report`を持つ
（公開reader `function-check-result-case-report`）:

```text
(:selection :exclusive :unit :normal-trials
 :declared-cases (NAME ...)
 :cases ((:name NAME :documentation S
          :called N :passed N :failed N :error N) ...)
 :case-selection-errors N
 :never-called (NAME ...))
```

集計対象は通常試行だけであり、shrink中の呼び出しや共通`:pre`で棄却した入力は
加算しない。ケース選択エラーはどのケースの`:called`も増やさない。選択後に判定側が
errorを送出した試行は、対象を呼んだそのケースの`:error`へ数える。reportは実際の試行から
集計し、そのために条件や対象を再実行しない。カウンタは一runのコンテキストが所有し、
登録定義やグローバル表へ保存しない。対象呼出件数は各ケースの`:called`の合計である。
`trials - rejected`には、`:capture`の失敗など、ケース選択前にエラーとなった試行も含む。

計測への参加は最初のobservationより前に確定する。計測対応backendは最初のdrawの前に
計測開始を宣言するため、試行0件や最初の入力生成での予算枯渇でも「既知のゼロ」を
計測済みとして報告し、生成枯渇は別report（`:failure-phase :generation`）で示す。
計測を開始せず観測も記録しなかったbackendだけが`:not-collected`を返す。手動で
組み立てた結果も同じ扱いである。

`function-spec-data`はケースを持つ契約について、順序付き`:cases`と
`:case-selection :exclusive`を返す（ケースを持たない契約はこれらのキーを省く）。
`definition-digest`はケース名・順序・条件・outcome・事後条件と、登録されたspec／
generator依存を反映する。ケースを持たない既存定義のdigestは変更しない。
引数や外部状態に依存する任意のコードの同一性までは保証しない。

`function-case`にも契約と同じ不変条件を課す。`:when-forms`と`:when-function`、
`:postconditions`と`:postcondition-function`は同時に更新し、`:post-value-variables`の
変更は新しいpost formsと述語を要求する。DSLとprogrammatic constructionで同一の規則を
適用し、拒否された再初期化は対象slotを巻き戻す。

ケース付き契約のruntime instrumentationは初版では未対応である。capabilityは
`:unavailable`を返し、install／refreshはfdefinitionを変更する前に
`unsupported-instrumentation-target`（reason `:named-cases-unsupported`）で拒否する。
ケースを無視して引数だけ検査するwrapperは作らない。ケースを持たない既存の
instrumentationは変更しない。

初版の非対象: ケースごとのgenerator合成・`:when`を満たすまでの再試行ループ・
ケース別scheduler・`check-function`のケース指定option・到達性の自動判定・
ケース別最低試行数やcoverage不足による自動失敗・ケース選択エラーのshrinking・
`old`（旧値の自動束縛。`:capture`は§17.3で追加する）・期待error後の状態に対する
事後条件・fixture／resetプロトコル・
状態機械PBT・並行性検証・CLOSメソッド契約の合成・mutation検出・一般的な制約solver・
新しいMCP tool。ケース条件も検証述語やreaderと同じく非破壊でなければならず、
cl-specはその違反を検出も復元もしない。

## 17.3 明示的な事前観測と終了後の状態制約

> **位置付け:** 実装済み。`defspec-function`の`:capture`と`:state-post`、
> `function-spec-data`の`:capture`／`:state-post`、`trial-observation-state`と
> `result-data`の`:state`として提供する。

目的は、返り値や期待エラーだけでなく、業務操作が状態を要求どおりに更新したかを
一つのFunction Specで記述・検査することである。これは状態の**観測**であり、
**復元**ではない。事前値と事後値が等しいことは実行途中に一度も変更されなかった
ことの証明ではなく、中間状態・並行実行・クラッシュ時の原子性・外部I/Oの非発生を
保証しない。

検証する処理と検証対象を区別する。対象関数は業務上必要な状態変更を行ってよいが、
capture式・case guard・post述語・state-post述語・readerは、入力およびそこから
到達可能な可変オブジェクトを変更してはならない。cl-specはその非破壊性への違反を
検出・復元しない。この契約を理由にmutation検出器を再導入しない。

### 構文

```text
CLAUSE    := (:args ...) | (:args-generator NAME) | (:pre FORM ...)
           | (:capture (NAME FORM) ...)
           | (:returns SPEC) | (:signals SPEC) | (:post FORM ...)
           | (:post-values (NAME ...) FORM ...)
           | (:state-post FORM ...) | (:cases CASE ...)
CASE      := (KEYWORD [DOCSTRING] (:when FORM) OUTCOME)
OUTCOME   := (:returns SPEC) [(:post ...) | (:post-values ...)] [(:state-post ...)]
           | (:signals SPEC) [(:state-post ...)]
```

`:capture`と`:state-post`は新しい節である。以前は未知の節として拒否していたため、
既存契約の意味を暗黙に変えない。

### `:capture`の宣言規則

- Function Specのトップレベルに一つだけ指定できる。省略できる。
- 一つ以上の`(NAME FORM)`という正確な2要素の束縛を受け取る。
- `NAME`は束縛可能なsymbolとする。constant、keyword、lambda-list keyword
  （名前が`&`で始まるsymbol）を許可せず、束縛間で一意でなければならない。
- `NAME`は引数名・supplied-p変数・明示的な`:post-values`名・`RESULT`と衝突しては
  ならない。
- `FORM`は引数と、それより前に宣言したcapture値を参照できる。`RESULT`と、
  それより後に宣言したcapture値を参照してはならない。これは対象を絞った拒否で
  あり、任意のLispコードの完全な自由変数解析器ではない。
- case内の`:capture`、入れ子capture、無名の自動観測は追加しない。

captureは対象関数への引数ではない。argument schema、generator、対象へ渡す実引数の
個数・順序・identityを変更しない。対象のデフォルト式をcaptureやcase選択のために
実行しない。マクロ展開・コンパイル・名前解決は既存方式を再利用し、実行時eval・
動的interning・文字列置換で束縛を作らない。

### `:state-post`の宣言規則

- ケースなし契約ではトップレベルに一つ、ケース付き契約では各caseの中に一つだけ
  指定できる。一つの位置に一節だけ、一つ以上の通常のLisp formを受け取る。
- case付き契約とトップレベルの`:state-post`は併用できない。共通state-postの
  継承・上書き・合成は導入しない。
- `:returns`ケースにも`:signals`ケースにも指定でき、ケースなしの通常返却契約・
  期待エラー契約でも利用できる。captureがなくても終了後の状態だけを検査できる。
- `:state-post`は`:signals`と既存`:post`／`:post-values`の併用禁止を緩和しない。
  既存の排他性と多値規則を維持する。
- 空の節、重複節、禁止された位置は登録前に`invalid-function-spec-form`で拒否する。
  節の出現と、その本体が空かどうかを混同しない。

### 変数の利用範囲

| 位置 | 参照できるもの |
|---|---|
| 共通`:pre` | 引数のみ（captureより前に実行する） |
| capture式i | 引数と、完了済みのcapture値0..i-1 |
| case`:when` | 引数と、完了済みのcapture値 |
| 既存`:post`／`:post-values` | 返り値束縛・引数・capture値 |
| `:state-post` | 引数とcapture値 |

初版の`:state-post`へ、暗黙の`RESULT`・condition・raw outcomeの束縛は追加しない。
返り値との関係は既存の`:post`で記述する。引数のoptional／key／rest／suppliednessは
既存call-layoutに従う。

### 事前観測の評価と値の意味

captureは共通`:pre`が許可した後、ケース選択より前に実行する。各式を宣言順に一度
だけ評価し、前のcapture変数を後の式から参照できる`let*`相当の意味とする。各式の
主値一つを束縛し、主値がNILであることと未評価を区別する。多値の全収集を暗黙に
行わない。capture取得・ケース選択・対象実行・終了後検査は同じ試行に属し、capture
値を次の試行や別runへ持ち越さない。失敗の説明を作るためにcapture式を再実行しない。
共通`:pre`が拒否した場合、captureもcase guardも対象も実行しない。

capture変数が保持するのは式が返した値である。呼び出し前のオブジェクト全体を
自動的に複製する機能ではない。`(:capture (before account))`はaccountの変更前内容の
保存にはならない。必要な範囲を`copy-seq`等で分離するのは作者の契約であり、
cl-specはaliasing・所有権・独立性を自動検証しない。任意のCLOS／hash-tableを走査する
snapshot機構、すべてのcapture値の暗黙のdeep-copy、inputとの共有を探すgraph walker、
validator前後の変更比較、「独立したsnapshotになっているか」を推定する検出器は
追加しない。報告用の証拠保存に既存snapshotを使うことは別の責務であり、その対応
範囲を拡大して任意のオブジェクトの凍結を保証しない。

### 一試行の評価順序と失敗の優先順位

1. 入力schemaの検証と引数束縛。
2. 共通`:pre`。
3. `:capture`。
4. 名前付きcaseがあれば、既存のexclusiveなcase選択。
5. 対象関数を一度だけ呼び、raw outcomeを取得する。
6. 既存のreturn／signal／post／post-values契約で分類する。
7. 6が`:passed`だった場合だけ、該当する`:state-post`を評価する。
8. 最終分類と証拠を一つの試行結果にまとめる。

ケースなし契約では4を省き、トップレベルのoutcomeとstate-postを使う。正常返却が
既存outcome契約を満たした場合と、`:signals`が要求したerrorで終了しそのerrorが
期待specを満たした場合の両方でstate-postを評価する。これにより「正しいerrorを
通知したが残高を変更してしまった」を検出できる。

return spec違反・post違反・missing-condition・condition不一致・予期しない対象
error・outcome判定側のerrorがあれば、既存の失敗を主結果として維持し、state-postは
実行しない。state-postの記録は`:not-evaluated`とし、その理由を示す。実行しなかった
検査を`:passed`と書かない。これは初版の意図的な制限であり、あらゆる異常終了後に
state-postを実行するfinally契約ではなく、outcome失敗とstate失敗を同時に列挙する
機能でもなく、先に判明した失敗を後続の診断errorで上書きしない。通常のreturnまたは
既存`invoke-target-once`が捕捉するerrorを対象とし、throw・外部abort・プロセス終了・
timeout・クラッシュ時に状態検査が必ず走ることは保証しない。

`:state-post`は宣言順に一式ずつ一度だけ評価し、非NILを成立、NILを不成立とする。
最初の不成立またはerrorで停止し、後続の式を診断のためだけに実行しない。成功した
outcomeにstate-postがすべて成立したら試行全体を`:passed`とする。対象実行後に
入力schema・capture・case guardを再評価しない。

### 失敗分類とphase

| 発生箇所 | status / reason | failure phase | 対象呼び出し |
|---|---|---|---|
| capture式のerror | `:error` / `:contract-error` | `:capture` | 0回 |
| case選択失敗 | 既存の分類 | `:case-selection` | 0回 |
| 既存outcome契約の失敗 | 既存の分類を維持 | 既存の意味 | 1回 |
| state-postのNIL | `:failed` / `:state-postcondition` | `:state-post` | 1回 |
| state-post式のerror | `:error` / `:contract-error` | `:state-post` | 1回 |

capture／state-postで発生したerrorを、対象が通知した期待errorとして受理しない。
spec-violationもその位置での契約評価errorであり、共通`:pre`の通常棄却へ変換しない。

phaseが非NILというだけで対象呼び出しを未実行扱いにしない。`:state-post`は対象
実行後のphaseであり、対象呼び出しを未実行扱いせず、`:not-a-target-failure`へ分類
せず、ケースの`:called`への加算を落とさず、元のraw outcomeを捨てない。発生段階は
その処理を実行した場所で明示的に記録し、conditionの型から推定しない。「ケースを
選択した」ことだけを「対象を呼んだ」証拠にも使わない。

期待errorのspecは通ったがstate-postが不成立だった場合、最終結果は`:failed` /
`:state-postcondition`とし、raw outcomeには実際に通知された期待errorを保持する。
分類側のconditionフィールドと対象outcomeのconditionを混同しない。state-post自体が
errorを出した場合も、対象outcomeと検証側のerrorの情報を両方保持する。

### 証拠

`:capture`または`:state-post`を宣言した契約の試行は、observation
（`trial-observation-state`）に状態証拠を持ち、`result-data`の`:state`へ投影される。

```text
(:capture (:status :not-evaluated | :completed | :error
           :declared (NAME ...)
           :values                                ; 完了した束縛だけ
           ((:name NAME :availability :collected :value VALUE) ...
            (:name NAME :availability :unavailable
             :reason :opaque-value :type TYPE) ...)
           :error (:binding NAME :index I :condition-type T))
 :state-post (:status :not-evaluated | :passed | :violation | :error
             :reason REASON                      ; :not-evaluatedのとき
             :case NAME | NIL
             :index I :form FORM                 ; violation／errorのとき
             :condition-type T))                 ; errorのとき
```

`:not-evaluated`の理由は`:precondition-rejected`・`:capture-failed`・
`:case-selection-failed`・`:outcome-failed`・`:contract-error`のいずれかである。
`:contract-error`は、対象を呼ぶ前の契約側のコード（典型的には`:pre`）が
`spec-violation`以外のerrorをsignalした場合である（`undefined-function`と
`program-error`は伝播する）。`:state-post`は契約が節を宣言していれば現れる。
ケースが選択される前はトップレベル節またはいずれかのケースの節を指し、そのとき`:case`は
`NIL`で理由は`:capture-failed`・`:case-selection-failed`・`:contract-error`のいずれかと
なり、「宣言していない」と「宣言はあるが選択・実行の前に止まった」を区別する。
どちらの節も宣言しない契約は状態証拠を持たず、`:state`を省略するので既存の投影は
変わらない。途中で失敗したcaptureは後続の束縛を取得済みと
して表示せず、`:values`は完了した束縛だけの順序付きper-binding recordのリストで
あり、`:name`で名前から引ける。各recordは
`(:name NAME :availability :collected :value VALUE)`または
`(:name NAME :availability :unavailable :reason :opaque-value :type TYPE)`である。
`:availability`はフレームワークのメタデータであり、値の形状から分類しない。`:value`は
アプリケーションのデータで、`:collected`のときだけ現れる。取得値NILは
`(:name NAME :availability :collected :value nil)`として未取得と区別する。
アプリケーション値は任意のplist——旧placeholderと同じ形を含む——を取り得るが、
周囲のrecordが意味を決めるため衝突しない。`:value`の有無はrecordのindicator位置で
判定し、値位置に現れる`:value`をkeyの存在と見なさない。

証拠の値は既存のsnapshotで投影する。診断の投影可能範囲を明示する。consとarrayは
複製として、number・character・symbolなど表現が自己完結したatomはそのまま報告する。
この範囲外のオブジェクト（CLOSインスタンス・構造体・hash-table・関数など）を
**その値自身が、または任意の深さで内包する**場合、その束縛のrecord全体を
`(:name NAME :availability :unavailable :reason :opaque-value :type TYPE)`
として報告し、`:value`は主張しない。`TYPE`は通常のデータであり、名前を持つ型は
その名前symbol、名前を持たない匿名CLOSクラスは
`(:kind :anonymous-class :metaclass NAME)`、投影が名前を付けられない型指定子は
`:unknown`とする。`type-of`がライブなclass
オブジェクトを返し得る場合でも、classオブジェクトを証拠に埋め込まない。
外側だけを複製して内部のライブ参照を残すと、
「保存済みの診断」から後の変更が見えてしまうためである。走査は値自身の構造に
よって束縛され、循環と共有は一度だけ訪問する。評価経路は元の値を後続のcapture式・
guard・述語へそのまま渡す。これは報告用の投影であり、deep copyでも新しいsnapshot
機構でもなく、opaqueオブジェクトのコピー対応を追加しない。投影失敗で元の対象
outcomeや確定済み失敗を失わない。成功試行のオブジェクトを保持する巨大なログは
追加しない。

state-post不成立の構造化説明（`:kind`・`:function`・`:case`・`:index`・`:form`）は、
`trial-observation-explanation`・`property-result-explanation`・
`function-check-result-explanation`・`result-data`の`:failure`内の`:explanation`の
いずれからも同じ内容で読める。state-post評価エラーの説明も同様である。

### 失敗同一性

```text
capture error        (:capture BINDING-INDEX :contract-error CONDITION-TYPE)
ケースなし state NIL  (:state-postcondition FORM-INDEX)
ケースあり state NIL  (:case CASE-NAME :state-postcondition FORM-INDEX)
ケースなし state err  (:state-post FORM-INDEX :contract-error CONDITION-TYPE)
ケースあり state err  (:case CASE-NAME :state-post FORM-INDEX :contract-error CONDITION-TYPE)
```

state-postの不成立は`:return-spec`／`:postcondition`とは別の失敗種別とする。式の
位置と、ケース付きならケース名を同一性に含める。具体値や変動するエラーメッセージを
同一性へ入れない。既存の`:case` wrapperと内側の比較規則を再利用し、任意のsignatureを
受け入れるようvalidatorを緩和しない。

### ケース集計

`check-function`の結果と`result-data`の`:case-report`は`:capture-errors`を追加する。

- capture失敗ではどのcaseの`:called`も増やさず、`:case-selection-errors`へ混ぜず、
  `:capture-errors`へ数える。
- state-post不成立では、対象を呼んだcaseの`:called`と`:failed`を各1増やす。
- state-post評価エラーでは、そのcaseの`:called`と`:error`を各1増やす。
- outcome判定時とstate-post判定時に二重計数せず、完成した試行の最終分類を既存の
  計数hookへ一度だけ渡す。

capture失敗が追加されるため、`trials - rejected`が対象呼出数やcase選択到達数に
常に一致するという説明はしない。生成件数・事前条件棄却・対象呼出件数の既存の意味を
維持する。

### 定義・introspection・digest

Function Specは順序付きcapture束縛名・ソース式・対応する実行関数と、ケースなしの
state-post forms・実行関数を構造化slotとして保持する。Function caseは自分の
state-post forms・実行関数を保持する。任意metadataへ隠すだけにせず、毎試行に登録
済み定義のslotを書き換えない。実行時の値は試行ローカルに持つ。

`function-spec-data`は宣言された`:capture`（`(:name NAME :form FORM)`の並び）と
`:state-post`、各caseの`:state-post`を返す。宣言のない契約はこれらのキーを省く。
introspectionはcapture式・state-post・対象を実行せず、closureを投影しない。

`definition-description`はcapture名・順序・ソース、state-post forms、ケースとの
関連を反映するので、変更はdigestを変える。captureで実際に得た値は実行データであり
宣言digestへ混ぜない。新機能を使わない定義のdigest bytes・失敗signature・多値・
ケース・期待エラー・postの判定を変更しない。外部readerの実装やDB状態までdigestが
固定するとは説明しない。

DSLだけでなく、programmatic construction、reinitialization、registryへの登録でも
同じ構造上の制約を検査する。captureの名前・順序・重複・束縛衝突、capture formsと
実行関数の対応、state-post formsと実行関数の対応、capture変数の変更時に依存する
述語の束縛整合を検査し、formsと実行関数の片方だけを差し替えさせない。更新拒否時は
参加slotを巻き戻して既存定義を保持する。任意のソースとclosureが意味的に同値かを
証明する機構は作らない。ソースのないprogrammatic definitionは既存のdigest
completeness方針に従う。

### 縮小・replay・artifact・instrumentationの初版制限

今回の機能は状態を観測するが復元しない。観測した値を保存できたことと、同じ状態から
再実行できることは別である。初版は保守的に、`:capture`または`:state-post`を持つ
Function Specについて次を採用する。純粋な利用例でも自動判定で例外を設けない。

- 通常の複数試行: 既存の`check-function`による新しい検査runは許可する。独立した
  試行が必要なら作者がgenerator等で試行ごとに新しい対象オブジェクトや初期状態を
  用意する。cl-specはそれを自動検出・検証・復元しない。captureは各試行で取り直すが、
  取り直しはresetの代わりではない。
- 自動縮小: 無効にする。失敗後に同じ可変オブジェクトで対象をもう一度呼ばず、生成値の
  型やmutation検出結果から縮小してよいと推測せず、custom shrinkerがあっても制限を
  迂回しない。取得済みの失敗証拠を保持し、shrink-reportの`:termination`に
  `:state-restoration-unavailable`を出す。これは「対象を呼んでいない」からではなく
  「同じ初期状態を再構築する契約がない」ための非対応である。無効な縮小を結果
  capabilityが利用可能と主張しないよう、`:shrinking :none`と整合させる。新機能を
  使わない既存Function SpecとPropertyの縮小は変更しない。
- replay: `check-function`へ過去結果をseedとして渡す経路を、対象を呼ぶ前に
  `unsupported-stateful-operation`（`:operation :replay`）で拒否する。
  `run-property`へ過去結果をseedとして渡す経路と、`replay-property`へ過去結果を
  渡す経路も、結果を整数seedへ変換して再適用の事実を失う前に同じ理由で拒否する。
  `recheck-counterexample`はstate観測契約の解決済み定義を、対象呼び出し前に既存の
  `:unsupported`結果と理由`:stateful-contract-unsupported`で拒否する。整数seedを
  指定した「新しいrun」は許可する。seedが再現するのは乱数系列だけで、外部状態や
  可変オブジェクトの初期内容まで復元されるとは説明せず、新しいrunの初期状態は作者が
  用意する。fixture・reset hook・新しいstate-policy指定は追加しない。
- counterexample artifact: result-dataによる診断は提供するが、artifact v1への保存と
  保存反例による自動直接再検査は非対応とする。`make-counterexample-artifact`は既存の
  拒否通知を使い、理由`:stateful-contract-unsupported`を明示する。制限は実行時に固定
  した定義情報から判断し、現在のregistryへ同名の別定義を登録しただけで変わらない
  ようにする。新機能のない既存artifactの保存・読込・再検査は維持する。汎用オブジェクト
  codecや状態復元adapterは追加しない。
- instrumentation: `:capture`または`:state-post`を使う契約のruntime
  instrumentationは未対応とする。ケースなし契約やinput-onlyのscopeでも同様に扱い、
  install／refreshをfdefinitionや既存wrapperを変更する前に
  `:state-constraints-unsupported`で拒否する。capabilityは`:unavailable`を返し、
  非対応理由と一致させる。新しい節を無視して部分的なwrapperを黙って作らない。既存の
  ケースなし・新機能なしのinstrumentationは維持する。

これらは初版の対応範囲であり、「状態制約は本質的に縮小・replayできない」という説明
にはしない。将来、明示的な状態構築・復元プロトコルを追加する余地を残す。backendと
結果プロトコルは、新しい観測値・phase・signature・state失敗をevaluatorだけでなく
結果検証・observation・function-check-result・result-dataまで一貫して扱い、可能な
限り共通evaluatorを使う。入力生成の共有予算・棄却数・終了理由は変更せず、capture
errorやstate-post errorを生成棄却や生成枯渇へ混ぜない。

## 17.4 一回限りの具象呼び出し検査（check-call）

> **位置付け:** 実装済み。登録済みFunction Specを、呼び出し側が用意した1つのraw
> 引数リストに対して、generator・trial loop・shrinking・replayを使わずに検査する。

```lisp
(cl-spec:check-call function-designator arguments &key registry)
```

- `function-designator`は登録名または`function-spec`オブジェクト。
- `arguments`はtargetに`apply`する形のraw引数リスト。
- `registry`は既存APIと同じく明示でき、既定は`*registry*`。

### 再利用する実行経路

新しいevaluator・classifier・case選択・evidence構築は追加しない。`check-function`と
同じ`function-check-property`を作り、`observe-trial`を1回呼ぶ。共通`:pre`
（`precondition-refuses-p`）、`:capture`、exclusiveなcase選択、targetの1回呼び出し、
`:returns`／`:signals`／`:post`／`:post-values`の分類、`:state-post`、evidence、
failure identityは、すべて生成検査と同じsingle-trial経路が生成する。したがって
同じ入力に対する生成検査とone-shot検査は同じ分類と同じfailure identityを返す。

### 引数の受理と拒否

`arguments`は契約自身のcall layoutから導いた`call-arguments-spec`
（`explain-data`で検査する）で検査する。これはgenerated pathと同じpresence-aware
validatorで、shape（arity、keyword tail、未知key、非list・vector・dotted・circular）
と、与えられた各引数の宣言specを検査する。省略された`&optional`は検証しない。
`&allow-other-keys`などのkeyword policyもcall layoutがそのまま決める。

`:shape`と`:argument-spec`の区別は**error kindではなくcall layout自身**が決める。
`:wrong-length`・`:unknown-key`・`:not-a-sequence`などは、呼び出し形の不正でも、
複合引数specを満たさない値でも同じkindで現れるためである。`call-layout-shape-error`
が拒否した場合は`:shape`、layoutが受理したうえで値が宣言specを満たさない場合は
`:argument-spec`とする。

- 生引数が不正な場合は`invalid-call-arguments`を送出し、targetは呼ばない。
  `:reason`は`:shape`か`:argument-spec`、`:errors`はstandardなEXPLAIN-DATA datumの
  列（`:kind`・`:path`・`:actual`・`:expected`など）で、非listやvectorの拒否も
  同じ形を取る。
- `unknown-function-spec`（未登録）と`unbound-target`（関数未定義）は既存どおり
  送出する。
- 共通`:pre`の拒否はsignalではなく`:rejected`の結果として報告する。判定は既存の
  `precondition-refuses-p`（preconditionの`spec-violation`を拒否として扱う）である。
- `:capture`やcase選択の失敗、分類中の通常の契約側エラーは`:error`の結果、宣言outcomeの
  違反は`:failed`の結果として報告する。targetが予期しないconditionを送出した場合は
  `:error`／`:condition`であり、これも生成検査と同じ意味である。
- error処理は既存single-trial evaluatorの意味論をそのまま継承し、新しい方針を
  持ち込まない。`:capture`・case guard・`:state-post`はすべての`error`を観測するため、
  `undefined-function`や`program-error`もそこで捕捉され、それぞれ
  `capture-error`・`case-selection-error`・`state-post-error`のstructured result
  （`:error`／`:contract-error`と対応するfailure phase）になる。既存evaluatorが
  捕捉しない箇所（壊れた`:pre`・`:post`・return/signal specの述語）では
  `undefined-function`と`program-error`が呼び出し側へ伝播し、predicateのtypoや
  arityの誤りをtargetの反例として報告しない。target自身が送出した場合は
  `:error`／`:condition`のtarget observationである。

### target呼び出し回数

targetはraw引数のshapeが不正な場合、引数specが失敗した場合、`:pre`が拒否した場合、
`:capture`が失敗した場合、case選択が失敗した場合に0回、入力が呼び出しに到達した
ときだけ`invoke-target-once`により正確に1回呼ばれる。resultの表示・projection・
introspectionはtarget・guard・capture・postを再実行しない。

### 結果

`check-call`は`call-check-result`を返す。これは`property-result`ではなく、seed・
trial budget・profile・shrink report・generation reportを持たない。
`call-check-result-observation`が共有の`trial-observation`を返し、status・reason・
signature・explanation・condition・観測outcome・value・選択case・state evidenceは
生成検査と同じ意味を持つ。`call-check-result-status`は`:passed`／`:failed`／
`:error`／`:rejected`、`call-check-result-failure-phase`は`:case-selection`／
`:capture`／`:state-post`またはNILを返す。

`call-check-data`はversion 1のresult envelope（`:schema-version 1`、
`:record-kind :result`、`:entity-kind :function-spec`、`:definition-digest`）に、
`:name`、`:status`、`:arguments`、`:failure-phase`、`:observation`を加えた
structured plistを返す。digestは宣言と登録依存を識別し、target実装のdigestでは
ない。成功したone-shot検査も結果として返し、case・outcome・state evidence・
宣言metadataを保持する。

### 制限

`check-call`は生成・shrinking・replayを行わず、seedを作らず、trial数を報告せず、
replay可能性を主張しない。状態を観測する契約を1回だけ検査できるのは、呼び出し側が
freshな状態を明示的に用意する場合に限られ、その状態を再現・復元・永続化可能には
しない。§17.3のstateful制限（縮小・replay・artifact・instrumentationの非対応）は
変更しない。coreの`cl-spec`のみで動作し、check-it backendを要求しない。

## 17.5 名前付き条件

> **位置付け:** 実装済み。`:pre`、`:post`、`:post-values`、`:state-post`の各形式に、
> 名前と説明を付けられる。ケース内の`:post`、`:post-values`、`:state-post`も同じ。

### 構文

```text
CONDITION := FORM | ((KEYWORD) FORM) | ((KEYWORD DOCSTRING) FORM)
```

- 第1要素がキーワードで始まるリストである要素を、名前付き条件として読む。
  CLの複合形式の先頭はシンボルかlambda式に限られる（CLHS 3.1.2.1.2）ので、
  この形は有効な形式と重ならない。キーワードに大域・局所の関数が定義されていても、
  `(:positive x)`のような呼び出しは従来どおり形式である。
- lambda式を先頭に置く呼び出しも通常の形式として扱う。名前付き条件の位置に
  キーワード以外の名前を書くと、マクロ展開時に`invalid-function-spec-form`を通知する。
- 要素の長さは2、名前のリストの長さは1または2で、2番目は文字列である。条件形式に
  文字列を置くことはできない。
- 名前は節ごとに一意である。別の節や別のケースでは同じ名前を使ってよい。
- 名前付きと名前無しを一つの節に混在させてよい。
- `defproperty`の本体は対象外である。

### 意味論

- 名前を取り除いた形式の列を、名前が無い場合と同じ順序・同じ短絡で評価する。
  名前は評価に関与しない。
- 失敗の同一性は形式位置のまま変えない（`(:post-form I)`、`(:state-postcondition I)`）。
  縮小中の候補の判定と`failure-identities-match-p`は名前の有無で変わらない。ただし名前の
  追加・変更は宣言digestを変えるので、変更前に保存した反例artifactの
  `recheck-counterexample`は`:definition-mismatch`を返す。
- 結果の記録（`result-data`、state evidence）には名前を加えない。名前は宣言の側にあり、
  形式位置から引く。`describe-function`は、結果の宣言digestが現在の定義と一致する
  ときだけ、その照合に使った定義オブジェクトから名前を引く。fixture付きの実行では
  recipeと`:setup`が組み立てた実引数を分けて示し、setup・cleanupの失敗理由を
  対象呼び出しの結果と並べて示す。対象呼び出しや契約評価が送出した条件のメッセージは、
  保存した呼び出しの記録から表示する。生成実行で縮小を止めた`:run-error`は、
  元の失敗と別の項目として示す。

### introspectionとdigest

- `function-spec-data`は、名前付きの形式があるときだけ`:condition-names`を持つ。
  値は節（`:pre`、`:post`、`:state-post`）から、形式と同じ順序・同じ長さの列への
  plistである。各要素は名前無しなら`NIL`、名前付きなら
  `(:name KEYWORD [:documentation STRING])`である。ケースの記録も同じキーを持つ。
- `:preconditions`、`:postconditions`、`:state-post`は名前を取り除いた形式のままである。
- 名前と説明は宣言digestに含める。説明だけの変更でも証拠は失効する。
- 手組みの契約で形式を置き換え、名前を渡さない場合、その節の名前は消える。
  どの形式にも名前の無い節の表は保持しない。名前を一つも持たない契約の投影と
  digestは、表を渡しても変わらない。
  別の形式に古い名前が付いたままにはならない。


# 18. 自動generative function test

> **位置付け:** 実装済み。`check-function`が以下を行う。

Function specだけで最低限のproperty testを生成できるようにする。

上記 `ranged-random` なら、

```text
1. args specからstart/endを生成
2. preconditionを満たす入力だけ採用
3. functionを呼ぶ
4. return specを検査
5. postconditionを検査

```

API：

```lisp
(check-function 'ranged-random)

```

これは明示的 `defproperty` とは別物である。

`check-function`の`:trials`は非負整数である。負の値はbackendの試行loopを
一度も回さずに`:passed`を返すため、型として拒否する。

`check-function`は`function-check-result`を返す。これは`property-result`の
subclassであり、status・seed・試行数・反例・縮小反例に加えて次を持つ。

- `function-check-result-rejected`：`:pre`が棄却した生成入力の件数。
  関数に届いた試行の数は「試行数 − 棄却数」である。呼び出し回数ではない
  ことに注意する。縮小は候補の試行として関数を呼ぶが、分類用の追加呼び出しは行わない。
- `function-check-result-failure-reason`：契約のどちら側が壊れたか。
  `:return-spec`、`:postcondition`、`:condition`、`:contract-error`、または`nil`。
  `:contract-error`はどちらも壊れていない場合で、契約自身の述語やspecが、関数が
  返した値の上で送出したことを意味する。責任はどちら側にもあり得る。
  `undefined-function`と`program-error`だけは伝播させる。存在しない述語、
  未登録のspec名、arityの合わない述語は構造的で、あらゆる入力で送出するため、
  失う反例が無く、報告すべきは壊れたspecそのものである。
  `:precondition`は存在しない。`:pre`が棄却した入力に対して試行の述語は真を
  返すので、棄却された入力が失敗の理由になることはない。
- `function-check-result-explanation`：`:return-spec`失敗時の`explain-data`。
- `function-check-result-shrunk-outcome`：縮小候補がどうなったか（`:used` / `:none` /
  `:different-failure`）。`shrunk-counterexample`がNILである理由を区別するため。
- `function-check-result-budget`：その実行に許された試行数。`trials`は実行が
  止まった位置であって許された数ではないため、両方を記録する。
  `:seed`にresultを渡した再実行は、seedとともにこの予算も引き継ぐ。
- `function-check-result-source-form`：実行時点の契約のsource form。実行は契約を
  同一性で保持するが、resultは名前でしか指していなかった。名前の再登録（reload、
  編集）があると、resultは「Fはpassした」と言い続けるのに、いまFの下にある契約は
  Fが破るものになり得る。

readerの前置は2種類ある。propertyの実行にもあるもの（status、trials、seed、
profile、両方の反例、condition、elapsed）は`property-result-`で読み、契約の実行が
追加するものだけが`function-check-result-`である。`function-check-result-status`は
存在せず、しかもreader errorになるので、それを含むform全体が読めなくなる。

関数を一度も呼ばなかった実行のstatusは`:skipped`であり、`:passed`ではない。
`:pre`が生成入力をすべて棄却した場合と、`:trials`が0の場合の両方が該当する。
関数を一度も呼んでいない実行を成功として報告しない（§73.3のゼロ件成功）。

`failure-reason`は試行のその場で求め、入力・返り値・condition・説明と一緒に観測へ保存する。
targetを再実行する分類処理は無い。戻り値のspec検査も`explain-data`を一度だけ呼び、
`validp`の後で再び説明を作ることによるSATISFIES述語の二重実行を避ける。

targetが送出したerrorは`:condition`、契約の述語側のerrorは`:contract-error`として区別する。
ただし契約側の`undefined-function`・`program-error`は初期試行では伝播する。
縮小時にのみ現れた構造的エラーは候補の拒否として扱い、既存の証拠を失わない。

縮小候補は**元の試行の失敗署名と一致**する場合だけ受理する。property側も同じ仕組みを使う。
Function Specではcondition型に加え、戻り値specの失敗形状、タプル位置、`:post`の形式位置を
比較する。`:return-spec`と`:postcondition`間を同じreturn-value失敗クラスとする既存規則は維持する。
ただし手組みの`function-spec`でpost述語が通常の1値だけを返す場合、失敗した形式は不明である。
この場合は節間の移動も含めてidentityの一致を認めず、元の反例を保持する。
形式別の縮小を可能にする述語は、失敗時に
`(values nil index :cl-spec-post-form-failure)`を返す。`index`は`:postconditions`内の
0始まりの有効な形式位置でなければならず、欠落・範囲外の番号はidentity不明として扱う。
既存の1値述語は引き続き契約の成否判定に使える。保存された形式から述語を再評価・導出はしない。
status・failure-reason・condition・縮小反例は採用した一つの観測から作り、元の観測も残す。
状態を持つtargetについても当時の所見を保持するが、後の再実行が同じ結果になるとは保証しない。

## Function spec

局所contractから自動生成するテスト。

## defproperty

ユーザーが意味的性質を明示するテスト。

両者を併用する。

---

# 19. Preconditionの扱い

> **位置付け:** 一部実装。棄却と件数の報告、function-level argument-set generatorは実装済み。
> 個々の引数から別の引数を参照するdependent DSLや制約solverは未実装。

以下のような入力生成は避けるべきである。

```text
ランダム生成
↓
99.999% reject
↓
1件だけvalid

```

そのため、

```lisp
(:pre ...)

```

だけに依存せず、可能ならgenerator側に制約を反映する。

例えば、

```lisp
(start integer)
(end (integer-greater-than start))

```

のようなdependent generatorを将来的に扱う。

`check-it` はchained generatorを提供しているため、この用途で利用できる。

現在は、関数全体にcustom generatorを指定して引数間の制約を生成側へ反映できる。

```lisp
(defgenerator bounded-arguments ()
  (let* ((low (random 10))
         (high (+ low 1 (random 10)))
         (value (+ low (random (1+ (- high low))))))
    (list low high value)))

(defspec-function bounded-value
  (:args (low (range integer 0 20))
         (high (range integer 0 20))
         (value (range integer 0 20)))
  (:args-generator bounded-arguments)
  (:pre (< low high) (<= low value high))
  (:returns integer))
```

`(:args-generator NAME)`を省略した場合は従来の独立生成である。内部では全引数を一つの
tuple schemaとしてcompileする。backendは`property-argument-schema`を使い、
Function Specのadapterは`function-spec-argument-schema`を返す。
`function-spec-data`の`:argument-generator`と`:argument-schema`からこの指定を読める。
schemaは通常のspec-dataで、generator未指定時にも両キーを返す。

generatorは引数なしで一回呼ばれ、引数順のproper listを返す（引数なしの関数では`nil`）。
個数・型・各specの違反、検証中のcons/配列の変更は`invalid-generated-arguments`となる。
そのreaderは`invalid-generated-arguments-generator`、`-value`、`-reason`、`-errors`で、
検証前の生成値と入力仕様内の違反箇所を確認できる。targetや`:pre`は呼ばれず、関数の反例として報告しない。
generator自身のerrorは伝播し、有効な値が出るまで再試行する隠れたloopはない。
check-it では通常の property の束縛や必須引数を個別に生成した場合も、引数列を検証してから
property 本体・`:pre`・対象関数を呼ぶ。入力不適合ではその時点で実行を止め、
`:status :error`、`:failure-phase :generation`、`:failure-reason :invalid-generated-arguments`
を返す。`result-data` の `:generation-error` は `:arguments`、局所的な `:errors`、`:reason`
を持つ。その候補は実行済み試行・事前条件の棄却・反例のいずれにも数えず、それ以前の件数を保持する。
rest 駆動または長さ制約付きのキーワード引数では、生成時に得た引数列全体の検証結果を使う。
§11 の `sample` は引き続き generator が生成した値をそのまま返す。

有効な引数でも`:pre`を満たさなければ棄却し、その件数を結果に載せる。
seedは通常の実行と同じrandom stateに適用されるため、generatorがそのstateを使い、
外部状態に依存しなければ入力列を再現できる。`defgenerator`は省略可能な先頭節
`(:shrink (arguments) body...)`をdocstringの後、draw bodyの前に受け付ける。
CLOSでは`:shrinker`に一引数関数またはNILを指定し、`custom-generator-shrinker`で読む。
既存の引数なしdraw bodyは変わらない。sourceがある定義のshrinker更新は、sourceとdraw関数を
同時に更新する。shrinkerの有無とsourceをdigestに反映し、省略した既存定義のdigestは維持する。

shrinkerはコピーされた現在の全引数listを受け、優先順の有限proper listとして候補を返す。
候補は全引数schema、`:pre`、targetの順に調べ、入力変更がなく元の失敗署名に一致する候補だけを
採用する。採用候補から探索を再開する。訪問済み入力を再実行せず、引数ごとの独立縮小を併用しない。
省略時は元の観測を保持して`:shrunk-outcome :none`となる。

custom全引数縮小では`:options '(:shrink-budget N)`で候補予算を指定する（既定100、整数0〜100000）。
生成前に予算を検証する。候補batch全体のproper-list検査も残予算内で行い、超過batchは実行しない。
候補数には重複・schema不適合・pre棄却も含む。縮小レポートの形式と候補の数え方は§16.1を参照。

候補列の不正、shrinker error、検出したcons/配列変更は探索を停止し、元の証拠とそれ以前の採用証拠を
保持する。任意のユーザーコード自体の停止・外部状態復元・大域的最小性は保証しない。
再現には決定的候補順序が必要。通常の property に引数が一つだけあり、その引数specの
generator に `:shrink` 節がある場合も、同じ候補予算と失敗署名で探索する。
shrinker は引数値を受け取り、各候補値をその引数に束縛して検証する（§9.4）。
実行器は cons と配列をコピーする。それ以外のオブジェクトは同じ個体を渡すため、
shrinker は入力を変更せずに候補を作る。

上記3変数の比較テスト（100生成、seed 42）では、独立生成は80棄却・20回の関数検査、
全引数generatorは0棄却・100回の関数検査となった。これはこの生成分布での実測であり、
一般にcustom generatorが`:pre`を満たす保証ではない。

---

# 20. Runtime validation

> **位置付け:** 実装済み。required/optional positional arguments・keywordと主返り値の契約を対象とする。

`validp`はboolean、`validate`は有効な値または構造化`spec-violation`を返す。
関数の呼び出し時検査は独立system `cl-spec/instrument`を明示的にloadして有効化する。
coreのみのloadでは関数定義を書き換えるmoduleもgenerator backendもloadしない。

```lisp
(asdf:load-system :cl-spec/instrument)
(cl-spec/instrument:instrument-function 'transfer
  :registry cl-spec:*registry*
  :scopes '(:input :output :post))
(cl-spec/instrument:instrumented-function-p 'transfer)
(cl-spec/instrument:uninstrument-function 'transfer)
```

公開packageは`cl-spec/src/instrument`、nicknameは`cl-spec/instrument`。
`instrument-function`はNAMEを返し、同じ名前への再適用はラッパーを重ねず検査を更新する。
`(instrument-function name registry)`も利用できる。位置引数・`:registry`ともNILは既定registryを表す。

| scope | 検査内容 | 実行時点 |
|---|---|---|
| `:input` | 引数個数、各引数spec、`:pre` | target実行前 |
| `:output` | 主返り値または固定多値のspecと個数 | targetが正常に返った後 |
| `:post` | 主返り値または明示束縛した各値と引数の事後条件 | output検査の後 |

`:args`はtargetのlambda listのprefixではなく、許容する全引数を定義する。
`(:args (a integer))`なら、targetが`&optional`・`&rest`・`&key`を持っていても
契約が許すのは1引数の呼び出しだけである。追加引数を許す場合はoptional/key/rest宣言を指定する。

既定は全scope。部分集合・空listを指定できる。不明なscope・proper list以外は
`type-error`で拒否し、既存の関数定義を変更しない。無効scopeの検査はコンパイルも実行もしない。
targetは一度だけ実行し、正常時は全multiple valuesをそのまま返す。
通常の返り値契約は主値のみ（0値ならNIL）、明示多値契約は全値と個数を検査する。
target自身のconditionはそのまま伝播する。
pre predicateの`spec-violation`は`check-function`と同じ入力refusalとして扱い、
`:input / :precondition`の`instrumentation-violation`へ変換する。
preのその他のerror、およびpostのerrorはそのconditionを伝播する。
引数・戻り値specのpredicate errorは通常のexplain/validateと同じ規則で扱う。

違反は`instrumentation-violation`（`spec-violation`のsubtype）。
`instrumentation-violation-function`、`-scope`、`-reason`で対象と分類を読み出す。
reasonは`:arity`、`:argument-spec`、`:precondition`、`:return-spec`、`:postcondition`。
既存の`spec-violation-spec/value/path/errors`も利用できる。
`:spec`は実際の引数・戻り値のIR、arityでは引数tuple、pre/postでは合成したpredicate spec。
preの`:value`は引数list、postの`:value`は通常`(primary-value . arguments)`、
`:post-values`では`(returned-values-list . arguments)`とし、
それぞれのpredicate specの入力と一致させる。関数名は専用のfunction readerに保持する。
errorsには`error-datum`を使い、値は`:actual`、kindは`:wrong-length`や`:predicate-failed`など
既存explainerの語彙で表す。scope・reasonはconditionの専用readerで区別する。
pathのprefixは`(:args parameter)`、`(:pre)`、`(:returns)`、`(:post)`。
DSLで識別できるpre／post形式は`(:pre zero-based-index)`／`(:post zero-based-index)`となる。
pre／postの失敗datumは`:expected`に宣言した式をそのまま持つ。たとえば
`(:precondition (< x 100) :index 1)`や`(:postcondition (< result 50) :index 1)`である。
式を特定できないときは`:index`を省き、節全体の式を持つ。datumは関数objectを含まない。
合成したpredicate specの`spec-source-form`は`(:pre FORM...)`／`(:post FORM...)`とする。
引数・戻り値のerrorsはexplainerの構造化エラーを保持し、分類のために述語を再実行しない。

インストール時の契約の引数名・直接のspec検査・pre/post関数を保持する。
契約を再定義したら再インストールする。名前によるspec参照は既存explainerと同じく、
選択したregistryから呼び出しごとに解決する。postにはtargetによる変更後の引数を渡す
（`check-function`と同じ意味論）。generatorと`:args-generator`は使用しない。

`instrumented-function-p`は現在のfdefinitionと自分のwrapperの同一性を検査し、
staleな内部記録を除去する。外部の再定義を自動検知するportable hookは無いため、
再定義後は状態queryまたは解除を行い、保持している元closureを解放する。
解除はwrapperが現在も有効な場合のみ元関数を復元してTを返す。
未登録・再定義済み・fmakunbound済みならNILを返し、内部記録だけを除去する。
再定義後の再インストールは新しい関数を対象にする。

対象はCOMMON-LISP package以外のsymbolで命名された通常関数に限る。
未知の契約は`unknown-function-spec`、未定義関数は既存の`unbound-target`。
macro・special operator・generic function・COMMON-LISPの関数は
`unsupported-instrumentation-target`で拒否する（`cl-spec-error`と`program-error`のsubtype）。
`unsupported-instrumentation-target-name`と`-reason`で対象と理由を取得できる。
既に保存されたfunction object、lexical function、inline展開済み呼び出しは捕捉できない。
並行実行時のインストール・解除・関数再定義は呼び出し側が直列化する。
productionでのoverheadを避ける場合は有効化しない。

---

# 21. Condition systemとの統合

Common Lisp固有機能としてcondition/restartと統合する。

例えば、

```lisp
(define-condition spec-violation (...)
  ...)

```

情報：

```text
spec
value
path
predicate
expected
actual
source

```

例：

```text
SPEC-VIOLATION

spec:
  POSITIVE-MONEY

value:
  -100

failed:
  PLUSP

path:
  TRANSFER / AMOUNT

```

LLMがstack traceを解析しなくても原因を取得できることを目標とする。

cl-specが定義するerror conditionは、すべて`cl-spec-error`を継承する。
`(handler-case ... (cl-spec-error ...))`でフレームワーク全体を捕捉できるようにするためである。
標準のconditionとしての性質も持つものは二重継承とする。

- `unbound-target`は`undefined-function`も継承する。
- 公開関数への型の合わない引数は`invalid-argument`で、`type-error`も継承する。
  `invalid-argument-operator`と`invalid-argument-argument`で、どの呼び出しのどの引数かを返す。
  型だけでは理由が分からない拒否（別の定義のresultを`:seed`に渡した場合など）は
  `invalid-argument-reason`に文で理由を持つ。

公開の入口は次の引数を実行前に検査し、`invalid-argument`とする。

- `:registry`：registry protocolを実装しない値（NILは既定のregistryとして扱う）。
- runnerの`:options`（`run-property`、`run-properties`、`replay-property`、`check-function`）：
  keywordをキーとする有限のplistで、runnerが自ら設定する`:trials`と`:registry`を含まないこと。
  `:generation-budget`は非負整数、`:shrink-budget`は0〜100000の整数で、それぞれの名前で拒否する。
  backend固有のキーは受け付け、resultに記録する。
- designatorとresult：`run-property`のdesignator、`run-properties`のlist、`result-data`・
  `evidence-summary`・`call-check-data`・`make-counterexample-artifact`のresult、
  `serialize-counterexample-artifact`・`recheck-counterexample`のartifact、
  `recheck-counterexample`の`:state-policy`（`:unconfirmed`・`:stateless`・`:fixture`）、
  名前で引く`definition-digest`の`:entity-kind`、`instrument-function`のoptions
  （`:registry`と`:scopes`だけ）。`recheck-counterexample`はこれらを`:contract-error`として
  記録しない。
- 受け付けないkeyword引数（`run-property`、`run-properties`、`replay-property`、
  `check-function`、`check-function-with-examples`、`check-call`、`check-fixture`、
  `check-contracts`、`check-state-machine`、`export-specification`）：argumentとdatumが
  そのkeyword、期待する型が受け付けるkeywordの`(member ...)`である。reportは拒否した
  keywordと受け付けるkeywordの一覧を示す。入口がそのkeywordへの案内を持つときは
  `invalid-argument-reason`に入る（§33の`:trials`）。

`generator-unavailable`は、拒否した最も内側のspecを`generator-unavailable-spec`に持つ。
加えて次の2つを持つ。

- `generator-unavailable-kind`：理由のキーワード。
  `:no-strategy`、`:unsupported-type`、`:empty-domain`、`:unregistered-generator`、
  `:recursive-spec`、`:range-too-wide`、`:unique-domain`、`:ambiguous-generator`、
  `:rejected-draws`、`:budget-exhausted`のいずれか。`generation-budget-exhausted`の
  kindは常に`:budget-exhausted`である。
- `generator-unavailable-argument`：property／function実行で、生成できなかった引数の名前。
  `generation-budget-exhausted`では、`:exhausted-at`のパスが`(:args NAME ...)`で始まるとき
  そのNAMEを持つ。

specはregistered nameかDSL formで表示する。

条件のreportは`*print-circle*`をTにし、呼び出し側が上限を設けていなければ
`*print-length*`と`*print-level*`を有限にして値を表示する。`explain`も同様である。
循環値や非常に深い値でも、表示は有限時間で終わる。値を文の途中に表示するreportは
`*print-pretty*`をNILにして1行で表示する（`unknown-spec`・`unknown-property`・
`unknown-function-spec`の名前、`invalid-argument`の期待する型を含む）。

`*print-length*`と`*print-level*`は、文字列、bit vector、シンボル名、数の桁の大きさを
制限しない。そのため、reportと`explain`が値を表示するときは、表示される範囲にある
次のものを、大きさを示す要約（`#<STRING of N characters starting "...">`、
`#<INTEGER of N bits>`など）に置き換える。

- 1000文字を超える文字列、bit vector、シンボル名
- 4096ビットを超える整数
- 分子・分母・複素数の部分のいずれかが4096ビットを超える数

共有構造と循環は保ったままにする。捕まえたconditionのreport（試行の観測、結果、
成果物の`:condition-report`を含む）は10000文字で切る。
`explain-data`と`spec-violation-value`は値そのものを持ち、要約しない。

---

# 22. Structured Explain

LLM-oriented frameworkとして、**構造化された説明データをprimary representationとする**。

API：

```lisp
(explain-data 'positive-money -100)
```

概念結果：

```lisp
(:valid nil
 :spec MY.DOMAIN::POSITIVE-MONEY
 :value -100
 :path ()
 :errors
 ((:kind :predicate-failed
   :predicate CL:PLUSP
   :expected (:satisfies CL:PLUSP)
   :actual -100)))
```

JSON等へ変換すると、

```json
{
  "valid": false,
  "spec": "MY.DOMAIN::POSITIVE-MONEY",
  "value": -100,
  "errors": [
    {
      "kind": "predicate-failed",
      "predicate": "CL:PLUSP"
    }
  ]
}
```

`range` の基底型に合わない値は `:type-failed` になる。その箇所のエラーには、
上下限を示す `:expected` と、検証に使った型を示す `:expected-base-type` が入る。
例えば `(range integer 0 10)` に対する `1/2` では、前者は `(:range :min 0 :max 10)`、
後者は `integer` である。基底型を省略した `(range 0 10)` の実効型は `real` であり、
`spec-data` の `:base-type` は宣言上の省略を `nil` で表す。

人間向けAPI：

```lisp
(explain 'positive-money -100)
```

は`explain-data`のprojectionとして実装する。例えば：

```text
-100 does not satisfy POSITIVE-MONEY

  ✓ INTEGER
  ✗ PLUSP
```

同様に、

```text
condition signal
CLI pretty printer
MCP response
HTML/Markdown documentation
```

も構造化データから派生させる。

Malliのstructured explain / humanize分離を参考にするが、cl-specではLLM consumptionを第一級要件として、path、predicate、expected、actual、child errors、source metadataをより明示的に保持する。

# 23. CLOS integration

> **位置付け:** 一部実装。`instance-of`に加え、明示readerでフィールドを観測する
> `object-of`（§9.4）を実装。専用generic仕様・統合inspection・MOPによるslot推論は将来構想。

CLOSはCommon Lispのsemantic structureとして積極的に利用する。

Spec primitive：

```lisp
(instance-of account)

```

Generic functionについて、

```lisp
(defspec-generic transfer ...)

```

のような専用仕様を将来的に導入可能。

LLM inspectionでは、

```text
generic function
methods
specializers
method qualifiers
applicable methods
related specs
related properties

```

を一括して返せることが望ましい。

---

# 24. Existing type declarationsとの統合

> **位置付け:** 将来構想。既存型宣言との照合規則は未決定。

既存の、

```lisp
(declaim
 (ftype
  (function (account account integer)
            transaction)
  transfer))

```

や、

```lisp
(declare
 (type account from)
 (type integer amount))

```

を可能な範囲で利用する。

ただし初期バージョンでCL compilerの型推論を完全に解析することは行わない。

可能なら、

```text
CL declared type
SPEC declared contract

```

の矛盾を検出する。

例：

```text
FTYPE:
  amount → INTEGER

SPEC:
  amount → STRING

```

ならwarningを出す。

---

# 25. Documentation生成

> **位置付け:** 未実装。以下は人間向け出力の概念例。

Spec/property registryからdocumentationを生成する。

例：

```lisp
(describe-spec 'transfer)

```

↓

```text
TRANSFER

Arguments
  FROM
    ACCOUNT

  TO
    ACCOUNT

  AMOUNT
    POSITIVE-MONEY

Returns
  TRANSACTION

Properties
  TRANSFER-PRESERVES-TOTAL
    invariant

  FAILED-TRANSFER-IS-NOOP
    failure-semantics

```

HTML / Markdown / JSON出力は将来対応する。

---

# 26. LLM向け設計原則

LLM利用では、人間向けpretty printingだけでは不十分。

すべての主要情報について、

```text
human-readable
machine-readable

```

両方のrepresentationを持つ。

原則としてMCP APIからはAST/structured dataを返す。

例えばproperty bodyそのものも、

```lisp
(equal
  (decode (encode x))
  x)

```

を単なるstringとして返すだけでなく、可能ならS-expressionとして保持する。

---

# 27. cl-mcpとの統合

> **位置付け:** 一部実装。semantic-dataとcl-mcp側のspec adapterは実装済み。
> 下の長い想定API一覧全体が実装済みという意味ではない。

本フレームワーク自体はMCP implementationへ依存させない。

代わりにpublic introspection APIを提供する。

cl-mcp側は`spec-list`・`spec-symbol`・`spec-describe`・`spec-check`を公開している。
`spec-symbol`がruntime情報とsemantic-dataの関連登録名をjoinし、定義本文と検査は
describe/checkで取得する。cl-mcp PR #154のversioned metadata投影もmainへマージ済み。
coreのschema versionと外部JSON schema versionの境界は§38.1を参照する。

以下の`describe_symbol`や個別操作名は設計上の概念であり、現行tool名を列挙したものではない。

§28の `describe_symbol` はcl-spec単独の値を返す関数ではなく、joinである。signature、CL型宣言、
CLOS methods、source locationはcl-mcp側だけが持つ情報であり、cl-specのregistryには存在しない。
したがって `describe_symbol` はcl-mcp側に実装する。

cl-spec側はそのjoinの半分——registryが持っている情報——を1回の呼び出しで返す `semantic-data` を
提供する。現在の返却値は、次の固定キーを持つ登録名のrouting tableである。

```lisp
(:symbol <symbol> :package <string-or-nil>
 :spec <symbol-or-nil> :function-spec <symbol-or-nil>
 :property <symbol-or-nil> :properties-about (<symbol> ...))
```

本文は埋め込まず、登録名から`spec-data`・`property-data`で取得する。
未登録symbolにも同じキー集合を返す。空の結果は未ロード・未登録の可能性があり、契約不要を意味しない。
これにより、cl-mcp側は `find-spec` ・`find-function-spec` ・`find-property` ・
`properties-for` のように個別のindexを列挙しなくてよい。registryのindex構成はcl-specの内部実装
であり、それを別リポジトリに漏らさないための境界がこの関数である。

想定API：

```text
semantic_data

list_specs
describe_spec

list_properties
describe_property

properties_for_symbol

validate_value

sample_spec

run_property
run_properties_for_symbol
run_property_suite

replay_property

check_function

instrument_function
uninstrument_function

```

---

# 28. LLMが関数編集前に取得すべき情報

> **位置付け:** 設計方針＋一部実装。cl-mcpのspec-symbolがruntime情報と登録名をjoinし、
> spec-describeが定義本文を返す。下の情報すべてを1つの応答に集める保証ではない。

例えば `TRANSFER` を変更しようとするLLMには、

```text
symbol information

function signature

CL type declarations

function spec

related properties

related generators

CLOS methods

source location

```

を取得させる。

概念的に：

```text
describe_symbol TRANSFER

kind:
  generic-function

spec:
  ...

properties:
  TRANSFER-PRESERVES-TOTAL
  FAILED-TRANSFER-IS-NOOP

methods:
  ...

source:
  transfer.lisp:42

```

---

# 29. LLM coding loop

利用フロー（具体的な判断規則は§0.4と§72）：

```text
task → inspect symbol / load specs
     → read contracts / select tests / record baseline
     → edit / persist / reload / compile
     → ordinary tests + related properties + saved counterexamples
     → assess result AND verification scope
          failure       → counterexample / diagnosis → repair
          error         → identify execution cause → retry or report
          insufficient  → expand checks or report missing evidence
          checks met     → report changes, evidence and remaining limits
```

成功したPropertyだけを根拠に完了としない。ゼロ件、skip、timeout、generator failure、
前提条件の枯渇を成功扱いしない。契約の弱体化による成功も元の要求を満たした証拠にしない。

---

# 30. PropertyをLLMへの仕様として利用する

Propertyはテスト実行時のみロードされる補助コードではなく、

```text
semantic specification

```

として扱う。

LLMが、

```lisp
(defproperty encode-decode-roundtrip
    ((message message-spec))
  (:about encode decode)
  (:kind :roundtrip)

  (equal message
         (decode
          (encode message))))

```

を読めば、

```text
MESSAGE-SPECの入力について、DECODE(ENCODE(message))がmessageに戻ることを要求する

```

と理解できる。

これはdocstringに実行による検査手段を加える。
ただしこのPropertyは`encode(decode(x)) = x`や全入力での逆関数関係まで示さない。
Propertyが表現する関係、入力domain、実際の検査範囲を区別する。

---

# 31. Source relationship

Propertyと対象symbolの関連付けを明示する。

```lisp
(:about encode decode)

```

この情報を逆indexする。

```text
ENCODE
 → ENCODE-DECODE-ROUNDTRIP

DECODE
 → ENCODE-DECODE-ROUNDTRIP

```

コード変更後に直接関連するpropertyを高速実行可能になる。
ただし補助関数の変更、間接呼び出し、generic method、共有状態を介した影響は、
`:about`の逆indexだけでは網羅しない。実行対象の選択根拠と網羅範囲を報告する（§72.5）。

---

# 32. Tags

任意tagを持つ。

例：

```lisp
(:tags
 :domain
 :money
 :critical)

```

利用：

```lisp
(cl-spec:run-properties
 (cl-spec:properties-with-tag :critical))

```

---

# 33. Test profiles

実行コスト別profileを用意する。

```text
:smoke
:normal
:extended
:stress

```

Propertyごとに、

```lisp
(:trials (:smoke 10 :normal 100 :extended 1000 :stress 100000))

```

profileはこの4つに限る。`:trials`表がほかのキーを持つと`defproperty`は
`invalid-property-form`で拒否し、`run-property`・`run-properties`・`replay-property`の
`:profile`にほかの値を渡すと`invalid-argument`になる。表が指定profileを持たないときは
backendの既定試行数を使う。綴り誤りが既定試行数に黙って置き換わらないための制限である。

のように指定可能にする。

`run-property`・`run-properties`・`replay-property`は試行数を引数で受け取らない。試行数は
propertyの`:trials`表が決め、実行側は`:profile`でその項目を選ぶ（省略時は`:normal`、
resultを`:seed`に渡したときはそのresultのprofile）。
`check-function`と同じつもりでこれらに`:trials`を渡すと`invalid-argument`（argument
`:trials`）になり、`invalid-argument-reason`が`defproperty`の`:trials`節と`:profile`を案内する。

CIでは、

```text
PR
 → smoke / normal

nightly
 → extended

manual
 → stress

```

とする。

---

# 34. Ordinary test frameworksとの関係

本フレームワークはFiveAM、Rove等のunit-test frameworkを置き換えない。

役割：

```text
unit test framework
 → concrete example testing

cl-spec
 → executable specification
 → generative/property testing

check-it
 → low-level generation/shrinking engine

```

Property resultを既存frameworkのassertionとしてwrapper提供することは可能。

---

# 35. ASDF integration

推奨構成：

```text
my-project.asd

my-project
my-project/spec
my-project/test
my-project/property-test

```

Production runtimeに `check-it` を要求しない構成を可能にする。

`cl-spec/definitions` は宣言マクロ、定義の検証、登録と検索を提供する。
アプリケーションはこの ASDF system に依存し、
`cl-spec/definitions` package の公開シンボルで契約を定義できる。
同じ image で `cl-spec` を追加でロードすると、登録済みの定義を
共通の registry から取得して検査できる。

例：

```text
MY-PROJECT/SPEC
 → spec declarations only

MY-PROJECT/PROPERTY-TEST
 → check-it dependency

```

Clojure specも、spec自体はruntimeで利用可能にしつつ、generative testing backendをtest dependencyとして分離する設計を採っている。

---

# 36. Registry persistence

> **位置付け:** 一部実装。image内registryのみ。永続exportは将来構想。

初期バージョンではLisp image内registryのみとする。

将来的には、

```text
JSON
S-expression
SQLite

```

へのexportを検討する。

LLMによるoffline indexingにはJSON/S-expression exportが有用。

---

# 37. Macro design / Normalization

Macroはsyntax sugarとして扱い、runtime coreおよびSemantic IRとは分離する。

例えば、

```lisp
(defspec positive-money
  ...)
```

は概念的に、

```text
source form
  ↓
normalize-spec-form
  ↓
SPEC object (Semantic IR)
  ↓
register-spec
```

となる。

同様に `defproperty`、`defspec-function` もnormalized definition objectを生成してregistryへ登録する。

これにより、

- macro debuggingが容易
- programmatic registration可能
- LLM toolから動的生成可能
- DSLとIRを独立にversioning可能
- source formとnormalized formの両方をinspection可能

となる。

---

# 38. Introspection first

> **位置付け:** 実装済み。spec-data・property-data・function-spec-data・semantic-dataと、
> definition/resultの共通メタデータを提供する。外部JSONの変換はadapterが担当する。

全metadataはregistryとSemantic IRから取得可能でなければならない。

避けるべき設計：

```text
macroexpandしなければmetadataが分からない
compiled functionしか残らず意味が読めない
pretty printed stringしか取得できない
```

公開API（登録名またはdefinition objectを受け取る）：

```lisp
(spec-data (find-spec ...))
(property-data (find-property ...))
(function-spec-data (find-function-spec ...))
```

だけでsemantic informationを取得できる。

主要なdefinition objectは元S-expressionとnormalized representationの双方を保持する。

Introspection-firstの原則はconsumer側にも及ぶ。consumerはregistryが `find-spec` ・
`find-function-spec` ・`find-property` ・`properties-for` のように複数のindexへ分かれている
ことを知らなくても、あるsymbolについて何が分かっているかを問い合わせられなければならない。
`semantic-data` (specification §27) がその入口であり、consumerはregistryの内部構造を列挙する
必要がない。

---

## 38.1 Agent-facing schema v1

`schema-info`はLisp plist protocolのversion・必須メタデータ・列挙値・digestの範囲を返す。
`spec-data`、`property-data`、`function-spec-data`の各definition recordと、
`result-data`のresult recordは次のキーを必ず持つ。メタデータは公開APIが返すルートrecordに
集約する。`:children`・引数・戻り値・argument-schema内のspecは`:entity-kind :spec`を持つ
通常のIR投影であり、独立したdigest計算やbackend probeは行わない。

| キー | v1の意味 |
|---|---|
| `:schema-version` | 整数`1`。Lisp protocolのversion |
| `:record-kind` | `:definition`または`:result` |
| `:entity-kind` | `:spec`、`:property`、`:function-spec`。名前のnamespaceを区別 |
| `:definition-digest` | 新規出力は`fnv1a64-v2:`で始まる文字列。比較不能なら`NIL` |
| `:definition-digest-complete` | 保存された宣言と登録依存先を全て表現できた場合`T`、他は`NIL` |
| `:definition-digest-covers` | `:declaration-and-registered-dependencies` |
| `:capabilities` | `:generation`、`:shrinking`、`:instrumentation`のplist |

capture状態証拠（§17.3）の`:capture`の`:values`は、各completed bindingを
`(:name NAME :availability :collected :value VALUE)`または
`(:name NAME :availability :unavailable :reason :opaque-value :type TYPE)`の
明示的なtagged recordとする。`:availability`は`:collected`／`:unavailable`の列挙で
フレームワークのメタデータ、`:value`はアプリケーションのデータであり、`:collected`の
ときだけ現れる。値の形状から意味を推測しないので、捕捉した合法な値がunavailable plistと
同じ形でも`:collected`のまま`:value`に入る。取得値NILは`:collected`と`:value nil`で表し、
未取得と区別する。`:value`の有無はrecordのindicator位置で判定し、値位置に現れる
`:value`をkeyの存在と見なさない。`schema-info`の`:capture-value-states`が
`:availability`の列挙、`:capture-value-keys`がrecordのkey、
`:capture-value-type-forms`が`:type`の形（`:named`・`:anonymous-class`・
`:unknown`）を列挙する。
`:unavailable`の`:type`は通常のデータであり、名前を持つ型は名前symbol、名前を持たない
匿名CLOSクラスは`(:kind :anonymous-class :metaclass NAME)`、投影が名前を付けられない
型指定子は`:unknown`とする。`type-of`がライブな
classオブジェクトを返し得る場合でも、classオブジェクトを証拠に埋め込まない。なお、
`:values`を`((NAME . VALUE) ...)` alistとし、投影できない値を値位置の
`(:unavailable :reason :opaque-value :type TYPE)` plistで表す形は、公開v1契約ではなく
リリース前の実装shapeであり、互換性の対象にしない。

consumerは未知のキーを無視し、未知のversionを既知のschemaとして解釈しない。
v1の必須キーで`NIL`は「欠落」の代用ではなく、上表に定義した値である。
versionの無い旧recordは旧protocolとして扱う。新しい省略可能キーの追加はversionを維持し、
既存キーの意味や型を非互換に変更する場合はversionを上げる。

省略可能な追加キー`:digest-omissions`は比較不能の理由、`:digest-exclusions`は意図した対象範囲外を
表す。新しいdefinition recordは両方を持つが、旧v1 recordに存在しない場合は「未収集」と解釈し、
既知の空リストと同一視しない。

### 定義識別

`definition-digest`はdefinition object、または`(definition-digest name :entity-kind kind
:registry registry)`を受け取り、`(values digest complete-p omissions)`を返す。
digestの符号化方式はschemaやartifactのversionとは独立している。
`schema-info`の`:digest-algorithm`は現在の符号化方式`:fnv1a64-v2`を返す。
保存済み反例の再チェックとfixture結果のreplayでは、保存されたdigestの接頭辞で符号化方式を選ぶ。
同名のspec/property/function-specは独立したnamespaceである。
`definition-metadata`はspec・property・function-spec objectから上表のメタデータを返す。
custom-generatorはdigestの依存先としては扱うが、v1の独立したmetadata recordではない。
非対応objectをmetadataへ渡すと`type-error`、名前のdigestで`:entity-kind`を省略・誤指定しても
`type-error`となる。欠落した登録先は`NIL/NIL`。拡張の記述method内のプログラムエラーは伝播し、
比較不能へ黙って変換しない。

omissionsは`(:kind KIND :path PATH :target SYMBOL-OR-NIL :reason REASON)`のリストである。
kindは`:unresolved-reference`・`:opaque-definition`・`:missing-source`・`:opaque-value`・
`:uninterned-symbol`・`:resource-limit`。同じ対象・kind・reasonは最初の経路で一度記録し、
独立した欠落は走査上限内でまとめて返す。経路は安定した走査番号を使い、参照先は
`(:definitions ID :links KIND NAME)`、childは`(:definitions ID :children INDEX)`、不透明値は
`:declarations`以下の位置index列で示す。上限に達した場合は網羅性を主張せず、上限の理由を残す。

digestは保存されたsource form・正規化IR・説明文・documentation・tags・宣言metadataを基にする。
標準IRの制約を全てslotで表現できる場合は、元source formが無くても完全な記述となる。
参照されたspecと登録された
custom generatorのsource formを推移的に含む。全引数generatorも対象であり、呼び出し側の宣言を
変えずにgeneratorを再定義した場合もdigestが変わる。登録先を解決できない場合、custom-specの
ように標準記述では実装を表せない場合、関数述語だけでsource formの無いproperty/generator等は
`NIL/NIL`を返す。CLOSから与えたsource formは著者の宣言であり、実行closureとの同一性を証明しない。
標準クラスの未知のsubclassも既定では比較不能とする。拡張は`definition-description`を特殊化し、
宣言data・順序付きchild definitions・`(kind . name)`形式のregistry links・完全性の4値を返す。
独自の制約スロットと拡張種別を宣言dataに含め、実行コードを呼ばずに記述する責任を持つ。

対象関数・helper関数の実装、closureの捕捉値、外部状態、source location、backendや実行時optionsは
digestに含めない。`:definition-digest-complete T`はこの限定された範囲の完全性であり、実装が同じ、
契約が正しい、あるいはseedから同じ実行を再現できるという証明ではない。
`:digest-exclusions`は`(:target-implementation :helper-implementations :captured-state
:external-state :source-location :backend)`を返す。この意図した除外はomissionではなく、完全性を
`NIL`に変えない。

v2はpackage-qualified symbol・整数・有理数・浮動小数点数・文字・文字列・cons・配列をタグ付きで
符号化する。consと配列は各出現箇所で内容を符号化し、走査中の祖先への参照だけを参照番号で表す。
したがって、同じ非循環リテラルをコンパイラが共有してもdigestは変わらない。
保存済みの`fnv1a64-v1:`の照合では、共有と循環の両方を参照番号で表す従来の方式を使う。
どちらもprinter設定やユーザーpretty printerに依存せず、各character codeを4個のlittle-endian
octetとしてFNV-1a 64-bitに入力する。暗号学的hashではない。
不透明なオブジェクト、非interned symbol、移植可能に符号化できないNaN/無限大は比較不能。
definition objectは10,000個まで、符号化は
100,000ノード・1,000,000文字・CAR/配列の入れ子128段まで。長いCDR列は反復処理する。
整数のbit長は65,536まで、配列要素数は100,000まで。上限超過も`NIL/NIL`とし、切り詰めたdigestは返さない。
異なるLisp実装での浮動小数点型・array element type等の一致は保証しない。

### Capabilityと結果

backend拡張用の`backend-capabilities`は`backend spec &key registry`を受け取る。
backend無しは`:generation :unavailable :shrinking :unavailable`、query未実装のbackendは
両方`:unknown`。check-itはgeneratorの構築を試み、成功を`:available`、構築エラーを`:unavailable`
として返す。値を生成せず、custom generator・対象関数・SATISFIES述語を実行しない。
生成成功や契約を満たすdrawの存在を保証するqueryではない。

縮小を無効化したproperty、空tuple、rootがshrinkerを持たないcustom generator（参照経由を含む）、tuple/mappingの
全要素に縮小戦略が無い場合は`:shrinking :none`。listは要素がcustomでも長さを縮小できる。
他の`:available`は縮小戦略の存在だけを意味し、要素ごとの縮小可能性や
必ず有効な縮小候補が得られることを保証しない。`:instrumentation`はcoreのみでは`:unavailable`。
`cl-spec/instrument`をloadすると、対応する通常関数のfunction-specに対して`:available`となる。
spec・property・未定義関数・非対応targetには`:unavailable`を返す。
これは有効化状態ではなく利用可能性であり、現在の有効化状態は`instrumented-function-p`で確認する。
capabilityは現在のbackend・任意module・targetに依存するがdigestには含めない。
捕捉済みmetadataのない手組みresultでは、instrumentationを含む全capabilityを`:unknown`とする。

`run-property`と`check-function`は生成開始前に定義のメタデータを捕捉する。
capability probe用の捨てるgeneratorは構築せず、backendが実行用generatorの構築時に捕捉した
`:capabilities`をoutcomeへ任意で返す。`:generation`と`:shrinking`の有効な列挙値が必須であり、
不正なreportは`invalid-backend-result`となる。未報告のbackendは結果で`:unknown`となる。
`definition-metadata`の`:capabilities`引数はこのprobeを省略するための明示的なreport指定である。
instrumentationは別systemの責務なので、generator backendのreportでは有効化されない。
`property-result-schema-metadata`と`property-result-budget`で保存値を読める。
`result-data`は保存したメタデータと`:name`、`:status`、必須の`:trials`、`:budget`、`:rejected`、
`:seed`、`:profile`、`:elapsed`、`:counterexample`、`:shrunk-counterexample`、`:shrunk-outcome`、
`:failure`、`:shrunk-failure`を返す。failureは捕捉済みの引数・status・reason・signature・explanation・
value・condition-reportを持つ。失敗の無い箇所は`NIL`。condition objectの代わりに捕捉済みreportを返す。
返すcons/配列はsnapshotされる。これはconsumerによる返却dataの変更から保存済み証拠を保護するためで、
任意のオブジェクトをJSON化したり復元可能にしたりするAPIではない。
`:trials`の型は`:record-kind`に従う。propertyのdefinitionではprofile table、resultでは実行件数であり、
互換性を維持するため既存キーを改名しない。Function Specのbudget readerは共通resultのslotを読む。
実行後にregistryを変更しても過去のresultのdigest・omissions・exclusionsは変わらない。
`:options`と`:provenance`も実行前に捕捉する。provenance内の`:collection-states`は各fieldについて
`:known`（収集済み）、`:unknown`（収集を試みたが不明）、`:not-collected`（未収集）を区別する。
未指定のtarget revisionは互換性のため値を`:unknown`とし、collection stateを`:not-collected`とする。
手組みresultに保存メタデータが無ければ
digestは明示的に比較不能となり、budgetは不明なら`NIL`となる。
実行途中に著者が依存定義や外部状態を変更することをfreezeする機能ではない。

cl-mcp adapterは既存のJSON `schema_version`と別に、describe/checkの`core_schema`へこの
メタデータを投影する。新coreでは捕捉済みresultのdigestを優先する。不完全・未対応versionを旧方式で
hashし直して「一致」にしない。versionを持たない旧cl-specのみ従来のadapter digestへfallbackする。
JSONの型表現、可逆なreplay artifact、値の復元は引き続き別protocolの課題である（§73.1 D3/D7）。

---

# 39. Property definition object

概念クラス：

```lisp
(defclass property-definition ()
  ((name ...)
   (variables ...)
   (specs ...)
   (body ...)
   (function ...)
   (targets ...)
   (kind ...)
   (tags ...)
   (documentation ...)
   (source-location ...)
   (options ...)))

```

`body` は可能なら元S-expressionも保存する。

これはLLMにとって重要である。

compiled functionだけではpropertyの意味を読むことができないため。

---

# 40. Side-effect property

> **位置付け:** 要件（現状は未保証）。以下のsetup/cleanup構文と実行規則は未実装。

副作用を伴うpropertyも許可する。

ただし状態セットアップ/cleanupを明示できるようにする。

例：

```lisp
(defproperty transaction-rollback
    ((scenario transaction-scenario))

  (:setup
   (make-test-database))

  (:cleanup
   (destroy-test-database))

  (:kind :failure-semantics)

  ...)

```

現在のMVPではsetup/cleanup DSLを提供しない。
副作用のあるPropertyを実行する場合は、呼び出し側が各実行の状態初期化と後始末を担う。
状態の独立性を確保できないPropertyに対して、replayやshrinkingの再現性を保証しない。
正式なtrial・縮小候補ごとのlifecycleは§72.4・§73のD5で定める。

---

# 41. Stateful property testing

逐次実行する状態機械を `defstate-machine` で `:kind :state-machine` のPropertyとして
登録できる。最初の束縛は `(変数 コマンドのSpec list-ofのオプション...)` で、
一試行に一つのコマンド列を生成する。コマンドはkeywordまたはkeywordで始まる
proper listであり、後者では引数を `tuple` などのSpecで制約できる。

```lisp
(defstate-machine withdrawal-history
    (commands (member :withdraw :cancel :balance) :max-length 12)
  :model :new :target (make-account)
  :model-step #'step-model :target-step #'apply-command
  :invariant (lambda (status account) (eq status (account-status account))))
```

各試行、縮小候補、直接再検査の開始時に `:model` と `:target` を評価する。両者が
独立した初期状態を用意する責任は定義者が持つ。それぞれのstepに現在の状態と同じ
コマンドを渡し、次の状態と観測値をちょうど2値で受け取る。観測値が `:compare`
（省略時は `equal`）で一致した後、更新した状態に `:invariant` を検査する。
この不変条件は初期化直後にも検査する。`:enabled` が現在のモデルとコマンドを
拒否するとその列は `:rejected` となり、そのコマンドのstepを実行しない。

最初の観測不一致または不変条件違反で `:failed`、コールバックがerrorを通知すると
`:error` を記録する。失敗したコマンドと0始まりの位置はexplanationに入る。
縮小では失敗種別とコマンド名を一致させる。コールバックerrorの場合は実行phaseと
条件型も一致させる。位置はfailure identityに含めず、不要な前置コマンドを削除できる。

`replay-property` はseedから再生成する。`check-state-machine` は与えた列をcoreで
一回実行する。通常のv1反例artifactには具体的な列を保存し、独立した初期状態を
用意できる場合に `:state-policy :stateless` で直接再検査する。SBCLとcheck-itを使う
実行例ではseed 2で生成した8コマンドが `(:withdraw :cancel :cancel)` に縮小し、
二度目の取消で残高100に対して110を観測する。モデルに基づく次コマンドの生成、
並行実行や外部状態の復元は将来の拡張範囲とする。
[実行手順とAPI](guides/state-machine-walkthrough.md)

---

# 42. Metamorphic testing

> **位置付け:** 設計方針。Property本体で記述可能。専用kindの追加は将来構想。

正解出力が簡単に分からない処理に対し、

```text
入力を変換すると
出力がどう変わるべきか

```

をpropertyとして書く。

例：

```text
sort(reverse(x)) = sort(x)

```

LLM生成コードやML/数値処理にも適用しやすいため、将来 `:metamorphic` kindを追加してもよい。

---

# 43. Mutation testingとの連携

> **一部実装** 1.4.0から手書きの誤実装を比較できる。外部mutation engineとの連携は将来構想である。

任意システム`cl-spec/mutation`で、決定的な純粋関数を同じ関数契約で比較できる。
引数と返り値は数値・シンボル・文字に限る。専用のregistryで`cl-spec/mutation:target`に
契約を宣言し、`cl-spec/mutation:check-mutations`に基準実装と比較対象を渡す。
正しい別実装を拒む契約と、既知の誤実装を見逃す契約の両方を調べられる。

固定例（`:fixed`）だけなら生成backendは不要である。seedと試行回数を指定すると、
基準実装で採用された共通入力の検査（`:common`）と、最初の失敗で止まる通常の生成検査
（`:generated`）も別々に報告する。誤実装を検出したと判定するには、元の失敗入力で
基準実装が通り、指定した条項の違反が誤実装で再現する必要がある。検査に通った
誤実装を見逃しと判定するには、指定した固定例で基準実装との差を確認する必要がある。

誤実装の自動生成や同値性の推論は行わない。外部のmutation engineと連携して
property suite全体のmutation scoreを算出する仕組みは未実装である。
[契約の評価手順](guides/mutation.md)と[比較実験](../eval/README.md#function-contract-mutants)を参照。

---

# 44. LLMによるProperty生成

> **位置付け:** 将来構想。候補生成の運用要件は§45・§72.2を参照。

将来的な重要機能。

LLMに、

```text
function implementation
type declarations
docstring
unit tests
call sites

```

を提示し、

```text
candidate properties

```

を生成させる。

ただし自動生成propertyを即座にtrusted specificationとして扱ってはならない。

状態：

```text
:experimental
:reviewed
:trusted
:deprecated

```

などをproperty metadataとして持つことを検討する。

---

# 45. Trust model

> **位置付け:** 要件（現状は未保証）。trust metadataの自動付与・昇格制御は未実装。

Property自体も間違う。

したがって、

```text
implementation
vs
specification

```

を単純に「propertyが絶対正しい」と扱わない。

Property metadata：

```lisp
(:status :reviewed)

```

候補：

```text
:experimental
:reviewed
:trusted
:deprecated

```

LLM生成propertyはデフォルト：

```text
:experimental

```

とする。これは目標運用であり、現在の`defproperty` DSLによる自動設定ではない。
`:status` clauseの構文や強制機構は未実装である。

trustはPropertyの由来・レビュー状態であり、正しさの証明でも実行権限でもない。
実装との同時変更、契約の削除・弱体化、承認後の内容変更を追跡する要件は§72.2に定める。

---

# 46. Property quality

以下のようなpropertyは弱い。

```text
result >= 0

```

実装が常に0でも通る。

良いpropertyの例：

```text
roundtrip
conservation
equivalence
idempotence
reference implementation comparison
state invariant

```

ただし分類名だけでPropertyの強さは決まらない。冪等性だけなら定数関数でも満たせる。
roundtripだけでは双方の実装が同じ誤りを共有する場合を排除できない。
独立した具体例・境界値・参照実装・失敗時の性質を組み合わせる。
Framework documentationではproperty設計guideを提供する。

---

# 47. Error taxonomy

> **位置付け:** 設計方針。以下は目標taxonomyであり、現行resultのstatus一覧ではない。

構造化されたfailure categoryを定義する。

```text
:generator-error
:precondition-exhausted
:property-failed
:property-signaled
:spec-violation
:timeout
:backend-error
:internal-error

```

LLMが原因を判別しやすくする。

---

# 48. Timeout

threaded SBCL上のcheck-it backendでは、`run-property`と`check-function`の
`:options`にwall-clock秒数を指定できる。

```lisp
(run-property 'foo :options '(:timeout 5 :trial-timeout 1 :cleanup-timeout 1/2))
```

`:timeout`はregistry解決などの準備、生成と縮小を含む全体予算、
`:trial-timeout`は各trialおよび
縮小候補の予算、`:cleanup-timeout`はfixture cleanupの上限である。
setupや評価を中断してもcleanupを実行し、期限後はその上限までの猶予を取る。
時間制限を有効にしてcleanupの上限を省略した場合は1秒とする。
中断に伴う猶予はフックごとに適用する。

縮小候補が試行期限に達したとき、必要なfixture cleanupが完了すれば候補を棄却し、
縮小レポート（§16.1）の`:timed-out-candidates`に加算する。期限がcleanup中に来た場合、フックは
開始時からのcleanup予算と外側の期限の範囲で続行できる。通常trialでは試行期限も
実行中のcleanupを中断する。

実行を停止する期限切れでは、結果のstatusは`:timeout`となり、
`:timeout`レコードに制限の種類、1始まりのtrial番号、到達phase、
該当する場合はcleanupの結果を記録する。同じ中断に対して複数のフックが実行された
場合は、最初に未完了となったcleanupの結果を記録する。既に観測した反例と
採用済みの縮小結果を保持する。replayは保存したoptionで新しい時計を開始する。
内側の時間制限付きfixture cleanupを通る非局所脱出を、外側のrunまたはtrialの中で
捕捉する場合、フック中に期限を迎えたら捕捉後の処理に進む前にタイムアウトする。
外側のcleanupフック内で捕捉する場合も、そのフックの期限に同じ規則を適用する。
脱出先が期限の適用範囲の外にある場合、フック中に迎えた期限はロールバックを妨げず、
元の脱出が呼び出し元に届く。フック終了時にまだ迎えていない期限は引き続き有効であり、
その後のロールバック中や、ロールバックが外側の実行内に制御を戻した後にも発火する。
ロールバックが外向きの脱出を生成試行のProperty内へ差し戻す場合、
`defproperty` は本体の最上位の式から次の式へ進む前に、述語の実行開始後に保留された
期限を確認する。入れ子の実行では外側の実行や試行の期限も対象になる。
既存の宣言には再コンパイルでこの確認を追加できる。ロールバック中に別の述語を直接
呼び出しても、呼び出し元の保留中の期限は通知しない。
ループの次の反復など一つの式の中で処理を再開する場合や、述語を手書きする場合は、
再開点に `check-deadline` または `with-deadline-checkpoint` を置ける。
`check-deadline` は現在のスレッドで適用される未通知の期限のうち最も早い元の絶対期限を
確認する。続行できる場合はNILを返す。期限が切れている場合は、保存したcleanupの
結果を保持して通常のタイムアウト経路で通知する。cleanupのために一時停止された
外側の期限は、そのcleanup内のチェック対象から外す。cleanup自身の期限は確認する。
`with-deadline-checkpoint` は本体から戻った地点で同じチェックを行い、続行時は
本体の多値を保持する。外向きの脱出は通常の非局所脱出として呼び出し元へ届く。
32ビットx86版WindowsのSBCLではcleanupに脱出先が渡らないため、最初の脱出を
内側で捕捉する場合にも、再開点で明示的に期限を確認できる。
割り込みを遅延するコードには実行ホストでの監督が必要である。


---

# 49. Dangerous operations

Property testでは大量のランダム入力を実行するため、

```text
network
production DB
filesystem destruction
external API

```

へのアクセスを不用意に行わない。

将来的にproperty metadata：

```lisp
(:effects (:database))

```

などを持たせてもよい。

MCP経由での実行ポリシーにも利用できる。

---

# 50. Package / System設計

production runtimeとgenerative testing backendを分離する。

推奨ASDF system構成：

```text
cl-spec/definitions
  declaration macros
  semantic IR
  normalization and definition validation
  registry protocol

cl-spec
  cl-spec/definitions
  validation
  structured explain
  introspection

cl-spec/check-it
  check-it generator compiler
  property execution backend
  shrinking / replay integration

cl-spec/instrument
  runtime function instrumentation

cl-spec/tests
  framework自身のtests
```

packageの内部分割例：

```text
CL-SPEC/IR
CL-SPEC/REGISTRY
CL-SPEC/NORMALIZE
CL-SPEC/VALIDATOR
CL-SPEC/EXPLAIN
CL-SPEC/GENERATOR
CL-SPEC/PROPERTY
CL-SPEC/FUNCTION-SPEC
CL-SPEC/INTROSPECTION
CL-SPEC/CONDITIONS
CL-SPEC/CHECK-IT
```

public package：

```text
CL-SPEC
```

`cl-spec` coreは可能な限り軽量に保ち、`check-it`をproduction dependencyとして強制しない。

# 51. MVP API

> **位置付け:** 目標API一覧。現在利用できる機能は§0.2を参照する。

最初の実用版では以下に絞る。

## Spec

```lisp
defspec
find-spec
list-specs
validp
validate
explain
explain-data

```

## Generators

```lisp
defgenerator
register-generator
find-generator
list-generators
custom-generator
custom-generator-name
custom-generator-function
custom-generator-documentation
custom-generator-source-form
custom-generator-source-location
spec-generator-name
generator-for
sample

```

## Functions

```lisp
defspec-function
find-function-spec
check-function
check-call

```

## Properties

```lisp
defproperty
find-property
list-properties
properties-for
run-property
run-properties
replay-property

```

## Introspection

```lisp
describe-spec
describe-property
spec-data
property-data
semantic-data

```

---

# 52. MVPでサポートするSpec

> **位置付け:** normalization・validationの対応範囲。generatorの自動導出範囲とは異なる。

裸の名前はCL型名または登録Spec参照となる。複合CL型は`(type (integer 0 *))`のように
明示する。rangeは`(range lo hi)`または`(range integer lo hi)`・`(range real lo hi)`を用いる。
基底型を省略したときの実効型は`real`である。基底型に`nil`を明示した
`(range nil 0 1)`は正規化時に`invalid-spec-form`を通知する。
現在の`defspec`は名前とSpec formに加えてoption節を受け付け、§11の`(:generator NAME)`を
実装している。他のoption節は拒否される。

```text
Common Lisp type
predicate
AND
OR
NOT
MEMBER
numeric range
list-of
vector-of
tuple
nullable
instance-of

```

---

# 53. MVPで対応しないもの

最初から以下は実装しない。

```text
static type checking
dependent types
SMT solving
automatic formal proof
full CLOS protocol specification
model-directed command generation and concurrent state machines
parallel property testing
distributed testing
automatic mutation testing
Coalton integration
automatic source-code rewriting

```

これらは後続phaseとする。

---

# 54. Implementation phases

> **位置付け:** 実装計画。phase一覧は完了状況を示さない。現状は§0.2を参照する。

## Phase 0: prototype

目的：

`defspec → generator → check-it → defproperty`

が一周することを確認。

実装：

```text
registry
primitive spec
check-it adapter
defproperty
run-property
shrinking result

```

---

## Phase 1: usable MVP

追加：

```text
function specs
automatic function check
structured result
seed replay
source location
tags
property kind
introspection
ASDF test integration

```

この段階で既存Common Lispプロジェクトへ実戦投入可能とする。

---

## Phase 2: LLM integration

現在はこのphaseに挙げる`explain-data`や一部introspectionを先行実装している。
一覧の順番は、全機能がそのphaseで初めて提供されることを意味しない。

追加：

```text
structured JSON-like API
properties-for-symbol
explain-data
cl-mcp adapter
related semantic data
LLM-oriented diagnostics

```

---

## Phase 3: runtime contracts

追加：

```text
instrument
uninstrument
function argument validation
return validation
condition integration

```

---

## Phase 4: advanced PBT

当初の追加候補のうち、逐次state-machine testingの実装範囲は§41に記載した。
残る候補に次がある。

```text
model-directed command generation
dependent generators
better shrinking
property coverage
mutation testing integration
parallel trials

```

---

## Phase 5: typed integration

Coaltonとの統合を検討する。

例えば：

```text
Coalton static type
       +
CL-SPEC dynamic specification
       +
property tests
       +
runtime state

```

Coaltonは型情報やcode generationに対するinspection APIを持つため、将来的には同じsemantic interfaceからCoaltonの静的情報も公開できる。

---

# 55. Coalton integration構想

> **位置付け:** 将来構想。MVP対象外。

将来、

```lisp
(import-coalton-type ...)

```

などにより、

```text
Coalton type
→ spec
→ generator

```

を一部自動化できる可能性がある。

ただし、

```text
type inhabitation

```

と、

```text
valid domain value generation

```

は同じではない。

したがって自動generator導出には限界がある。

---

# 56. CI推奨

CIでは最低限、

```text
compile
unit tests
property tests

```

を実行する。

推奨：

```text
Pull Request:
  100 trials/property

main:
  1000 trials/property

nightly:
  10000+ trials/property

```

実際のtrial数はpropertyのコストに応じて調整する。

---

# 57. Failure artifact

> **位置付け:** 要件（現状は未保証）。artifactの自動保存・永続replay形式は未実装。

CI failure時には以下を必ず保存する。

```text
property name
seed
original counterexample
shrunk counterexample
condition
backtrace optionally
source location
framework version
check-it version

```

LLM coding agentがCI failureから直接再現可能にする。

---

# 58. Versioning

> **位置付け:** 将来構想。contractの自動互換性判定は未実装。

Specは実質的にAPI contractである。

Spec変更：

```text
widening
narrowing
semantic change

```

を将来的に比較できると有用。

例：

```text
old:
(integer 0 *)

new:
(integer 1 *)

```

は入力domainのnarrowing。

API compatibility analysisへの応用が可能。

---

# 59. Performance policy

Specを通常のproduction execution pathへ強制的に入れない。

```text
declarations
registry

```

自体は軽量に保つ。

高コストな、

```text
check-it
generative tests
instrumentation

```

はdevelopment dependencyとして利用可能にする。

---

# 60. セキュリティ

LLM/MCPからpropertyを実行する場合、

property bodyは任意Common Lisp codeである。

したがってframework自体でsandboxingができるとは考えない。

MCP側で、

```text
trusted project only
explicit tool permissions
isolated test environment

```

を管理する。

---

# 61. 主要な設計判断

### 決定1

`check-it` はbackendとして使用する。

上位DSLを `check-it` 固有APIへ密結合させない。

### 決定2

SpecとPropertyを分ける。

### 決定3

Propertyと対象symbolの関係を明示する。

### 決定4

metadataはruntime registryへ保存する。

### 決定5

LLM用structured representationを第一級機能とする。

### 決定6

既存Common Lisp関数の書き換えを必須としない。

### 決定7

Propertyはテストコードではなくsemantic specificationとして扱う。

---

# 61.1 先行プロジェクトからの設計判断

## Schemata

Common LispのSchemataは、以下について重要な先行例である。

- CLOSによるschema object hierarchy
- `defschema`からruntime objectへのnormalization
- named schema registry
- Common Lisp typeとの統合
- schema composition
- schemaから`check-it` generatorを生成する試み

一方でcl-specではSchemataを直接dependencyまたはfork元とはしない。理由：

- 主目的がserialization / data validation寄りであり、program semantics中心のcl-specとは軸が異なる。
- core dependencyがcl-specのMVPには過剰である。
- generator実装が未完成であり、`check-it`内部APIへの密結合を含む。
- structured explain、function semantics、property graph、LLM introspectionの要件が大きく異なる。

したがって、CLOS schema設計、CL type integration、DSL normalizationの実例として参考にする。

## Malli

ClojureのMalliはarchitecture referenceとして特に重要である。以下を参考にする。

- schemaをdata / IRとして扱う設計
- registry protocolと複数registry実装
- validator / explainer / generator等をschemaから生成するcompiler型architecture
- structured explainをprimary dataとしhuman readable outputを分離する設計
- function schemaとinstrumentation
- generative function checking

ただしcl-specはMalliのCommon Lisp移植を目的としない。

cl-spec独自の中心は、

```text
Common Lisp program symbol
  + function spec
  + property relationships
  + source/runtime/CLOS metadata
  + compiler diagnostics
  + LLM/MCP introspection
```

から **program semantic graph** を形成する点にある。

## 基本方針

```text
Schemata
  → Common Lisp上のschema implementation patternを参考

Malli
  → Semantic IR / compiler / registry architectureを強く参考

check-it
  → 初期PBT backendとして直接利用

cl-spec
  → 独立実装
```

---

# 62. Clojure specとの差別化

Clojure specから以下を強く参考にする。

```text
spec registry
predicate-based specification
function specification
validation
instrumentation
generator derivation
generative testing
documentation integration

```

Clojure spec自身も、仕様記述の労力をvalidation、error reporting、instrumentation、test-data generation、generative testingへ最大限再利用することを主要目標としている。

本フレームワークではさらに、

```text
LLM introspection
explicit property registry
property-to-symbol relationship
CLOS/MOP integration
condition/restart integration
MCP exposure

```

を重視する。

---

# 63. Haskell型システムとの関係

本フレームワークはHaskell型システムを再現しない。

Haskell：

```text
invalid program
→ type checker rejects before execution

```

本フレームワーク：

```text
executable specification
→ generated execution
→ counterexample

```

したがって保証の性質は異なる。

しかしLLM coding agentにとっては、

```text
generate
→ execute
→ minimal counterexample
→ repair

```

というfeedback loopを構築できる。

---

# 64. Common Lispであることの強み

Common Lispでは以下を同一imageから取得できる。

```text
source definitions
runtime objects
CLOS classes
generic functions
methods
method combinations
compiler diagnostics
conditions
restarts
specifications
properties

```

これをcl-mcp等からLLMへ公開すると、

```text
Common Lisp image
=
semantic oracle

```

として利用できる。

---

# 65. 最終的なシステム像

```text
                     Source code
                         │
           ┌─────────────┼──────────────┐
           │             │              │
      CL declarations   Specs       Properties
           │             │              │
           │             ▼              ▼
           │        Spec Registry   Property Registry
           │             │              │
           │             └──────┬───────┘
           │                    │
           │             Generator Layer
           │                    │
           │              check-it backend
           │                    │
           │            Property execution
           │                    │
           └──────────────┬─────┘
                          │
                    Structured results
                          │
                         MCP
                          │
                         LLM
                          │
                    source modification
                          │
                          └────────→ repeat

```

---

# 66. 成功条件

本フレームワークの成功は、DSLの美しさではなく以下で評価する。

## 人間に対して

- 仕様がコードから読み取れる
- propertyを書く負担が過度でない
- failureが理解しやすい
- 既存プロジェクトへ段階導入できる

## LLMに対して

- 対象symbolの契約を問い合わせ可能
- 関連propertyを自動発見可能
- propertyを個別実行可能
- minimal counterexampleを取得可能
- seedから再現可能
- 修正後に関連propertyだけ再実行可能

## 工学的に

- production runtimeへの依存を最小化できる
- check-itを交換可能
- property/spec registryを外部からinspection可能
- Common Lispの通常の開発スタイルを破壊しない

---

# 67. 最初に実装すべきvertical slice

最初の実装ではProperty runnerだけを急がず、Semantic IRの価値が一周することを確認する。

```lisp
(defspec positive-integer
  (and integer
       (range 1 *)))
```

これに対して、

```lisp
(find-spec 'positive-integer)
(spec-data 'positive-integer)
(validp 'positive-integer 10)
(explain-data 'positive-integer -1)
(sample 'positive-integer)
```

が動作する。

`spec-data` の概念結果：

```lisp
(:name CL-USER::POSITIVE-INTEGER
 :kind :and
 :source-form (AND INTEGER (RANGE 1 *))
 :children
 ((:kind :type :type INTEGER)
  (:kind :range :min 1 :max :unbounded)))
```

上の例は説明のため省略している。実際の`spec-data`は全ノードで同じキー集合
（`:name` `:kind` ノード固有キー `:source-form` `:source-location`）を返し、
`:children` は子を持つノードにのみ付く。値によってキーが出没しないほうが、
JSON/MCP投影の消費側を壊しにくい。

次に、

```lisp
(defproperty addition-preserves-order
    ((x positive-integer)
     (y positive-integer))
  (:about +)
  (:kind :monotonicity)

  (> (+ x y) x))
```

を追加し、

```lisp
(properties-for '+)
(run-property 'addition-preserves-order)
```

までを通す。

内部フロー：

```text
DEFSPEC
→ normalize
→ Semantic IR
→ registry
→ validator / explainer / generator compilation

DEFPROPERTY
→ Property IR
→ registry / reverse index
→ check-it backend
→ structured property result
```

このvertical sliceが完成してからfunction specs、instrumentation、MCP integrationへ進む。

---

# 68. 初期テスト方針

framework自体にもproperty testingを使う。

特に、

```text
generator outputs always satisfy spec

successful validation implies VALIDP

replay(seed) reproduces generated sequence

registry lookup is stable

spec composition obeys boolean semantics

```

などをpropertyとして記述する。

自身が提供する仕組みを自身の品質保証に使う。

## 68.1 実行可能な自己仕様

`cl-spec/specs`を読み込むと、`specs/`以下の`defspec`・`defspec-function`・
`defproperty`・`defgenerator`が現在のregistryへ登録される。
通常のcore読み込みからは分離し、Rove・check-it・instrumentationには依存しない。
生成検査の実行時だけbackendを別途読み込む。関数の自動instrumentationは行わない。
registryを消去・交換した場合は`cl-spec/specs:register-specifications`で再登録できる。

| 記述対象 | 実行可能な保証 |
|---|---|
| `validp` | 判定できた場合はbooleanを返す。参照深度超過・非生産的な参照循環・未定義の参照先は下記の共通caseで検査する |
| `validate` | 適合値は同一オブジェクトを返し、不適合値は`spec-violation`を通知する。参照エラーには共通caseを適用し、拒否時の条件・errorsの一致はPropertyでも検査する |
| `explain-data` | 判定できた場合は必須field、valid/errorsの整合性、対象値の同一性を検査する。参照エラーには共通caseを適用する |
| `compile-validator` / `compile-explainer` | spec IRから関数を返す |
| `spec-data` | v1 definition envelope、digestの完全性とomissionの整合性、kind・source-formの保持 |
| `definition-digest` | keyword registryを省略・指定した定義のdigest主値を検査 |
| `find-spec` | optional registryの省略時は現在のregistry、指定時はそのregistryから検索 |
| `trial-observation-outcome` | 未収集、returned全値、signaled条件診断を表すdata |
| `custom-generator-shrinker` | generatorの縮小関数またはNILを返す |
| digest詳細 | 第3戻り値とmetadataのomissionsの一致。意図したexclusionsは完全性を損なわない |
| `semantic-data` | 対象symbolと関連Propertyの保持 |
| 正規化 / `normalize-spec-form` | IR再正規化の同一性、source-formの保持。不正DSLの有限例には`invalid-spec-form`と非空reasonを要求 |
| 検証の意味論 | compiled validator・validp・explainの一致、AND/OR/NOTの真理条件 |
| `schema-info` / `make-hash-table-registry` | v1 schema metadataの必須keyと、新規registryが空であること |
| `function-spec-data` / `property-data` / `definition-description` | v1 envelopeと宣言projectionの必須key。`function-spec-data`はcase名・順序・guard・outcome、capture名・順序・source form、caseごとのstate-postも保持する（追加Property） |
| `result-data` | v1 result envelopeの必須keyとstatus。state-post違反・capture error・case選択停止のstate evidenceを保持し、captureしたNILと未取得を区別する（追加Property） |
| `registry-register-property` | 明示的なtargets/tagsの新規登録・同名置換・不正索引引数の拒否を、`:capture`/`:state-post`で検査する。シナリオ種別のkeywordを`:fresh` fixtureのrecipeとし、試行ごとに専用registryを再構築する。失敗はartifactとして保存でき、`recheck-counterexample`の`:state-policy :fixture`で1回再構築して再検査できる |
| `property-call-arguments-p` / `property-named-arguments` | 生の呼出し形と束縛へのprojection |
| `property-argument-schema` / `function-spec-argument-schema` | 引数schemaがSemantic IRのspecオブジェクトであること |
| `make-counterexample-artifact` / `recheck-counterexample` | 通常のpropertyで小さな保存可能な述語違反が起きた場合、artifactの元の反例・縮小反例と選択を照合する。失敗のないrunは`:not-failure-evidence`で拒否する。保存した反例を再検査できる |
| `deserialize-counterexample-artifact` | 不正な保存artifactをreader評価なしで拒否する |
| `validate-definition` | 妥当なprogrammatic定義はオブジェクトの同一性を保つ |
| `check-fixture` / `fixture-check-data` | fixtureを欠く宣言は対象関数の定義の有無にかかわらず拒否する。fixtureありの自己契約は定義済みの対象を検査する。直接検査の成功・違反・事前条件による拒否・エラーについて、保存したrecipe、判定、cleanup状態、呼出し証拠をprojectionと照合する |
| `check-state-machine` | 状態機械オブジェクトと、その機械のSpecが許すコマンド列について、入力の記録と判定・失敗種別の整合を検査する。専用カウンタの意味論はProperty `counter-machine-reports-first-dropped-increment` が最初の取りこぼしの位置・期待値・観測値を照合する（§41） |
| `check-contracts` / `judge-contract-result` | 同じ名前を持つ関数契約とPropertyを選び、seed順と各結果の種別・対象・試行数を照合する。生成試行がすべて成功しても、未到達caseを固定例だけが通過した場合は、生成試行の証拠不足を報告する |
| `check-deadline` / `with-deadline-checkpoint` | 満了していない場合に戻り値の個数と外向きの脱出を保持する。threaded SBCLでは対象呼出しとfixture cleanupで満了させ、停止したphase・元の時間制限・cleanupの結果を照合する |
| カスタム全引数縮小 | 候補の評価順と予算の消費を固定列で検査する。無効入力、重複、成功、別の失敗を含む列から同じ失敗だけを採用し、次の候補列が残予算を超えた場合は、そこまで採用した反例を保持する |
| `register-law-set` / `requirements-data` / `list-requirement-targets` / `check-requirements` | scope付きの要件について、対象の検索、宣言元の集合、実行仕様との紐付けを検査する。仕様が未登録のときは実行結果を持たず、登録後に失敗したPropertyからは違反の証拠を保持する |
| `register-law` / `register-requirements` / `assess-requirements` | 保存した証拠を使い、必要試行数を引き上げた場合は証拠不足、法則のrevisionを変更した場合は古い証拠と判定する。再評価前後の対象呼出し回数を照合する |
| `format-check-summary` | 保存したfixture検査の実行結果と評価を一行の文字列で返す |
| `evidence-summary` / `assess-evidence` | 直接fixtureの実行結果からchecked件数（0か1）を照合する。単一の`:min-checked-trials`要件について任意の正整数の閾値と不足件数を検査し、空のpolicy、ベクタで渡した要件、不正なversion・kind・countを拒否する |
| `coverage-schema` / `coverage-data` | 入力schemaのdigestが得られる宣言では、coverage discoveryのdigestと完全性を照合する。直接fixtureでは保存した計測値または未測定理由を照合する |
| 生成実行のcoverage | 通常試行は任意キーを含み、採用した縮小候補はそのキーを省く固定列を使う。各計測段階の通常試行数は1、キーありの件数は1、キーなしの件数は0とし、`coverage-data`・`result-data`・`evidence-summary`の報告を照合する |
| 必須位置引数の整数coverage | `(range integer -1 1)` を直接宣言した関数の単発検査で、境界と符号の件数を独立に照合する。観測時は実在する有限端だけを境界とし、`:exercise` の対象は従来のplistに限る。詳細は[入力カバレッジ](guides/coverage.md#required-integer-arguments)を参照。 |
| 状態フレーム | 許可済みキーへの更新は成功する。別のキーの追加・置換・削除ではobserver名、キー、変更前後の存在と値を照合する。呼出し後にテーブルを変更しても、保存済みの違反証拠は検査時点の状態を保持する |
| `observation-failure-p` / `failure-identities-match-p` | 失敗観測の判定とfailure identityの反射性 |
| registry往復 | `register-*`→`find-*`の同一性、`register-*`の戻り値と`find-*`のfound-p（未登録名はNIL・NIL）、`registry-clear`がregistryを返すこと、`list-*`の含有、逆引きindexの更新、4種すべての定義に対する`clear-registry`の空化、名前順でない登録に対する`list-*`・逆引き問い合わせのソート順、4種すべての同名再登録による置換、異なるpackageの同名symbolを別entryとして保持し名前・package名の順に並べること |
| registry protocol適合性 | `check-registry-implementation`が、`registry-conformance-names`の契約・Propertyを任意の`REGISTRY-*`実装に対して実行する。対象registryは`*registry-constructor*`から作られ、実装判定は`registry-implementation-p`が15個の総称関数の主methodの適用可能性で行う |
| `explain` / `compile-explainer` | 描画とcompiled explainerが`explain-data`と一致 |
| DSL網羅 | MEMBER/VECTOR-OF/PLISTの真理条件、field errorのpath、surface macroの不正宣言拒否 |
| コレクション制約 | LIST-OF/VECTOR-OFの長さ・一意性の真理条件と`:too-short`/`:too-long`/`:duplicate-element` |
| runner再利用 | seedからのreplay一致、artifactのserialize/deserialize往復 |
| instrumentation | status形状、`instrumented-function-p`/`uninstrument-function`、install/uninstall往復と未契約拒否 |

`cl-spec/specs:contract-names`と`property-names`が対象名を返す。
`function-spec-data`・`property-data`・`properties-for`を通して、cl-mcp等からも
人間向け文書の解析なしに参照できる。Propertyには`:cl-spec-self` tagを付ける。
これは本文の設計意図・非機能要件を置き換えるものではなく、検査可能な部分の一次記述である。

生成器は整数・文字列・NIL・T・list・vectorの値と、type・range・AND・OR・NOT・
nullable・list-of・tupleの有限DSL例を生成する。公開契約の入力domainをこの標本集合だけに
狭めるものではない。正規化Property自体の引数domainにはこの有限集合を明記し、不正DSLの
正規化成功まで主張しない。`validate`・`validp`・`explain-data`の生成器はDSL例と値の組、
`integer`・`string`・`boolean`・`member`・`or`等の適合・不適合の固定例、
および専用registryで5リンクを深度4で検査する例、非生産的な参照循環の例、未定義の参照先の例を使う。
3契約の共通caseはそれぞれ`validation-depth-exceeded`、`invalid-spec-form`、`unknown-spec`の通知を要求する。
境界testは`*scripted-validate-inputs*`に明示列を渡し、乱数seedに到達を依存させない。
この自己仕様のcustom generatorにはshrinkerを指定していないため、失敗は元の反例を保持する。
explainとdefinition envelopeの構造は§9.2のplist DSLで記述し、必須キー・値specを
introspectionへ公開する。valid/errorsの関係のみLisp述語に残す。
Projectionのshape specはv1の方針どおり未知キーを無視し、必須キーの除去と型の改変を拒否する。
自己仕様のfixtureは`specs/fixtures/`に置き、試行ごとに専用registryを作る。
`function-spec-data`/`result-data`の追加Propertyは、外側の自己仕様実行から1試行だけの
内側runを行い、内外のregistry・counter・seedを混ぜない。

通常profileの試行数は固定値ではなく各Propertyの`:trials`宣言に従う。一括実行testは
実行結果をその宣言された予算と照合し、`:skipped`・`:pending`・生成枯渇・全事前条件棄却を
`:passed`へ読み替えない。さらに各実行の保存済みevidenceを`cl-spec/specs:evidence-policy`で
`assess-evidence`し、`:satisfied`を要求する。このpolicyは予算の完走、全試行の判定到達、
宣言した各caseの判定1回以上を要件とし、`:passed`でも未到達のcaseがあれば`:insufficient`になる。`tests/self-specs-test.lisp`は独立registryで再登録・構造化照会・
不整合データの拒否を検査し、`contract-names`と`property-names`が返す全関数契約・全Propertyを
seed 1・42・2026で実行する。本節は件数を記載しない。`tests/self-api-contracts-test.lisp`は
`contract-names`の各契約名が本節に記載されていることを検査する。
`tests/self-api-contracts-test.lisp`は一覧と実行対象の集合一致、`validate`境界列、
registry新規・置換・拒否の各case、故障registryで失敗したrecipeのartifact保存と
`:same-failure`/`:passed`の再検査、projectionのnegative data、意図的に偽のPropertyが
失敗と報告されることを、独立した期待値で確認する。
生成・縮小のPropertyは組み込みspec標本に対して生成器自体を走らせ、生成値が元のspecを満たすこと、
保持された縮小反例が引数schemaを満たし再検査で同一失敗を維持することを検査する。
構造化生成の標本は`specs/fixtures/structured-generation.lisp`に置き、各試行で全標本を走査する。
対象はalist/hash-tableのfield仕様、EQ/EQL/EQUAL/EQUALPの同種map、
空・固定件数・入れ子のmap、tagged unionの両分岐、数値畳み込みとbounded-filterのANDである。
別Propertyは`sample :branch`で各タグを明示選択する。
構造化反例は元と採用された縮小後の両方を`check-call`で直接再検査し、failure identityも照合する。
hash-tableのartifact対応は追加しない。従来のlist/keyword標本のartifact再検査は継続する。
文字列MEMBERキーはEQLによる同一性がcons/array snapshotの文字列コピーで失われるため、
生成標本には含めるが、再検査標本ではSTRINGへ置き換える。この制限はnegative testで記録する。
独立した境界testは非空標本で実際の縮小採用を要求し、空mapで縮小なしを確認する。
拒否し続けるANDと同一キーを返すmap generatorの予算枯渇も自己仕様で検査する。
予算0・1・5の境界testは回数と枯渇位置を確認し、枯渇を充足不能の主張へ読み替えない。
任意のinstrumentation自己契約(status、`instrumented-function-p`、`uninstrument-function`と
install/uninstall往復・未契約拒否の2 Property)は別途登録し、専用テストで実行する。
既存の`tests/self-properties-test.lisp`の生成・registry・replay検査も継続する。

keyword optionを指定した呼出し(`:registry`、`:state-policy`)、組み込み`hash-table-registry`、
result/artifactの基本envelope、instrumentationの基本protocolは取り込み済みである。
独自registry実装は`check-registry-implementation`で同じ契約・Propertyにより検査できる。
残る記述範囲は、すべてのkeyword option組合せ、独自のgenerator backend実装、`defspec`自身の不正form、
shrink候補生成の全過程、`describe-*`の表示である。
不正DSLの有限例は`:signals`によるFunction SpecとmacroexpansionのPropertyで表現する。
`validate`は適合・拒否と3種の参照エラーを1つの契約にまとめ、拒否条件のvalue・errorsとexplain-dataの
関係は引き続きPropertyで記述する。`registry-register-property`の状態契約は逐次実行を対象とし、
入力domainを固定scenario集合として宣言する（任意の索引リストへの一般契約ではない）。
並行実行の原子性や任意のbackend内部エラーからのrollbackまでは新たに保証しない。
`registry-register-property`はシナリオ種別をrecipeとする`:fresh` fixtureを宣言するので、
失敗をartifactとして保存し再検査できる。各keywordは固有のcaseを選び、case名はfailure identityに
含まれるため、recipeの縮小器は指定しない。bundleが登録する状態付き自己契約はこの1つである。
`function-spec-data`/`result-data`の追加Propertyが内側runで使う検査対象の契約はfixtureを持たず、
従来どおり縮小・過去結果replay・artifactの対象外である。誤実装検出とLLM修正比較の手順は`eval/README.md`と
`docs/guides/self-specification-guide.md`に分離し、比較実験の実測結果はまだ無い。
追加APIの仕様を実装する際は、このbundleへ契約またはPropertyを追加し、対象名一覧と検査を更新する。

任意システム `cl-spec/mutation` の自己仕様は `cl-spec/specs/mutation` で明示的に登録する。
`check-mutations` の固定例で、契約名・実装順・入力・リビジョンが報告に残ることを照合する。
誤実装の失敗を元の引数で再検査し、同じ事後条件で期待する条項の位置だけを変えると
判定が検出から要調査に変わることをPropertyで確認する。比較は純粋関数と不変のスカラー値に
限定する。通常の検査結果、Evidence Policy v1、反例の形式には影響しない。
[契約の評価手順](guides/mutation.md)を参照。

---

# 69. 最初に検討すべき技術的論点

> **位置付け:** 未決定事項の入口。実装済みの判断も含む歴史的リスト。残課題は§73で管理する。

実装開始時には以下を優先的に決定する。

1. Semantic IRのcanonical representation
2. Spec DSLの正確なsyntaxとnormalization rule
3. `*` 等のCL type syntaxとの互換性
4. Predicate specとCL type specの統合方法
5. registry protocolとdefault registryのdynamic binding
6. validator / explainer compiler API
7. structured explain/error schema
8. generator backend protocol
9. check-it generatorへの変換層
10. source location取得方法
11. package reload / ASDF reload時のregistry更新
12. 重複spec/property定義の扱い
13. property bodyおよびsource form保持方法
14. random seedの管理
15. check-it shrinking resultの取得方法
16. destructive test valueへの対応
17. recursive/reference specのgenerator strategy
18. compiler artifactのcache invalidation

---

# 70. 推奨する実装開始順

> **位置付け:** 実装計画。初期の依存順を示す。次の実証順は§73.2を参照する。

今回の先行実装調査を踏まえ、実装順を以下へ更新する。

```text
1. Semantic IR
2. Registry protocol
3. Hash-table registry
4. DEFSPEC normalization
5. Validator compiler
6. Structured explainer
7. VALIDP / VALIDATE / EXPLAIN / SPEC-DATA
8. Generator backend protocol
9. check-it adapter
10. Property IR
11. Property registry / reverse index
12. DEFPROPERTY
13. Property runner
14. Structured property result
15. seed / replay / shrink integration
16. Function Spec IR
17. Function checker
18. Introspection API
19. Runtime instrumentation
20. cl-mcp adapter
```

この順序の重要な点は、generatorやPBTに入る前に、

```text
DSL → Semantic IR → registry → validation → structured explain
```

というsemantic infrastructureを完成させることである。

---

# 71. プロジェクトの核心

本プロジェクトの本質はProperty-Based Testing libraryをもう一つ作ることではない。

`check-it` が既に担っている、

```text
random generation
shrinking
```

を再実装する必要はない。

また、Schemataのようなserialization schema libraryを再実装すること自体も目的ではない。

本当に構築したいのは、Common Lisp program semanticsを表現する **executable Semantic IR** と、その周辺runtimeである。

```text
Common Lisp code
      +
machine-readable Semantic IR
      +
executable properties
      +
semantic registry / graph
      +
validator / explainer / generator compilers
      +
LLM introspection
```

その結果、LLMは、

```text
「このコードは何をするか」
```

だけではなく、

```text
「どの入力を受け入れるか」
「どの出力を返すべきか」
「どの関係・不変条件を壊してはいけないか」
「どのpropertyを変更後に再実行すべきか」
「失敗した最小反例は何か」
```

を直接問い合わせ、実行によって確認できる。

これは静的型システムの代替ではない。

Common Lispの動的性、CLOS、REPL、condition system、runtime introspectionを維持しながら、LLMが安全にコードを変更するためのsemantic feedbackを大幅に強化するための仕組みである。

アーキテクチャ上の短い定義として、cl-specを次のように捉える。

> **cl-spec is an executable semantic IR and property framework for Common Lisp programs, designed for both humans and LLM coding agents.**

---

# 72. LLM利用の受け入れ要件

> **位置付け:** 要件（現状は未保証）。以下は自律開発に利用するための受け入れ条件であり、
> 現在のresultに同名のslotやJSON keyが存在するという意味ではない。
> 具体的なAPI/schemaとcore・backend・adapter間の責務は§73で確定する。

## 72.1 検証結果と検証範囲（LLM-01）

結果は「性質が反証されたか」と「要求した検査を実施できたか」を区別する。

報告に必要な情報：

- 選択したProperty名、選択根拠、対象revision、契約の識別情報。
- 要求した試行予算、実際に評価した件数、生成・前提条件による棄却件数。
- 成功・失敗・実行エラー・skip・中断と、その理由。
- 未ロード・未登録・未選択・未対応による未検証範囲。
- 生成domainや重要な境界値の検査状況。計測していないcoverageは不明とする。

**受け入れ条件:** Propertyがゼロ件、実行件数がゼロ、前提条件の枯渇、
timeout、generator/backend errorのケースが、成功した検証として報告されない。
成功した試行数から、未計測の入力網羅率や正しさの確率を導出しない。

現在のrunnerに情報がない場合は、呼び出し側の実行記録を併記するか不明と報告する。
不足した値をLLMが推測で埋めない。

## 72.2 契約の由来と変更（LLM-02）

Spec/Propertyについて、由来となる要求・文書・具体例、作成者または生成元、
レビュー状態、内容のversionまたはdigestを追跡可能にする。

`:experimental`、`:reviewed`、`:trusted`、`:deprecated`を共通の状態語彙とし、
レビューは特定の内容に対して記録する。内容変更後に以前のレビューを自動継承しない。
状態遷移の権限と記録形式は未決定であり、現在のregistryが強制するものではない。

**受け入れ条件:** 実装修正と同時にPropertyを削除、前提条件を追加、入力domainを縮小、
期待値を変更、または試行予算を削減した場合、契約・検査条件の変更として差分に現れる。
候補Propertyの成功だけで既存のtrusted契約を置き換えない。

契約変更自体がユーザー要求である場合は、その要求に基づく変更として扱う。
この要件は正当な仕様変更を禁止するものではない。

## 72.3 再生成と反例の再検査（LLM-03）

再現には二つの目的がある。

| 操作 | 固定するもの | 確認すること |
|---|---|---|
| 生成列のreplay | seed、定義、環境、生成設定、初期状態 | 同じ条件で失敗を再生成できるか |
| 保存反例の再検査 | 入力と必要なfixture | 修正後の実装でその失敗が解消したか |

再現artifactには、Property名、元の入力と縮小済み入力、失敗段階・理由、
seed、profile名と解決済み数値予算、生成・縮小options、framework/backend/Lispのversion、
ソースrevision、Spec/Property/generatorの識別情報、fixtureの復元条件を保存する。
未コミット・REPLのみの変更がある場合は、revisionだけで定義を特定できないことを示す。

**受け入れ条件:** 定義・環境・予算の不一致を検出または呼び出し側の責任範囲として明示し、
条件を変更した再実行を「元の実行を厳密に再現した」と報告しない。
読めるプレビューしか保存できない値は、直接replay可能な入力として扱わない。

外部I/Oや時刻などseedで制御しない要素はfixtureで固定するか、再現保証の対象外として記録する。

## 72.4 状態・縮小・時間上限（LLM-04）

各trialと各縮小候補の評価は、独立に復元できる初期状態から開始する。
破壊的に変更される生成値は実行前の入力を保持し、適切なcopyまたは再構築手段を用いる。
任意のCLOSオブジェクトに汎用の安全なdeep copyがあるとは仮定しない。

縮小中も入力Specとpreconditionを満たすこと、および元の失敗との対応を確認する。
別の例外が出ただけの候補を、元の論理的失敗の縮小結果として置き換えない。
失敗の同一性を判定する詳細規則は§73のD4で決定する。

**受け入れ条件:** 通常終了・失敗・エラーでcleanupが実行され、縮小の完了・予算切れ・
中断が区別される。強制終了でcleanupを保証できない場合はその事実を記録し、
状態が不明なワーカーを後続検証に再利用しない。

時間予算は生成・評価・縮小・cleanupを含む全体とtrial単位を区別する。
具体的な強制終了機構は実行ホストの責務を含めて定める。
framework内のmetadataはsandboxや外部アクセス制御の代わりにはならない。

## 72.5 変更影響とimageの整合性（LLM-05）

`properties-for`が返すのは`:about`に直接登録された関連である。
依存関係を辿って選択する場合は、その取得元と限界を併記する。
呼び出し関係、generic method、共有状態を含む完全な変更影響解析はMVPで保証しない。

実行した定義が保存済みソースと一致するよう、再ロード・コンパイルを行う。
registryの重複登録、削除された定義、参照先の変更、compiled artifactのcacheについて、
更新・無効化規則を明示する。現在の個別実装を越える一括保証は§73のD6で確定する。

**受け入れ条件:** 直接関連の部分実行を「全回帰テスト」と報告しない。
REPLの一時定義で成功しても、保存・再ロード後の検証を完了するまで修正完了としない。
imageの状態が不明な場合は、クリーンなプロセスで必要な検証を行う。

## 72.6 機械可読境界（LLM-06）

Lisp内部のIR/plistと外部JSON schemaを区別し、外部表現にschema versionを持たせる。
MCP公開時には利用可能な操作・未対応機能・実行制限を取得できるようにする。
coreの`schema-info`・definition/resultの`:capabilities`と、adapterの`core_schema`投影は
§38.1で確定済み。MCP全操作の可否・実行制限を統一的に列挙するprotocolと、
任意値の可逆な外部表現は引き続きD7の残課題である。

外部表現では、少なくとも次の区別を保持する。

- symbolのpackageと名前、未登録と情報未取得。
- false、null、空list、値なし、および多値の個数。
  Lispの`NIL`の用途はフィールドの型で定め、任意値だけから意味を推測しない。
- 整数・有理数等の値の正確さと、表示用文字列。
- 再構築可能な値、CLOS等の不透明オブジェクト、循環・共有参照。
- 完全な本文と、長さ・深さの制限による省略。

symbolの表示文字列を任意のreader入力として評価しない。既存symbolの解決と
未解決の診断を用い、tool入力の解釈のために任意code実行や動的internを要求しない。
表示用previewを保存反例の復元形式と混同しない。

**受け入れ条件:** packageの異なる同名symbolを区別できる。省略を完全なデータと誤認しない。
非対応schemaや復元不能な入力に明示的な診断を返す。
無制限のProperty本体や巨大な値を毎回返さず、概要から必要な詳細を取得できる。

# 73. 未決定事項と次の検証

## 73.1 設計判断の一覧

以下の項目はAPIを推測で補うための候補一覧ではなく、実装前に決める判断事項である。
解決時には当該節・実装状況表・対応する受け入れテストを併せて更新する。

| ID | 決定・実装済み | 残る判断・受け入れ条件 | 関連節 |
|---|---|---|---|
| D1 | required/optional/key/rest引数・主返り値/固定多値・pre/post/post-values、必須errorのsignals契約、ケース内の選択的outcome（`:either`）、全引数generator、runtime scope | signalsの非error・実行前状態・optional/rest返り値は拡張時に決める | §17〜21 |
| D2 | statusとreason、必須trials、budget・棄却数、0件／全件棄却のskip、adapterの検証不足集計 | 実行環境・入力coverageの未知情報、fixture／timeout等の結果との統合 | §14・19・47、LLM-01 |
| D3 | seed/profile replay、宣言digest、観測した元／縮小反例の保持 | 保存入力の直接再検査API、可逆artifact、options・環境・fixture復元条件 | §15・57、LLM-03 |
| D4 | 入力domain/pre検査、failure identity、未知post identity拒否、縮小採否の表示、mutation検知 | 中断・時間／回数予算切れ・完了を分ける結果、任意状態の復元。大域最小性は保証しない | §14・16、LLM-04 |
| D5 | adapterの実行ホストtimeout・worker診断 | coreのtrial／候補ごとのfixture lifecycle、cleanup保証、強制終了との責務境界 | §40・48・60、LLM-04 |
| D6 | SBCLのregistry複合更新lock、参照specの動的解決、wrapperの安全な再設定／解除 | 定義削除・registry世代・in-place編集・cache無効化・並行seed取得 | §8・9.1・20、LLM-05 |
| D7 | Lisp schema v1とMCP JSONの分離、entity-kind、digest・capability投影、表示の省略情報 | 可逆な値表現、opaque/cycle/shared値の復元、MCP操作可否・制限の統一記述 | §26〜28・38.1、LLM-06 |
| D8 | source form・documentation・metadata・宣言digestの保持 | trust／由来の標準保存形式、内容に紐づくreview、遷移権限と変更時の失効 | §44〜45、LLM-02 |

## 73.2 次の実証順

初期のFunction Spec、cl-mcp接続、既知の純粋関数のseed再実行は実証済み。
2026-09-10の実測は以下に履歴として残す。保存入力を直接再検査した実証ではない。

現在は次の順で進める。詳細な受け入れ条件は§73.5に定める。

1. 仕様と現状の不一致を整理し、defpropertyの宣言検査を厳格化する（本改訂で実施）。
2. 保存反例の直接再検査と最小artifact形式を定め、修正前後を同じ入力で検査する。
3. trial・縮小候補ごとのfixture、cleanup、中断結果、worker再利用の責務を固める。
4. registry更新・reload・cache無効化の規則を定め、その上でnamed specの実行コストを測る。
5. これらの実証結果を踏まえてFunction Specの表現力や副作用対象を広げる。

§70は初期architectureの依存順であり、現在の完了状況を意味しない。

### スレッドについて

§48に従い時間上限を実行ホストが持つ以上、検査は呼び出し元とは別のスレッドで走る。
新しいスレッドは動的束縛を継承しないので、`*registry*`と`*generator-backend*`の
rebindはスレッド境界を越えない。ホストはこれを自分で持ち越す必要がある（`progv`、
または各entry pointが取る`:registry`引数）。持ち越さない場合、実行はglobalな
registryで名前を解決する。同じ名前が両方に登録されていれば、別の定義を検査して
その結果を報告し、resultにはそれと分かる情報が無い。

**registryの過去の問題と現状:** 2026-09-10には表の単一操作だけが同期され、
逆引きindexのread-modify-writeで更新が失われた。8スレッドから3000件を登録して
properties-forが1146件しか返さなかった実測は修正前の履歴である。
現在はSBCLで書き手・読み手が同じWITH-REGISTRY-LOCKを取得し、複合更新も保護する。
回帰テストと4000/4000の修正後実測は§73.4 #8に記録した。
他処理系では単一writerを前提とし、汎用の並行更新保証とはしない。

`make-seed`は呼び出しごとに`(make-random-state t)`で初期化した状態から引く。
seedの生成状態は呼び出し間で独立し、呼び出し側の`*random-state*`の系列を保つ。
修正前のprocess共有状態では、8スレッドが密なループで各5000回引くと
40000件中の相異なる値は14277件（重複64%）だった。各スレッドが1回だけ引いて
joinする形での重複は0件だった。

### 1〜3の実測（2026-09-10）

Function checkerとcl-mcp adapterを接続し、既知の欠陥で一周させた。対象は
`(floor (* count (- value low)) (- high low))`、閉区間の右端で`count`を返す
off-by-one。

- `:about`で選ばれる2つのPropertyは両方passした。単調性も左端も、この欠陥では
  壊れない。契約の`(:post (< result count))`だけが壊れる。
  Property中心の運用では見つからない欠陥が存在する、という具体例である。
- 契約の初回実行（100 trials、backend default）はpassした。棄却83件、実際の
  呼び出しは17回。棄却数を報告しなければ「100試行が通った」と読める実行が、
  実際には17回しか関数を呼んでいない。§19の懸念は理論上のものではない。
- 試行数を2000に上げて18試行目で反例。縮小結果は
  `VALUE=-1 LOW=-2 HIGH=-1 COUNT=1`、壊れた側は`:postcondition`。
- 修正後、同じseedとdigestで再実行してpass、`reproduction: faithful`。
  Propertyも引き続きpass。

判明した不足：

1. 契約には`:trials` tableがないため、profileでは試行数を上げられない。
   adapter側に明示的な試行数の引数が要る。cl-spec本体では`check-function`の
   `:trials`で足りる。
2. 棄却率が80%を超えるのは、独立に生成した3つの整数に`(< low high)`と
   `(<= low value high)`を課したためである。当時は生成側にこの関係を反映できなかった。
   現在は§19の`(:args-generator NAME)`で引数集合全体を生成できる。
3. 反例が「境界1点」である場合、一様生成では到達確率が試行数に線形にしか
   効かない。§46のProperty品質と同じ問題が契約側にもある。

## 73.4 繰り越した指摘

以下はFunction Spec初期レビューで挙がった指摘の履歴であり、現在も全件が未解決という
意味ではない。1〜10は下の解決記録を参照し、12は本改訂で解決した。
11・13は§73.5の残課題へ引き継ぐ。本文の修正前の挙動と現行仕様を混同しない。

**報告の正確さ**

1. 契約側で`cl-spec:validate`を使うと、`spec-violation`が`:contract-error`として
   報告される。`validate`の仕事は「値がspecを満たさない」と断定することであり、
   「評価できなかった、責任はどちらとも言えない」の正反対である。`:pre`をこれで
   書くと、30試行passする実行が最初の棄却対象で`:error`になる。
2. 縮小結果の採否をreason keywordの`eq`で判定している。これは粗すぎる。
   条件は種類を問わず`:condition`に、範囲違反は種類を問わず`:return-spec`に
   潰れるので、無関係な縮小がなお採用され、元のconditionやexplanationが
   上書きされる。分類器が既に持っている情報（conditionの型、`explain-data`の
   `:kind`）で比べれば両方とも捕まる。
3. `:returns`を`:post`より先に分類するため、縮小値が同じ契約の別の節にも
   触れると正当な縮小が捨てられる。
4. 縮小結果を抑制したことが呼び出し側から見えない。`shrunk-counterexample`が
   `nil`であることは「縮小は何も小さくできなかった」とも読めるが、引数を持つ
   契約の失敗では常に「縮小結果を捨てた」の意味になる。

**再実行の副作用**

5. 分類の再実行は、実行が終わったあとにtargetを最大2回追加で呼ぶ。§3.2が
   既存コードへの後付けを謳う以上、副作用のあるtargetは想定内であり、
   報告された反例はもはや呼び出し側が置かれている状態を表さない。
   `*random-state*`を読むtargetでは、再実行はseedの先頭から引くため、
   失敗した試行が見たのとは別のdrawで分類される。

**生成の再現性**

6. `sample`と`generate-value`は依然として周囲の`check-it:*size*`を読むため、
   実行が生成する分布と食い違う。`sample`のdocstringは「specが何を認めるかを
   見るため」と言うが、実行が決して引かない分布を見せうる。
7. `check-it:*list-size*`・`*list-size-decay*`・`*num-trials*`は固定していない。
   「生成は(spec, seed, backend)の関数である」はまだ真ではない。

**registry**

8. 上記の逆引きindexの件。

**その他**

9. `run-generated-test`の返すplistがgenericのdocstringに記述されていない。
   0試行を`:skipped`へ写す規則により、`:trials`は事実上backend protocolの
   必須keyになったが、protocolはそれを要求していない。
10. `function-spec-data`の`:kind`は、`spec-data`（IRのkind）や`property-data`
    （著者の分類）とは別の軸の値である。record typeの判別子としては使えない。
11. `shared-initialize :around`のrollbackはslot名の手書きリストを使うため、
    subclassのslotを戻さない。テストがリストとclassの一致を検査していない。
12. `defproperty`は`defspec-function`より緩く、7つの形式で「受理したうえで
    意味の一部を落とす」。厳しさ自体は契約側が正しいが、片方だけが厳しい状態は
    APIとして一貫しない。既存定義を壊す変更になるため、単独で判断する。
13. `:post`の戻り値束縛は、契約自身のpackageという代理で解決している。マクロは
    `:post`の文面が読まれたpackageを見られないので、代理が外れうるケースは
    すべて拒否している（§17）。恒久的な解は明示束縛
    （`(:post (result) ...)`）だが、§17の公開例とcl-mcpのfixtureに波及する。

### 解決記録（2026-09-12以降）

上のうち 1・2・3・4・6・7・8 を実装し、修正前後の挙動を同一の入力で実測して回帰テストを追加した。
その後、verification evidenceの修正で5・9・10とproperty側のfailure identityを実装した。
2026-09-13の本改訂では12のdefproperty宣言検査を厳格化した（§4.1）。
余分なbinding要素と重複optionが受理された修正前の挙動を再現し、拒否と既存定義の保持を
tests/dsl-test.lispで検証する。条項番号は変えない。

| 項 | 直したこと | 修正前 → 修正後（実測） |
|---|---|---|
| 1 | `:pre` を `VALIDATE` で書くと `SPEC-VIOLATION` が `:CONTRACT-ERROR` になっていた。`PRECONDITION-REFUSES-P` がこれを棄却として扱う | 同一契約・同一seed: `:ERROR` / 棄却0 → `:PASSED` / 棄却23 |
| 2 | 縮小結果の採否を reason keyword の `EQ` で判定していた。`FAILURE-SIGNATURE` が condition の型と、`:RETURN-SPEC` では `EXPLAIN-DATA` の `:ERRORS` の形（`:ACTUAL` を除いたもの）を較べる | 無関係な `SIMPLE-TYPE-ERROR` を縮小値として報告 → 実行が見つけた `SIMPLE-ERROR` を保持。`:RETURNS` の別の連言に移った候補も `:DIFFERENT-FAILURE` になる |
| 3 | `:RETURNS` を先に分類するため、同じ契約の別の節に触れる正当な縮小が捨てられていた。`:RETURN-SPEC` と `:POSTCONDITION` を一つのクラスとして較べる | 縮小値が `NIL`（破棄）→ 採用（`:RETURN-SPEC` / `:USED`） |
| 4 | 破棄が呼び出し側から見えなかった。`FUNCTION-CHECK-RESULT-SHRUNK-OUTCOME` を追加（`:USED` / `:NONE` / `:DIFFERENT-FAILURE`） | 引数のない契約と破棄が同じ `NIL` → 区別できる |
| 6 | `SAMPLE` / `GENERATE-VALUE` が周囲の `CHECK-IT:*SIZE*` を読んでいた | 周囲を `*SIZE*` 5000 にすると ±4000 → 既定と同一の列 |
| 7 | `*LIST-SIZE*` / `*LIST-SIZE-DECAY*` / `*BIAS-SENSITIVITY*` / `*RECURSIVE-BIAS-DECAY*` が周囲に依存していた。`WITH-GENERATION-ENVIRONMENT` が `*SIZE*` と共に固定する | `*LIST-SIZE*` 1 の下で縮小候補が空リスト → 既定と同一の引数列 |
| 8 | 逆引きindexが read-modify-write で、並行登録で更新が失われていた。`WITH-REGISTRY-LOCK` が定義表のロックを書き手と読み手の双方で取る | 8スレッド×500（開始バリアあり）で `PROPERTIES-FOR` 1211/4000 → 4000/4000 |

回帰テストは `tests/function-spec-test.lisp`（1・2・3・4）、
`tests/backends/check-it-test.lisp`（6・7）、`tests/registry-test.lisp`（8）にあり、
いずれも修正前のコードで失敗することを確認してある。

**レビューでの追加指摘2件**も直した。ひとつは 2 の最初の実装のバグで、`EXPLAIN-DATA` の
トップレベルから `:kind` と `:path` を読んでいた（トップレベルに `:kind` は無く、`:PATH` は
常に NIL）。そのため `:RETURN-SPEC` の signature が `(:return-value nil nil)` に潰れ、
`:RETURNS` の別の連言へ移った候補を縮小として採用していた。もうひとつは
`hash-table-registry` の `:INITFORM` が `:SYNCHRONIZED` を無条件で渡していたことで、
このキーワードを受け付けない処理系では CL-SPEC 自体がロードできなかった（CLISP で実測:
`SIMPLE-KEYWORD-ERROR`）。`MAKE-REGISTRY-TABLE` が、保証がある処理系でだけそれを要求する。

レビュー2巡目でさらに2件。`FAILURE-SHAPE` が `:ERRORS` しか辿らず、`OR` が枝ごとの失敗を
入れる `:BRANCHES` の中の `:ACTUAL` が署名に残っていた。そのため同じ枝を外す2つの入力が
別の失敗と見なされ、正当な縮小が捨てられていた（`(or (range integer 0 10) string)` に対して
`(- -1 value)`、seed 42 で `:DIFFERENT-FAILURE`、`:BRANCHES` も辿るようにして `:USED`）。
また `:GENERATOR` を `NODE-ATTRIBUTES` の基本メソッドで出していたが、この総称関数のノード別
メソッドは基本メソッドを**置き換える**ため、TYPE / RANGE / MEMBER / PREDICATE / INSTANCE-OF /
REFERENCE の spec では `SPEC-DATA` から消えていた。定義レベルの属性は `SPEC->DATA` が出す。

追加の仕様判断として、ANDの生成元選択を次の規則に固定する。AND自身に指定された
custom generatorは従来どおり優先する。それがない場合、生成元として競合する連言に
custom generatorの指定が一つだけあれば、その連言を優先して生成元とし、得られた候補に
AND全体のvalidatorを適用する。複数の競合するcustom生成元がある場合は、暗黙に一つを
選ばず`generator-unavailable`とする。選択を明示するにはAND全体へgeneratorを指定する。
aliasや入れ子のANDを処理する際にcustom generatorの指定を失わせてはならない。
collection内部のfield用generatorは、それだけで外側のANDの競合生成元とはしない。
無制限の再生成は採用しない。予算切れは`generation-budget-exhausted`とし、
件数・枯渇フェーズ・位置を報告する。このときAND全体のvalidatorが呼ぶ述語と
readerは入力を変更してはならず、cl-specはその違反を検出・復元しない
（§73.5 addendumの「検証述語の非破壊性」）。

`:post`の複数形式は、先頭から短絡評価し、最初に偽を返した形式の位置を内部の分類に使う。
別形式を破る縮小候補は`:different-failure`として棄却する。公開スロットは追加せず、DSLが
生成する既存の述語からタグ付きの追加値として位置を返す。各形式の評価回数は増やさない。
プログラムから直接渡された通常の1値述語は内部位置を持たず、失敗形式identityは不明となる。
その観測は有効な反例として保持するが、同一性を確定できないため縮小候補としては採用しない。
既知identityの場合だけ、`:return-spec`と`:postcondition`間の移動を同じreturn-value失敗クラスとする
既存の規則を維持する。未知identityは節を横断しても一致させない。

タプルの要素位置は異なる制約を指すため、EXPLAIN-DATAの要素エラーに`:tuple-path`として
保持し、失敗署名でも比較する。入れ子のタプルでは外側から内側への位置のリストとなる。
一方、LIST-OFやVECTOR-OFの要素の添字は値の位置であり、従来どおり`:path`には含むが
失敗署名には含めない。

**Verification evidenceの追加修正**: propertyも偽の戻り値と例外を区別し、例外はcondition型を
比較して縮小候補の採否を決める。§13の「conditionも失敗」と「元と同じ失敗の縮小」は別の判断で
あり、両立する。通常のproperty本体の内部式までは区別せず、同型の例外も同じ分類になる。

分類用のtarget再実行を廃止し、各試行を`trial-observation`に保存する。回帰例では引数なしの
失敗がtarget呼び出し2回→1回、戻り値SATISFIES述語3回→1回となり、返り値の説明も当時の値を指す。
`:trials`欠落のbackend応答は`:skipped`へ推測せず拒否する。結果とbackendのprotocolは§14を参照。

`spec-data`、`property-data`、`function-spec-data`は`:entity-kind`を持ち、それぞれ`:spec`、
`:property`、`:function-spec`でrecordを判別する。既存の`:kind`は互換性のため保持し、IRの種類や
著者の分類として読む。例えば`:kind :function-spec`のpropertyでも`:entity-kind :property`である。
結果オブジェクトは`property-result-entity-kind`で同じ軸を取得する。

## 73.3 LLM向け有用性の評価

同じ修正課題について、通常のソース・テスト・REPLを使う条件と、
それらにcl-specを追加する条件を比較する。モデル、ツール、時間・試行予算、
初期コードを揃え、複数課題・複数実行でばらつきを記録する。

測定対象：

- 独立した受け入れテストで確認した修正成功率と回帰の発生。
- 修正時間、tool呼び出し数、LLMへ渡す情報量。
- 失敗の再現率、保存反例による修正確認の可否。
- 契約の不当な弱体化、ゼロ件成功、検証不足の見落とし。
- 人間がSpec・generator・Propertyを用意し、保守する負担。

評価用の受け入れ条件は、修正を行うLLMが都合よく変更できない形で管理する。
単一の成功例や生成したPropertyの成功率だけで、開発全体の改善を主張しない。
数値目標は初期実証のbaseline取得後に決める。

## 73.5 現在の残課題と受け入れ順（2026-09-13）

以下は2026-09-13時点で未実装・未確定だった作業の一覧であり、項目の記載そのものは
新しい公開APIが利用できるという意味ではない。純粋関数の反例を修正根拠として扱う用途から順に進める。

AとBはその後に実装された。現在の意味は、本節末尾の
「§73.5 implementation addendum: counterexample artifacts (issue #9)」と
「§73.5 implementation addendum: reproducible fresh fixtures」が定める。
A・Bの本文は決定前の検討記録として残す。未着手の項目はC〜Eである。

### A. 保存反例の直接再検査と最小artifact（D3、優先度高）

**状況：実装済み**（§73.5 implementation addendum: counterexample artifacts）。

現状のreplay-propertyはseedとprofileを使って再生成する。resultには予算とdigestが保存されるが、
replayはそれらを強制復元しない。実測では元の予算2を7へ変更してから同じresultでreplayすると、
7試行でpassしdigestも変わる（現在の§14の制限内）。これは保存入力の修正確認とは別の操作である。

次に決めること：
- 保存した入力を生成器なしで評価するAPIと、入力spec／preの不適合を反例解消と区別する結果。
- property／Function Spec、元／縮小入力、failure identity、seed、profile、数値予算、
  options、宣言digest、target revision、framework/backend/Lisp環境を保持する最小artifact。
- 直接復元できる値の範囲。opaque・循環・共有・表示省略された値とfixture要件の扱い。

受け入れ条件：targetの修正前後を同一保存入力で評価できる。宣言や環境の不一致、
復元不能値は明示し、preview文字列をreaderへ渡して入力復元しない。
既存の再生成replayと直接再検査を、API・結果・文書のすべてで区別する。

### B. Fixture・中断・cleanup（D4/D5、副作用対象を広げる前）

**状況：`:isolation :fresh` と `:isolation :around` を実装済み**（§73.5）。
DB rollbackなどは呼び出し側がラッパーで実装する。

cons/array snapshotとmutation検知は、初期状態の復元ではない。
cl-mcpのホストtimeoutも、coreのtrial／縮小候補の独立性を保証しない。

次に決めること：各trialと各候補のsetup/evaluate/cleanup境界、復元不能な任意オブジェクト、
全体／trial／縮小の予算、完了・中断・予算切れ・cleanup失敗の結果とworker再利用条件。
受け入れ条件：通常終了・失敗・errorでcleanupを実行し、強制終了で保証できない場合は
状態不明を明示する。未復元の状態を次候補の反例の根拠にしない。

### C. Registry世代・reload・cache（D6、継続的REPL運用の保証前）

named specは現在、参照先を呼び出しごとに解決・compileする。同じIR objectへの
reinitialize-instanceも次の呼び出しへ反映するため、objectのEQだけを使うcacheは不正となる。

次に決めること：ファイルから消えた登録定義の削除、更新世代、in-place編集、依存先の無効化、
instrumentationの捕捉契約との関係、並行時のseed取得。
受け入れ条件：再定義・削除・参照先変更後の検査が古いcompiled artifactを使わない。
世代規則を先に確定し、測定に基づいてcacheを追加する。SBCLの既存index lockを
全処理系・任意のREPL操作の整合性保証へ拡大解釈しない。

### D. 型・由来・宣言APIの整合性（D2/D7/D8）

- core Lisp schemaとMCP JSONの可逆値表現を分けて設計する。現行core_schemaはメタデータ投影であり、
  artifactのserializerではない。操作capabilityと実行制限の一覧も別途定める。
- trust/reviewを特定の宣言digestに紐づけ、内容変更で古いreviewを自動継承しない規則を定める。
  任意metadataに保存できることは、権限や状態遷移が強制されることを意味しない。
- defpropertyの厳格化はDSLの宣言parserが対象。直接構築するpropertyのCLOS APIについて、
  初期化・再初期化・登録時の検査責務、metadata値の型制約と互換性を別途確定する。
- Function Specのsubclass追加slotまでrollbackする一般規則（§73.4 #11）は未対応。
  postの明示的な返り値束縛（#13）はDSLとadapter fixtureへ波及するため独立した変更とする。
- condition reportの生成サイズ制限と、大きな値のsnapshotコストを評価する。
  adapterの表示制限だけではcoreでの巨大report構築を防げない。

### E. その後の表現力拡張

optional/key/rest引数と固定個数の多値は実装済み（§73.1 D1）。
正常復帰と指定したerrorのどちらも許す場合は、名前付きケース内で`:either`を使う（§17.2）。
単独の`:signals`は引き続き指定したerrorを必須とする（§17.1）。
warningや非errorのsignalを検査する契約とgeneric function instrumentationは今後の課題である。
引数間参照DSLや制約solverは、実装済みのfunction-level argument-set generatorとは別の拡張である。
`list-of`/`vector-of`の長さ・一意性制約は実装済み（§9、§68.1）。alist/hash-tableの
フィールド仕様も実装済みで、`:test`によるキー比較、キー欠落とNIL値の区別、
alistの重複キー拒否を意味論として固定した（§9.3）。構造体・CLOSのフィールド仕様は
明示readerで観測する`object-of`として実装済み（§9.4）で、生成は
`(:generator NAME)`に委ねる。タグ付きunionは`tagged-by`として実装済み（§9.5）で、
tag readerで分岐を選び、該当branchだけを検証して分岐名を返す。
describe-*は人間向け補助として継続するが、structured dataを利用するLLM検証経路のblockerではない。


### §73.5 implementation addendum: counterexample artifacts (issue #9)

Core exposes `make-counterexample-artifact`, `counterexample-artifact-data`,
`serialize-counterexample-artifact`, `deserialize-counterexample-artifact` and
`recheck-counterexample`. Artifact v1 freezes original and accepted shrunk
observations, selection, captured declaration digest/capability, seed/profile/
budget/options and execution provenance. Provenance `:collection-states` distinguishes
known, unavailable and uncollected fields while retaining legacy scalar values.
The additive `:digest-omissions` and `:digest-exclusions` fields preserve captured
comparison details. Artifact v1 remains unchanged; the data reader represents these
fields as `:not-collected` when an older artifact omitted them.
Recheck is a concrete-input operation without backend loading, generator draws
or shrinking. It requires complete matching declaration identity, admitted input
and `:state-policy :stateless`; it performs at most one target invocation.
Target implementation identity is deliberately separate, so repaired code can be
checked against old evidence. Missing/changed/incomplete definitions, rejected
input/preconditions, unsupported state, same/different failure and success are
separate outcomes. Failure comparison uses the runner's existing failure identity
protocol. Input mutation causes refusal; external application state is outside
this first version's restoration model.

AV1 is a manually parsed, bounded tagged tree, never a Lisp reader form. Only
existing symbols and documented scalar/tree values are supported; aliasing,
cycles and opaque values are rejected rather than silently copied with changed
semantics. Tag 7 reconstructs a simple array of `character`. Tag 10 reconstructs
a simple array of `base-char` and requires every character to belong to that
type. The tag determines the element type even for empty strings and ASCII-only
contents. Older writers used tag 7 for both types, so a legacy record contains
no evidence that its string was specialized. A symbol's package is resolved
by its exact package name, with no
global or package-local nickname in effect, so decoding does not depend on the
caller's `*package*`. Integers are limited to 13,000 bits as `integer-length`
counts them, the same bound on both sides, and decoding allocates close to linearly in the digits it reads. The public data
reader and serializer return independent copies.
Invalid version, duplicate/unknown record fields, malformed tags and excessive
resources signal `invalid-counterexample-artifact`. See README for value types
and limits. MCP serialization remains the adapter's responsibility.


### Definition invariant implementation addendum (issue #10)

The object model validates Property, Function Spec and custom generator
construction and shared initialization, then validates again before registry
writes. Macro validation is an early diagnostic layer over this boundary.
`validate-definition` and `definition-validation-slots` expose validation and
explicit subclass participation in rollback. Failed updates restore slot values
and boundness; registry storage/indexes are changed only after validation.
Standard class-update initialization is checked too. This is not an arbitrary
object graph transaction: destructive nested edits, unlisted extension slots
and implementation-specific class-change recovery are outside rollback promises.
Registered target/tag index changes remain explicit re-registration operations.
A source-less callable definition remains valid but cannot have a complete
source-based digest. The executable self-spec covers identity preservation of
valid programmatic definition validation.

Generation is another such boundary: `generator-for`/`sample` run
`validate-definition` over the spec object and every spec it contains before
compiling it, so a programmatically built node cannot reach a backend with
constraints that normalization and registry validation would have refused.
Shared and circular object graphs are walked once. This is validation of the
object passed for generation, not a general object-graph transaction.


### Instrumentation freshness implementation addendum (issue #12)

`cl-spec/instrument:instrumentation-status` is a read-only structured query;
`instrumented-function-p` retains its existing boolean/cleanup semantics.
An installation captures registry and contract identity, scopes, its local
unresolved declaration graph, pre/post predicate identities and full dependency
digest. Queries distinguish absent/current/stale/indeterminate and report reasons,
installed/current digests, and dependency status. `:installed-digest-omissions` and
`:digest-exclusions` preserve installation-time details; `:current-digest-omissions`
is freshly collected, including missing-definition or inspection-error diagnostics.
Absent inspection is `:not-collected`, distinct from a known empty omission list.
Named references resolve during
calls, so a dependency-only change is not itself a stale captured check. Opaque
or incomplete declarations cannot establish freshness. Closure state is not
checkpointed. No digest is recomputed in the hot wrapper call path.

`refresh-instrumentation` requires an active installation and defaults to its
stored registry/scopes. Compilation and metadata capture precede replacement;
failure preserves the installed wrapper, and external function redefinitions are
refused rather than overwritten. Target invocation counts and multiple values
remain unchanged. The module is still separate from core; no new dependency on
instrumentation is introduced in `cl-spec` or `cl-spec/specs`.


### PR #22 review corrections

Artifact depth counts nested elements; cdr traversal stays at the current depth.
Node limits bound list length and scheduled traversal work. AV1 remains wire
compatible, with iterative encoding, decoding, writing and parsing. Nonfinite
floats signal the public invalid artifact condition through the codec error type.

Artifact v1 accepts an optional `:metadata-omissions` list of `(:field FIELD
:reason REASON)` records. Unsupported optional metadata gets an unavailable
placeholder; combined metadata budget exhaustion also triggers omission before
retrying evidence encoding. Evidence values, failure identity and declaration
identity are never omitted. Record validation is cycle-safe and factory creation
uses one normal-path wire encoding, without re-decoding that wire to validate it.
Direct recheck uses `property-argument-schema`, including evaluator subclass
specializations; generator annotations do not cause a draw during validation.

Local instrumentation snapshots and full definition digests share the ordered
definition graph walker. Incomplete descriptions cannot establish local equality
or inequality; independently known object/predicate identity changes still can
establish staleness. Existing complete definition digests are unchanged.

Registry index arguments remain independently validated because low-level callers
supply them separately from a property's slots. Invalid index diagnostics preserve
the offending value and describe the finite symbol-list constraint. Runtime version
provenance uses a release version variable, checked against the ASDF system by tests,
without importing ASDF into the property-runner module.


### Call schema / observed outcome implementation addendum (issue #14)

`src/call-schema.lisp`は内部の`call-layout`、`argument-binding`、`bound-call`、
`return-schema`を定義する。実呼出し引数、述語の束縛値、名前付きbinding、suppliednessを分離し、
対象関数のdefault式や述語を実行しない。このIR導入時点では必須位置引数のみを表した。optional対応は後述の#15で追加する。
`function-spec-call-layout`と`function-spec-return-schema`は現在のslotから導出するため、
reinitialize後に古いschemaを参照しない。公開`function-spec-argument-schema`は従来のtupleを返し、
reader、generator指定、宣言digestの既存値を維持する。

`src/call-outcome.lisp`の`invoke-target-once`はtargetを一度だけ呼び、
returnedの全値list、またはsignaledの元のerror instanceを保持する。
`:returns`は従来どおり主値だけを検査し、0値ならNILへ射影する。
`evaluate-trial`の先頭6戻り値は互換とし、省略可能な第7値でtarget outcomeを渡す。
条件判定と戻り値述語の前に、全戻り値のcons/配列をsnapshotする。
PROGRAM-ERROR/UNDEFINED-FUNCTION予約、`:signals`の排他・必須error、既存の失敗署名は変わらない。

`trial-observation-outcome`とresult v1のfailure内`:outcome`は
`(:kind :returned :values LIST)`または
`(:kind :signaled :condition-type TYPE :condition-report STRING-OR-NIL)`を返す。
旧6値拡張の欠落は`:not-collected`。既存`:value`は主値のまま。
artifact v1は実引数と失敗同一性を保持し、targetの返した任意オブジェクトを永続化する要件は加えない。
旧artifactの読込とgeneratorなしの再検証は維持する。

instrumentationは同じbinding/return射影を使うが、targetをcatchして再signalするhelperは使わない。
既存のmultiple-value-callを保ち、callerからtargetのrestartを利用できる。
optional対応は#15、key/restおよび明示的な多値DSLは後続issueで追加する。


### Optional call declarations implementation addendum (issue #15)

`(:args (a SPEC) &optional (b SPEC supplied-p) (c SPEC))`を受け付ける。
optional宣言は2要素または3要素、3番目は省略可能なsuppliedness変数。
必須・optional値・suppliednessを含め全変数名は一意で、定数やlambda-list markerを変数にしない。
`&optional`は一回のみ、必須宣言の後に置く。`&key`/`&rest`等はまだ拒否する。
`defproperty`は従来どおり必須pairのみとし、この構文拡張を暗黙に適用しない。
CLOSの`:argument-specs`も同じmarker/宣言列を受け、spec位置のみを正規化する。

省略された値の契約内束縛はNIL、suppliednessはNIL。明示NILはsuppliedness T。
省略時は値specを評価しない。targetのdefault値を予測・複製せず、default式はtargetで一度だけ評価する。
pre/postはvalueと任意のsuppliednessの順のflat bindingを受け取る。
複数optionalは位置引数なので、後方だけの指定はできない。

必須だけのschemaは既存tupleとdigestを維持する。拡張呼出しには内部`:call-arguments` specを使い、
子spec、required/optional区分、名前、suppliednessをintrospection・digest・explainへ反映する。
`property-call-arguments-p`は述語を再実行せず観測したraw callの形を検査し、
`property-named-arguments`は契約の名前付き束縛へ射影する。artifactには元のraw listを保存する。

生成器はoptional prefixの長さを0〜個数から選び、指定した値だけを生成する。
縮小はoptional suffixの除去、その後の指定値縮小を試みる。schema/pre/失敗同一性/変更検出を通過した
観測だけを採用する。custom引数generatorも同じcall schemaで検査する。
instrumentationはmin/max arityと指定値を検証し、default、多値、targetのconditionを維持する。
自己仕様では`find-spec`のoptional registryを通常生成と省略の両方で検査する。


### Keyword call declarations implementation addendum (issue #16)

`&key ((:external-key variable) SPEC supplied-p)`を受け付ける。suppliednessは省略可能。
暗黙のkeyword名生成は行わず、明示pairを要求してruntime interningを避ける。
変数名と宣言keywordは一意。`:allow-other-keys`はcontrol用に予約する。
`&allow-other-keys`は&key節の最後に一度だけ指定可能。`&rest`は後続で追加する。

raw callのkeyword tailは有限・偶数長で、キーはkeywordでなければならない。
重複keywordはCommon Lisp同様、先頭の値だけを束縛・検証する。後続重複値は無視する。
未知キーは宣言の&allow-other-keys、またはcall中の最初の:allow-other-keysが真なら受け付ける。
controlの重複も先頭優先。省略と明示NILはsuppliednessで区別する。
optionalは位置を貪欲に消費するので、keyword指定には先行optionalの全位置を埋める必要がある。

targetへは元の順序・重複・controlを含むraw listを一度だけ渡す。pre/postは投影した束縛を受ける。
generatorは宣言済みkeyの指定・省略を生成し、shrinkerはpair単位の除去と値の縮小を行う。
省略可能な項目も子generatorが必要。空の&keyだけのcall schemaに縮小戦略があるとは報告しない。
external keyword、名前、suppliedness、global allowanceをintrospection/digestへ含める。
explainの値違反は宣言keyを経路に持つ。未知の入力keyはvalue由来であり、failure identityへ含めない。
自己仕様ではdefinition-digestのkeyword registryを検査する。


### Rest call declarations implementation addendum (issue #17)

`&rest (NAME WHOLE-LIST-SPEC)`は一つのrest宣言を表す。suppliedness変数は指定しない。
required/optionalの後、任意の&key節の前に置く。重複marker、変数名、余分な宣言を拒否する。
restのspecは要素ではなく残りのリスト全体に適用する。空リストも検証対象であり、
rest束縛のpresenceは常に真とする。位置引数を消費したraw listのtailをそのまま束縛し、
要素・tailのidentityを保存する。raw callは常に有限proper listを要求する。

&restと&keyが共存する場合は同じtailを共有し、重複・control pairもrestに含める。
whole-list specと既存keyword検証の両方を満たす必要がある。生成・縮小では組み立てたcallを
再検証し、不適合候補を実行しない。rest単独ではwhole-list specのgeneratorを使い、固定の最大arityを仮定しない。
restとkeyの共存では、注釈なしの正確な(list-of t)をkeyword generatorで生成し、
この判定はrest specが名前参照でも同じで、参照連鎖を解決してから適用する
（generator注釈を持つリンク・ノードはそのgeneratorを所有者として優先し、keyword生成へ切り替えない）。
長さ制約付きのuniversal list `(list-of t :min-length N [:max-length M])`は
境界内の長さになるようkeyword pairで埋める。宣言keyの個数より`:min-length`が長い場合は
宣言keyを再利用する（raw callでは重複keyが許され、最初の出現だけが束縛される）。
宣言keyが無い空の`&key`節でも`:allow-other-keys`制御pairを使えば充足できるため、
生成不能とはせず制御pairで埋める（未知keywordの新規生成＝runtime interningは行わない）。
宣言key・制御pairとも同じ生成プロトコルで値を得るので、値specが定数へcompileされる場合
（`null`、`(member nil)`、その名前参照など）はその定数を渡す。NILを「生成器なし」の
センチネルとして流用しない。keyword pairの除去は宣言keyと制御pairの双方を対象とし、
全引数schemaを満たす候補だけを採用する。
それ以外はrest generatorから最大100候補callを
生成し、全引数schemaで交差条件を検査する。
上限まで適合しなければgenerator-unavailableとする。custom generator注釈も検証を迂回せず、
拒否された生成候補でtargetを呼ばない。
explain経路には宣言rest名を用い、introspection/digestは:kind :restとwhole-list specを保持する。
自己仕様のrest-projection-agrees-with-targetはcheck-functionを通じ、CL:LISTの実際の戻り値と
postconditionのrest束縛が一致する法則を生成検査する。


## Fixed multiple-value return contracts implementation addendum (issue #18)

`(:returns (values SPEC...))`は固定個数の返り値を要求する。0個、1個のNIL、
複数個を区別し、不足・余剰をそれぞれ`:missing-values`・`:extra-values`で報告する。
通常の`:returns SPEC`と`:post`のRESULTは従来どおり主値で、0値ならNIL。
VALUESはFunction Specの戻り値宣言だけで認識し、一般データDSLへ追加しない。
内部`return-values-spec`は順序付き子specを持ち、派生return-schemaは`:values` modeとなる。

`(:post-values (NAME...) FORM...)`は固定値数と同数の変数を明示束縛する。
変数は相互に一意かつ束縛可能で、引数・suppliedness変数・RESULT名との衝突を拒否する。
空の変数listは0値契約に対応する。bodyは必要。`:post`・`:signals`と併用不可。
RESULTの暗黙束縛は主値のまま。CLOSの`:post-value-variables`は通常`:primary`、
明示多値では変数listで、対応するcompiled post predicateの第一引数は全値listとなる。
同readerを公開し、再初期化も他のpost slotと整合しなければrollbackする。

返り値を取得するためにtargetを再実行しない。1回の実行で全値を取得し、predicate前に
証拠をsnapshotする。固定多値のfailure identityは`:return-values`、位置は既存の
`:tuple-path`へ保持し、異なる位置・個数違反・post違反への縮小を採用しない。
postの失敗form位置が不明の場合は同一失敗と認めない。

instrumentationはoutput scopeで同じ値射影を検査し、正常時は元の全値を同順・同個数で返す。
post scopeだけを有効にした場合、明示束縛はmultiple-value-bind同様、不足位置をNILとし
余剰値を束縛しない。個数の契約はoutput scopeが担当する。targetのcondition/restartは保持する。

definition/result schema v1へ`:values` nodeと`:post-value-variables`を加算する。
古いprimary-only宣言のdigestは変更しない。artifact v1は新しいfailure identityを認識し、
従来どおり入力と失敗の同一性を保存する。返り値の保存可能性を反例保存の条件にしない。
自己仕様はfind-specの2値、definition-digestの3値とその相互関係を検査する。

## Bounded AND generation implementation addendum (2026-09-16)

This addendum fixes the executable contracts for bounded-AND generation and
amends §9.2/§9.3/§10/§11/§14/§15/§38.1/§47/§48/§72.1/§72.4 by section meaning.
The design is
`docs/superpowers/specs/2026-09-15-and-generation-composability-design-revised.md`.

### Source selection

The check-it backend selects one generation source at construction time without
drawing a value, running a custom generator body, evaluating a predicate, or
running a target. Priority: the outer AND's own `(:generator NAME)`; then a
unique conjunct carrying a custom generator (direct, through an alias, or a node
annotation discovery reaches without descending into collection fields), ahead
of numeric folding; then supported numeric/primitive folding; then the first
conjunct, in declaration order, whose ordinary construction succeeds. The
default generators for `keyword`, `symbol`, `list` and `vector` are considered
after the other ordinary candidates. Multiple
competing custom-bearing conjuncts signal `generator-unavailable`; the explicit
choice is a whole-AND generator. A candidate that signals
`generator-unavailable` during construction is skipped; malformed declarations,
invalid references and other errors propagate. A successfully constructed
constant, including NIL, is a source, not an absence. Once selected, the source
is not reselected on rejection or exhaustion. Discovery finds every competing
annotation before choosing an ordinary source.

### Bounded filter and request budget

The fallback wraps the source in a `bounded-filter-generator` whose filter is
the whole-AND validator. Its `generate`, `shrink` and `regenerate` methods
reserve candidate units from the active generation request; a request that
cannot reserve signals `generation-budget-exhausted`. Reservation precedes the
source call, so a propagated error is not a rejection. The last permitted
candidate may succeed; exhaustion is signalled only when another reservation is
required, and consumes no extra draw or random number. Every candidate the
wrapper returns satisfies the whole AND, provided the predicates and readers the
validator calls honor the non-destructiveness contract below.

One request is one `sample` call or one `run-generated-test` invocation. Its
budget is shared by all structural descendant and sibling filters and by
shrink-time regeneration; it is not reset per value and there is no independent
per-value cap. The default is `*generation-budget-coefficient*` (1000) × N,
where N is the planned normal root count (the sample count, or the runner's
trial-loop bound). An explicit nonnegative total is supplied as
`:generation-budget` on `sample` or in the runner's `:options`; explicit zero is
not an omission. The applied budget, its scope (`:request`), unit
(`:bounded-filter-source-call`), planned N, `:default`/`:explicit` origin,
default coefficient, and source-policy identifier `:and-single-source-v1` are
recorded before execution. A public single-value draw without an active request
gets an implicit request with N = 1; internal retry and recursive descent never
create a fresh budget. Finite candidate counts are not a wall-clock timeout.
A homogeneous map's key redraw (§9.6) is also a bounded-filter source call: the
key generator is the source and "not equal under the declared test to a placed
key" is the filter. The first draw for each key slot is not reserved; each
redraw reserves one unit before it calls the key generator and records a
rejection when it collides again, so `rejections ≤ attempts` holds. A map that
already holds `:min-count` keys asks whether a unit remains without reserving
one and stops instead of exhausting the request; a denied reservation records
`:exhausted-at (:map-key)`.

### 検証述語の非破壊性（作者の契約）

仕様検証に用いる述語とreaderは、渡された値、およびそこから到達可能な可変
オブジェクトを変更してはならない。plist/alistの破壊的変更、hash-tableのentry
変更、配列・vectorの要素変更、CLOS・構造体のslot変更、入力内部で共有された
可変オブジェクトの変更がこれに含まれる。

cl-specはこの契約違反の検出も、変更の復元も行わない。AND wrapperはsnapshot・
deep copy・digest・slot監視・validator再実行・mutation専用condition・
optional/debugモードでの検出を追加しない。`generate`/`shrink`/`regenerate`は
validator実行の前後で候補を比較しない。違反があった場合、その検証結果に依存する
生成値の適合性、縮小結果、再現性は保証せず、特定のconditionが通知されることも
保証しない。

この契約は次を禁止しない：generatorによる新規オブジェクトの構築・初期化、
対象関数の意図した状態変更、runner/backendのカウンタ更新、既存Property本体に
よる状態を伴うテスト。一般的な副作用禁止や純粋性の強制ではなく、時刻・乱数・
外部状態に依存するreplayの決定性は既存の保証条件のままである。

したがって「返された候補はAND全体を満たす」は、検証述語とreaderがこの契約を
守ることを前提とする。縮小・再生成もvalidatorを対象callbackより先に呼び、
callbackで観測した候補だけを採用するが、検証が候補を変更したかは検査しない。
入力変更の検出機構を再導入するかは別の判断であり、破壊的述語を検出できない
ことだけを理由に本PRの範囲へ戻さない。

### Generation report

Backend outcomes carry `:generation-report`; `property-result` exposes
`property-result-generation-report`; `result-data` includes `:generation-report`,
`:failure-phase` and `:failure-reason`. The report is an immutable plist:

```lisp
(:scope :request
 :unit :bounded-filter-source-call
 :policy :and-single-source-v1
 :budget 10000
 :budget-source :default
 :default-coefficient 1000
 :requested-values 10
 :generated-values 10
 :attempts 18
 :rejections 8
 :phases (:generation (:attempts 18 :rejections 8)
          :shrinking (:attempts 0 :rejections 0))
 :termination :completed
 :exhaustion-phase nil
 :exhausted-at nil)
```

`generation-report-p` validates nonnegative counts, roots within N, phase sums,
rejection bounds, attempts within budget, and coherent exhaustion fields; owned
exhaustion requires attempts = budget. `:termination` is `:completed`,
`:budget-exhausted` or `:interrupted`. `:exhaustion-phase` is `:generation` or
`:shrinking` for owned exhaustion and NIL otherwise; `:exhausted-at` is the
stable declaration path of the denied reservation, NIL only when nothing was
exhausted. The path runs from the declaration root: `:value` for `sample` and
`generator-for`, `:args NAME` for a property or function argument. It then names
each step down to the filter: a tuple position, `:element` for a collection
element, a field key, `:map-key` or `:map-value`, a tagged-union branch name,
`:or INDEX`, and `:and` followed by the conjunct path of the selected source
(nothing after `:and` when the source is the folded numeric range). A denied map
key redraw ends in `:map-key`. For example `(:args items :element :and)` or
`(:value :and 0)`. `generated-values` counts
roots the top-level generator returned normally, including a tuple later
refused by a precondition; `attempts - rejections` is not that count. `:rejected`
keeps its existing meaning (precondition-refused trials) and is not the report's
`:rejections`. Absence is `:not-collected`, never a fabricated zero-work report.

`sample` returns `(values samples generation-report)`; primary-value callers are
unchanged, but multiple-value callers observe the extension. On exhaustion the
same report schema is read from the condition.

### Exhaustion condition and the generation-only outcome

`generation-budget-exhausted` subclasses `generator-unavailable`, so existing
handlers keep catching it, and adds an immutable report snapshot plus request
ownership. Its readers expose attempts, rejections, budget, exhaustion phase and
the denied filter's declaration path. The diagnostic states that the selected
strategy exhausted its candidate budget and makes no claim that the
specification is unsatisfiable. An empty finite numeric range keeps its distinct
construction diagnosis.

When the request owns a normal-generation exhaustion, the runner returns
`(:status :error :failure-reason :generation-budget-exhausted :failure-phase
:generation :condition ...)` with the report and the already-collected trial and
precondition counts, and with no target failure observation, counterexample or
fabricated invocation. A partial prefix is not a pass. Creating a counterexample
artifact from such a result is refused. An inadmissible independent draw is also
a generation-only error. Its run-owned admission condition and interrupted
generation report account for one more drawn root than completed trials.
Shrink-phase depletion stops
regeneration, retains the original and any accepted reduced observation, records
`:budget-exhausted` with `:exhaustion-phase :shrinking`, and adds
`:generation-budget-exhausted` to a collecting shrink report's termination
vocabulary. A condition signalled by a target, a nested public request, or an
unrelated source is not treated as this request's depletion. Capability
semantics are unchanged: `:available` means construction succeeded and promises
neither a valid draw within the budget nor an accepted shrink.

### Reproducibility

Selection, candidate order, counting and stopping are deterministic given the
same declarations, registry, seed, backend/version, source-policy version,
requested count, effective budget, other runner settings, and deterministic
generator/validator behavior. Budget reservation and reporting make no extra
random calls. Because the effective budget and applied options are recorded, a
replay can reproduce roots, work counts and exhaustion when those conditions
hold; changing the budget intentionally changes completion. Claims limited to
`(spec, seed, backend)` remain too strong once configuration or custom code
varies.

### Acceptance tests

`tests/backends/and-generation-test.lisp` covers structured-source composition,
numeric folding regressions, the nonnumeric structured fallback, ordered source
selection, no-source unavailability, unique-custom reuse and competing-custom
refusal, budget boundaries and explicit zero, shared sibling budgets, difficult
values exceeding 1000 candidates with spare request budget, fresh per-request
counters, construction-only capability, report validation, the generation-only
runner branch and artifact refusal, target-outcome reports, and shrink safety.

---

## Function Spec case selection implementation addendum (2026-09-16)

This addendum fixes the executable contracts for §17.2 named case selection and
amends §17/§18/§19/§20/§28/§57/§73.1 D1 by section meaning. The design is
`docs/superpowers/specs/2026-09-16-function-spec-cases-design.md`; the runnable
tour is `docs/guides/function-spec-cases-walkthrough.md`.

### Declaration and model

`:cases` is accepted once, with at least one case. A case is a keyword name, an
optional docstring, exactly one `(:when FORM)`, and exactly one of `(:returns
SPEC)` or `(:signals SPEC)`; a `:returns` case may add `:post` or `:post-values`,
a `:signals` case may not -- judged by clause occurrence, so an empty `(:post)`
is refused in either order, exactly as at the contract level. Inside a case
`:post` and `:post-values` are mutually exclusive, exactly as at the contract
level, and `:post-values` additionally requires a fixed `(values ...)` return
declaration and a post predicate; clause order never decides which predicate
survives. Cases are stored as ordered
`function-case` objects on the single `function-spec` registered under the
function's name; a case is never registered as a public function spec of its own.
`:cases` is exclusive with the contract-level `:returns`, `:signals`, `:post` and
`:post-values`; there is no inherited common outcome. The DSL and programmatic
construction enforce the same invariants: a clause's forms and its compiled
predicate (`:when-forms` with `:when-function`, `:postconditions` with
`:postcondition-function`) change together, and a `:post-value-variables` change
requires new post forms and a new compiled predicate. A refused reinitialization
restores the participating slots, and a case-less contract keeps its accepted
clauses, meaning, signatures, projection and digest bytes.

### Selection

After the argument schema and common `:pre` admit an input and any declared
`:capture` succeeds, guards run in declaration order, including after a match.
A guard that signals stops selection with `:case-guard-error`, including a
`SPEC-VIOLATION`. When all guards finish, exactly one match selects that case.
Zero and several matches give `:no-matching-case` and `:ambiguous-case`.
These errors produce `:error` / `:contract-error` results with
`:failure-phase :case-selection`, a `case-selection-error` condition, the
signature `(:case-selection KIND)` (or `(:case-selection :case-guard-error NAME)`)
and the structured explanation fixed in §17.2. The target is not invoked, the
trial is not a rejection, the failure is not shrunk, and no target counterexample
artifact is persisted for it. Guards are never re-evaluated for a report or after
the call, and a case is not reselected from the value the target returned.

### Outcome, evidence and reporting

A selected case is judged by the established classification against that case's
outcome; no rule is relaxed to make a case pass, and expected-error successes
count as case passes. A classification error raised after selection -- a case
postcondition or an outcome-spec predicate that signals -- keeps everything the
trial produced: the recorded selected case, the captured target outcome, the
case-wrapped `:contract-error` identity `(:case NAME :contract-error TYPE)` and
the call counted as that case's `:error`. The failure phase is the one the
classifier recorded, never one inferred from a condition's class, so a target
that signals the public `CASE-SELECTION-ERROR` condition remains an ordinary
target failure that may be shrunk and persisted. The selected name is recorded on
the trial observation and wraps the existing failure signature as
`(:case NAME . INNER)`; `failure-identities-match-p` compares the names and then
applies the existing rules to INNER, so shrinking, replay and rechecking stay
inside the case while case-less identities are unchanged. `check-function`
results and `result-data` carry `:case-report` with `:selection :exclusive`,
`:unit :normal-trials`, the declared cases, per-case call and outcome counts, the
selection-error count and the never-called names. Counters belong to one run and
receive a snapshot; shrink candidates and precondition refusals are not counted.
A participating backend opens reporting before its first draw, so zero trials and
a first draw that exhausts the generation budget report known zeros while the
exhaustion itself is reported separately under `:failure-phase :generation`;
only a backend that neither opens reporting nor records an observation answers
`:not-collected`. `:passed` keeps its meaning over the trials that ran and does
not claim every case ran. Sum per-case `:called` counts for target calls.
`trials - rejected` includes errors before case selection, such as a failing capture.

The counterexample artifact format version is unchanged: the case name is
payload inside the existing signature, so a pre-change artifact loads unchanged
and matches only case-less failures, and a case-selection error is refused
rather than persisted as a call the target never made.

### Introspection, digest and instrumentation

`function-spec-data` adds ordered `:cases` and `:case-selection :exclusive` for a
case-carrying contract and omits both otherwise; no executable closure is
projected and producing the data runs neither guard nor target. `definition-digest`
covers case names, order, guard source, outcome specs, post forms and post-value
bindings, and the registered spec/generator dependencies they name, so a case
change changes the digest while a case-less digest is unchanged; it does not
claim identity of arbitrary code that depends on arguments or external state.
Runtime instrumentation of a case-carrying contract is unsupported:
`definition-instrumentation-capability` returns `:unavailable`, and install and
refresh refuse with reason `:named-cases-unsupported` before replacing the
function or touching an existing wrapper.

### Acceptance tests

`tests/function-cases-test.lisp` covers declaration and refusal (DSL and
programmatic, including rollback and the unchanged case-less projection), exclusive
selection with controlled input sequences (one match, zero, several, a later
guard error after a match, once-per-trial evaluation, precondition refusal,
optional/suppliedness bindings, no reselection from the returned value, `:when
NIL`), the reused outcome classifier (returns, post, post-values, expected error,
missing condition, wrong condition, non-selected outcomes, reserved failures),
the case report (counts, never-called, shrinking exclusion, `result-data`,
per-run ownership, `:not-collected`, all-rejected runs), evidence and replay
(case-wrapped failure identity, shrinking inside a case, artifact round trip and
recheck, case-selection refusal, replay, legacy case-less artifacts), digest
sensitivity, and the instrumentation refusal.

It also pins the review follow-ups: a classification error after selection keeps
its case, identity and count; a target signalling the public
`CASE-SELECTION-ERROR` stays a target failure whose evidence is persistable; a
case reinitialization must update forms and predicate together; `:post` and
`:post-values` are exclusive inside a case, and a `:signals` case refuses either
one by clause occurrence (an empty `(:post)` included); a participating backend's
zero-trial and first-draw-exhaustion runs report known zeros while a
non-participating backend answers `:not-collected`.


### §73.5 implementation addendum: reproducible fresh fixtures (2026-09-26)

§17.3と§73.5 Bのstate-observing contract制限に、明示的な `:fixture` を持つ
契約だけの例外を追加する。初回実装は `:isolation :fresh` に限定し、DB rollback、
外部サービスの復元、worker kill時の監督は含まない。

- `:fixture` は `:isolation`、正の整数 `:version`、`:recipe (NAME SPEC)`、
  `:setup (CONTEXT) FORM...`、`:cleanup (CONTEXT) FORM...` を各一つ宣言する。
  `:args-generator` との併用は拒否する。生成・縮小の入力はrecipeであり、
  setupが作るraw引数を既存のbinding/pre/capture/case/outcome/state-post経路で検査する。
- recipeはbounded AV1 codecで複製できる木に限定する。各試行には独立したコピーと
  EQ hash-table contextを渡す。recipeの破壊的変更はfixture errorであり、targetへ
  渡す可変オブジェクトはsetupが別に構築する。fresh性はfixture作者の契約である。
- setup開始を `unwind-protect` 内に置く。途中失敗、pre拒否、target errorを含めて
  cleanupを一度試みる。state-postと証拠固定はcleanupより前に行う。
  cleanup失敗は `:state :unknown`、実行全体は `:error`、phaseは `:fixture` とする。
  先行する契約失敗と `:run-error` は別に保持し、追加の縮小候補を実行しない。
  Lisp外部の強制終了について、このcoreから結果を返せるとは主張しない。
- `check-fixture` と `fixture-check-data` はcoreだけで一つのrecipeを検査する。
  `check-call` は従来どおりcaller所有のraw引数を検査し、fixture hookを実行しない。
- fixture実行結果はschema version 2、`:input-kind :fixture-recipe` とlifecycleを持つ。
  `schema-info` の `:fixture-protocol` が対応versionとisolationを記述する。
  fixture case-reportは通常試行の `:fixture-errors` を追加し、縮小候補を計数しない。
- 完了・cleanup成功・target実行済みの同一failure identityだけを縮小反例に採用する。
  fixture artifactはversion 2でrecipeを保存し、`:state-policy :fixture` の明示、
  完全な宣言digestとfixture versionの一致後に、生成なしで再検査する。
  resultをseedに渡すreplayでは定義、options、profile、試行予算の一致を要求する。
  不一致は`unsupported-stateful-operation`の理由で区別する。定義の変更、または保存runが
  fixture runでない場合は`:definition-mismatch`、どちらかの宣言digestが不完全なら
  `:incomparable-definition`、options・profile・試行予算の違いは`:run-options-mismatch`
  である。fixtureなしのstate観測契約の拒否だけが`:state-restoration-unavailable`を使う。
  試行の失敗証拠を持たない結果からのartifact作成は、失敗した試行が無ければ
  `:not-failure-evidence`、失敗した試行が無いままrunが`:error`で終わっていれば
  （生成予算の枯渇など）`:run-error`で拒否する（fixtureのrunのrun errorは従来どおり
  `:fixture-lifecycle-incomplete`）。
- fixtureなしのstate観測、stateless artifact v1、既存result v1の意味は維持する。
  fixture契約のruntime instrumentationは拒否する。

構文、実行例、診断と制限は
[reproducible-stateful-contracts guide](guides/reproducible-stateful-contracts.md)を参照。


### §73.5 implementation addendum: dynamically scoped fixture isolation

`:isolation :around` requires one `(:around (THUNK) FORM...)` clause. After
recipe validation, the hook calls THUNK synchronously exactly once. The
thunk runs setup, call checks and cleanup within the hook's dynamic extent.
Calling the thunk outside that extent returns `nil` and
`:fixture-around-thunk-outside-extent`. A misuse observed during the hook is
also recorded as a lifecycle error for that invocation.
This applies to direct fixture checks, generated trials and shrink candidates.
An error escaping the hook, an omitted or repeated thunk call, or a hook that
returns after an incomplete trial produces a fixture lifecycle error. Control
transfers to exits outside the check proceed after applicable cleanup, as in
`:fresh` isolation. A cl-spec cleanup deadline can end the cleanup attempt
while the original transfer proceeds. The caller's wrapper supplies any
rollback guarantee.

Lifecycle records identify the isolation, and an around lifecycle records
completion of the wrapper. The wrapper source and isolation participate in the
definition digest. Earlier fixture v2 artifacts with implicit fresh isolation
remain readable and recheckable.

### §17.3 implementation addendum: state frames

A top-level `(:modifies (OBSERVER KEY-FORM ...) ...)` adds a frame
condition to a Function Spec. Observers are registered in the contract's
registry and captured when it is declared. The declaration digest includes
the frame and its observer descriptors. Allowed keys use the argument and
capture bindings. A key form `(:each FORM)` contributes the members of its
finite proper list. The frame digest includes that declaration.
Observer snapshots before the target and after the passing
outcome define the change set. A forbidden change records its observer, key
and bounded before/after projections with reason `:state-postcondition`.
Frame checks use the existing state-observing rules for fixture restoration,
shrinking, artifacts and instrumentation.

[State frame guide](guides/state-frames.md)

## Evidence sufficiency implementation addendum (2026-09-26)

Execution status and sufficiency of evidence are separate core protocols.
`format-check-summary` renders saved execution status and evidence on one line.
Omit the policy to display observed gaps, or supply an explicit policy to display
its assessment, measured shortfalls and missing measurements. The default returns
a string; an output stream receives the line with a newline.

`evidence-summary` projects saved facts without an implicit policy;
`assess-evidence` accepts a closed version-one policy with
`:min-checked-trials`, `:all-declared-cases`, and
`:requested-trials-completed` requirements. Its assessment is
`:satisfied`, `:insufficient`, `:unknown`, or `:not-assessed` and never
changes execution status. Known gaps take precedence over missing measurements;
all-inapplicable requirements yield `:not-assessed`.

Only ordinary trials with final passed/failed verdicts count as checked. Error,
rejection, shrink candidates, and generation filtering are excluded. Run-owned
reports check provenance, one-time reporting, completion, counts, and agreement
with named-case reports. Nonparticipating backends retain unknown measurements.
Direct calls retain the declared-case snapshot and use single-call scope, with
no generated budget. Summaries and assessments never re-execute targets, consult
the current registry, or infer target implementation identity from a declaration
digest. Returned data is defensively copied.

Existing result and counterexample schema versions remain unchanged. Data
projections gain an additive, independently versioned `:evidence` record.
Policy validation refuses unknown or malformed requirements instead of ignoring
them. Optional-field/boundary/combination coverage and aggregation across runs
remain outside version one.

The detailed protocol and runnable examples are in
[the evidence sufficiency guide](guides/evidence-sufficiency.md), with rationale
in [the design](superpowers/specs/2026-09-26-evidence-sufficiency-design.md).

## Open case outcome implementation addendum (2026-12-22)

This addendum amends §17.2 and the case selection addendum above. The design is
`docs/superpowers/specs/2026-12-22-case-either-outcome-design.md`.

A case may declare `(:either (:returns SPEC) [POST] (:signals SPEC))` in place of
one `:returns` or `:signals`. Its model is a `function-case` whose outcome kind is
`:either`, whose outcome spec is the return spec, and whose signal spec is the
condition spec; construction refuses a signal spec on any other kind. The captured
outcome of the one target call selects the half that judges it. Failures use the
existing `:return-spec`, `:postcondition` and `:condition-spec` identities wrapped
in the case name, so shrinking, replay and artifacts need no new form;
`:missing-condition` cannot occur. `:state-post` and `:modifies` follow both
outcomes.

The case report entry of such a case adds `:returned` and `:signaled`: each call
whose outcome was captured adds one, whatever its verdict. A side that never
occurred is not an evidence gap, because an implementation normally answers an open
question one way. `function-spec-data` answers `:outcome :either` with both
`:returns` and `:signals`, and the declaration digest covers both specs. Other
cases keep their projection, digest, report and failure identities.
