;;; claude-compose.el --- Claude 向けの入力欄と履歴 -*- lexical-binding: t; -*-

;;; Commentary:

;; Emacs の入力欄で書いた文章を、Claude / Claude Duet のデスクトップアプリの
;; 入力欄に貼り付ける。貼り付けるだけで Enter は送らないので、内容を確認して
;; から自分で送信する。貼り付けた文章は、アプリごとの履歴に移る。
;;
;; macOS 専用。初回は「プライバシーとセキュリティ」で Emacs に
;; 「アクセシビリティ」と「オートメーション (System Events)」の許可が必要。
;;
;; 履歴、書きかけ、プロジェクトの一覧は私的な情報なので、リポジトリには入れず
;; `claude-compose-directory' に保存する。

;;; Code:

(require 'subr-x)
(require 'tabulated-list)

;;; --- 設定 ---

(defvar claude-compose-directory
  (expand-file-name "claude-compose/" user-emacs-directory)
  "履歴、書きかけ、プロジェクトの一覧を保存するフォルダ。")

(defvar claude-compose-apps
  '(("Claude" . "history-claude.eld")
    ("Claude Duet" . "history-duet.eld"))
  "送り先のアプリ名と、履歴のファイル名。
アプリ名は /Applications にある名前から .app を除いたもの。")

(defvar claude-compose-project-app "Claude"
  "登録したプロジェクトを開くアプリ名。")

;; 画面の切り替わりは検知できないため、一定時間待ってから貼り付ける。
;; 切り替わる前に貼り付けられてしまう場合は、値を大きくする。
(defvar claude-compose-project-wait 2000
  "プロジェクトを開いてから貼り付けるまでの待ち時間（ミリ秒）。")

(defvar claude-compose-history-shown 200
  "履歴の画面に表示する件数。これより古いものもファイルには残る。")

;;; --- 内部の状態 ---

(defconst claude-compose--input-name "*Claude 入力*")
(defconst claude-compose--history-name "*Claude 履歴*")
(defconst claude-compose--projects-name "*Claude プロジェクト*")

(defvar claude-compose--destination nil
  "いまの送り先。(アプリ名 . プロジェクト名または nil)。")
(defvar claude-compose--histories nil
  "読み込み済みの履歴。(アプリ名 . 新しい順の項目) のリスト。")
(defvar claude-compose--process nil "貼り付け中のプロセス。")
(defvar claude-compose--saved-windows nil "入力欄を開く前のウィンドウ配置。")
(defvar claude-compose--draft-timer nil "書きかけを保存するタイマー。")
(defvar claude-compose--saved-draft nil "最後に保存した書きかけの内容。")
(defvar claude-compose--recall-index nil
  "呼び出し中の履歴の番号（0 が最新）。呼び出していなければ nil。
-1 は、呼び出したあとに送り先を変えたなどで、どの履歴とも対応しない状態。
nil でない間は `claude-compose--recall-draft' に元の書きかけがある。")
(defvar claude-compose--recall-draft ""
  "履歴を呼び出す前に入力欄にあった文章。")
(defvar claude-compose--recalled-text nil
  "最後に呼び出した履歴の文章。呼び出したあとの編集を見分けるために使う。")

;;; --- ファイルの読み書き ---

(defun claude-compose--file (name)
  "保存用フォルダの中の NAME のパスを返す。フォルダがなければ作る。"
  (unless (file-directory-p claude-compose-directory)
    (with-file-modes #o700
      (make-directory claude-compose-directory t)))
  (expand-file-name name claude-compose-directory))

(defun claude-compose--read-all (name &optional log)
  "NAME に 1 行ずつ保存された Lisp のデータを、順に読んでリストで返す。
壊れた行は読み飛ばす。LOG が nil なら、次の保存で上書きされて失われないよう、
壊れたファイルの写しを残す。"
  (let ((file (claude-compose--file name))
        (items nil)
        (broken nil))
    (when (file-exists-p file)
      (with-temp-buffer
        (let ((coding-system-for-read 'utf-8-unix))
          (insert-file-contents file))
        (dolist (line (split-string (buffer-string) "\n" t "[ \t]+"))
          (condition-case nil
              (push (car (read-from-string line)) items)
            (error (setq broken t)))))
      (when broken
        (if log
            (message "%s の壊れた行を読み飛ばしました" file)
          (let ((copy (concat file (format-time-string ".broken-%Y%m%d%H%M%S"))))
            (copy-file file copy t)
            (message "%s が壊れているため、写しを残しました: %s" file copy)))))
    (nreverse items)))

(defun claude-compose--write (name data &optional append)
  "DATA を NAME に保存する。APPEND が non-nil なら末尾に 1 行加える。"
  (let* ((coding-system-for-write 'utf-8-unix)
         (print-escape-newlines t)
         (print-length nil)
         (print-level nil)
         (file (claude-compose--file name))
         (line (concat (prin1-to-string data) "\n")))
    (if append
        ;; 前の行が途中で切れていても巻き込まれないよう、改行してから書く
        (write-region (concat "\n" line) nil file t 'silent)
      ;; 書き込みの途中で終了しても壊れないよう、別のファイルに書いて置き換える
      (let ((temporary (make-temp-file (concat file ".tmp"))))
        (write-region line nil temporary nil 'silent)
        (rename-file temporary file t)))))

;;; --- プロジェクトの一覧 ---

(defun claude-compose--projects ()
  "登録済みのプロジェクトを (名前 . リンク) のリストで返す。"
  (seq-filter (lambda (project)
                (and (stringp (car-safe project)) (stringp (cdr-safe project))))
              (let ((projects (car (claude-compose--read-all "projects.eld"))))
                (and (proper-list-p projects) projects))))

(defun claude-compose--save-projects (projects)
  "PROJECTS を保存する。"
  (claude-compose--write "projects.eld" projects))

(defun claude-compose--link (url)
  "claude.ai の URL を、Claude アプリで開くリンクに変える。対象外なら nil。"
  (when (string-match
         (concat "\\`[ \t\n]*\\(?:https\\|claude\\)://claude\\.ai/"
                 "\\(\\(?:code/project\\|project\\|chat\\)/[A-Za-z0-9_-]+\\)"
                 "/?\\(?:[?#].*\\)?[ \t\n]*\\'")
         url)
    (concat "claude://claude.ai/" (match-string 1 url))))

(defun claude-compose--read-project-name (prompt &optional initial)
  "PROMPT を表示し、INITIAL を初期値として、未使用のプロジェクト名を読む。"
  (let ((name (string-trim (read-string prompt initial))))
    (when (string-empty-p name)
      (user-error "名前を入力してください"))
    (when (and (not (equal name initial))
               (assoc name (claude-compose--projects)))
      (user-error "「%s」は登録済みです" name))
    name))

;;; --- 送り先 ---

(defun claude-compose--destination ()
  "いまの送り先を返す。前回の送り先があれば引き継ぐ。"
  (or claude-compose--destination
      (setq claude-compose--destination
            (let ((saved (car (claude-compose--read-all "destination.eld"))))
              (if (and (assoc (car-safe saved) claude-compose-apps)
                       (or (null (cdr saved))
                           (assoc (cdr saved) (claude-compose--projects))))
                  saved
                (list (caar claude-compose-apps)))))))

(defun claude-compose--label (destination)
  "DESTINATION の表示名を返す。"
  (if (cdr destination)
      (format "%s › %s" (car destination) (cdr destination))
    (format "%s（いま開いている画面）" (car destination))))

(defun claude-compose--set-destination (destination)
  "送り先を DESTINATION に変え、履歴の表示も合わせる。"
  (setq claude-compose--destination destination)
  (when claude-compose--recall-index
    (setq claude-compose--recall-index -1))
  (claude-compose--write "destination.eld" destination)
  (claude-compose--render-history)
  (force-mode-line-update t))

(defun claude-compose-select-destination ()
  "送り先を選ぶ。"
  (interactive)
  (let* ((choices
          (mapcar (lambda (destination)
                    (cons (claude-compose--label destination) destination))
                  (append
                   (list (list claude-compose-project-app))
                   (mapcar (lambda (project)
                             (cons claude-compose-project-app (car project)))
                           (claude-compose--projects))
                   (delq nil
                         (mapcar (lambda (app)
                                   (unless (equal (car app) claude-compose-project-app)
                                     (list (car app))))
                                 claude-compose-apps)))))
         (choice
          (completing-read
           "送り先: "
           ;; 並べ替えずに、上の順番のまま表示する
           (lambda (string predicate action)
             (if (eq action 'metadata)
                 '(metadata (display-sort-function . identity)
                            (cycle-sort-function . identity))
               (complete-with-action action choices string predicate)))
           nil t)))
    (when-let ((found (assoc choice choices)))
      (claude-compose--set-destination (cdr found)))))

;;; --- 履歴 ---

(defun claude-compose--history (app)
  "APP の履歴を新しい順で返す。"
  (cdr (or (assoc app claude-compose--histories)
           (car (push (cons app
                            (seq-filter
                             (lambda (entry)
                               (and (proper-list-p entry)
                                    (stringp (plist-get entry :text))))
                             (nreverse
                              (claude-compose--read-all
                               (cdr (assoc app claude-compose-apps)) t))))
                      claude-compose--histories)))))

(defun claude-compose--add-history (destination text)
  "DESTINATION に貼り付けた TEXT を履歴に加える。"
  (let* ((app (car destination))
         (entry (list :time (format-time-string "%Y-%m-%d %H:%M")
                      :project (cdr destination)
                      :text text))
         (history (claude-compose--history app)))
    (claude-compose--write (cdr (assoc app claude-compose-apps)) entry t)
    (setcdr (assoc app claude-compose--histories) (cons entry history))))

(defun claude-compose--render-history ()
  "履歴の画面を、いまの送り先のアプリに合わせて書き直す。"
  (when-let ((buffer (get-buffer claude-compose--history-name)))
    (with-current-buffer buffer
      (let* ((inhibit-read-only t)
             (app (car (claude-compose--destination)))
             (history (claude-compose--history app)))
        (erase-buffer)
        (if (null history)
            (insert "（履歴はまだありません）\n")
          (dolist (entry (reverse (take claude-compose-history-shown history)))
            (let ((start (point)))
              (insert (propertize
                       (concat (plist-get entry :time)
                               (when-let ((project (plist-get entry :project)))
                                 (concat "  " project))
                               "\n")
                       'face 'font-lock-keyword-face)
                      (plist-get entry :text) "\n\n")
              (put-text-property start (point) 'claude-compose-entry entry)))
          ;; 最後の空行を除き、最新の履歴の上にカーソルを置く
          (delete-char -2))
        (setq header-line-format
              (claude-compose--escape (format " %s の履歴  RET: 入力欄に呼び出す" app)))
        (goto-char (point-max))
        (dolist (window (get-buffer-window-list buffer nil t))
          (set-window-point window (point-max)))))))

(defun claude-compose--escape (string)
  "STRING を、モードラインの記号として解釈されないようにする。"
  (string-replace "%" "%%" string))

(defun claude-compose-history-recall ()
  "カーソル位置の履歴を、入力欄に呼び出す。"
  (interactive)
  (let ((entry (get-text-property (if (eobp) (max (point-min) (1- (point))) (point))
                                  'claude-compose-entry)))
    (unless entry
      (user-error "ここに履歴はありません"))
    (let ((index (seq-position
                  (claude-compose--history (car (claude-compose--destination)))
                  entry #'eq)))
      (claude-compose--show)
      (claude-compose--recall index))))

(defvar claude-compose-history-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "RET") #'claude-compose-history-recall)
    (define-key map (kbd "q") #'claude-compose-quit)
    map)
  "履歴の画面のキー。")

(define-derived-mode claude-compose-history-mode special-mode "Claude履歴"
  "Claude に貼り付けた文章の履歴を表示するモード。"
  (visual-line-mode 1)
  ;; 最新の履歴を画面の一番下に表示する
  (setq-local scroll-conservatively 101
              scroll-margin 0))

;;; --- 履歴の呼び出し ---

(defun claude-compose--check-input ()
  "入力欄でなければエラーにする。ほかのバッファを書き換えないため。"
  (unless (derived-mode-p 'claude-compose-mode)
    (user-error "Claude の入力欄で使ってください（C-c s で開きます）")))

(defun claude-compose--input-text ()
  "入力欄の文章全体を返す。
装飾が付いたままだと、保存した履歴を読み込めなくなるため、文字だけにする。"
  (save-restriction
    (widen)
    (buffer-substring-no-properties (point-min) (point-max))))

(defun claude-compose--replace-input (text)
  "入力欄の中身を TEXT に置き換える。"
  (widen)
  (erase-buffer)
  (insert text))

(defun claude-compose--recall (index)
  "INDEX 番目の履歴を入力欄に出す。nil なら、呼び出す前の文章に戻す。"
  (let ((text (claude-compose--input-text)))
    (cond
     ((null claude-compose--recall-index)
      (setq claude-compose--recall-draft text))
     ;; 呼び出したあとに編集した文章も、失われないよう書きかけに加える
     ((not (or (string-blank-p text)
               (equal text claude-compose--recalled-text)))
      (setq claude-compose--recall-draft
            (if (string-blank-p claude-compose--recall-draft)
                text
              (concat (string-trim-right claude-compose--recall-draft)
                      "\n\n" text))))))
  (setq claude-compose--recall-index index
        claude-compose--recalled-text
        (when index
          (plist-get (nth index (claude-compose--history
                                 (car (claude-compose--destination))))
                     :text)))
  (claude-compose--replace-input
   (or claude-compose--recalled-text claude-compose--recall-draft))
  ;; 呼び出しを undo で取り消すと、入力欄と上の変数が食い違うため、戻れなくする。
  ;; 元の書きかけには `claude-compose-next' で戻れる。
  (setq buffer-undo-list nil))

(defun claude-compose-previous ()
  "1 つ前の履歴を呼び出す。"
  (interactive)
  (claude-compose--check-input)
  (let ((index (if claude-compose--recall-index
                   (1+ claude-compose--recall-index)
                 0)))
    (unless (nth index (claude-compose--history
                        (car (claude-compose--destination))))
      (user-error "これより前の履歴はありません"))
    (claude-compose--recall index)))

(defun claude-compose-next ()
  "1 つ後の履歴を呼び出す。最後は、呼び出す前の文章に戻る。"
  (interactive)
  (claude-compose--check-input)
  (unless claude-compose--recall-index
    (user-error "これより後の履歴はありません"))
  (claude-compose--recall (when (> claude-compose--recall-index 0)
                            (1- claude-compose--recall-index))))

;;; --- 貼り付け ---

;; 目的のアプリが前面に来たことを確認できたときだけ貼り付ける。
;; 日本語入力がオンでも効くよう、文字ではなくキーコード (9 = V) で送る。
;; 引数: アプリ名、前面に来てから貼り付けるまでの待ち時間 (ミリ秒)、開くリンク (省略可)
(defconst claude-compose--script "
on frontAppId()
  tell application \"System Events\"
    return bundle identifier of first application process whose frontmost is true
  end tell
end frontAppId

on run argv
  set appName to item 1 of argv
  set waitSeconds to (item 2 of argv) / 1000
  set wasRunning to application appName is running
  if (count of argv) > 2 then
    do shell script \"open \" & quoted form of (item 3 of argv)
  else
    do shell script \"open -a \" & quoted form of appName
  end if
  if not wasRunning then return \"launched\"
  set appId to id of application appName
  repeat 30 times
    delay 0.1
    if my frontAppId() is appId then
      delay waitSeconds
      if my frontAppId() is not appId then return \"timeout\"
      tell application \"System Events\" to key code 9 using command down
      return \"pasted\"
    end if
  end repeat
  return \"timeout\"
end run"
  "アプリを前面に出して Command+V を送る AppleScript。")

(defun claude-compose-send ()
  "入力欄の文章を送り先のアプリに貼り付ける。送信はしない。
成功したら文章を履歴に移し、入力欄を空にする。"
  (interactive)
  (claude-compose--check-input)
  (let* ((text (string-trim-right (claude-compose--input-text)))
         (destination (claude-compose--destination))
         (app (car destination))
         (link (cdr (assoc (cdr destination) (claude-compose--projects)))))
    (when (string-blank-p text)
      (user-error "貼り付ける文章がありません"))
    (when (and (cdr destination) (not link))
      (user-error "「%s」は登録されていません。C-c C-d で送り先を選び直してください"
                  (cdr destination)))
    (when (process-live-p claude-compose--process)
      (user-error "貼り付けの途中です"))
    (claude-compose--save-draft)
    (kill-new text)
    (message "貼り付けています…: %s" (claude-compose--label destination))
    (setq claude-compose--process
          (make-process
           :name "claude-compose"
           :buffer (generate-new-buffer " *claude-compose*")
           :command (append
                     (list "osascript" "-e" claude-compose--script app)
                     (if link
                         (list (number-to-string claude-compose-project-wait) link)
                       (list "200")))
           :connection-type 'pipe
           :noquery t
           :sentinel
           (lambda (process _event)
             (unless (process-live-p process)
               (let ((output (with-current-buffer (process-buffer process)
                               (string-trim (buffer-string)))))
                 (kill-buffer (process-buffer process))
                 (claude-compose--finish destination text
                                         (process-exit-status process)
                                         output))))))))

(defun claude-compose--clear-sent (text)
  "貼り付けた TEXT を入力欄から消す。履歴を呼び出していたら、元の書きかけに戻す。"
  (when-let ((buffer (get-buffer claude-compose--input-name)))
    (with-current-buffer buffer
      ;; 貼り付けている間に履歴を呼び出すと、貼り付けた文章が書きかけに入る
      (when (and claude-compose--recall-index
                 (equal (string-trim-right claude-compose--recall-draft) text))
        (setq claude-compose--recall-draft ""))
      (if (equal (string-trim-right (claude-compose--input-text)) text)
          (progn
            (claude-compose--replace-input
             (if claude-compose--recall-index claude-compose--recall-draft ""))
            (setq claude-compose--recall-index nil))
        ;; 貼り付けている間に書き換えられた文章は消さない
        (when claude-compose--recall-index
          (setq claude-compose--recall-index -1)))
      (claude-compose--save-draft))))

(defun claude-compose--finish (destination text status output)
  "DESTINATION への TEXT の貼り付け結果を、STATUS と OUTPUT から処理する。"
  (let ((app (car destination))
        ;; osascript が警告を出しても判定できるよう、結果の行だけを探す
        (result (when (string-match "^\\(pasted\\|launched\\|timeout\\)$" output)
                  (match-string 1 output))))
    (cond
     ((not (eq status 0))
      (message "%s に貼り付けできませんでした（文章は入力欄に残っています）。Emacs の「アクセシビリティ」と「オートメーション」の許可を確認してください: %s"
               app output))
     ((equal result "pasted")
      (let ((failure (condition-case err
                         (progn (claude-compose--add-history destination text) nil)
                       (error (error-message-string err)))))
        (if failure
            (message "貼り付けましたが、履歴に保存できませんでした（文章は入力欄に残っています）: %s"
                     failure)
          (claude-compose--clear-sent text)
          (claude-compose--render-history)
          (message "貼り付けました（未送信）: %s" (claude-compose--label destination)))))
     ((equal result "launched")
      (message "%s を起動しました。画面が出たら、もう一度 C-c C-c を押してください" app))
     ((equal result "timeout")
      (message "%s が前面に出なかったため、貼り付けませんでした。もう一度 C-c C-c を押してください"
               app))
     (t
      (message "貼り付けの結果がわかりません。%s の入力欄を確認してください: %s"
               app output)))))

;;; --- 書きかけの保存 ---

(defun claude-compose--draft-data ()
  "書きかけとして保存する内容を返す。"
  (list :text (claude-compose--input-text)
        ;; 履歴を呼び出している間は、元の書きかけも残す
        :recalled (and claude-compose--recall-index
                       claude-compose--recalled-text)
        :draft (and claude-compose--recall-index
                    claude-compose--recall-draft)))

(defun claude-compose--save-draft ()
  "前回の保存から変わっていれば、入力欄の内容を書きかけとして保存する。"
  (when-let ((buffer (get-buffer claude-compose--input-name)))
    (with-current-buffer buffer
      ;; undo すると未変更の印に戻ることがあるため、印ではなく内容を比べる
      (let ((data (claude-compose--draft-data)))
        (unless (equal data claude-compose--saved-draft)
          (claude-compose--write "draft.eld" data)
          (setq claude-compose--saved-draft data)))
      (set-buffer-modified-p nil))))

;;; --- 入力欄 ---

(defvar claude-compose-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "C-c C-c") #'claude-compose-send)
    (define-key map (kbd "C-c C-d") #'claude-compose-select-destination)
    (define-key map (kbd "C-c C-e") #'claude-compose-list-projects)
    (define-key map (kbd "C-c C-l") #'claude-compose-toggle-history)
    (define-key map (kbd "C-c C-q") #'claude-compose-quit)
    (define-key map (kbd "M-p") #'claude-compose-previous)
    (define-key map (kbd "M-n") #'claude-compose-next)
    map)
  "入力欄のキー。")

(define-derived-mode claude-compose-mode gfm-mode "Claude入力"
  "Claude / Claude Duet に送る文章を書くモード。

\\{claude-compose-mode-map}"
  (setq header-line-format
        '(:eval (claude-compose--escape
                 (format " 送り先: %s   C-c C-c: 貼り付け  C-c C-d: 送り先を変更"
                         (claude-compose--label (claude-compose--destination))))))
  (add-hook 'kill-buffer-hook #'claude-compose--save-draft nil t)
  (add-hook 'kill-emacs-hook #'claude-compose--save-draft)
  (unless claude-compose--draft-timer
    (setq claude-compose--draft-timer
          (run-with-idle-timer 2 t #'claude-compose--save-draft))))

(defun claude-compose--input-buffer ()
  "入力欄のバッファを返す。なければ作り、書きかけを読み込む。"
  (or (get-buffer claude-compose--input-name)
      (let* ((saved (car (claude-compose--read-all "draft.eld")))
             (saved (and (proper-list-p saved) saved))
             (draft (plist-get saved :draft)))
        (with-current-buffer (get-buffer-create claude-compose--input-name)
          (setq default-directory (expand-file-name "~/"))
          (claude-compose-mode)
          (insert (or (plist-get saved :text) ""))
          (set-buffer-modified-p nil)
          (setq buffer-undo-list nil
                claude-compose--recall-index (and (plist-get saved :recalled)
                                                  (stringp draft)
                                                  -1)
                claude-compose--recalled-text (plist-get saved :recalled)
                claude-compose--recall-draft (or draft "")
                claude-compose--saved-draft (claude-compose--draft-data))
          (current-buffer)))))

(defun claude-compose--history-buffer ()
  "履歴のバッファを返す。なければ作る。"
  (or (get-buffer claude-compose--history-name)
      (with-current-buffer (get-buffer-create claude-compose--history-name)
        (claude-compose-history-mode)
        (claude-compose--render-history)
        (current-buffer))))

(defun claude-compose--show-history-window ()
  "選択中のウィンドウを上下に分け、上に履歴を表示する。"
  (let* ((input (selected-window))
         (window (split-window input
                               (max window-min-height
                                    (floor (* 0.6 (window-total-height input))))
                               'above)))
    (set-window-buffer window (claude-compose--history-buffer))
    (set-window-point window
                      (with-current-buffer (window-buffer window) (point-max)))))

(defun claude-compose--show ()
  "入力欄を選ぶ。表示されていなければ、上に履歴、下に入力欄を並べる。"
  (let* ((buffer (claude-compose--input-buffer))
         (window (get-buffer-window buffer)))
    (if window
        (select-window window)
      ;; 履歴や一覧が表示されている間は、開く前の配置を上書きしない
      (unless (and claude-compose--saved-windows
                   (seq-some #'get-buffer-window
                             (list claude-compose--history-name
                                   claude-compose--projects-name)))
        (setq claude-compose--saved-windows (current-window-configuration)))
      (let ((ignore-window-parameters t))
        (delete-other-windows))
      (set-window-dedicated-p nil nil)
      (switch-to-buffer buffer)
      (claude-compose--show-history-window))))

(defun claude-compose-toggle-history ()
  "履歴の表示と非表示を切り替える。"
  (interactive)
  (if-let ((window (get-buffer-window claude-compose--history-name)))
      (delete-window window)
    (claude-compose--show-history-window)))

(defun claude-compose-quit ()
  "入力欄を閉じ、開く前のウィンドウ配置に戻す。書きかけは残る。"
  (interactive)
  (claude-compose--save-draft)
  (if claude-compose--saved-windows
      (set-window-configuration claude-compose--saved-windows)
    (bury-buffer))
  (setq claude-compose--saved-windows nil))

;;;###autoload
(defun claude-compose ()
  "Claude 向けの入力欄を開く。選択範囲があれば入力欄に取り込む。"
  (interactive)
  (let ((text (when (and (use-region-p)
                         (not (derived-mode-p 'claude-compose-mode)))
                (string-trim-right
                 (buffer-substring-no-properties (region-beginning) (region-end))))))
    (when text
      (deactivate-mark))
    (claude-compose--show)
    (when text
      ;; 書きかけがあれば、消さずに後ろへ加える
      (widen)
      (goto-char (point-max))
      (skip-chars-backward " \t\n")
      (delete-region (point) (point-max))
      (unless (bobp)
        (insert "\n\n"))
      (insert text))))

;;; --- プロジェクトの一覧の画面 ---

(defun claude-compose--project-entries ()
  "一覧に表示する項目を返す。"
  (mapcar (lambda (project)
            (list (car project) (vector (car project) (cdr project))))
          (claude-compose--projects)))

(defun claude-compose--project-at-point ()
  "カーソル位置のプロジェクト名を返す。"
  (or (tabulated-list-get-id)
      (user-error "ここにプロジェクトはありません")))

(defun claude-compose-project-add ()
  "コピーしてある claude.ai の URL を、名前を付けて登録する。"
  (interactive)
  (let* ((copied (ignore-errors (substring-no-properties (current-kill 0))))
         (link (or (and copied (claude-compose--link copied))
                   (claude-compose--link (read-string "プロジェクトの URL: "))
                   (user-error "claude.ai のプロジェクトの URL ではありません")))
         (name (claude-compose--read-project-name
                (format "登録する名前 (%s): " link))))
    (claude-compose--save-projects
     (append (claude-compose--projects) (list (cons name link))))
    (revert-buffer)
    (message "「%s」を登録しました" name)))

(defun claude-compose-project-rename ()
  "カーソル位置のプロジェクトの名前を変える。過去の履歴の名前は変わらない。"
  (interactive)
  (let* ((old (claude-compose--project-at-point))
         (new (claude-compose--read-project-name "新しい名前: " old)))
    (claude-compose--save-projects
     (mapcar (lambda (project)
               (if (equal (car project) old) (cons new (cdr project)) project))
             (claude-compose--projects)))
    (when (equal (cdr (claude-compose--destination)) old)
      (claude-compose--set-destination (cons claude-compose-project-app new)))
    (revert-buffer)))

(defun claude-compose-project-delete ()
  "カーソル位置のプロジェクトの登録を消す。Claude 側には影響しない。"
  (interactive)
  (let ((name (claude-compose--project-at-point)))
    (when (y-or-n-p (format "「%s」の登録を消しますか？（Claude 側のプロジェクトは残ります） " name))
      (claude-compose--save-projects
       (assoc-delete-all name (claude-compose--projects)))
      (when (equal (cdr (claude-compose--destination)) name)
        (claude-compose--set-destination (list claude-compose-project-app)))
      (revert-buffer))))

(defun claude-compose-project-select ()
  "カーソル位置のプロジェクトを送り先にして、入力欄に戻る。"
  (interactive)
  (claude-compose--set-destination
   (cons claude-compose-project-app (claude-compose--project-at-point)))
  (quit-window))

(defvar claude-compose-projects-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "RET") #'claude-compose-project-select)
    (define-key map (kbd "a") #'claude-compose-project-add)
    (define-key map (kbd "r") #'claude-compose-project-rename)
    (define-key map (kbd "d") #'claude-compose-project-delete)
    map)
  "プロジェクトの一覧のキー。")

(define-derived-mode claude-compose-projects-mode tabulated-list-mode "Claudeプロジェクト"
  "送り先のプロジェクトを管理するモード。"
  (setq tabulated-list-format [("名前" 30 t) ("リンク" 0 nil)]
        tabulated-list-entries #'claude-compose--project-entries)
  ;; 列の見出しの代わりに、使い方を表示する
  (setq header-line-format
        " a: コピーした URL を登録  r: 名前を変更  d: 登録を消す  RET: 送り先にする  q: 戻る"))

(defun claude-compose-list-projects ()
  "登録済みのプロジェクトの一覧を、入力欄の場所に開く。"
  (interactive)
  (let ((buffer (get-buffer-create claude-compose--projects-name)))
    (with-current-buffer buffer
      (claude-compose-projects-mode)
      (tabulated-list-print))
    (switch-to-buffer buffer)))

(provide 'claude-compose)
;;; claude-compose.el ends here
