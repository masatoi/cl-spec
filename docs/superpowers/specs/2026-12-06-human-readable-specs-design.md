# 人間向け可読性・レビュー可能性の改善：調査と設計

対象は `main` の `df63f1c`（2026-12-06）。目的は機能を増やすことではない。
既にある意味的仕様と検証能力を、人間が読み、俯瞰し、レビューできるようにする。

結論を先に書く。

- 必要な機械可読データはほぼ揃っている。`spec-data`、`property-data`、
  `function-spec-data`、`requirements-data`、`assess-requirements`、
  `evidence-summary`、`assess-evidence` を組み合わせれば、
  Phase 1 の表示に新しい IR、Registry、検証ロジックは要らない。
- 足りないのは三つ。人間向けの表示層（`describe-*` はスタブのまま）、
  個々の条件式の名前（今は位置 index だけで識別される）、
  スナップショットと差分（比較できる機構が無い）である。
- Phase 6（状態変化 DSL）と Phase 7（`defverification`）は、
  今は新しい構文を入れない方向で設計する。既存機構と表示で目的の大半を
  達成でき、構文を足すと意味論上のリスクが利益を上回る。

---

## 1. 調査範囲

README だけでなく、`src/` の実装、`tests/`、`examples/`、`docs/guides/`、
既存設計書、`docs/cl-spec-specification-v0.2-draft.md` を読んだ。
REPL では決済例（`cl-spec/examples/payment-requirements`）と
状態観測例（`cl-spec/examples/stateful-withdraw`）を実際に登録し、
`requirements-data`、`function-spec-data`、`evidence-summary`、
`assess-evidence` の出力を確認した。cl-mcp（`cl-ai-project/cl-mcp`、
`79c010f`）は、cl-spec のどのシンボルを参照しているかを検索した。

## 2. 現状調査の結果

### 2.1 仕様構文と正規化

- `defspec`、`defspec-function`、`defproperty`、`defgenerator` は
  `src/dsl.lisp` がマクロ展開時に解析する。spec 式は `normalize-spec-form` が
  Semantic IR（`src/ir.lisp` の `spec` サブクラス）に正規化する。
- `defspec-function` が受け付ける句は `:args :args-generator :fixture :pre
  :capture :modifies :returns :post :post-values :signals :state-post :cases`
  （`src/dsl.lisp:133-136`）。未知の句と句の重複は定義時に拒否される。
- `defproperty` は `(:about :kind :tags :trials :shrink)` のオプションの後に
  本体を置く。本体は暗黙の `progn` で、最後の値だけが判定に使われる。

### 2.2 条件の識別子と説明

- 名前と説明を持つのはケース（`:cases` の各要素。名前はキーワード、
  説明は任意の文字列）だけである。
- `:pre`、`:post`、`:state-post` の個々の式は名前も説明も持たない。
  `:post` は先頭から順に評価し、最初に偽になった式で止まる（暗黙の AND）。
  `(values nil INDEX TAG)` で失敗位置を返す（`src/dsl.lisp:572-583`）。
- 失敗の識別は index で行う。シグネチャは `(:return-value :postcondition
  (:post-form I))`、`(:state-postcondition I)`、`(:capture I ...)` の形をとる。
  反例の照合（`failure-identities-match-p`、`counterexample-signature.lisp`）
  もこの index を使う。
- `:pre` が偽になったときは index を捨てる。結果は `:rejected` になるだけである。
  index を使うのは計装（instrumentation）の違反報告だけ。
- 注意点がある。`(:post (:non-negative (>= result 0)))` は現在、定義時に
  **受理される**。キーワードを先頭に持つ式は、未定義関数の呼び出しとして
  コンパイルされる。実行時の扱いは句によって違う。`:pre`/`:post` では
  `undefined-function` を捕捉しないので、`check-function` の外へ伝播する。
  `:state-post` では `state-post-error` になる。

### 2.3 Semantic IR と機械可読イントロスペクション

- `spec-data`、`property-data`、`function-spec-data` は、スキーマの封筒
  （`:schema-version`、`:definition-digest` など 7 キー）付きの
  切り離された plist を返す。spec 部分は IR をそのまま投影したもので、
  参照（`:kind :reference :target NAME`）は展開しない。
- `function-spec-data` は、ケース、`:capture`、`:state-post`、`:modifies`、
  `:fixture` を、書かれた順のフォームのまま返す。
- `semantic-data` はシンボル単位のルーティング表である。未登録のシンボルでも
  例外を出さない。
- データ生成時にユーザー関数（述語、観測関数、対象関数）は実行されない。
  例外は `print-object` だけで、これは表示時にのみ起こりうる。

### 2.4 `describe-*`

- `describe-spec` と `describe-property` はスタブで、`not-implemented` を
  通知する。ラムダリストは `(designator &optional stream)`。
- `docs/compatibility.md` は名前とスタブ条件を「予約」としている。
  `docs/cl-spec-skeleton-followups.md` は、ラムダリストを `explain` と同じ
  `&key` に揃えるなら実装時が最後の安価な機会だと記録している。
- `describe-function`、Law requirements の表示、証拠の表示は存在しない。
  証拠の表示に近いものとして、一行要約の `format-check-summary` がある。

### 2.5 Law requirements

- `register-law`、`register-law-set`、`register-requirements` は関数 API で、
  Registry の law record テーブルに version 1 の plist を格納する。
  再登録は宣言全体を置き換える。
- `requirements-data` が集合グラフ（菱形、循環、未知の集合）を解決する。
  義務ごとに束縛状態（`:bound`、`:missing`、`:unmapped`、`:target-mismatch`、
  `:not-applicable`）と、束縛先定義の digest を返す。
- `check-requirements` は `check-contracts` を介して実行し、証拠レコードを返す。
- `assess-requirements` は保存された証拠を、現在の宣言とポリシーで再評価する。
  実行はしない。義務ごとの状態は `:unverified`、`:satisfied`、
  `:insufficient-evidence`、`:stale-evidence`、`:evidence-unknown`、
  `:violation`、`:execution-error`、`:missing-specification`、
  `:target-mismatch`、`:not-applicable`、`:unknown-law` のいずれかになる。
- 宣言、具体的仕様との対応、実行、ポリシー充足、鮮度は、
  データ上は既に分離されている。足りないのは人間向けの表示である。

### 2.6 状態観測と capture

- `:capture` は `:pre` が入力を受理した後、対象を呼ぶ前に、宣言順に
  一度ずつ評価される。値は主値だけを保持し、コピーはしない。
  例外が起きると capture-error になり、対象は呼ばれない。
- 事前と事後の対称な記法は無い。`:state-post` は観測関数を自分で
  再度呼んで事後状態を読む。
- `:modifies` は宣言された観測器で事前と事後のスナップショットを取り、
  宣言外のキーの変更を検出する。`:state-post` より先に検査される。

### 2.7 検証設定と意味的仕様の結合

- プロパティは `:trials`（プロファイル別の試行数表）を定義に持ち、
  その表は digest に含まれる。
- 関数契約には試行数の句が無い。試行数は `check-function :trials` か
  `check-contracts :trials` で実行時に与える。digest には含まれない。
- `:args-generator`、`:fixture`、spec の `:generator` は定義の一部で、
  digest に含まれる。時間制限、`:profile`、`:options` は実行時オプションで、
  digest に含まれない。
- 証拠ポリシーは試行数と独立している（`validate-evidence-policy`）。
  要求宣言に保存され、`check-requirements` と `assess-requirements` が使う。
  下限は 1 以上でなければならず、基準線を下回るポリシーは作れない。

### 2.8 証拠、fingerprint、失効

- `definition-digest` は、宣言と、登録済みの依存先（`:spec` と `:generator`
  への参照）を FNV で畳み込む。docstring、タグ、試行数表、metadata、
  ソースのフォームを含む。ソース位置、実装本体、外部状態、
  バックエンドは除外される（`digest-exclusions`）。
- したがって、説明文だけを変えても digest は変わり、証拠は保守的に失効する。
- 結果単体（`run-property` の結果など）には鮮度判定 API が無い。
  digest の比較は、反例の再検査と fixture の replay、要求証拠の
  `evidence-freshness` の内部で個別に行われている。
- 差分、比較、スナップショットの機構は存在しない。

### 2.9 定義間の依存関係

- 前方依存は IR から得られる。`reference-spec` の参照先、`:generator`、
  `:args-generator`、fixture の recipe spec、`:modifies` の観測器である。
- 逆引きは、プロパティの `:about` 対象とタグだけが索引化されている。
  spec の利用者や関数契約からプロパティへの逆引きは無い。

### 2.10 cl-mcp が依存する公開 API

cl-mcp は `find-symbol` 経由で次を参照している。`spec-data`、
`property-data`、`function-spec-data`、`semantic-data`、`list-specs`、
`list-properties`、`list-function-specs`、`properties-for`、
`properties-with-tag`、`run-property`、`check-function`、`check-call`、
`call-check-data`、`check-fixture`、`fixture-check-data`、`result-data`、
`property-result-*`、`function-check-result-*`、`backend-default-trials`、
各種条件型。`describe-spec` と `describe-property` は参照していない。

## 3. 開発項目の分類

| 項目 | 分類 | 根拠 |
|---|---|---|
| 人間向け `describe-spec` / `describe-property` | 新規実装が必要（データは既存） | スタブ。データ API は揃っている |
| `describe-function` | 新規実装が必要（データは既存） | `function-spec-data`、`properties-for`、`requirements-data` の組み合わせ |
| Law requirements の表示 | 既存機構の組み合わせで実現可能 | `requirements-data` / `assess-requirements` に全状態がある |
| 証拠の表示 | 既存機構の組み合わせで実現可能 | `evidence-summary` / `assess-evidence`。結果と現在の定義の digest 照合だけ追加 |
| 名前付き条件 | 新規実装が必要 | 条件式に名前の器が無い。index 識別は残す |
| 条件ごとの証拠 | 現時点では実装すべきでない | 証拠モデルは試行単位。条件単位の計数は意味論の拡張になる |
| Law の宣言的構文 | 部分的に実装済み | 関数 API は宣言的。マクロは薄い糖衣で足りる |
| Markdown 仕様書・カタログ | 新規実装が必要 | Phase 1 の表示層を再利用する |
| 構造化された仕様差分 | 新規実装が必要 | スナップショットも比較も無い |
| 数値範囲の強化・弱化判定 | 新規実装が必要（限定的） | `range` は `:min`/`:max`/`:base-type` を持つ |
| 状態変化の対称記法 `:observe` / `before` / `after` | 現時点では実装すべきでない | 観測回数、副作用、異常時の事後観測の意味論を新たに定める必要がある |
| `unchanged` などの状態述語 | 既存機構の組み合わせで実現可能 | 通常の Lisp 関数（または `cl-spec/laws` 風の補助）で書ける |
| `defverification` | 現時点では実装すべきでない | 関数契約の試行数は既に実行時オプション。プロパティの `:trials` は digest の対象 |
| 仕様記述スタイルガイド | 新規作成 | `docs/guides/` に追加 |

## 4. 四層と既存 API の対応

| 層 | 既存のデータ | 表示（Phase 1） |
|---|---|---|
| Requirements | `requirements-data`（law-set グラフ、義務、束縛状態） | `describe-requirements`、`describe-function` の Required laws 節 |
| Contracts / Properties | `function-spec-data`、`property-data`、`spec-data` | `:detail :summary` と `:full` |
| Verification | `:args-generator`、`:fixture`、`:trials`、`:generator`、要求ポリシー | `:detail :verification` |
| Evidence | 結果オブジェクト、`evidence-summary`、`assess-evidence`、`assess-requirements` | `:detail :evidence` |

四層への分離は表示のモードで行い、内部アーキテクチャは変えない。

---

## 5. Phase 1 設計：人間向けイントロスペクション

### 5.1 公開 API

```lisp
(describe-spec name &key (stream *standard-output*) (registry *registry*)
                         (detail :summary))
(describe-property name &key (stream *standard-output*) (registry *registry*)
                             (detail :summary) results policy)
(describe-function name &key (stream *standard-output*) (registry *registry*)
                             (detail :summary) results policy evidence)
(describe-requirements target &key (stream *standard-output*) (registry *registry*)
                                   evidence)
```

- 戻り値はすべて NIL で、`explain` と同じ規約に従う。キーワード引数の形も
  `explain` に揃える。`&optional stream` は廃止する（スタブなので互換性の
  影響は無い。§9 を参照）。
- `describe-spec` と `describe-property` は、未登録の名前に対して
  それぞれ `unknown-spec`、`unknown-property` を通知する。
  これは対応するデータ API と同じ挙動である。
- `describe-function` の引数は契約の指定子ではなく、関数名（対象）として扱う。
  Registry がその関数について知っていること（契約、`:about` プロパティ、
  要求宣言）をすべて集める。契約が無くても通知しない。
  「関数契約は登録されていない」と明示し、プロパティと要求の表示を続ける。
  決済例の `execute-payment` には契約が無く、要求とプロパティだけがある。
  その欠落自体を見せることが目的なので、こうする。
  `semantic-data` が未知のシンボルで通知しないのと同じ方針である。
- `detail` は `:summary`、`:full`、`:verification`、`:evidence` のいずれか。
  `describe-spec` は `:summary` と `:full` だけを受け付ける。
  spec 自体は実行証拠を持たないからである。それ以外の値は `invalid-argument`。
- `results` は保存済みの結果オブジェクトのリスト。`evidence-summary` が
  受け付ける型、つまり `run-property`、`check-function`、`check-call`、
  `check-fixture` の結果である。`policy` は `assess-evidence` に渡す
  version 1 ポリシーで、省略時は評価しない。`evidence` は
  `check-requirements` の `:evidence`（要求証拠レコード）で、
  `assess-requirements` に渡す。

### 5.2 各モードの内容

`:summary`：契約層をひと目で読むためのモード。

- 名前と種別、ドキュメンテーション
- 引数と各引数の spec（書かれた形のフォーム）、種別、supplied-p 変数。
  `&key` / `&allow-other-keys` による受理規則は独立した行に出す。
  引数を取らない呼び出しと任意のキーワードを受け付ける呼び出しを区別するためである
- 事前条件（`:pre`）、事前観測（`:capture`）
- 返り値（`:returns` と `:post` / `:post-values`）、通知（`:signals`）
- ケース（名前、説明、`:when`、結果、事後条件、`:state-post`）
- 事後状態（`:state-post`、`:modifies`）
- 関連プロパティ（`:about` で登録された名前）
- 必須の Law：義務ごとの束縛状態。証拠の有無はここには出さない
- 最後に、このモードが証拠を表示しない旨を一行で示す

`:full`：`:summary` に次を加える。

- 正規化済み IR の木（ノード種別と属性）
- 依存する定義（参照 spec、生成器、fixture の recipe spec、観測器）
- digest、完全性、除外範囲、ソース位置、capability

`:verification`：検証方法の層。

- 入力の経路を一つだけ示す。spec ごとの生成器か、`:args-generator` か、`:fixture` かである。
  fixture の場合は、生成される recipe の spec と生成器、引数を組み立てる `:setup`、
  `:cleanup`、`:isolation`、`:version` を示す。引数 spec は生成元ではなく、
  組み立て後の引数に課す検査として示す
- プロパティの `:trials` 表
- 関数契約については「試行数は定義に無く、実行時に与える」と明記する
- 要求宣言の証拠ポリシーと、各義務の束縛先の定義
- 縮小の可否（capability）

`:evidence`：証拠の層。

- 与えられた結果ごとに、実行状態と `evidence-summary` の各次元を表示する。
  次元とは checked trials、ケースごとの呼び出し、要求試行数である。
  加えて gap、unknown、limitation を出す。gap と unknown は `evidence-summary` の
  「実行で観測されたもの」を常に表示する。`policy` があれば、`assess-evidence` の
  評価と「そのポリシーに対する不足」を別の欄に出す。ポリシーを満たしていても、
  未実行のケースは観測された gap として残る。`:not-assessed` には理由を添える
  （`:policy` が無い、またはポリシーに適用できる要件が無い）。
- 宣言 identity の照合結果を出す（§5.4）。
- 関数の結果は、契約が削除されていても名前が一致すれば表示し、
  宣言の照合を `:definition-missing` とする。
- 対象の契約やプロパティのうち、結果が与えられていないものは
  「結果が与えられていない（この表示では未検証）」と列挙する。
- 要求がある場合は、`assess-requirements` の行ごとの状態と verdict を出す。
- 主題と無関係な結果は「他の主題の結果（無視）」として数を示す。

### 5.3 状態の表示規則（証拠に対する厳密性）

状態の値は、元データのキーワードを**必ずそのまま**表示する。
固定の注釈表で短い説明を添えるが、注釈は状態を格上げしない。
たとえば次のように表示する。

```text
:unverified           no evidence supplied to this view
:satisfied            declared checks met the evidence policy (finite evidence, not a proof)
:stale-evidence       evidence predates a change to the declaration
:missing-specification MISSING: no executable specification is bound
```

- 「仕様が存在する」「束縛されている」「実行された」「ポリシーを満たした」を
  別々の行と語彙で表示する。`:bound` の注釈は
  「bound to a registered definition (not evidence)」とする。
- 未知の状態キーワード（将来追加されるもの）は注釈なしで生のまま表示し、
  「unrecognized status」と添える。良い状態として扱わない。
- 欠けているデータ（ドキュメント無し、digest 不完全など）は
  `none`、`unknown`、`incomplete` と明示する。推測では埋めない。
- `evidence-summary` の `:limitations`（例：`:no-correctness-proof`、
  `:single-execution-only`）は常に表示する。

### 5.4 結果と現在の定義の照合

結果単体には鮮度判定 API が無い。表示層の中に、宣言 identity を照合する
小さな純粋関数を置く。結果に保存された digest と、現在の定義を
`definition-digest-for-comparison` で計算した digest を比べるだけである。
この照合は既に反例の再検査と replay が同じ手順で行っている。
分類は次の四つ。

- `:declaration-matches`：両方の digest が完全で、一致している
- `:declaration-changed`：両方が完全で、異なる
- `:not-comparable`：どちらかが不完全
- `:definition-missing`：現在その名前の定義が無い

一致しても、実装本体の変更は追跡範囲外である。そこで
`digest-exclusions` を limitation として併記する。

### 5.5 出力形式

- テキストは見出し、インデント、ラベルと値の行で構成する。幅は 100 桁を
  目安にする。フォームは pretty printer で出力し、改行時は値の列に揃える。
- 決定性を保つため、印字変数を明示的に束縛する。具体的には
  `*print-case* :downcase`、`*print-pretty* t`、`*print-right-margin* 100`、
  `*print-circle* t`、`*print-readably* nil` を束縛する。長さと深さは
  `with-bounded-printing` の上限を使う。`*package*` は**主題の名前の
  ホームパッケージ**に束縛するので、フォームはソースに書いたとおりに読める。
  見出しの名前だけは常にパッケージ修飾で出す。
- 要素の順序は元データの順序（宣言順）に従う。名前の一覧は
  Registry の既存のソート順に従う。
- `function-spec-data` の出力は部分構造を共有している（`#1=` が出る）。
  そこで、フォームは一つずつ個別に印字する。こうすると共有ラベルは出ず、
  循環に対する保護も保たれる。

### 5.6 内部構造

表示を「アウトライン構築」と「描画」の二段に分ける。アウトラインは
意味的 IR ではなく、表示専用の小さな木である。Markdown 出力
（Phase 4）が同じアウトラインを再利用する。

```text
(:section TITLE NODE...)          見出しと子
(:field LABEL INLINE...)          ラベル付きの一行
(:line INLINE...)                 ラベル無しの一行
(:forms LABEL FORM...)            ラベル付きのフォーム群
INLINE = string | (:form F) | (:name SYMBOL) | (:status KEYWORD) | (:absent STRING)
```

- `(:status K)` は描画時に生キーワードと注釈表の説明になる。
- `(:name S)` は Markdown ではアンカーへのリンクになる。
- `(:absent S)` は「無い」「不明」の明示である。

ファイルは次のように分ける。

| ファイル | 責務 |
|---|---|
| `src/description/outline.lisp` | ノード語彙、印字環境、テキスト描画 |
| `src/description/status.lisp` | 状態キーワードの注釈表（格上げしない） |
| `src/description/definitions.lisp` | spec、property、function のアウトライン構築（データ API の出力だけを読む） |
| `src/description/evidence.lisp` | 結果、証拠、要求のアウトライン構築と宣言 identity 照合 |
| `src/describe.lisp` | 公開関数、引数検査、印字環境の確立 |

`describe-spec` と `describe-property` のスタブは `src/introspection.lisp` から
取り除き、`src/describe.lisp` に移す。`main.lisp` の再エクスポート元も変える。
`cl-spec` の公開シンボル集合は、`describe-function` と
`describe-requirements` の二つが増えるだけである。

### 5.7 安全性

- 表示はデータ API の出力（切り離された plist）だけを読む。
  コンパイル済みの述語、観測関数、生成器、対象関数は呼ばない。
- `check-*`、`run-*` は呼ばない。証拠は引数で与えられたものだけを表示する。
- Registry に書き込まない。テストで `registry-revision` が変化しないことを
  確かめる。
- 印字で `print-object` が呼ばれる可能性は残る（`member` の値など）。
  これは `explain` と同じ前提として文書に明記する。

### 5.8 Phase 1 の受け入れ条件

1. スナップショットだけに頼らないテストを用意する。データの各要素
   （引数名、ケース名、義務の束縛状態、結果の状態）が出力に現れ、
   対応する行にあることを、データから期待値を作って検査する。
2. 次を否定側のテストで確かめる。
   - `:unverified`、`:missing-specification`、`:stale-evidence` の行に
     `:satisfied` が出ない。
   - 結果が与えられていないプロパティが「未検証」として出る。
   - digest が変わった結果が `:declaration-changed` になる。
3. 表示の前後で Registry のリビジョンが変わらない。カウンタ付きの
   `satisfies` 述語が一度も呼ばれない。
4. 同じ入力に対して出力がバイト単位で同一である（二回描画して比較）。
5. 既存スイート、新しい警告ゼロ、mallet の新規指摘ゼロ。

---

## 6. Phase 2 以降の設計方針

### 6.1 Phase 2：名前付き条件と説明

**構文。** `:pre`、`:post`、`:post-values`、`:state-post` の各要素を、
名前のリストと形式の組として書けるようにする。

```lisp
(:post
  ((:non-negative) (>= result 0))
  ((:exact-deduction "The balance decreases by exactly the amount.")
   (= result (- balance amount))))
```

- 第1要素がキーワードで始まるリストである 2 要素のリストを、名前付き条件として
  解釈する。名前のリストは `(NAME)` か `(NAME "doc")` である。それ以外の要素は
  従来どおりのフォームである。CL の複合形式の先頭はシンボルか lambda 式に
  限られる（CLHS 3.1.2.1.2）ので、この形は従来有効だったどの形式とも重ならない。
- 当初はケースと同じ `(NAME [DOC] FORM)` を採り、「SBCL では KEYWORD
  パッケージがロックされている」ので既存の意味は変わらないと書いた。これは誤りで、
  キーワードには大域にも局所（`flet`）にも関数を定義できる。PR #237 の
  レビューで、`flet` で定義した `:positive` を使う `(:pre (:positive x))` が
  名前付き条件と読み替えられ、事前条件が黙って `x` だけになることを確認した。
  `fboundp` では局所関数を検出できないため、構文で区別する現在の形に改めた。
- 名前付きと名前無しは一つの句の中で混在させてよい。
- 名前は句ごとにスコープを持つ。同じ句の中での重複は定義時エラーにする。
  句をまたぐ同名は許すが、表示とデータでは `(:post :name)` のように
  句を併記する。ケース内の条件は、ケース名と句名で限定される。

**意味論の保存。**

- 展開結果は、名前を取り除いた式の列と同一にする。評価順序、短絡評価、
  `(values nil INDEX TAG)` はそのまま保つ。名前の表は index から引く。
- 失敗シグネチャは変えない。今の形 `(:post-form I)` を保つので、
  反例 artifact と `failure-identities-match-p` の互換性が保たれる。
- 当初は名前を explanation と state evidence に `:condition-name` として加える
  予定だった。しかし postcondition の explanation `(:post-form I)` は失敗
  シグネチャにそのまま埋め込まれ、反例の照合も形を厳密に見ている。結果の記録には
  名前を加えず、名前は宣言の側に置いて形式位置から引く。人間向けには
  `describe-function :detail :evidence` が、結果の宣言 digest が現在の定義と
  一致するときに限り、失敗した形式の名前を表示する。
- 未評価の条件を成功として扱わない。短絡で評価されなかった後続の条件は、
  データに含めない（評価済みの範囲は index が示す）。

**IR とデータ。**

- 関数契約とケースに、index 順の条件名の表を持たせる。表は節から列への
  plist で、各要素は `(:name KW [:documentation STRING])` または NIL である。
- `function-spec-data` は、名前付きの条件があるときだけ `:condition-names`
  （上の plist）を出す。当初案の節ごとの 3 キーより、宣言と同じ形を一つのキーで
  出すほうが単純なので改めた。名前付き条件が一つも無い契約の投影は変わらない。
- `:preconditions` などの既存キーは、名前を取り除いた式の列のまま保つ。

**fingerprint。** 名前と説明は digest に含める（既存の docstring と同じ方針）。
説明文の変更は意味の変更ではないが、宣言 identity の変更として
証拠を保守的に失効させる。差分（Phase 5）が「説明のみの変更」と
分類して見せることで、レビュー上の負担を下げる。digest から説明を
外す案は、既存の保守的な方針と矛盾するので採らない。

**defproperty。** 本体は暗黙の `progn` なので、名前付き条件を入れると
意味が変わる。対象外とする。

### 6.2 Phase 3：Law requirements の宣言的インターフェース

既存の関数 API の上にマクロを置く。新しい Registry は作らない。

```lisp
(deflaw fund-conservation
  "The sum of balances is unchanged."
  (:revision 1)
  (:helpers cl-spec/laws:preserves-observation-p))

(deflaw-set monetary-transfer-laws
  (:law fund-conservation :observation :sum-of-balances)
  (:law-set request-laws))

(defrequirements execute-payment
  (:include monetary-transfer-laws)
  (:bind (:law fund-conservation :observation :sum-of-balances)
         (:property payment-conservation))
  (:policy (:policy-version 1 :requirements ((:kind :min-checked-trials :count 100)))))
```

- 展開先は `register-law`、`register-law-set`、`register-requirements` の
  呼び出しだけにする。検証、解決、評価は既存関数のものを使う。
- 再定義は既存の置き換え意味論に従う。
- 未定義の Law への参照は、今と同じく `requirements-data` の診断になる。
  マクロは黙って無視しない。
- 事前の検討課題がある。今の API では、束縛ごとに義務のスコープ全体を
  繰り返し書く必要がある。決済例の冗長さの大半はここにある。
  これを省略形で解決するかは、Phase 1 の表示で実例を見てから決める。

### 6.3 Phase 4：Markdown 仕様書とカタログ

```lisp
(export-specification :package :payment :format :markdown
                      :include-evidence nil :stream s)
```

- Phase 1 のアウトラインを Markdown 描画器で出力する。
  - 見出しアンカーは、パッケージ名とシンボル名から決定的に作る。
  - フォームはコードブロックに入れる。
  - 本文中のテキストは Markdown 特殊文字をエスケープする。
- カタログには次を含める。spec、関数契約、プロパティ、Law と Law set の
  一覧、対象ごとの義務と束縛、欠落（`:missing-specification` など）。
- 集計は指標ごとに分母と分子を示す。たとえば「束縛済み義務 / 全義務」と
  「契約を持つ対象 / Registry に名前がある対象」は別の指標である。
  Registry に無い関数は列挙できないので、システム全体の網羅率は出さない。
- `:include-evidence` を真にしたときだけ、与えられた結果と要求証拠を載せる。
- 外部依存は追加しない。

### 6.4 Phase 5：構造化された仕様差分

- `specification-snapshot` を追加する。Registry（パッケージで絞り込み可）の
  各定義について、データ API の投影、digest、要求データを、
  version 付きの切り離された plist に集めたものである。
  ソース位置と capability は比較対象から外す。
- `specification-diff old new` はスナップショット同士を比べる。
  スナップショットのバージョンが異なる場合は比較を拒否する。
- 分類は次のとおり。
  - `:added`、`:removed`、`:modified`
  - 変更の内訳：引数、返り値、`:pre`、`:post`、ケース、`:state-post`、
    `:capture`、`:modifies`、束縛、ポリシー、依存
  - `:documentation-only`
- 関係の判定は保守的にする。
  - 判定できるのは `range` の区間比較と `member` の集合包含だけ。
  - それ以外は `:structurally-different`、`:relation-unknown` とする。
  - 局所的な強化・弱化と、契約互換性への影響を分けて出す。
    事前条件の強化は呼び出し側に非互換、事後条件の弱化は保証の喪失である。
- 証拠への影響は、digest の変化と、要求の義務の消失
  （`:obligation-removed`）から導く。

### 6.5 Phase 6：状態変化の記述

結論として、新しい構文は入れない。

- `before`/`after` の対称記法には、新しい意味論の定義が要る。
  事後観測の回数、観測関数の副作用、異常終了時の事後観測、
  コピーと参照の区別、`:modifies` との順序である。
  既存の `:capture`（事前観測、コピーしない）と `:state-post`（事後に再度
  呼ぶ）は、これらを既に明示的に決めている。別の記法は二つ目の意味論になる。
- Phase 2 の名前付き条件を `:state-post` に適用すれば、可読性の課題の
  大部分（どの状態制約か）は解決する。
- `unchanged`、`increased-by` などは通常の関数として例とガイドで示す。
  `(= (balance a) balance-before)` に名前を付けるだけで足りるかを、
  Phase 2 の後に評価例で確かめる。

### 6.6 Phase 7：意味的仕様と検証設定の分離

結論として、`defverification` は導入しない。

- 関数契約の試行数は、既に定義の外（実行時オプション）にある。
  プロパティの `:trials` はプロファイル別の表で、意味的仕様と同居しているが、
  digest に含まれるので、変更は証拠に反映される。
- 証拠ポリシーは要求宣言にあり、試行数を下げてもポリシーは緩まない。
- 不足しているのは二つ。設定の所在を見せることは Phase 1 の
  `:detail :verification` が担う。一組の実行設定に名前を付けたい需要は、
  通常の Lisp 関数（`check-requirements` を呼ぶ関数）で満たせる。
  Registry に新しい種類の宣言を追加する必要は、現時点では確認できない。

---

## 7. Semantic IR と Registry への影響

| Phase | IR | Registry |
|---|---|---|
| 1 | なし | なし（読み取りのみ） |
| 2 | 関数契約とケースに条件名の表を追加 | なし |
| 3 | なし | なし（既存の law record） |
| 4 | なし | なし（読み取りのみ） |
| 5 | なし | なし。スナップショットは Registry の外の値 |

## 8. 検証意味論と証拠モデルへの影響

- Phase 1、3、4 は意味論に触れない。表示とマクロだけである。
- Phase 2 は展開結果を、名前を除いた従来の式と同一に保つ。
  失敗シグネチャは変えない。名前は digest に入る。
- Phase 5 は既存の digest と要求の鮮度判定を読むだけで、新しい失効規則は作らない。

## 9. 後方互換性

- `describe-spec` と `describe-property` のラムダリストを `&optional stream`
  から `&key stream registry detail ...` に変える。現在は常に
  `not-implemented` を通知するスタブなので、動作する呼び出し元は存在しない。
  `docs/compatibility.md` の予約の記述と CHANGELOG を更新する。
- Phase 2 で、キーワードを先頭に持つ長さ 2〜3 の要素の意味が変わる。
  現在、その形は実行時エラーにしかならない。
- 既存のデータ API のキーと形は変えない。追加するキーは任意のものだけ。

## 10. cl-mcp への影響

- Phase 1：影響なし。cl-mcp は `describe-*` を参照していない。
  人間向けの文字列が欲しくなれば、cl-mcp は同じイメージ内で
  `describe-function` を `with-output-to-string` で呼べる。
- Phase 2：`function-spec-data` に任意キーが増える。cl-mcp の `spec-describe`
  は未知のキーを無視する規約（`docs/compatibility.md`）に従っているかを、
  Phase 2 の PR で確認する。
- Phase 5：スナップショットと差分は、cl-mcp からも REPL 経由で呼べる
  Lisp データとして提供する。新しい MCP ツールは cl-mcp 側の判断とする。

## 11. テスト計画

- `tests/describe-test.lisp` を追加し、`tests.lisp` に登録する。
- 各テストは専用の `make-hash-table-registry` で作った Registry を使う。
- 対応テストでは、データ API の出力から期待行を組み立てて、出力に含まれることを検査する。
- 否定テストでは、状態の格上げが起きないこと、未検証が検証済みに見えないこと、
  欠落 Law が充足に見えないこと、失効が有効に見えないことを確かめる。
- 副作用テストでは、Registry のリビジョン不変と、ユーザー述語の呼び出し回数 0 を確かめる。
- 決定性テストでは、同じ入力を二回描画してバイト列が一致することを確かめる。
- 既存の `introspection-test` のスタブ検査は、実装済みの検査に置き換える。
- PR 前に、新しいプロセスで `(asdf:compile-system :cl-spec :force :all)` を実行し、
  続けて全スイートと mallet を実行する。

## 12. PR 計画

| PR | 内容 | 依存 |
|---|---|---|
| 1 | 本設計文書 | — |
| 2 | Phase 1a：アウトラインとテキスト描画、`describe-spec`、`describe-property`、`describe-function`（`:summary`、`:full`、`:verification`） | 1 |
| 3 | Phase 1b：`describe-requirements`、`:detail :evidence`、宣言 identity の照合 | 2 |
| 4 | Phase 2：名前付き条件（DSL、IR、データ、explanation、表示） | 2 |
| 5 | Phase 3：`deflaw`、`deflaw-set`、`defrequirements` | 3 |
| 6 | Phase 4：Markdown 描画とカタログ | 3 |
| 7 | Phase 5a：スナップショット | 4 |
| 8 | Phase 5b：差分と表示 | 7 |
| 並行 | スタイルガイド（`docs/guides/specification-style.md`）と評価例 | 各 Phase |

各 Phase の完了時に、後続の必要性を再評価する。

## 13. 延期・見送り

| 項目 | 判断 | 理由 |
|---|---|---|
| 状態変化の `:observe` / `before` / `after` 構文 | 見送り | §6.5。既存の capture と state-post に二つ目の意味論を重ねることになる |
| `defverification` | 見送り | §6.6。既存の実行時オプションと要求ポリシーで足りる |
| 条件単位の証拠 | 見送り | 証拠モデルは試行単位。失敗した条件名の報告で足りる |
| defproperty 本体の名前付き条件 | 見送り | 暗黙の `progn` の意味が変わる |
| 任意述語の含意判定 | 見送り | 決定不能。`range` と `member` に限る |
| HTML 出力、GUI | 見送り | Markdown の安定後に再検討する |
| spec の逆引き索引（Registry 内） | 延期 | Phase 4 で、表示時の走査で足りるかを確かめる |

## 14. 評価例

- 改善前後の比較は、既存の例を出発点にする。
  - 純粋関数：`tutorial-cart` の割引と、`coalton-discount`
  - 状態変化：`stateful-withdraw` と `reproducible-withdraw`
  - 複数仕様の構成：`payment-laws` と `payment-requirements`
- Phase 1 では、同じ仕様について `function-spec-data` の生 plist と
  `describe-function` の出力を並べる。依頼 §12 の 9 つの質問に、
  どちらからどこまで答えられるかを記録する。
- 決済例には関数契約が無い。そのため Phase 1 の表示は
  「契約：未登録」「要求：6 義務、すべて束縛済み」「証拠：与えられていない」と
  正直に示すはずであり、それ自体が欠落発見の評価になる。
- AI による読解比較は補助にとどめる。人間による可読性評価の代替ではないことを
  評価記録に明記する。

---

## 15. Phase 1 の実施記録（2026-12-06）

実装は §5 のとおりで、ファイルは `src/describe.lisp` と `src/description/*.lisp`、
テストは `tests/describe-test.lisp`（20 件）。

設計からの変更は一点。義務を一行で出すと、実例のスコープ（5 項目の plist）が
行の途中で折り返して読めなかった。そこで義務ごとに小さなブロックを作る。
見出しは「法則名と状態」とし、その下にスコープ、束縛先、照合した証拠記録を置く。
`:runtime-freshness :unknown` は全レコードで同じ値なので、節に一度だけ出す。

依頼 §12 の 9 つの質問について、実装者が既存の例で読み比べた結果を記録する。
別のレビュアーによる比較ではない。AI による評価でもなく、人間による可読性評価の
代替にはならない。

| 質問 | 生データ（`*-data`） | `describe-*` |
|---|---|---|
| 1 何を受け取るか | `:arguments` の入れ子の plist を読む | 引数名と spec を一行ずつ表示 |
| 2 呼び出しに必要な条件 | `:preconditions` と各ケースの `:when` を別々に探す | Preconditions 節と Cases 節に並ぶ |
| 3 正常時に成立すること | `:returns` と `:postconditions`、ケースでは別の場所 | Returns / Postconditions、またはケースごと |
| 4 異常時に成立すること | `:signals` を持つケースを探す | ケースの `signals` と `state-post` |
| 5 許される状態変化 | `:capture` と `:state-post` の関係を自分で読む | 「Observed before the call」と state-post を並べて表示 |
| 6 必須とされる性質 | `requirements-data` を別に呼ぶ | Required laws 節に含まれる |
| 7 欠落している性質 | 行の `:binding-status` キーワードを読み分ける | `MISSING` の注釈付きで行頭に出る |
| 8 何がどの証拠で検証されたか | `assess-requirements` と `evidence-summary` を組み合わせる | `:detail :evidence` の一画面。ポリシーも併記 |
| 9 変更で何が失われたか | 答えられない | 答えられない（Phase 5 の対象） |

決済例の `execute-payment` について、生データで同じ情報を得るには
`requirements-data` を 1 回、`property-data` を 6 回、law-set レコードを 3 件読む。
`describe-function` は 1 回の呼び出しで済む。

表示を作ってみて分かったことがある。決済例の要求は既定ポリシー
（checked trials 1 回以上）で `:satisfied` になる。弱いポリシーと `:satisfied` が
同じ画面に並ぶので、レビュアーが「1 回の試行で満たされた」と気づける。
これは §2.6 の「有限回の成功を一般的な正しさとして表示しない」が求める効果である。

### 15.1 PR #236 のレビューを受けた修正

レビューでは、元データでは区別できている状態が表示では区別できなくなる箇所が
8 件指摘された。すべて再現を確認して修正し、それぞれに回帰テストを加えた
（`tests/describe-test.lisp`、計 30 件）。修正は表示層に収まり、データ API と
DSL は変えていない。

| 指摘 | 誤りの内容 | 修正 |
|---|---|---|
| ポリシーと gap | `:policy` を渡すと gap の取得先が `assess-evidence` に替わり、未実行ケースが消えた | 観測された gap/unknown（`evidence-summary`）は常に表示し、ポリシーに対する不足は別の欄に出す |
| 削除された契約の結果 | 契約が無いと、同じ関数の結果を「別の対象」として捨てた | 名前が一致する結果は表示し、宣言の照合を `:definition-missing` とする |
| 引数の受理規則 | supplied-p 変数と `&key`/`&allow-other-keys` が表示されなかった | 引数ごとの supplied-p と、呼び出し全体のキーワード受理規則を出す |
| fixture の入力経路 | 引数 spec に生成器を付け、実際に生成される recipe spec を隠した | recipe とその生成器、`:setup`、`:cleanup` を示し、引数 spec は組み立て後の検査として示す |
| spec の依存 | ルート自身の参照先と生成器が依存一覧から落ちた | ルートから探索する |
| digest の取れない束縛 | `:bound` と「束縛された定義が無い」が並んだ | 束縛済みなら「digest を得られない（digest omissions 参照）」と出す |
| 未定義の Law set | 診断に `:unknown-law-set` を出しつつ「義務は課されていない」と出した | 「解決できた義務が無い。未知の Law set がある」と出す |
| `:not-assessed` の理由 | ポリシーを渡しても「ポリシーが適用されなかった」と出た | `:policy` が無い場合と、適用できる要件が無い場合を書き分ける |

あわせて、共有された部分構造を持つソースフォームが `#1=` ラベル付きで印字されて
いたのを直した。この変更は再レビューで性能退行と指摘され、§15.2 で上限付きに改めた。

### 15.2 PR #236 の再レビューを受けた修正

再レビューでは 6 件が指摘された。5 件は再現し、修正前のコードで失敗する回帰テストを
加えて直した（`tests/describe-test.lisp`、計 36 件）。

| 指摘 | 誤りの内容 | 修正 |
|---|---|---|
| 共有の多いフォーム | 循環が無ければラベルを外したため、共有が重なるフォームは参照のたびに展開され、深さ 40 の二分共有で 42,747 文字になった | 共有を展開したときの印字量を数え（各 cons は 1 回だけ走査し、走査数と展開量はともに 2000 で打ち切る）、循環があるか上限を超えるときはラベルを使う。同じフォームは 416 文字、1 回 0.03 ms |
| 通常の `&key` | 「宣言したキーのみ受理」と出したが、呼び出し側の最初の `:allow-other-keys` が真なら未宣言キーも通る | その例外を併記する |
| `&rest` と `&key` の併用 | 「各引数を各 spec の生成器から生成」と出したが、両者は一つの末尾を共有し、末尾は呼び出し単位で一度だけ生成される | 「呼び出し全体の引数スキーマから生成」と出し、引数ごとの生成器は示さない（バックエンドの分岐は複製しない） |
| 要求宣言の削除 | `:not-required` の分岐で終わり、保存済み証拠を渡しても渡さなくても同じ表示だった | `:not-required` でも未使用証拠の件数を出す |
| `:evidence-unknown` の説明 | 「現在の宣言と照合できない」と断定し、同じ記録の `freshness :declarations-match` と矛盾し得た | 「同一性を比較できないか、評価が確定しない」とし、どちらかは記録の freshness と assessment で読む |

追加レビューで、ベクターの共有では展開量が数えられないことが指摘された。cons だけが
自身を 1 と数え、ベクターとアトムは 0 だったため、`#(leaf)` を各段 3 回参照するベクターを
8 段重ねると、実体は 9 個でも 70,390 文字に展開された。印字されるアトム、cons、ベクターを
すべて 1 と数えるよう改め、同じフォームは 141 文字（`#1=` ラベル付き）になった。短い共有
ベクター `(#(amount) #(amount))` はラベルなしのまま印字されることもテストで固定した。

さらに、多次元配列が見積もりから漏れていることが指摘された。プリンターは多次元配列の
要素も印字するが、見積もりは cons とベクターしかたどらず、配列を 1 と数えていた。1×20 の
配列を 3 段共有させると 52,842 文字に展開された。多次元配列の印字量は見積もらず、含むフォーム
はラベルを使う（同じフォームは 318 文字）。文字列も配列だが、対象はベクターでない配列に限る
ため、文字列を含む共有末尾はラベルなしのまま印字される。あわせて、ベクターの走査は累計が
上限を超えた時点で打ち切る。

seed の印字（呼び出し側の `*print-base*` で `seed 10` になる）は再現しなかった（レビュアーも撤回）。
`check-contracts` は seed を `(format nil "~D" seed)` で十進の文字列として保存するため、
`~A` でも基数の影響を受けない。整数の seed が渡された場合にも十進で出るよう `~D` に
替え、基数を変えても `seed 16` と出ることをテストで固定した。

## 16. Phase 2 の実施記録（2026-12-06）

§6.1 の方針で実装した。§6.1 には実装で判明した修正（構文を `((NAME [DOC]) FORM)` に改めたこと、
結果の記録に名前を加えない判断、`:condition-names` 一つのキー）を反映済みである。

- **DSL**（`src/dsl.lisp`）：`parse-condition-forms` が各節の要素を名前と形式に
  分ける。形式の列は名前を取り除いたもので、以後のコンパイル（`expand-postcondition-forms`
  など）は変えていない。
- **定義**（`src/function-spec-definition.lisp`）：`function-spec` と `function-case`
  に `condition-names` スロットを足した。検証は表の形、形式との整合、節内の
  一意性を見る。手組みの再初期化で形式だけを置き換えた場合、その節の名前は消す。
- **digest**：名前があるときだけ定義記述に `:condition-names` を加える。名前の無い
  契約の digest は変わらない。
- **表示**：`describe-function` は名前と説明を形式の上に出す。`:detail :evidence`
  の結果ごとに失敗の節を出し、失敗した形式を節と位置で示す。宣言が一致する
  ときだけ名前と説明を添え、一致しないときは「名前を示さない」と書く。
- **テスト**（`tests/named-conditions-test.lisp`）：名前付きと名前無しの
  契約が同じ seed で同じ状態・失敗シグネチャ・反例を返すこと（postcondition、
  state-post、ケース）、投影、digest、再初期化、不正な表と構文の拒否、
  キーワード先頭の呼び出しが形式のまま残ること、表示を確かめる。

**後続 Phase の再評価。** 名前は宣言側にあり、Phase 5 の差分は `:condition-names`
を構造として比較できる。説明だけの変更を「説明のみ」と分類する材料も揃った。

### 16.1 PR #237 レビューへの対応

| 指摘 | 対応 |
|---|---|
| P1 `flet` でキーワードに定義した述語の呼び出しが名前と読み替えられ、契約が黙って弱くなる | 再現を確認した。構文を `((NAME [DOC]) FORM)` に改め（§6.1）、`fboundp` による拒否を削除した。`flet` の `:positive` を使う事前条件が `-1` を拒否し続けることをテストで固定した |
| P2 fixture 付きの結果で recipe が実引数として表示され、包まれた explanation から条件名を引けない | fixture の観測は可用性つきの記録から値を取り出し、`recipe` と `setup arguments`（`:setup` が組み立てた実引数）を別の行に出す |
| P2 `check-call`・`check-fixture` の結果で失敗した条件が出ない | 両方の `:observation` から失敗の節を作る |
| P2 digest の照合と名前の取得の間の再定義 | `declaration-match` が照合した定義オブジェクトを第 2 値で返し、名前はそのオブジェクトから引く |
| P2 名前の無い表で digest が変わる | どの形式にも名前の無い節の表は検証後に取り除く |
| `:not-comparable` の文言、guard エラーで「counterexample」と呼ぶ見出し | 「宣言の一致を確認できない」に改め、見出しを「failing observation」にした |

### 16.2 PR #237 再レビューへの対応

| 指摘 | 対応 |
|---|---|
| P2 setup・cleanup の失敗理由が表示されない | 表示は対象呼び出しの記録だけでなく、fixture 全体の `:reason` と lifecycle のエラー（段階・condition 型・報告）を読む。setup が失敗したときは「対象を呼んでいない」と書き、cleanup が失敗したときは対象呼び出しの結果（`:passed`、または名前付きの失敗した条件）を並べる。生成実行では `:run-error` を元の失敗とは別の項目として表示する |
| P3 不透明な実引数が `not collected` になる | 保存された可用性・理由・型を `not shown: :unavailable :opaque-value, type T` のように表示する |
| P3 README の「保存済みの反例は照合を保つ」 | 保たれるのは失敗シグネチャであり、名前の追加・変更で digest が変わり `recheck-counterexample` は `:definition-mismatch` を返す、と明記した（README と仕様書 §17.5） |

