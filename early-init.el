;;; early-init.el --- init.el より前に読み込まれる設定 -*- lexical-binding: t; -*-

;;; --- macOS: Native Compile のリンクエラー対策 ---
;; .eln の作成には Homebrew の gcc に含まれる libemutls_w.a が必要だが、
;; libgccjit がその場所を見つけられず
;;   ld: library 'emutls_w' not found
;; で失敗することがある。場所を明示的に渡し、gcc がない場合は
;; Native Compile を止めて通常のバイトコードで動かす。
;; パッケージの読み込みより先に設定する必要があるため、ここに書く。
(defvar my-homebrew-prefix "/opt/homebrew"
  "Homebrew のインストール先 (Apple Silicon Mac の標準)。")

(defvar native-comp-driver-options)     ; comp.el はまだ読み込まれていない

(when (and (eq system-type 'darwin)
           (fboundp 'native-comp-available-p)
           (native-comp-available-p))
  (let ((lib (car (file-expand-wildcards
                   (concat my-homebrew-prefix
                           "/opt/gcc/lib/gcc/current/gcc/*/*/libemutls_w.a")))))
    (if lib
        ;; "-Wl,-w" は macOS での Emacs の既定値
        (setq native-comp-driver-options
              (list "-Wl,-w"
                    (concat "-L" (directory-file-name (file-name-directory lib)))
                    (concat "-L" my-homebrew-prefix "/lib/gcc/current")))
      (setq native-comp-jit-compilation nil
            native-comp-enable-subr-trampolines nil)
      (message "libemutls_w.a が見つからないため Native Compile を無効にしました (brew install gcc で有効になります)"))))

;;; early-init.el ends here
