<p align="center">
  <img src="App/Assets.xcassets/AppIcon.appiconset/icon_128x128.png" width="112" alt="Trilium Widgetのアイコン">
</p>

<h1 align="center">Trilium Widget</h1>

<p align="center">Triliumのジャーナルを、Macのデスクトップに。</p>

<p align="center"><img src=".github/assets/demo.png" alt="Demo Screenshot" width="600" /></p>

<p align="center"><a href="README.md">English</a></p>

[Trilium Notes](https://github.com/TriliumNext/Trilium) で毎日のタスクを管理していると、残りのタスクを確認するためだけにジャーナルを開くことがよくあります。もう少し手軽に使えたらと思い、このウィジェットを作りました。

今日のチェックリストや月間ジャーナルをMacのデスクトップに表示できます。ウィジェット上でタスクを完了にすると、Trilium側にも反映されます。

## できること

- **今日のTodo：** チェックリストと進捗を表示。Triliumを開かずにタスクの完了・未完了を切り替えられます。
- **月間カレンダー：** ジャーナルが作成された日付や、ノートに設定した色をバーで表示します。
- **3種類のウィジェット：** 小はTodoのみ、中はTodoとカレンダーを左右に、大は上下に配置。
- **簡単なタスク編集：** 編集ボタンから小さな編集ウィンドウを開き、内容の修正やタスクの追加ができます。
- **任意の見出し：** `Todo` 以外の見出しも対象にできます。
- **日本語・英語：** システムの言語に合わせるか、アプリで指定できます。

SwiftUI・WidgetKit・App Intentsで実装しています。常駐して通信を繰り返す方式ではなく、WidgetKitの更新タイミングと月間データのキャッシュを利用しています。

## インストール

現在は**ソースコードからビルドする形式**で公開しています。Appleの公証を受けたインストーラーはまだありません。

### 必要なもの

- macOS 14 Sonoma以降
- Xcode 16以降
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)
- Xcodeに設定済みのApple開発チーム（ローカルビルドの署名用）
- HTTPSで接続できるTriliumサーバーとETAPIトークン

開発時に使用したTriliumのバージョンはv0.104.0です。他のバージョンの動作は未確認です。

### ビルド

リポジトリをクローンするか、GitHubからソースコードのZIPをダウンロードしてください。

Homebrewを利用している場合は、XcodeGenを次のコマンドでインストールできます。

```sh
brew install xcodegen
```

プロジェクトのディレクトリで次を実行します。

```sh
./setup.sh YOUR_TEAM_ID
```

`YOUR_TEAM_ID` は自分の10文字のApple Team IDに置き換えてください。スクリプトはローカルの署名設定を作成し、Xcodeプロジェクトを生成して開きます。

Xcodeで **TriliumTodo** スキームと **My Mac** を選択します。アプリとウィジェットの両方に同じ開発チームとApp Groupが設定されていることを確認し、**⌘R** で実行してください。

署名設定が済んでいれば、ターミナルからもビルドできます。

```sh
./build.sh
```

個人利用向けの開発署名付きアプリが `dist/Trilium Widget.app` に生成されます。署名エラーが出る場合は、Xcodeで両方のターゲットの署名設定を確認してください。

## Triliumとの接続

1. Triliumの設定からETAPIトークンを作成します。
2. 日次ジャーナルのテンプレートに見出し（例：`Todo`）を追加し、その下にTriliumのチェックリスト機能でタスクを作成します。
3. Trilium Widgetを開き、サーバーURL（例：`https://trilium.example.com`、末尾の `/etapi` は不要）とETAPIトークンを入力して保存します。
4. Macのデスクトップを右クリックして「ウィジェットを編集」を開き、**Trilium Widget** を好きなサイズで追加します。

ジャーナルの構成例：

```markdown
## Todo

- [ ] ノートの復習
- [x] メールを確認
- [ ] 明日の予定を立てる

## Journal

ここから下には普段の日記を書く。
```

太字の段落ではなく、Triliumの見出し機能で作成した見出しを使ってください。

## 仕様・注意点

- ウィジェットから直接できるのはチェック状態の変更です。文字編集とタスク追加にはアプリの編集画面を使用します。
- 他端末での変更はWidgetKitの更新タイミングで反映されます。すぐに同期したい場合は更新ボタンを使ってください。
- カレンダーのバーは日次ノートとその直下の子ノートを表します。色は `#color` や従来の `#calendar:color` 属性を参照します。macOSの設定によってはモノクロで表示されます。
- タスクの削除や並べ替えにはまだ対応していません。複雑な書式が設定されたタスクは、書式を保護するため文字編集が制限されます。
- サーバーとの通信は直接行います。トークンはApp Group内にアクセス権を制限したファイルとして保存されます（Keychainではありません）。
- まずはバックアップを取り、テスト用のチェックリストで試してください。編集前に競合を確認しますが、別端末と完全に同時に編集すると競合する可能性があります。

## 開発・不具合報告

Xcodeプロジェクトは `project.yml` をもとに生成しています。ビルド設定を変更する場合はこのファイルを編集し、XcodeGenで再生成してください。アプリアイコンはAsset Catalogに組み込み済みです。

パーサーとカレンダーのテストは、Macで次のコマンドを実行できます。

```sh
./test.sh
```

IssueやPull Requestは歓迎です。不具合報告にはmacOS・Triliumのバージョン、ウィジェットのサイズ、再現手順を書いてもらえると助かります。ログやスクリーンショット内の個人情報、サーバーURL、トークンは削除してください。

## ライセンス

[MIT](LICENSE) © 2026 Shinya4tech

Trilium Widgetは個人による非公式プロジェクトです。Trilium NotesやAppleとは関係ありません。
