;;; --- Claude / Claude Duet に送る文章を Emacs で書く (macOS のみ) ---
;; 本体は lisp/claude-compose.el。使い方は README.md を参照。
(when (eq system-type 'darwin)
  (add-to-list 'load-path (expand-file-name "lisp" user-emacs-directory))
  (autoload 'claude-compose "claude-compose"
    "Claude 向けの入力欄を開く。選択範囲があれば入力欄に取り込む。" t)
  (global-set-key (kbd "C-c s") 'claude-compose))
