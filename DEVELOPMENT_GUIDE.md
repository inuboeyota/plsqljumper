# PL/SQL Language Extension - 開発ガイド

このドキュメントは、この拡張機能のコードをカスタマイズ・拡張したい初心者向けのガイドです。

## 📋 プロジェクト概要

**何をするプロジェクト？**

このプロジェクトはVSCode拡張機能で、Oracle PL/SQLのサポートを提供します。以下の機能を実装しています：

1. **シンタックスハイライト** - `.sql`, `.pks`, `.pkb`ファイルを色分け表示
2. **コードナビゲーション** - 関数・プロシージャへのジャンプ（Go to Symbol、Go to Definition）
3. **オートコンプリート** - パッケージメンバーの自動補完
4. **ドキュメント生成** - 関数・プロシージャのドキュメント自動生成

---

## 🏗️ プロジェクト構造

```
plsql-language/
├── main/                          # メイン拡張機能のコード
│   ├── src/
│   │   ├── extension.ts          # 拡張機能のエントリーポイント（最初に実行される）
│   │   ├── provider/             # 言語機能を提供するプロバイダー
│   │   │   ├── plsqlCompletion*.provider.ts
│   │   │   ├── plsqlDefinition.provider.ts
│   │   │   ├── plsqlHover.provider.ts
│   │   │   └── plsqlSignature.provider.ts
│   │   └── lib/                  # パーサーと共通ライブラリ
│   │       ├── plsqlParser.ts   # PL/SQLコード解析エンジン
│   │       ├── plsqlNavigator.ts # シンボルナビゲーション
│   │       └── regEx/            # 正規表現パターン
│   └── test/                      # テストコード
├── snippets/                      # スニペット定義
├── syntaxes/                      # シンタックスハイライト定義
└── package.json                   # 拡張機能メタデータ

```

---

## 🚀 開発を始める前に

### 必要なもの
- **Node.js** (v12以上)
- **TypeScript** の基本知識
- **VSCode** (開発環境として)

### セットアップ手順

```bash
# 1. 依存パッケージをインストール
npm install

# 2. TypeScriptをコンパイル
npm run compile:main

# 3. デバッグモードで拡張機能を実行
# VSCodeで F5 キーを押すか、
# VS Code ウィンドウで拡張機能をテストできます
```

---

## 🔧 コードの流れを理解する

### 1. **拡張機能の起動** (`extension.ts`)

```typescript
export function activate(context: vscode.ExtensionContext) {
    // ここで拡張機能が有効になります
}
```

このファイルが最初に実行される部分です。ここで以下を設定します：
- 言語の設定（単語パターン、インデント等）
- プロバイダーの登録（補完、定義ジャンプ、ホバーヒント等）
- コマンド（ユーザーが実行できるアクション）

### 2. **プロバイダー** - 各機能の実装

プロバイダーは言語サポート機能を提供します：

| ファイル | 機能 | 例 |
|---------|------|-----|
| `plsqlCompletion*.provider.ts` | オートコンプリート | `my_package.` と入力すると関数がリスト表示 |
| `plsqlDefinition.provider.ts` | Go to Definition | `my_function`を右クリック→定義に移動 |
| `plsqlHover.provider.ts` | ホバーヒント | マウスを載せると説明が表示 |
| `plsqlSignature.provider.ts` | シグネチャヘルプ | 関数引数のヒント |
| `plsqlDocumentSymbol.provider.ts` | Go to Symbol | `Ctrl+O` で関数一覧表示 |

### 3. **パーサー** - コード解析エンジン

[`plsqlParser.ts`](main/src/lib/plsqlParser.ts) がコア部分です：

```typescript
// 正規表現を使ってPL/SQLコードを解析
// 関数・プロシージャ・変数などを抽出
```

**やっていること：**
- PL/SQLコードから「関数」「プロシージャ」「変数」などを抽出
- シンボルの位置（行番号・列番号）を記録
- オートコンプリートやジャンプ機能に必要なデータを生成

---

## 💡 カスタマイズ例

### 例1: 新しい構文をハイライトする

**ファイル:** [`syntaxes/plsql.tmLanguage`](syntaxes/plsql.tmLanguage)

TextMate形式で正規表現パターンを追加：

```xml
<dict>
    <key>match</key>
    <string>\b(MY_NEW_KEYWORD)\b</string>
    <key>name</key>
    <string>keyword.custom.plsql</string>
</dict>
```

### 例2: 新しいコマンドを追加する

**ファイル:** [`main/src/extension.ts`](main/src/extension.ts)

```typescript
context.subscriptions.push(
    vscode.commands.registerCommand('plsql.myNewCommand', () => {
        vscode.window.showInformationMessage('Hello, World!');
    })
);
```

### 例3: パーサーをカスタマイズして新しいシンボルを認識する

**ファイル:** [`main/src/lib/plsqlParser.ts`](main/src/lib/plsqlParser.ts)

正規表現を追加してカスタムシンボルを抽出：

```typescript
// 例：新しい型のオブジェクトを解析
const myCustomSymbolRegex = /MY_CUSTOM_SYMBOL\s+(\w+)/gi;
```

---

## 🧪 テストを実行する

```bash
# テストをコンパイルして実行
npm run compile:test

# または
npm test
```

テストファイルは `main/test/` にあります：
- [`plsqlCompletionItem.test.ts`](main/test/plsqlCompletionItem.test.ts)
- [`plsqlDefinition.test.ts`](main/test/plsqlDefinition.test.ts)
- [`plsqlDocumentSymbol.test.ts`](main/test/plsqlDocumentSymbol.test.ts)

---

## 📝 主要ファイルの解説

| ファイル | 目的 | 修正頻度 |
|---------|------|---------|
| `main/src/extension.ts` | 拡張機能の初期化・登録 | 新機能追加時 |
| `main/src/lib/plsqlParser.ts` | コード解析 | 新しい構文対応時 |
| `main/src/provider/*.ts` | 言語機能の実装 | 機能改善時 |
| `syntaxes/plsql.tmLanguage` | ハイライト色の定義 | 色を変えたい時 |
| `snippets/*.json` | コード補完テンプレート | スニペット追加時 |
| `package.json` | 拡張機能の設定・メタデータ | 新機能・コマンド追加時 |

---

## 🔍 デバッグの方法

### VSCodeでデバッグモードで実行

1. `F5` キーを押す
2. 新しいVSCodeウィンドウが開く（拡張機能が実行中）
3. 左パネルのデバッグアイコンでブレークポイント設定可能
4. 左パネルで変数を監視できます

### ブレークポイントの設定

```typescript
// TypeScriptコードの左端をクリックして、赤い丸を付ける
console.log('デバッグ出力'); // 出力パネルで確認
```

---

## 🎯 よくある修正・追加

### ✅ スニペットを追加したい

**ファイル:** `snippets/plsql.completion.json`

```json
{
    "label": "CUSTOM_TRIGGER",
    "kind": "Snippet",
    "sortText": "020",
    "insertText": "CREATE OR REPLACE TRIGGER ${1:trigger_name}...",
    "documentation": "カスタムトリガーテンプレート"
}
```

### ✅ 新しいコマンドを追加したい

**ファイル:** `package.json` (contributes > commands)

```json
{
    "command": "plsql.myCommand",
    "title": "My Custom Command"
}
```

**そして** `extension.ts` で実装：

```typescript
vscode.commands.registerCommand('plsql.myCommand', () => {
    // 処理をここに書く
});
```

### ✅ ハイライト色をカスタマイズしたい

**ファイル:** `syntaxes/plsql.tmLanguage`

または **VSCodeの設定** で上書き：

```json
{
    "editor.tokenColorCustomizations": {
        "textMateRules": [
            {
                "scope": "keyword.plsql",
                "settings": {
                    "foreground": "#FF0000"
                }
            }
        ]
    }
}
```

---

## 📦 ビルド・公開

### コンパイル（開発用）

```bash
npm run compile:main
```

### パッケージ化（配布用）

```bash
npx vsce package --no-rewrite-relative-links --allow-missing-repository
```

すると `plsqljumper-1.8.2.vsix` ファイルが生成され、
VSCodeにインストール可能です。

（`--no-rewrite-relative-links` と `--allow-missing-repository` は、
`package.json`に`repository`フィールドを設定していないために必要です。
GitHubにリポジトリを作成して`package.json`に`repository`を設定すれば、
これらのオプションなしで`npx vsce package`だけで実行できます。）

---

## 🆘 トラブルシューティング

| 問題 | 解決策 |
|------|-------|
| コンパイルエラー | `npm run compile:main` を再実行 |
| 機能が反映されない | `npm run compile:main` してから F5 でリロード |
| テスト失敗 | テストコードを確認、またはデバッグモードで実行 |
| パーサーが認識しない | `plsqlParser.ts` の正規表現を確認 |

---

## 📚 さらに学ぶ

- **VSCode API:** https://code.visualstudio.com/api
- **TextMate言語定義:** https://macromates.com/manual/en/language_grammars
- **TypeScript:** https://www.typescriptlang.org/ja/

---

## 💬 質問・困ったことがあれば

各ファイルのコメント（`//` で始まる行）を読むと詳細が分かります。
`main/src/lib/` のファイルが特に重要な処理を含んでいます。

Happy Coding! 🚀
