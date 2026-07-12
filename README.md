# PLSQLjumper

VS Code に Oracle PL/SQL のサポートを追加する拡張機能です。

[`zabel-xyz/plsql-language`](https://github.com/zabel-xyz/plsql-language) をフォークし、
シンタックスハイライト定義を独自に書き直すなど手を加えたものです（詳細は[CHANGELOG.md](CHANGELOG.md)を参照）。

## インストール

ビルド環境がないPCでも、`.vsix`ファイルから導入できます。
手順は[INSTALL_ja.md](INSTALL_ja.md)を参照してください。

## 主な機能

### シンタックスハイライト

`.sql`, `.pks`, `.pkb` などPL/SQL関連ファイルの色分け表示。
独自に作成したTextMate文法定義（[syntaxes/plsql.tmLanguage](syntaxes/plsql.tmLanguage)）を使用しています。

**extensionDependencies** を使ったカスタマイズも可能です。
[こちらの例](plsql-language-custom/xyz.plsql-language-custom-0.0.1)を参照してください。

### Go to Symbol（シンボル一覧）

以下の要素へジャンプできます。
- プロシージャ、ファンクション
- 定数、変数、型、サブタイプ、カーソル（パッケージのspec/body内で宣言されたもの）

### Go to Definition（定義へ移動）

プロシージャ・ファンクションの定義へジャンプできます（一部制限あり）。
- 同一ファイル内のシンボル（Go to Symbol参照）へのジャンプ
- ファイル名にパッケージ名またはメソッド名を含む別ファイル内のシンボルへのジャンプ
  <br />例: *XXX_MyPackage.pkb* や *XXX_MyFunction.sql*

### 検索パスの指定

設定 `plsql-language.searchPaths` で検索対象を指定できます。
- `null`（デフォルト）: すべてのワークスペースを検索
- `${workspaceFolder}`: 現在のワークスペースのみに限定
- `${workspaceFolder: 名前}`: ワークスペース名で限定
- `${workspaceFolder: インデックス}`: ワークスペースのインデックスで限定
- 任意のパス文字列: 指定フォルダのみに限定

配列で複数の場所を指定することも可能です。
<br />例: `["${workspaceFolder: pl}", "C:/Develop/MyProjects/Oracle"]`

### ドキュメント自動生成

プロシージャ・ファンクションの詳細なドキュメントを自動生成します。

関数・プロシージャ宣言の直前の空行にカーソルを置き、Ctrl+Spaceを押すと
（他のスニペットと同様に）専用のスニペットが生成されます（デフォルトのプレフィックスは `__doc`）。

デフォルトのテンプレートは[snippets/pldoc.json](snippets/pldoc.json)です。<br />
（このファイルは拡張機能の更新時に上書きされるため、直接編集しないでください）<br />

- `plsql-language.pldoc.path`: 独自のスニペットファイルの配置場所を指定
- `plsql-language.pldoc.author`: 著者名を定義
- `plsql-language.pldoc.enable`: この機能を無効化

**カスタマイズ方法:**<br>
- 独自の `pldoc.json` ファイルを作成する（デフォルトファイルは更新時に上書きされるため直接変更しないこと）
- 設定 `plsql-language.pldoc.path` でファイルの配置場所（フォルダのみ）を指定する

**補足**<br>
ドキュメントが `/**`（二重アスタリスク）で始まる場合、Signature／Hover／Completionにも表示されます。

### コード補完

パッケージメンバーに対するIntelliSense（自動補完）に対応しています。

テーブルやフィールドに対する独自の補完候補を定義することもできます。
例は[snippets/plsql.completion.json](snippets/plsql.completion.json)です。<br />
（このファイルは拡張機能の更新時に上書きされるため、直接使用しないでください）<br />

- `plsql-language.completion.path`: 配置場所を指定

### スニペット

いくつかのスニペットを同梱しています。

- `plsql-language.snippets.enable`: この拡張機能に含まれるスニペットを無効化

## 補足設定

`.sql`ファイルに対してこの拡張機能を有効にするには、設定（ユーザーまたはワークスペース）に
以下を追加してください。

```json
"files.associations": {
    "*.sql": "plsql"
}
```

## コンパイル／タスク実行

sqlplusでPL/SQLパッケージをコンパイルする場合、以下のようなタスクを作成できます。

```json
{
    "version": "2.0.0",
    "tasks": [{
        "label": "sqlplus",
        "command": "sqlplus",
        "args": ["username/password@sid", "@\"${file}\""]
    }]
}
```

sqlplusを確実に終了させるには、以下のようなバッチファイルを使うと良いでしょう。

```
run_sqlplus.bat
    echo exit | echo show errors | sqlplus %1 %2
```

これによりsqlplusが実行され、エラーが出力された後、VS Codeに正常に戻ります。

## 開発

コードを改修・拡張したい場合は[DEVELOPMENT_GUIDE.md](DEVELOPMENT_GUIDE.md)を参照してください。

## ライセンス

MIT License。詳細は[LICENSE](LICENSE)を参照してください。
