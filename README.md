# Modern Emacs Configuration (macOS / Windows / WSL2)

macOS (Apple Silicon)、Windows ネイティブ、および WSL2 での利用に最適化した、クリーンでモダンな Emacs 設定テンプレートです。
Emacs 29+ の標準機能と厳選されたモダンなパッケージを組み合わせ、**軽量・高速・メンテナンス性**の両立を目指しています。

---

## 特徴

- **マルチプラットフォーム対応**: macOS, Windows (Native), WSL2 の各環境を自動判別し、最適な設定（IME、フォント、キーバインド）を適用します。
- **Simple & Modular**: 全ての設定を `conf/` 配下に分割。OS 固有の設定と共通設定が明確に分離されています。
- **Modern Completion**: Vertico + Orderless + Consult を採用。高速で直感的なミニバッファ補完を提供します。
- **Ready for Development**: Magit, vterm, Project.el など、開発に必要なツールを最適化して導入済み。
- **Beautiful UI**: Iceberg テーマと PlemolJP フォントによる、視認性が高く美しいコーディング環境。

## 外観 / デザイン

- **Theme**: [iceberg.vim](https://cocopon.github.io/iceberg.vim/) (Iceberg Theme)
- **Font**: [PlemolJP Console](https://github.com/yuru7/PlemolJP)

## 前提条件

- **Emacs 29.1 以上**: `use-package` や透過設定などの標準機能を利用。
- **Font**: `PlemolJP Console` (推奨)
- **Common Tools**: `ripgrep` (consult-grep 等での高速検索に必要)

### macOS
- `emacs-plus` または `emacs-mac` を推奨。
```bash
brew tap d12frosted/emacs-plus
brew install emacs-plus@29 --with-native-comp
brew install cmake ripgrep
```

### Windows (Native)
- [GNU Emacs 公式バイナリ](https://www.gnu.org/software/emacs/download.html#windows) または winget でのインストールを推奨。
```powershell
winget install --id GNU.Emacs -e --source winget
winget install --id Git.Git -e --source winget
winget install --id BurntSushi.ripgrep.MSVC -e --source winget
```

### WSL2 (Ubuntu 等)
```bash
sudo apt update && sudo apt install emacs ripgrep cmake
```

## 導入方法

1. 既存の設定をバックアップ：
   ```bash
   mv ~/.emacs.d ~/.emacs.d.bak
   ```
2. このリポジトリをクローン：
   ```bash
   git clone https://github.com/YOUR_USERNAME/emacs-d.git ~/.emacs.d
   ```
3. Emacs を起動すると、初回に自動でパッケージのダウンロードとインストールが始まります。

## ディレクトリ構成

設定は `conf/` 内のファイルが順次ロードされます。

```text
.emacs.d/
├── init.el             # エントリポイント。パッケージ管理とロード設定
├── lisp/
│   └── claude-compose.el  # Claude 向けの入力欄 (メジャーモード) の本体
└── conf/
    ├── 01-display      # 外観、共通フォント、テーマ、透過設定
    ├── 02-editing      # 基本挙動、編集支援
    ├── 03-mac          # macOS 固有（Commandキー、IME連携等）
    ├── 03-windows      # Windows/WSL2 固有（IME、WSLクリップボード等）
    ├── 04-completion   # Vertico/Consult 等のモダン補完
    ├── 05-whichkey     # キーバインドのガイド表示
    ├── 11-magit        # Git 操作 (Magit)
    ├── 14-vterm        # 高速ターミナル (vterm)
    └── 15-claude-compose  # Claude 向けの入力欄を呼び出すキー (macOS)
```

##  主なキーバインド

| キー | 機能 |
|:--- |:--- |
| `C-x g` | Magit Status (Git 操作) |
| `C-x b` | Consult Buffer (プレビュー付きバッファ切り替え) |
| `M-s l` | Consult Line (ファイル内検索) |
| `M-s r` | Consult Ripgrep (プロジェクト内高速検索) |
| `M-x vterm` | ターミナル起動 |
| `C-c w m` / `C-c w i` / `C-c w f` | ウィンドウの最大化 / 最小化 / 全画面 (macOS のみ) |
| `C-c w` + 矢印キー | ウィンドウのサイズ変更。続けて矢印キーだけで変更可 (macOS のみ) |
| `C-c s` | Claude 向けの入力欄を開く。[使い方](#claude-向けの入力欄-macos-のみ) (macOS のみ) |

---

## Claude 向けの入力欄 (macOS のみ)

Claude / Claude Duet のデスクトップアプリに送る文章を、Emacs で書くためのメジャーモードです (`claude-compose-mode`)。下に入力欄、上に履歴が並びます。書いた文章はアプリの入力欄に**貼り付けるだけで、送信はしません**。内容を確認してから、アプリで Enter を押してください。

### 使い方

1. `C-c s` で入力欄を開きます。範囲を選択して押すと、その文章を入力欄に取り込みます。
2. 文章を書きます。Markdown として色付けされます。書きかけは自動で保存され、Emacs を終了しても残ります。
3. `C-c C-c` で、送り先のアプリに貼り付けます。成功すると文章は履歴に移り、入力欄は空になります (`M-p` で過去の文章を呼び出していた場合は、その前の書きかけに戻ります)。失敗したときは入力欄に残ります。

| キー (入力欄) | 機能 |
|:--- |:--- |
| `C-c C-c` | 送り先のアプリに貼り付け |
| `C-c C-d` | 送り先を選ぶ (Claude / 登録したプロジェクト / Claude Duet) |
| `C-c C-e` | プロジェクトの一覧を開く |
| `M-p` / `M-n` | 過去の文章を呼び出す。`M-n` で進むと元の書きかけに戻る |
| `C-c C-l` | 履歴の表示 / 非表示 |
| `C-c C-q` | 入力欄を閉じて、元の画面に戻る |

呼び出した文章を編集してから `M-p` / `M-n` で移ると、編集した文章は書きかけの後ろに加わります。

履歴の画面では、`RET` でカーソル位置の文章を入力欄に呼び出せます。履歴は Claude と Claude Duet で分かれています。

### プロジェクトの登録

Claude のプロジェクトの URL (`https://claude.ai/code/project/...` など) をコピーし、`C-c C-e` で開く一覧で `a` を押して名前を付けます。一覧では `r` で名前の変更、`d` で登録の削除、`RET` で送り先に指定できます。

### 必要な許可

「システム設定」の「プライバシーとセキュリティ」で、Emacs に「アクセシビリティ」と「オートメーション (System Events)」を許可してください。

### 制約

- 履歴に移るのは貼り付けた時点です。アプリで実際に送信したかどうかは、Emacs からはわかりません。
- 確認しているのは、アプリが前面に来たことだけです。アプリの入力欄にカーソルがないと、貼り付けられていなくても履歴に移ります。その場合は `M-p` で呼び出して、もう一度貼り付けてください。
- 貼り付けにはクリップボードを使うため、コピーしていた内容は置き換わります。貼り付けが終わるまで、ほかのものをコピーしないでください。
- プロジェクトを選んだときは、画面が切り替わるのを約 2 秒待ってから貼り付けます。切り替わる前に貼り付けられる場合は、`claude-compose-project-wait` (ミリ秒) を大きくしてください。
- `claude.ai/code/project/...` を開くリンクは公式の説明にないため、アプリの更新で使えなくなる可能性があります。

履歴、書きかけ、プロジェクトの一覧は `~/.emacs.d/claude-compose/` に保存されます。Git の管理対象外です。

---

## ライセンス

[MIT License](LICENSE)
