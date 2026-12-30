;;; -*- lexical-binding: t; -*-
;;; --- Emacsで書いた文章を他のアプリの入力欄に貼り付ける (macOS のみ) ---
;; 貼り付けるだけで Enter は送らない。内容を確認してから自分で送信する。
;; 初回は macOS の「プライバシーとセキュリティ」で Emacs に
;; 「アクセシビリティ」と「オートメーション (System Events)」の許可が必要。
(when (eq system-type 'darwin)
  ;; キーとアプリ名（/Applications にある名前から .app を除いたもの）の対応
  (defvar my-send-to-app-keys
    '(("C-c s c" . "Claude")
      ("C-c s d" . "Claude Duet"))
    "`my-send-to-app' を割り当てるキーと、貼り付け先のアプリ名。")

  ;; 目的のアプリが前面に来たことを確認できたときだけ貼り付ける。
  ;; 日本語入力がオンでも効くよう、文字ではなくキーコード (9 = V) で送る。
  (defconst my-send-to-app-script "
on run argv
  set appName to item 1 of argv
  set wasRunning to application appName is running
  do shell script \"open -a \" & quoted form of appName
  if not wasRunning then return \"launched\"
  set appId to id of application appName
  repeat 30 times
    delay 0.1
    tell application \"System Events\"
      set frontId to bundle identifier of first application process whose frontmost is true
    end tell
    if frontId is appId then
      delay 0.2
      tell application \"System Events\" to key code 9 using command down
      return \"pasted\"
    end if
  end repeat
  return \"timeout\"
end run"
    "アプリを前面に出して Command+V を送る AppleScript。")

  (defun my-send-to-app--report (app status output)
    "APP への貼り付け結果を、終了コード STATUS と OUTPUT から表示する。"
    (message
     "%s"
     (cond
      ((not (eq status 0))
       (format "%s に貼り付けできませんでした（文章はコピー済み）。Emacs の「アクセシビリティ」と「オートメーション」の許可を確認してください: %s"
               app output))
      ((equal output "pasted")
       (format "%s に貼り付けました（未送信）" app))
      ((equal output "launched")
       (format "%s を起動しました。入力欄で Command+V を押してください" app))
      (t
       (format "%s が前面に出ませんでした。入力欄で Command+V を押してください" app)))))

  (defun my-send-to-app (app)
    "選択範囲（なければバッファ全体）を APP の入力欄に貼り付ける。送信はしない。"
    (interactive
     (list (completing-read "貼り付け先: "
                            (mapcar #'cdr my-send-to-app-keys) nil t)))
    (let ((text (string-trim-right
                 (if (use-region-p)
                     (buffer-substring-no-properties (region-beginning) (region-end))
                   (buffer-substring-no-properties (point-min) (point-max))))))
      (when (string-blank-p text)
        (user-error "貼り付ける文章がありません"))
      (kill-new text)
      (deactivate-mark)
      (make-process
       :name "send-to-app"
       :buffer (generate-new-buffer " *send-to-app*")
       :command (list "osascript" "-e" my-send-to-app-script app)
       :connection-type 'pipe
       :noquery t
       :sentinel
       (lambda (process _event)
         (unless (process-live-p process)
           (let ((output (with-current-buffer (process-buffer process)
                           (string-trim (buffer-string)))))
             (kill-buffer (process-buffer process))
             (my-send-to-app--report
              app (process-exit-status process) output)))))))

  (dolist (entry my-send-to-app-keys)
    (let ((app (cdr entry)))
      (global-set-key (kbd (car entry))
                      (cons (concat app " に貼り付け")
                            (lambda () (interactive) (my-send-to-app app)))))))
