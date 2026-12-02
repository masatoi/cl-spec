# 再利用可能な法則と要求トレーサビリティの先行事例

2026年12月3日調査。ソースへのリンクは調査時のコミットに固定した。公開ガイドはAPIの意図を確認し、解決や実行の挙動は固定した実装とテストを優先して確認した。外部コードは取り込んでいない。

## P0

### Typelevel Discipline

Disciplineは型クラス群の法則を集め、同じ性質を何度も検査せずScalaCheckに渡す。外側の `Laws` trait が内側の `RuleSet` を定義し、`RuleSet` は `name: String`、`props: Seq[(String, Prop)]`、`parents: Seq[RuleSet]`、`bases: Seq[(String, Laws#RuleSet)]` を持つ。個々の法則を表す独立した `Law` 型はこの実装に存在せず、名前と実行可能なScalaCheck `Prop` の組で表す。組み立てには `DefaultRuleSet`、`SimpleRuleSet`、`emptyRuleSet` があり、`RuleSet.all` がScalaCheckの `Properties` を返す。合成の規則はDiscipline側、入力生成や試行と縮小はScalaCheck側が担う。 [README][discipline-readme] [Laws.scala][discipline-laws]

- `parents` は同じ外側の `Laws` インスタンスに属する同系統の集合。自分と親のプロパティを名前順の `SortedMap` で再帰的に集め、親側の `bases` は展開対象から外す。型の制約は集合オブジェクトの構築時に効き、Registryのような名前解決段階はない。
- `bases` は異なる系統から取り込める名前付き集合。別の `Laws` インスタンスも許し、基底名でソートしてから各 `base.all` を再帰的に展開する。各項目名に `baseName:` を付け、外側の `Properties` が集合名も付ける。基底の経路が異なれば同じプロパティが異なる名前で現れ得る。
- `ring` は `rig` と `rng` を親とし、双方から `semiring` に届く。テストは `distributive` が一件になり、加法群と乗法モノイドの連結名が決まった順に現れることを確認する。親の重複排除は名前の `SortedMap` への統合による。同じキーに別の `Prop` を入れても実装は衝突を診断せず、後から加えた項目で上書きする。基底の重複別名を検査する処理や、経路全体を通じた訪問済み管理と明示的な循環検出もこのコードにはない。 [Laws.scala][discipline-laws] [RingLaws][discipline-ring] [集合名と順序のテスト][discipline-test]

cl-specのプロパティは既に独立して実行できる。Disciplineからは小さな集合表現、再帰的展開、既存エンジンへの委譲を採用する価値がある。型クラス階層向けの二種類の辺や、名前だけの上書きはcl-specで必要となる義務の区別に適さない。単一の包含関係を用い、法則の識別子と適用内容が一致する義務だけを統合すると、ダイヤモンド内の経路を保持しながら、異なる比較関数や観測範囲の義務を残せる。代償は、簡潔な名前一つに比べて完全な識別キーの管理が必要になること。

### quickcheck-classes

Haskellの型クラスインスタンスに対して、同じ法則を繰り返し実行するためのライブラリ。調査したコミットの `quickcheck-classes` は **0.6.5.0**、`quickcheck-classes-base` は **0.6.2.0**。Hackageの0.6.5.0配布物から取り出した公開モジュールのソースが固定コミットの同ファイルとバイト単位で一致することも確認した。内部の `Laws` は型クラスを表示する文字列 `lawsTypeclass` と名前付きQuickCheck `Property` のリスト `lawsProperties` からなる。記述者は通常の関数で集合を構築できる。例えば `monoidLaws (Proxy :: Proxy Ordering)` は型を選び、型クラス制約から操作、比較、生成、表示を得る。 `lawsCheck` / `lawsCheckWith` はこれを走査してQuickCheckに委譲し、`lawsCheckOne` / `lawsCheckMany` は型や集合をまとめて実行する。 [Hackage API][quickcheck-hackage] [Lawsのデータ型][quickcheck-internal] [既存ランナーへの委譲][quickcheck-base]

| 集合 | 固定ソースで確認した主なプロパティ |
| --- | --- |
| `Eq` | 推移性、対称性、反射性。 [Eq.hs][quickcheck-eq] |
| `Ord` | 反対称性、推移性、全域性。 [Ord.hs][quickcheck-ord] |
| `Semigroup` | 結合律、`sconcat`、`stimes` との整合。可換性と冪等性は追加の集合。 [Semigroup.hs][quickcheck-semigroup] |
| `Monoid` | 結合律、左右単位元、`mconcat` との整合。可換性と `mappend` / `(<>)` の一致は追加の集合。 [Monoid.hs][quickcheck-monoid] |
| `Functor` | 恒等、合成、定数写像。 [Functor.hs][quickcheck-functor] |
| `Applicative` | 恒等、合成、準同型、交換、`liftA2` の一部。 [Applicative.hs][quickcheck-applicative] |
| `Monad` | 左右単位元、結合律、`return` と `pure`、`ap` と `(<*>)` の整合。 [Monad.hs][quickcheck-monad] |

通常の型では `Arbitrary` が生成と縮小、`Eq` が観測結果の比較、`Show` が診断に関わる。型構築子では量化制約か `Arbitrary1`、`Eq1`、`Show1` を使い、例えばMonadの左単位元では生成した関数相当の値を使って比較する。集合ごとに比較や生成の前提がコードに現れ、同じ名前の項目の同一性や依存グラフを解決する仕組みはこのデータ型にない。 [型構築子の補助表現][quickcheck-internal] [Monad.hs][quickcheck-monad]

cl-specでは通常のCommon Lisp関数に演算、比較、射影を渡し、`defproperty` または `defspec-function` で適用を実行可能にできる。専用の法則式DSLや型クラスを作る必要性はこの事例からは生じない。再利用コードを検証エンジンの外に置くとランナーを共有できる一方、CL側の利用者が生成ドメインと比較方法を選ぶ。Law集合作成関数の戻り値を長期管理するだけでは、対応関係の探索と証拠の来歴に必要な情報が残らないので、宣言した識別子と参照を別途保持する価値がある。

### OpenFastTrace

要求、設計、実装、テスト等を仕様項目として取り込み、明示された対応関係を追跡する。 `SpecificationItemId` の同一性は成果物種別、名前、リビジョンの三つ組。例えば `req~refund~3` で、リビジョンの区切りに `#` も受理する。Coverage requesterは `needsArtifactTypes` で必要な種別を宣言し、Coverage providerは `coveredIds` で対象のIDを指す。Java側では `SpecificationItem.builder()`、`Linker.link()`、`Tracer`、`Trace` が解析の境界で、CLIは集約したトレースをレポートにする。 [概念と用語][oft-concepts] [用語集][oft-terminology] [SpecificationItemId.java][oft-id] [Tracer.java][oft-tracer] [CLIレポート][oft-report]

`LinkedItemIndex` は完全なIDとリビジョンを除いたIDを引ける。 `Linker` は完全一致した宛先が提供元の種別を要求していれば双方向のリンクを作る。同じ完全IDの宛先が複数なら `AMBIGUOUS`。要求していない種別なら `UNWANTED` と `COVERED_UNWANTED`。Undercoverageは要求種別の集合から有効に提供された種別の集合を引く。Overcoverageはこの不要な種別に対するリンクを指し、必要な種別に複数の提供元があるだけでは該当しない。完全一致に失敗すると欠けたIDへの `ORPHANED` を保持し、種別と名前に一致する項目があれば、リビジョンの大小に応じて `OUTDATED` / `PREDATED` を付ける。深い充足の問い合わせは有効な入辺を再帰的にたどり、浅い充足、循環、必要に応じ承認状態を評価する。 [Linker.java][oft-linker] [LinkedItemIndex.java][oft-index] [LinkedSpecificationItem.java][oft-linked] [DeepCoverageResolver.java][oft-deep]

cl-specには実行可能な仕様と実行結果が既にある。OFTからは、必要な関係の宣言と提供側の参照を明示し、欠落、参照不整合、改訂違いを診断する構造を採用する価値がある。グラフでの充足はリンクの整合性を伝える。結ばれたテストが要求を捉えているかはテスト本体の意味に依存し、実行の有無や実行結果、入力分布、試行数も別の事実である。cl-specでの鮮度評価は既存の定義ダイジェストと明示した依存の改訂を利用できる。比較対象の版を取得できない場合に不明を返す方が、OFTのリビジョン照合を関数の意味的同一性まで拡張したと誤解されにくい。一般の成果物種別カタログ、文書の取込と出力、複数段階の承認規則は今回の検証義務に必要な層を越える。

## P1

### Hypothesis Ghostwriter

`hypothesis.extra.ghostwriter.idempotent`、`roundtrip`、`equivalent`、`binary_operation` は呼出し可能な対象とオプションを受け取り、pytestまたはunittest向けのテストコードを文字列として返す。 `binary_operation` は結合律、可換性、左右単位元、分配律を選べる。単位元を省略すると生成戦略から小さい例を探して候補とし、その候補を生成コードに埋め込む。実装はシグネチャ、型ヒント、既定値、場合によってdocstringを参照して各引数の戦略を作り、`@given` と検査を整形する。ラウンドトリップでは後続関数の先頭引数に前の結果を渡すため、その引数の戦略を合成から外す。等価性では共有する引数名の戦略を統合する。生成されたコードを編集して、推測できなかった戦略やドメイン特有の比較を記述できる。 [公式API][ghostwriter-doc] [ghostwriter.py][ghostwriter-source]

cl-specの通常の `defproperty` は、同様の検査を直接書ける。コード生成は初回記述の補助として有用で、生成物をレビューしやすい。一方、生成したコードを継続管理すると、共通法則を修正した時に各箇所へ反映し、各コピーの来歴を管理する手間が生じる。既存の実行可能な仕様を名前で参照し、共通計算を普通の関数として呼ぶ形なら、宣言の探索と共通実装の変更を両立できる。戦略推測や生成コマンドは今回の要件から外せる。

### icontract / icontract-hypothesis

icontract **2.7.3** は `require`、`ensure`、`snapshot`、`invariant` と `DBC` / `DBCMeta` を公開する。条件は呼出し可能オブジェクトと診断情報を持つ `Contract`、事前の観測は名前付きの `Snapshot` で表し、ラッパーに条件と観測を保持する。継承時にはメタクラスが基底と派生の契約を集める。事前条件は各グループ内でAND、グループ間でOR。明示された事前条件を派生側で追加すると、基底から許可されていた入力を引き続き許可できる。事前条件を持たない基底メソッドに派生側が条件を追加するケースは設定時に拒否する。事後条件と不変条件は集約した全条件を課す。基底のコンストラクタ契約には別ルールがある。これらは置換可能な呼出し規約を意図し、述語同士の一般的な含意を証明する仕組みではない。 [継承の公式解説][icontract-doc] [契約データ型][icontract-types] [継承の実装][icontract-meta] [検査ラッパー][icontract-checkers]

icontract-hypothesis **1.1.7** は `infer_strategy`、`test_with_inferred_strategy`、`make_assume_preconditions` を公開する。型ヒントを戦略に変え、比較の境界や正規表現を認識できる場合は生成範囲に織り込む。残余の条件は `filter` で検査し、事前条件の各ANDグループで引数辞書の戦略を組み立て、ORグループを `one_of` で連結する。便利さは推測可能な条件に依存し、強いフィルタは多くの試行を棄却し得る。 [公式README][icontract-hypothesis-doc] [戦略導出実装][icontract-hypothesis-source]

cl-specには関数仕様、事前条件、状態の観測、ジェネレータがある。条件と観測を明示したまま再利用する設計は参考になる。法則集合の包含では、比較すべき義務を集めるだけで関数呼出しの許可範囲は変えない。契約継承のOR/AND規則を導入すると、集合を足しただけで呼出し可能な入力や義務の意味が変わり、既存の `defspec-function` と競合する。

### Clojure.spec / Malli

Clojure `spec.alpha` の調査スナップショットはPOM上で **0.6.250-SNAPSHOT**。 `s/def` は名前空間付きkeywordまたはsymbolをプロセス内の `registry-ref` に登録し、`get-spec` と `registry` が公開参照の入口になる。定義には述語、正規表現的な仕様、他の仕様名を使える。内部の `reg-resolve` / `deep-resolve` は別名をたどり、解決できない参照は `reg-resolve!` を通る用途でエラーになる。この別名ループには訪問済み集合がない。 `and`、タグ付きの `or`、`keys`、`merge` は検査する値の意味を合成し、`form` / `describe` は人やツールが扱う形を返す。 `fdef` は `fspec` を関数名に登録し、実行はinstrumentationや `check` へ委ねる。この基本Registry APIの lookup は共有atomを参照し、呼出しごとのRegistry選択を取らない。 [公式ガイド][clojure-doc] [alpha.clj][clojure-source] [POM][clojure-pom]

Malliはデータとして書いたschemaを中心にする。schemaをvector、map、keyword等の形で与え、`m/schema` が `Schema` として解釈し、`m/form`、`m/ast`、`m/from-ast` が表現の変換を提供する。Registryは解決と列挙のプロトコルを持ち、単純、合成、可変、遅延の実装を選べる。オプションの `:registry` に加え、schema自身の `:registry` を外側のRegistryに重ねて局所定義を作る。 `:ref` は遅延して解決できる参照を保持する。 `m/walk` はschemaと経路を走査し、`m/deref` と `m/deref-all` は先頭の参照を、`m/deref-recursive` は木を展開する。後者は再帰のアンカーである明示的な `:ref` を残し、任意の参照を無条件に展開しない。 [公式READMEのRegistry][malli-doc] [Registry実装][malli-registry] [Schemaと参照の実装][malli-core]

cl-specの名前付きRegistry、`spec-data` / `property-data` / `function-spec-data`、明示的なRegistry引数は既に対応する能力を持つ。法則集合でも定義時の参照と解決時の経路を読めるようにすれば、問い合わせのために属性を推測する必要がない。一方、Malliの再帰は値の有限の部分構造を検査するため意味を持つ。法則集合の循環は構成エラーとして扱うと、追跡経路の有限性と診断が保たれる。Registryの種類や値仕様の新たなSchema階層を増やすコストを払う必要はない。

### StrictDoc

技術文書にある要求と実装、検証のトレースを管理する。SDocの `UID` が参照先を識別し、オプションの `MID` は名称変更や文書間移動をまたぐノードの識別に使える。文書・節内の構造と、意味上の階層である `RELATIONS` の `Parent` / `Child` は別に扱う。コードとテストは `TYPE: File` やソースの `@relation(UID, scope=..., role=...)` で結べる。JUnit XML等の取込で、要求とテストケース、テスト結果も参照できる。公開面はSDocの文法、CLIのエクスポート、UIのトレース表示、プロジェクト設定。 [User Guide][strictdoc-doc] [固定したガイド原稿][strictdoc-doc-source]

`TraceabilityIndexBuilder` は先にUIDを索引化して重複を検査し、その後親子参照を解決して逆方向からも引けるグラフを構築する。未定義の親子UID、未定義のインラインリンク先、循環を検査する。 `FileTraceabilityIndex` はファイルへの逆引きを作り、存在しないファイルや要求を指すマーカーを検出する。トレース表は関係のない行や空の対応欄を確認する材料になり、ソース・テストとのリンク範囲を設定できる。 [索引構築][strictdoc-builder] [トレース索引][strictdoc-index] [ファイルのトレース索引][strictdoc-file]

StrictDocは汎用文書を起点にグラフを構築し、OFTは要求する提供物の種別と改訂を明示する。cl-specで必要な最小範囲は、OFTの欠落検出とStrictDocの逆引きに相当する、宣言から実行可能な定義への追跡である。ソースファイルの注釈、文書の編集、階層表示やインポートを足すと利用者が保守する識別子と設定が増える。既存Registryに置くデータから前後の関係を問い合わせるだけで、法則集合の変更が影響する対象を把握できる。

## P2

### Hypothesis Stateful Testing

`RuleBasedStateMachine` は単一入力の性質を越え、初期状態からの操作列を生成し、反例の操作列を短縮する。公開デコレータ `@initialize`、`@rule`、`@precondition`、`@invariant` と `Bundle`、`consumes`、`run_state_machine_as_test` を使う。内部ではデコレータで宣言した関数、引数戦略、事前条件、出力先をルールのデータにまとめ、試行ごとにインスタンスを作る。初期化ルールを先に各一回呼び、その後、現在の状態で実行可能なルールを選ぶ。 `Bundle` は後続ルールが先行ルールの出力を参照する名前付きの値集合で、消費も指定できる。初期化中の指定を考慮しつつ各ステップ後に不変条件を評価し、`finally` で `teardown` を呼ぶ。公式のDB例は同じ操作を実装と簡単な辞書モデルの両方に適用し、読出し結果を比較する。モデルの提供と観測の比較は利用者の責務。 [公式ガイド][stateful-doc] [stateful.py][stateful-source]

cl-specの `defstate-machine`、`check-state-machine`、既存のfixtureと重なる。比較したい状態と実行モデルを法則適用のメタデータに残せば、逐次的な反復、状態機械による操作列、並行モデルを用途ごとに識別できる。Bundle相当の動的な入力生成や新しい状態機械ランナーには、今回の参照を解決する機能とは別の実装・縮小コストがある。

### Property Specification Patterns

Dwyer、Avrunin、CorbettによるICSE 1999論文と著者のパターン集を調査した。有限状態モデルの時相的な要求を、繰り返し現れる形で記述し、検証形式への写像を再利用する研究。パターン集はソフトウェアライブラリのAPIではなく、パターン名、関与する状態・事象、適用スコープ、形式体系ごとの対応式と例を公開している。出現のパターンにはAbsence（範囲で起きない）、Existence（範囲で起きる）、Universality（範囲を通じて成立）がある。順序のパターンにはPrecedence（対象の発生には先行事象が必要）、Response（起点の発生には後続の応答が必要）がある。スコープにはGlobal、Before、After、Between、After-untilがあり、終端事象の有無は観測すべき区間を変える。著者のサイトはLTL、CTL、QREなどへの写像を掲載する。 [ICSE論文][psp-paper] [パターン集][psp-patterns] [スコープ][psp-scopes]

cl-specでは時相検証を実装せず、パターン識別子とは別に適用条件と観測境界を記録する発想を使える。例えばWebhook再送時の「口座残高だけ」の冪等性と「残高、台帳、通知件数」の冪等性は別の義務になる。この区別は記述と検索の精度を上げる。観測範囲を表すデータを追加しても、その意味を計算したり、サンプルから普遍的な時相命題を導いたりする機能は得られない。

## Coaltonに接続する場合

Coalton標準ライブラリは既に `Monoid`、`Functor`、`Applicative`、`Monad` を `define-class` で定義し、型クラス制約と実装の型を静的に検査する。将来のオプショナルな接続層では、具体的な型または型構築子に特化した演算をCL側から呼べる形で公開し、法則集合と比較方法に渡せる。型から導出できるジェネレータは、その表現を扱う接続層で組み立てる。精密なドメインや関数値の生成、外部作用の観測的同値は利用者が定義する。Coaltonのコンパイル成功、cl-specで観測した契約結果、生成試行とその証拠充足、要求との宣言上の対応、数学的証明はそれぞれ異なる保証を伝える。 [Coalton言語ガイド][coalton-doc] [クラス定義][coalton-classes]

## 調査時のソース識別子

| 対象 | 固定ソース |
| --- | --- |
| Typelevel Discipline | [`8c77f0697197bd87cce3398a590b4a461c6e0078`](https://github.com/typelevel/discipline/tree/8c77f0697197bd87cce3398a590b4a461c6e0078) |
| quickcheck-classes | [`9aeedc602c4b8ecaf440693b916846575bbf39d3`](https://github.com/andrewthad/quickcheck-classes/tree/9aeedc602c4b8ecaf440693b916846575bbf39d3) |
| OpenFastTrace | [`a141b63f58cd8af065b6f110235da8f767c7a813`](https://github.com/itsallcode/openfasttrace/tree/a141b63f58cd8af065b6f110235da8f767c7a813) |
| Hypothesis Ghostwriter / Stateful Testing | [`b1841830afc2504199a6f7d2519f6b9db03742d7`](https://github.com/HypothesisWorks/hypothesis/tree/b1841830afc2504199a6f7d2519f6b9db03742d7) |
| icontract | [`3e733f9e790359036c4da2cc550c599107710b60`](https://github.com/Parquery/icontract/tree/3e733f9e790359036c4da2cc550c599107710b60) |
| icontract-hypothesis | [`0cf0aa169342d0ca859d06026adc3d0bc4f68e2a`](https://github.com/mristin/icontract-hypothesis/tree/0cf0aa169342d0ca859d06026adc3d0bc4f68e2a) |
| Clojure spec.alpha | [`6b698eed1787c14907082c86de3410dd51e816b4`](https://github.com/clojure/spec.alpha/tree/6b698eed1787c14907082c86de3410dd51e816b4) |
| Malli | [`099c80390ec58537ac2f951cfcb3819191c353d2`](https://github.com/metosin/malli/tree/099c80390ec58537ac2f951cfcb3819191c353d2) |
| StrictDoc | [`56f8a8a9631967013cce11da8fc839935db31eb5`](https://github.com/strictdoc-project/strictdoc/tree/56f8a8a9631967013cce11da8fc839935db31eb5) |
| Property Specification Patterns | [ICSE 1999、pp. 411–420][psp-paper]、[サイト原稿 `af25b22c3047e70ce2be9064be42fe5ba80df0bf`](https://github.com/matthewbdwyer/matthewbdwyer.github.io/tree/af25b22c3047e70ce2be9064be42fe5ba80df0bf/psp) |
| Coalton | [`c4359999f0221a0185eaecea310042d01fb42f08`](https://github.com/coalton-lang/coalton/tree/c4359999f0221a0185eaecea310042d01fb42f08) |

[quickcheck-hackage]: https://hackage-content.haskell.org/package/quickcheck-classes-0.6.5.0/docs/Test-QuickCheck-Classes.html
[ghostwriter-doc]: https://hypothesis.readthedocs.io/en/latest/reference/integrations.html#ghostwriter
[icontract-doc]: https://icontract.readthedocs.io/en/latest/usage.html#inheritance
[clojure-doc]: https://clojure.org/guides/spec
[strictdoc-doc]: https://strictdoc.readthedocs.io/en/stable/stable/docs/strictdoc_01_user_guide.sdoc.html
[stateful-doc]: https://hypothesis.readthedocs.io/en/latest/stateful.html
[psp-paper]: https://georgeavrunin.github.io/georgeavrunin.io/papers/dwyer99-icse-patterns.pdf
[discipline-readme]: https://github.com/typelevel/discipline/blob/8c77f0697197bd87cce3398a590b4a461c6e0078/README.md
[discipline-laws]: https://github.com/typelevel/discipline/blob/8c77f0697197bd87cce3398a590b4a461c6e0078/core/src/main/scala/org/typelevel/discipline/Laws.scala
[discipline-test]: https://github.com/typelevel/discipline/blob/8c77f0697197bd87cce3398a590b4a461c6e0078/core/src/test/scala/org/typelevel/discipline/LawSpec.scala
[discipline-ring]: https://github.com/typelevel/discipline/blob/8c77f0697197bd87cce3398a590b4a461c6e0078/core/src/test/scala/org/typelevel/discipline/laws.scala
[quickcheck-internal]: https://github.com/andrewthad/quickcheck-classes/blob/9aeedc602c4b8ecaf440693b916846575bbf39d3/quickcheck-classes-base/src/Test/QuickCheck/Classes/Internal.hs
[quickcheck-base]: https://github.com/andrewthad/quickcheck-classes/blob/9aeedc602c4b8ecaf440693b916846575bbf39d3/quickcheck-classes-base/src/Test/QuickCheck/Classes/Base.hs
[quickcheck-eq]: https://github.com/andrewthad/quickcheck-classes/blob/9aeedc602c4b8ecaf440693b916846575bbf39d3/quickcheck-classes-base/src/Test/QuickCheck/Classes/Eq.hs
[quickcheck-ord]: https://github.com/andrewthad/quickcheck-classes/blob/9aeedc602c4b8ecaf440693b916846575bbf39d3/quickcheck-classes-base/src/Test/QuickCheck/Classes/Ord.hs
[quickcheck-semigroup]: https://github.com/andrewthad/quickcheck-classes/blob/9aeedc602c4b8ecaf440693b916846575bbf39d3/quickcheck-classes-base/src/Test/QuickCheck/Classes/Semigroup.hs
[quickcheck-monoid]: https://github.com/andrewthad/quickcheck-classes/blob/9aeedc602c4b8ecaf440693b916846575bbf39d3/quickcheck-classes-base/src/Test/QuickCheck/Classes/Monoid.hs
[quickcheck-functor]: https://github.com/andrewthad/quickcheck-classes/blob/9aeedc602c4b8ecaf440693b916846575bbf39d3/quickcheck-classes-base/src/Test/QuickCheck/Classes/Functor.hs
[quickcheck-applicative]: https://github.com/andrewthad/quickcheck-classes/blob/9aeedc602c4b8ecaf440693b916846575bbf39d3/quickcheck-classes-base/src/Test/QuickCheck/Classes/Applicative.hs
[quickcheck-monad]: https://github.com/andrewthad/quickcheck-classes/blob/9aeedc602c4b8ecaf440693b916846575bbf39d3/quickcheck-classes-base/src/Test/QuickCheck/Classes/Monad.hs
[oft-concepts]: https://github.com/itsallcode/openfasttrace/blob/a141b63f58cd8af065b6f110235da8f767c7a813/doc/user_guide/introduction/concepts_and_terms.md
[oft-terminology]: https://github.com/itsallcode/openfasttrace/blob/a141b63f58cd8af065b6f110235da8f767c7a813/doc/terminology.md
[oft-id]: https://github.com/itsallcode/openfasttrace/blob/a141b63f58cd8af065b6f110235da8f767c7a813/api/src/main/java/org/itsallcode/openfasttrace/api/core/SpecificationItemId.java
[oft-linked]: https://github.com/itsallcode/openfasttrace/blob/a141b63f58cd8af065b6f110235da8f767c7a813/api/src/main/java/org/itsallcode/openfasttrace/api/core/LinkedSpecificationItem.java
[oft-deep]: https://github.com/itsallcode/openfasttrace/blob/a141b63f58cd8af065b6f110235da8f767c7a813/api/src/main/java/org/itsallcode/openfasttrace/api/core/DeepCoverageResolver.java
[oft-tracer]: https://github.com/itsallcode/openfasttrace/blob/a141b63f58cd8af065b6f110235da8f767c7a813/core/src/main/java/org/itsallcode/openfasttrace/core/Tracer.java
[oft-linker]: https://github.com/itsallcode/openfasttrace/blob/a141b63f58cd8af065b6f110235da8f767c7a813/core/src/main/java/org/itsallcode/openfasttrace/core/Linker.java
[oft-index]: https://github.com/itsallcode/openfasttrace/blob/a141b63f58cd8af065b6f110235da8f767c7a813/core/src/main/java/org/itsallcode/openfasttrace/core/LinkedItemIndex.java
[oft-report]: https://github.com/itsallcode/openfasttrace/blob/a141b63f58cd8af065b6f110235da8f767c7a813/doc/user_guide/reference/console_tracing_report.md
[ghostwriter-source]: https://github.com/HypothesisWorks/hypothesis/blob/b1841830afc2504199a6f7d2519f6b9db03742d7/hypothesis/src/hypothesis/extra/ghostwriter.py
[stateful-source]: https://github.com/HypothesisWorks/hypothesis/blob/b1841830afc2504199a6f7d2519f6b9db03742d7/hypothesis/src/hypothesis/stateful.py
[icontract-types]: https://github.com/Parquery/icontract/blob/3e733f9e790359036c4da2cc550c599107710b60/icontract/_types.py
[icontract-meta]: https://github.com/Parquery/icontract/blob/3e733f9e790359036c4da2cc550c599107710b60/icontract/_metaclass.py
[icontract-checkers]: https://github.com/Parquery/icontract/blob/3e733f9e790359036c4da2cc550c599107710b60/icontract/_checkers.py
[icontract-hypothesis-doc]: https://github.com/mristin/icontract-hypothesis/blob/0cf0aa169342d0ca859d06026adc3d0bc4f68e2a/README.rst
[icontract-hypothesis-source]: https://github.com/mristin/icontract-hypothesis/blob/0cf0aa169342d0ca859d06026adc3d0bc4f68e2a/icontract_hypothesis/__init__.py
[clojure-source]: https://github.com/clojure/spec.alpha/blob/6b698eed1787c14907082c86de3410dd51e816b4/src/main/clojure/clojure/spec/alpha.clj
[clojure-pom]: https://github.com/clojure/spec.alpha/blob/6b698eed1787c14907082c86de3410dd51e816b4/pom.xml
[malli-doc]: https://github.com/metosin/malli/blob/099c80390ec58537ac2f951cfcb3819191c353d2/README.md#registry
[malli-registry]: https://github.com/metosin/malli/blob/099c80390ec58537ac2f951cfcb3819191c353d2/src/malli/registry.cljc
[malli-core]: https://github.com/metosin/malli/blob/099c80390ec58537ac2f951cfcb3819191c353d2/src/malli/core.cljc
[strictdoc-doc-source]: https://github.com/strictdoc-project/strictdoc/blob/56f8a8a9631967013cce11da8fc839935db31eb5/docs/strictdoc_01_user_guide.sdoc
[strictdoc-builder]: https://github.com/strictdoc-project/strictdoc/blob/56f8a8a9631967013cce11da8fc839935db31eb5/strictdoc/core/traceability_index_builder.py
[strictdoc-index]: https://github.com/strictdoc-project/strictdoc/blob/56f8a8a9631967013cce11da8fc839935db31eb5/strictdoc/core/traceability_index.py
[strictdoc-file]: https://github.com/strictdoc-project/strictdoc/blob/56f8a8a9631967013cce11da8fc839935db31eb5/strictdoc/core/file_traceability_index.py
[coalton-doc]: https://github.com/coalton-lang/coalton/blob/c4359999f0221a0185eaecea310042d01fb42f08/docs/manual/site/topics/language-guide.md
[coalton-classes]: https://github.com/coalton-lang/coalton/blob/c4359999f0221a0185eaecea310042d01fb42f08/library/classes.ct
[psp-patterns]: https://matthewbdwyer.github.io/psp/patterns.html
[psp-scopes]: https://matthewbdwyer.github.io/psp/patterns/scopes.html
