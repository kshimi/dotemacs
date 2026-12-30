;;; --- Mac固有の使い勝手向上 ---
(when (eq system-type 'darwin)
  ;; CommandキーをMeta、OptionキーをAlt（あるいはそのまま）に
  (setq mac-command-modifier 'meta)
  (setq mac-option-modifier 'alt)
  ;; Macのインライン日本語入力を有効化
  (mac-auto-ascii-mode 1)
  ;; ミニバッファ等で自動的に英数モードにする設定
  (add-hook 'minibuffer-setup-hook (lambda () (mac-auto-ascii-mode 1)))

  ;;; --- フォント設定 (Apple Silicon Mac 最適化) ---
  (defun my-setup-font-mac ()
    (let* ((font-name "PlemolJP Console")
	   (font-size 18)                 ;; 以前の180相当は16〜18程度
           (font-spec (font-spec :family font-name :size font-size)))
    
      ;; 英数フォントの設定
      (set-face-attribute 'default nil :family font-name :height (* font-size 10))
    
      ;; 日本語フォントの設定 (emacs-mac 向けの簡潔な書き方)
      (set-fontset-font nil 'japanese-jisx0208 font-spec)
      (set-fontset-font nil 'japanese-jisx0212 font-spec)
      (set-fontset-font nil 'katakana-jisx0201 font-spec)))

  ;; 起動時および新しくフレームを作った時にフォントを適用
  (add-hook 'after-init-hook 'my-setup-font-mac)

  ;;; --- フレーム（ウィンドウ）設定 ---
  (setq initial-frame-alist
	'((top . 0.0) (left . 1.0)
          (height . 65) (width . 140)))

  ;;; --- フレーム（ウィンドウ）操作のキー割り当て ---
  ;; emacs-mac 29.4 は macOS 27 でマウスによるサイズ変更・最小化・最大化が
  ;; 効かないため、キーボードで操作できるようにする
  ;; https://github.com/jdtsmith/emacs-mac/issues/151
  (defun my-frame-resize (columns lines)
    "フレームの幅を COLUMNS 文字、高さを LINES 行だけ増減する。
画面からはみ出す場合は、画面内に収まるように大きさと位置を調整する。"
    (when (frame-parameter nil 'fullscreen)
      (user-error "最大化・全画面を解除してからサイズを変更してください"))
    (pcase-let* ((`(,area-x ,area-y ,area-w ,area-h) (frame-monitor-workarea))
                 (`(,x . ,y) (frame-position))
                 (extra-w (- (frame-outer-width) (frame-text-width)))
                 (extra-h (- (frame-outer-height) (frame-text-height)))
                 (width (min (max (+ (frame-text-width)
                                     (* columns (frame-char-width)))
                                  (* 40 (frame-char-width)))
                             (- area-w extra-w)))
                 (height (min (max (+ (frame-text-height)
                                      (* lines (frame-char-height)))
                                   (* 10 (frame-char-height)))
                              (- area-h extra-h))))
      (set-frame-size nil width height t)
      (set-frame-position
       nil
       (max area-x (min x (- (+ area-x area-w) width extra-w)))
       (max area-y (min y (- (+ area-y area-h) height extra-h))))))

  (defun my-frame-wider ()    "フレームの幅を広げる。"   (interactive) (my-frame-resize 10 0))
  (defun my-frame-narrower () "フレームの幅を狭める。"   (interactive) (my-frame-resize -10 0))
  (defun my-frame-taller ()   "フレームの高さを増やす。" (interactive) (my-frame-resize 0 5))
  (defun my-frame-shorter ()  "フレームの高さを減らす。" (interactive) (my-frame-resize 0 -5))

  (defvar my-frame-resize-map
    (let ((map (make-sparse-keymap)))
      (define-key map (kbd "<right>") 'my-frame-wider)
      (define-key map (kbd "<left>") 'my-frame-narrower)
      (define-key map (kbd "<down>") 'my-frame-taller)
      (define-key map (kbd "<up>") 'my-frame-shorter)
      map)
    "フレームのサイズ変更キー。")

  (defun my-frame-resize-start ()
    "押された矢印キーでサイズを変え、続けて矢印キーだけで変更できるようにする。"
    (interactive)
    (call-interactively (lookup-key my-frame-resize-map
                                    (vector last-command-event)))
    (set-transient-map my-frame-resize-map t))

  (global-set-key (kbd "C-c w m") 'toggle-frame-maximized)  ; 最大化 / 解除
  (global-set-key (kbd "C-c w f") 'toggle-frame-fullscreen) ; 全画面 / 解除
  (global-set-key (kbd "C-c w i") 'iconify-frame)           ; 最小化
  (dolist (key '("<right>" "<left>" "<down>" "<up>"))       ; サイズ変更
    (global-set-key (kbd (concat "C-c w " key)) 'my-frame-resize-start))
  )
