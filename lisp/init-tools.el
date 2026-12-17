;;; init-tools.el --- Development tools -*- lexical-binding: t; -*-

;; --- Magit ---
(use-package magit
  :defer t
  :commands (magit-status magit-log-current magit-blame)
  :config
  (setq magit-repository-directories '(("~/org" . 2) ("~/.dotfiles" . 3) ("~/workspace" . 3))
        magit-save-repository-buffers 'dontask
        magit-revision-show-gravatars '("^Author:     " . "^Commit:     ")))

;; --- Ediff ---
(with-eval-after-load 'ediff
  (setq ediff-split-window-function #'split-window-horizontally
        ediff-window-setup-function #'ediff-setup-windows-plain
        ediff-merge-revisions-with-ancestor t
        ediff-show-clashes-only t)
  (defvar kp/ediff-last-windows nil)
  (defun kp/store-pre-ediff-winconfig ()
    (setq kp/ediff-last-windows (current-window-configuration)))
  (defun kp/restore-pre-ediff-winconfig ()
    (set-window-configuration kp/ediff-last-windows))
  (add-hook 'ediff-before-setup-hook #'kp/store-pre-ediff-winconfig)
  (add-hook 'ediff-quit-hook #'kp/restore-pre-ediff-winconfig))

;; --- Eglot (built-in) ---
(defun kp/eglot-ensure-safe ()
  "Start eglot only when an interactive client frame exists (prevents daemon freeze)."
  (when (or (not (daemonp))
            (cl-some (lambda (f)
                       (or (display-graphic-p f)
                           (frame-parameter f 'tty-type)))
                     (frame-list)))
    (eglot-ensure)))

(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs '(latex-mode . ("texlab")))
  (add-to-list 'eglot-server-programs '(sql-mode . ("sqls"))))

;; --- Treesit-auto (auto-install grammars, deferred to after-init) ---
(use-package treesit-auto
  :hook (after-init . global-treesit-auto-mode)
  :config
  (setq treesit-auto-install 'prompt))

;; --- Envrc (direnv integration) ---
(use-package envrc
  :demand t
  :config
  (envrc-global-mode 1))

;; --- Apheleia (async formatting) ---
(use-package apheleia
  :defer t
  :hook (prog-mode . apheleia-mode)
  :config
  (setf (alist-get 'sqlfluff apheleia-formatters) '("sqlfluff" "fix" "--dialect" "oracle" "-"))
  (add-to-list 'apheleia-mode-alist '(sql-mode . sqlfluff)))

;; --- PDF-tools ---
(use-package pdf-tools
  :defer t
  :mode ("\\.pdf\\'" . pdf-view-mode)
  :config
  (pdf-tools-install-noverify)
  (setq-default pdf-view-display-size 'fit-page))

;; --- Editorconfig (built-in since Emacs 30) ---
(editorconfig-mode 1)

;; --- Flymake (built-in, eglot + silverplate use it) ---

;; --- Vundo (visual undo) ---
(use-package vundo
  :defer t
  :commands vundo)

;; --- Trim trailing whitespace (built-in) ---
(add-hook 'before-save-hook #'delete-trailing-whitespace)

;; --- Shell ---
(with-eval-after-load 'shell
  (define-key shell-mode-map (kbd "C-r") #'consult-history)
  (evil-define-key 'insert shell-mode-map (kbd "C-r") #'consult-history))

;; --- Dired ---
(with-eval-after-load 'dired
  (setq dired-no-confirm t
        dired-hide-details-hide-symlink-targets t
        dired-recursive-copies 'always
        dired-recursive-deletes 'always
        dired-listing-switches "-AGFhlv --group-directories-first --time-style=long-iso"
        dired-dwim-target t
        dired-auto-revert-buffer #'dired-directory-changed-p
        dired-make-directory-clickable t
        dired-free-space nil
        dired-mouse-drag-files t
        dired-guess-shell-alist-user
        '(("\\.\\(png\\|jpe?g\\|tiff\\)" "feh" "open")
          ("\\.\\(mp[34]\\|m4a\\|ogg\\|flac\\|webm\\|mkv\\)" "mpv" "open")
          (".*" "open"))))

(add-hook 'dired-mode-hook #'dired-hide-details-mode)
(add-hook 'dired-mode-hook #'hl-line-mode)

;; --- Isearch ---
(with-eval-after-load 'isearch
  (setq isearch-allow-scroll 'unlimited
        isearch-yank-on-move 'shift
        isearch-repeat-on-direction-change t
        isearch-wrap-pause nil
        isearch-lazy-count t
        lazy-count-prefix-format "(%s/%s) "
        lazy-count-suffix-format nil
        search-whitespace-regexp ".*?"))

;; --- Compilation ---
(with-eval-after-load 'compile
  (require 'ansi-color)
  (defun kp/colorize-compilation-buffer ()
    (when (eq major-mode 'compilation-mode)
      (let ((inhibit-read-only t))
        (ansi-color-apply-on-region compilation-filter-start (point-max)))))
  (add-hook 'compilation-filter-hook #'kp/colorize-compilation-buffer))

;; --- Project ---
(setq project-vc-extra-root-markers '(".project"))
(setq project-key-prompt-style t)

;; --- Elfeed (feeds) ---
;; The feed list (elfeed-org) is found through `rmh-elfeed-org-files', set in the private settings file that
;; post-init.el loads; the database lives in XDG data, outside this repo.
;; Topic tags (lisp/kp-elfeed.el): a new entry whose title or abstract matches one of its area's topics gets the
;; tags `hit' and the topic's tag, and SPC o f then opens on the hits (SPC o F shows everything). The topics are set
;; in the private settings file (`kp/elfeed-area-topics'); with none set, nothing is tagged and SPC o f shows
;; everything.
;; Export (lisp/kp-elfeed.el): after each complete fetch every entry is written to entries.jsonl in the database
;; directory, for tools outside Emacs; `kp/elfeed-export' writes it on demand.
(require 'kp-elfeed)

(defun kp/elfeed-all ()
  "Open elfeed on every unread entry of the last two months, not only the topic hits."
  (interactive)
  (elfeed)
  (elfeed-search-set-filter "@2-months-ago +unread"))

(use-package elfeed
  :defer t
  :commands (elfeed elfeed-update)
  :init
  (setq elfeed-db-directory
        (expand-file-name "elfeed" (or (getenv "XDG_DATA_HOME") "~/.local/share")))
  ;; setq-default: once elfeed is loaded, setting this variable makes it local to the current buffer.
  (setq-default elfeed-search-filter
                (concat "@2-months-ago +unread" (if (or kp/elfeed-area-topics kp/elfeed-hit-topics) " +hit" "")))
  (with-eval-after-load 'general
    (kp/leader-def "of" '(elfeed :wk "feeds")
                   "oF" '(kp/elfeed-all :wk "feeds, all")))
  :config
  (add-hook 'elfeed-new-entry-hook #'kp/elfeed-tag-hit)
  (add-hook 'elfeed-update-hook #'kp/elfeed-export-when-done))

(use-package elfeed-org
  :after elfeed
  :config
  (elfeed-org))

;; Daily fetch at 07:30, in the daemon only (plain sessions and batch runs skip it).
;; If the Mac sleeps through 07:30, the timer fires once on wake. Elfeed saves new entries itself when Emacs is idle.
(defun kp/seconds-until (hour minute)
  "Seconds from now until HOUR:MINUTE next comes round, today or tomorrow.
`run-at-time' reads a number as seconds from now; `encode-time' can return a plain
number (Emacs 31), so pass this, never an absolute time."
  (let* ((now (decode-time))
         (today (encode-time (list 0 minute hour (decoded-time-day now) (decoded-time-month now)
                                   (decoded-time-year now) nil -1 nil)))
         (secs (float-time (time-subtract today nil))))
    (if (> secs 0) secs (+ secs (* 24 60 60)))))

(defvar kp/elfeed-daily-timer nil "Timer of the daily elfeed fetch.")
(when (eq (daemonp) t)
  (when (timerp kp/elfeed-daily-timer) (cancel-timer kp/elfeed-daily-timer))
  (setq kp/elfeed-daily-timer
        (run-at-time (kp/seconds-until 7 30) (* 24 60 60) #'kp/elfeed-daily-update)))

(provide 'init-tools)
