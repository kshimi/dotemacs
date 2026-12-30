;; 新しいファイルは UTF-8 で保存し、既存ファイルの判定でも UTF-8 を優先する
;; （日本語 Windows では既定が Shift_JIS 系になるため）
(set-coding-system-priority 'utf-8)
(setq-default buffer-file-coding-system 'utf-8)

;; C-h を Backspace (DEL) として扱う
(keyboard-translate ?\C-h ?\C-?)

;; バックアップ (ファイル名~) を編集中のフォルダに作らず、1か所にまとめる
(setq backup-directory-alist
      `(("." . ,(expand-file-name "backups/" user-emacs-directory))))

;; paren
(show-paren-mode t) ; モード自体を有効化

(custom-set-faces
 ;; 対応するカッコ：背景を少し明るくし、文字を鮮やかなシアンに
 '(show-paren-match ((t (:background "#454b68" :foreground "#00ffff" :weight bold :underline t)))))

;; Claude Code など、Emacs の外で変更されたファイルを自動で読み直す
;; （未保存の編集があるバッファは読み直さない）
(global-auto-revert-mode 1)
