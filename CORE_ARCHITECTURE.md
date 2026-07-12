# PL/SQL拡張機能 - コア部分解説（最小構成で開発したい人向け）

このドキュメントは、このプロジェクトの**本質的な部分**だけを抽出して、自分好みに開発を進めたい人向けです。

---

## 🎯 コアアーキテクチャの全体像

```
┌─────────────────────────────────────────────────────┐
│                 VSCode Editor                       │
│           (ユーザーがコード入力)                     │
└────────────────────┬────────────────────────────────┘
                     │
         ┌───────────┴───────────┐
         │   extension.ts        │
         │  (プロバイダー登録)   │
         └───────────┬───────────┘
                     │
    ┌────────────────┼────────────────┐
    │                │                │
┌───▼────┐  ┌───────▼──────┐  ┌──────▼─────┐
│Complete │  │  Definition  │  │   Hover    │
│Provider │  │   Provider   │  │  Provider  │
└───┬────┘  └───────┬──────┘  └──────┬─────┘
    │                │                │
    └────────────────┼────────────────┘
                     │
        ┌────────────▼────────────┐
        │  PlSqlParser（ラッパー）│
        │  (ファイル解析、検索)   │
        └────────────┬────────────┘
                     │
        ┌────────────▼──────────────┐
        │  RegExParser（コア）       │
        │  正規表現でコード解析      │
        │  シンボル抽出              │
        └───────────────────────────┘
                     │
                     ▼
        ┌──────────────────────┐
        │   PLSQLRoot          │
        │  - fileName          │
        │  - symbols[]         │
        │    - name            │
        │    - kind            │
        │    - offset          │
        │    - symbols[]       │
        └──────────────────────┘
```

---

## 🔍 3つのレイヤーを理解する

### レイヤー1: **RegExParser（最重要！）**

**ファイル:** [`main/src/lib/regEx/RegExParser.ts`](main/src/lib/regEx/RegExParser.ts)

**何をしている？**
```typescript
// 正規表現でコードを走査
// 「FUNCTION」「PROCEDURE」「PACKAGE」などを抽出
// 各シンボルの位置（offset）を記録
```

**コアロジック：**

```typescript
const regSymbols = `(?:\\b(function|procedure|package|trigger|view|table)\\b(?:\\s+(body))?)\\s+`;
const regSymbolsName = `(?:\"?${RegExpParser.REG_WORD}+\"?\\.)?\"?(${RegExpParser.REG_WORD}+)\"?`;
```

**構造：**
1. `initParser()` - 全ての正規表現をコンパイル
2. `getSymbols(text)` - テキスト全体をパース、`PLSQLRoot`を返す
3. `getSymbolsSpec()` / `getSymbolsBody()` - パッケージのSPEC/BODYを解析
4. `parseParams()` - 関数のパラメータを抽出

**カスタマイズポイント：**

```typescript
// 新しいキーワードを認識させたい場合
private static regSymbols = `(?:\\b(function|procedure|package|MY_KEYWORD)\\b...`;

// 新しい構文を追加したい場合
private static regMyCustom = `(?:MY_CUSTOM_KEYWORD\\s+([\\w]+))`;
```

### レイヤー2: **PlSqlParser（ラッパー）**

**ファイル:** [`main/src/lib/plsqlParser.ts`](main/src/lib/plsqlParser.ts)

**何をしている？**
```typescript
// RegExParserの結果を加工
// 使いやすいメソッドを提供
```

**主要メソッド：**

```typescript
// 1. ファイルをパース
PlSqlParser.parseFile(fileName, content)
  → PlSQLRoot { symbols: [...], fileName: ... }

// 2. シンボルを検索
PlSqlParser.findSymbolByName(symbols, 'my_function')
  → PLSQLSymbol { name, kind, offset, ... }

// 3. パラメータを抽出
PlSqlParser.parseParams(symbol)
  → PLSQLParam[] { name, type, direction, ... }
```

**カスタマイズポイント：**

```typescript
// 新しい検索メソッドを追加
public static findSymbolByType(symbols, type) {
    // 型で検索...
}
```

### レイヤー3: **プロバイダー（VSCode連携）**

**ファイル:** [`main/src/provider/*.provider.ts`](main/src/provider/)

**何をしている？**
```typescript
// ParserからのデータをVSCode APIに変換
// ユーザーのアクション（補完、クリック等）に応答
```

**3つの主要プロバイダー：**

| プロバイダー | VSCodeイベント | やること | 例 |
|-------------|--------------|--------|-----|
| **Completion** | オートコンプリート要求 | シンボルを補完候補として返す | `my_pkg.` で関数リスト |
| **Definition** | Go to Definition | シンボルの定義位置を返す | `Ctrl+Click` で定義へジャンプ |
| **DocumentSymbol** | Go to Symbol | ファイル内の全シンボルを返す | `Ctrl+O` でシンボル一覧 |

**基本パターン：**

```typescript
class MyCustomProvider implements vscode.CustomProvider {
    provideMyFeature(document, position, ...): Result {
        // 1. ドキュメントをパース
        const symbols = PlSqlParser.parseFile(document.fileName, document.getText());
        
        // 2. 必要なシンボルを検索
        const symbol = PlSqlParser.findSymbolByName(symbols, targetName);
        
        // 3. VSCode形式に変換
        return vscode.CompletionItem | vscode.Location | ... ;
    }
}
```

---

## 📊 データフロー例：「オートコンプリート機能」

```
ユーザーが「my_package.」と入力
        │
        ▼
CompletionItemProvider.provideCompletionItems()
        │
        ▼
PlSqlParser.parseFile(document)
        │
        ▼
RegExParser.getSymbols(text)  ← 正規表現で解析
        │
        ▼
PLSQLRoot {
    symbols: [
        { name: 'my_package', kind: 'package', symbols: [...] },
        ...
    ]
}
        │
        ▼
PlSqlParser.findSymbolByName('my_package')
        │
        ▼
my_package.symbols[] に含まれる関数・プロシージャ
        │
        ▼
CompletionItem[] に変換
        │
        ▼
ユーザーに候補表示
```

---

## 🚀 最小構成で始める手順

### Step 1: **RegExParserを理解する**

1. 実際の正規表現を確認
   ```typescript
   private static regSymbols = `(?:\\b(function|procedure|package|...)\\b...`;
   ```

2. どのようなキーワードをキャッチしているか把握

3. 新しい言語・構文に合わせて正規表現を修正

### Step 2: **プロバイダーを1つ選ぶ**

最初は **DocumentSymbolProvider** がおすすめ（最もシンプル）

```typescript
// main/src/provider/plsqlDocumentSymbol.provider.ts
class PLSQLDocumentSymbolProvider implements vscode.DocumentSymbolProvider {
    provideDocumentSymbols(document) {
        const symbols = PlSqlParser.parseFile(...);
        return symbols.map(s => new vscode.DocumentSymbol(...));
    }
}
```

### Step 3: **extension.ts に登録**

```typescript
context.subscriptions.push(
    vscode.languages.registerDocumentSymbolProvider('plsql', new PLSQLDocumentSymbolProvider())
);
```

### Step 4: **テストして改善**

```bash
npm run compile:main
# F5 キーで拡張機能をデバッグ実行
```

---

## 🛠️ カスタマイズシナリオ別ガイド

### シナリオ1: 新しい言語に対応させたい

**手順：**

1. **RegExParser.ts** の正規表現を修正
   ```typescript
   // 例：Rubyに対応させる
   private static regSymbols = `(?:\\b(def|class|module)\\b)\\s+`;
   ```

2. **package.json** の `languages` を修正
   ```json
   "languages": [
       {
           "id": "ruby",
           "extensions": [".rb"]
       }
   ]
   ```

3. **extension.ts** で言語を指定
   ```typescript
   vscode.languages.register...('ruby', new MyProvider());
   ```

### シナリオ2: 新しい機能を追加したい（例：References）

**手順：**

1. **新しいプロバイダーを作成**
   ```typescript
   // main/src/provider/myCustom.provider.ts
   class MyCustomProvider implements vscode.ReferenceProvider {
       provideReferences(document, position) {
           // シンボルを検索 → Location[] を返す
       }
   }
   ```

2. **extension.ts** に登録
   ```typescript
   context.subscriptions.push(
       vscode.languages.registerReferenceProvider('plsql', new MyCustomProvider())
   );
   ```

### シナリオ3: パーサーの精度を上げたい

**手順：**

1. **テストケースを作成**
   ```typescript
   // main/test/myLang.test.ts
   const content = `CREATE FUNCTION my_func(...`;
   const symbols = PlSqlParser.parseFile('test.sql', content);
   assert(symbols.length > 0);
   ```

2. **RegExParser.ts** を改善
   ```typescript
   // より詳細な正規表現に変更
   ```

3. **テスト実行**
   ```bash
   npm run compile:test
   ```

---

## 📝 重要な型定義

```typescript
// コア型（main/src/lib/definition.ts に定義）

interface PLSQLRoot {
    fileName?: string;
    symbols: PLSQLSymbol[];
}

interface PLSQLSymbol {
    name: string;              // 'my_function'
    kind: PLSQLSymbolKind;     // function / procedure / package
    offset: number;            // ファイル内の位置
    offsetEnd?: number;        // 終了位置
    definition?: string;       // CREATE FUNCTION ... の部分
    symbols?: PLSQLSymbol[];   // ネストされたシンボル（パッケージ内の関数等）
    parent?: PLSQLSymbol;
    root?: PLSQLRoot;
}

enum PLSQLSymbolKind {
    function,
    procedure,
    packageSpec,
    packageBody,
    trigger,
    table,
    view,
    // ...その他
}

interface PLSQLParam {
    name: string;      // 'param1'
    type: string;      // 'VARCHAR2'
    direction: string; // 'IN' / 'OUT' / 'IN OUT'
}
```

---

## 🔨 実践：「最小限の拡張機能」を作る

### ステップバイステップ

**1. RegExParser.ts の正規表現をコピー＋修正**

```typescript
// あなたの言語の構文に合わせて修正
private static regSymbols = `(?:\\b(yourKeyword)\\b)\\s+`;
```

**2. DocumentSymbolProvider を作成**

```typescript
// main/src/provider/minimal.provider.ts
import PlSqlParser from '../lib/plsqlParser';

export class MinimalProvider implements vscode.DocumentSymbolProvider {
    provideDocumentSymbols(document) {
        const content = document.getText();
        const root = PlSqlParser.parseFile(document.fileName, content);
        
        // シンボルをVSCode形式に変換
        return root.symbols.map(symbol => 
            new vscode.DocumentSymbol(
                symbol.name,
                '',
                this.kindToSymbolKind(symbol.kind),
                new vscode.Range(
                    document.positionAt(symbol.offset),
                    document.positionAt(symbol.offsetEnd || symbol.offset)
                ),
                new vscode.Range(
                    document.positionAt(symbol.offset),
                    document.positionAt(symbol.offsetEnd || symbol.offset)
                )
            )
        );
    }
    
    private kindToSymbolKind(kind) {
        // あなたの kind を vscode.SymbolKind に変換
        return vscode.SymbolKind.Function;
    }
}
```

**3. extension.ts に登録**

```typescript
context.subscriptions.push(
    vscode.languages.registerDocumentSymbolProvider('myLang', new MinimalProvider())
);
```

**4. テスト**

```bash
npm run compile:main
# F5 で実行 → Ctrl+O でシンボル一覧が表示される
```

---

## 📚 ファイル参照ガイド

| ファイル | 目的 | 読むべき順序 |
|---------|------|----------|
| `main/src/lib/definition.ts` | 型定義 | **1番目** - 型を理解 |
| `main/src/lib/regEx/RegExParser.ts` | パーサーコア | **2番目** - 解析ロジック |
| `main/src/lib/plsqlParser.ts` | ラッパー | **3番目** - 使いやすいAPI |
| `main/src/provider/plsqlDocumentSymbol.provider.ts` | プロバイダー例 | **4番目** - VSCode連携 |
| `main/src/extension.ts` | 登録処理 | **5番目** - 全体像 |

---

## 💡 Tips

### Tip 1: デバッグ出力

```typescript
// RegExParser.ts の中で
console.log('Found symbol:', found);

// extension.ts の出力パネルで確認
// デバッグモード（F5）で実行すると、VS Code の「デバッグコンソール」に出力される
```

### Tip 2: 正規表現のテスト

```bash
# PowerShell で簡単テスト
$text = "CREATE FUNCTION my_func"
$regex = [regex]"(?:\\b(function)\\b)"
$matches = $regex.Matches($text)
$matches
```

### Tip 3: インクリメンタル開発

```
1. 正規表現を修正
2. コンパイル
3. F5 で実行
4. テストファイルで確認
5. 繰り返す
```

---

## 🎓 次のステップ

1. **定義ジャンプ機能を追加** → DefinitionProvider を実装
2. **ホバーヒントを追加** → HoverProvider を実装  
3. **補完機能を追加** → CompletionItemProvider を実装
4. **カスタム構文対応** → 正規表現をさらに細かく調整

---

## 🆘 トラブル診断

| 症状 | 原因 | 対策 |
|------|------|------|
| シンボルが認識されない | 正規表現が間違い | RegExParser の regex をテスト |
| 値が空で返る | parseFile() の戻り値を確認 | console.log() でデバッグ |
| コンパイルエラー | 型が合わない | definition.ts の型を確認 |

---

## 最後に

このプロジェクトの本質は **RegExParser の正規表現** です。

```
正規表現 → シンボル抽出 → プロバイダーで変換 → VSCode表示
```

この流れを理解すれば、任意の言語・構文に対応できます！
