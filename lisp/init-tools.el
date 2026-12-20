;;; init-tools.el --- Development tools -*- lexical-binding: t; -*-

;; --- VC (built-in, Git-only for speed) ---
(setq vc-handled-backends '(Git)
      vc-follow-symlinks t
      vc-git-diff-switches '("--patch-with-stat" "--histogram")
      vc-git-print-log-follow t
      vc-annotate-display-mode 'scale
      vc-async-checkin t
      vc-dir-save-some-buffers-on-revert t
      vc-use-incoming-outgoing-prefixes t)

(defun kp/vc-diff-dwim ()
  "Show diff of unsaved buffer edits against disk, or VC diff against HEAD."
  (interactive)
  (if (and (buffer-file-name) (buffer-modified-p))
      (diff-buffer-with-file (current-buffer))
    (call-interactively #'vc-diff)))

(defun kp/vc-annotate-apply-theme-colors (&rest _)
  "Sync `vc-annotate-color-map' age gradient with the active Hanji/Modus palette."
  (when (and (featurep 'vc-annotate)
             (fboundp 'modus-themes-get-color-value))
    (let ((fg-dim (modus-themes-get-color-value 'fg-dim)))
      (when (stringp fg-dim)
        (setq vc-annotate-background-mode nil
              vc-annotate-very-old-color fg-dim
              vc-annotate-color-map
              `(( 20. . ,(modus-themes-get-color-value 'red))
                ( 40. . ,(modus-themes-get-color-value 'red-cooler))
                ( 60. . ,(modus-themes-get-color-value 'red-warmer))
                ( 80. . ,(modus-themes-get-color-value 'yellow-warmer))
                (100. . ,(modus-themes-get-color-value 'yellow))
                (120. . ,(modus-themes-get-color-value 'yellow-cooler))
                (140. . ,(modus-themes-get-color-value 'green-warmer))
                (160. . ,(modus-themes-get-color-value 'green))
                (180. . ,(modus-themes-get-color-value 'green-cooler))
                (200. . ,(modus-themes-get-color-value 'cyan-cooler))
                (220. . ,(modus-themes-get-color-value 'cyan-warmer))
                (240. . ,(modus-themes-get-color-value 'cyan))
                (260. . ,(modus-themes-get-color-value 'blue-warmer))
                (280. . ,(modus-themes-get-color-value 'blue))
                (300. . ,(modus-themes-get-color-value 'blue-cooler))
                (320. . ,(modus-themes-get-color-value 'blue-intense))
                (340. . ,(modus-themes-get-color-value 'magenta-cooler))
                (360. . ,fg-dim)))))))

(with-eval-after-load 'vc-annotate
  (kp/vc-annotate-apply-theme-colors)
  (add-hook 'enable-theme-functions #'kp/vc-annotate-apply-theme-colors))

;; --- Magit ---
(use-package magit
  :defer t
  :commands (magit-status magit-log-current magit-blame magit-list-repositories)
  :init
  ;; Set in `:init' so `magit-list-repositories' (in `magit-repos.el') works
  ;; before `magit.el' itself is loaded.  Depth 1 skips scratch `try/*' and worktrees.
  (setq magit-repository-directories
        '(("~/org" . 0)
          ("~/workspace" . 1)
          ("~/workspace/simulation" . 1)
          ("~/.config/emacs" . 0)
          ("~/.config/nvim" . 0)))
  (with-eval-after-load 'magit-repos
    (setq magit-repolist-columns
          `(("Name" 25 ,#'magit-repolist-column-ident)
            ("Version" 15 ,#'magit-repolist-column-version
             ((:sort magit-repolist-version<)))
            ("Unpulled" 10 ,#'magit-repolist-column-unpulled-from-upstream
             ((:help-echo "Upstream changes not in branch")
              (:right-align t)
              (:sort <)))
            ("Unpushed" 10 ,#'magit-repolist-column-unpushed-to-upstream
             ((:help-echo "Local changes not in upstream")
              (:right-align t)
              (:sort <)))
            ("Path" 99 ,#'magit-repolist-column-path))))
  :config
  (setq magit-save-repository-buffers 'dontask
        magit-revision-show-gravatars '("^Author:     " . "^Commit:     ")
        magit-diff-refine-hunk t
        magit-diff-refine-ignore-whitespace t
        magit-log-auto-more t
        magit-section-visibility-indicators '((" ▼" . t))
        git-commit-summary-max-length 72)
  (with-eval-after-load 'kp-icons
    (setq magit-format-file-function #'kp-icons-magit-format-file)))

;; --- Ediff ---
(defun kp/ediff-visible-buffers ()
  "Run `ediff-buffers' on the two visible windows in the current frame."
  (interactive)
  (let ((wins (window-list nil 'no-minibuf)))
    (unless (= (length wins) 2)
      (user-error "Need exactly 2 visible windows (found %d)" (length wins)))
    (ediff-buffers (window-buffer (nth 0 wins))
                   (window-buffer (nth 1 wins)))))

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

(defun kp/eglot-disable-watched-files-on-macos (caps)
  "Disable LSP `didChangeWatchedFiles' dynamic registration on macOS.
macOS GNU Emacs clamps RLIMIT_NOFILE to FD_SETSIZE (1024), so kqueue
file-notify watches exhaust FDs on large repos, and rejecting
`client/registerCapability' via `eglot-max-file-watches' causes servers
such as pyright-langserver to exit with status 1."
  (when-let* ((ws (plist-get caps :workspace))
              (dwf (plist-get ws :didChangeWatchedFiles)))
    (plist-put dwf :dynamicRegistration :json-false))
  caps)

(with-eval-after-load 'eglot
  (when (eq system-type 'darwin)
    (advice-add 'eglot-client-capabilities :filter-return
                #'kp/eglot-disable-watched-files-on-macos))
  (add-to-list 'eglot-server-programs '((python-mode python-ts-mode) . ("ruff" "server")))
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
  (setf (alist-get 'python-mode apheleia-mode-alist) '(ruff-isort ruff))
  (setf (alist-get 'python-ts-mode apheleia-mode-alist) '(ruff-isort ruff))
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

;; --- Shell & Comint ---
(with-eval-after-load 'comint
  (add-hook 'comint-output-filter-functions #'comint-osc-process-output)
  (add-hook 'comint-output-filter-functions #'comint-truncate-buffer)
  (setq comint-buffer-maximum-size 9999
        comint-prompt-read-only t
        comint-input-ignoredups t))

(with-eval-after-load 'shell
  (define-key shell-mode-map (kbd "C-r") #'consult-history)
  (evil-define-key 'insert shell-mode-map (kbd "C-r") #'consult-history))

;; --- Proced (built-in process monitor) ---
(with-eval-after-load 'proced
  (setq proced-auto-update-flag 'visible
        proced-enable-color-flag t
        proced-auto-update-interval 5
        proced-descend t
        proced-filter 'user))

;; --- Dired (macOS-tailored + Prot essentials, subtree, and preview) ---
(defvar kp/dired-limit-history nil
  "Minibuffer history for `kp/dired-limit-regexp'.")

(defun kp/dired-limit-regexp (regexp omit)
  "Filter the current Dired buffer to entries matching REGEXP.
With prefix argument OMIT, exclude matching entries instead.
Restore all entries with `revert-buffer' (`g')."
  (interactive
   (list (read-regexp (if current-prefix-arg
                          "Omit files matching REGEXP: "
                        "Keep files matching REGEXP: ")
                      nil 'kp/dired-limit-history)
         current-prefix-arg))
  (dired-mark-files-regexp regexp)
  (unless omit (dired-toggle-marks))
  (dired-do-kill-lines))

(defun kp/dired-open-directory-externally ()
  "Open the current Dired directory in Finder (macOS) or xdg-open."
  (interactive)
  (unless (derived-mode-p 'dired-mode)
    (user-error "Not in a Dired buffer"))
  (let ((cmd (if (eq system-type 'darwin) "open" "xdg-open")))
    (call-process cmd nil 0 nil (expand-file-name default-directory))))

(with-eval-after-load 'dired
  (require 'dired-aux)
  (require 'dired-x)
  (setq dired-no-confirm t
        dired-hide-details-hide-symlink-targets t
        dired-recursive-copies 'always
        dired-recursive-deletes 'always
        dired-listing-switches "-AGFhlv --group-directories-first --time-style=long-iso"
        dired-dwim-target t
        dired-auto-revert-buffer #'dired-directory-changed-p
        dired-do-revert-buffer (lambda (dir) (not (file-remote-p dir)))
        dired-make-directory-clickable t
        dired-free-space nil
        dired-mouse-drag-files t
        dired-isearch-filenames 'dwim
        dired-create-destination-dirs 'ask
        dired-create-destination-dirs-on-trailing-dirsep t
        dired-vc-rename-file t
        dired-clean-up-buffers-too t
        dired-clean-confirm-killing-deleted-buffers t
        dired-x-hands-off-my-keys t
        dired-guess-shell-alist-user
        (if (eq system-type 'darwin)
            '((".*" "open"))
          '((".*" "xdg-open"))))
  (define-key dired-mode-map (kbd "C-+") #'dired-create-empty-file)
  (define-key dired-mode-map (kbd "C-<return>") #'dired-do-open)
  (define-key dired-mode-map (kbd "C-M-<return>") #'kp/dired-open-directory-externally)
  (define-key dired-mode-map (kbd "C-c C-l") #'kp/dired-limit-regexp)
  (define-key dired-mode-map (kbd "C-x v v") #'dired-vc-next-action)
  (with-eval-after-load 'evil
    (evil-define-key 'normal dired-mode-map
      (kbd "gl") #'kp/dired-limit-regexp
      (kbd "C-<return>") #'dired-do-open
      (kbd "C-M-<return>") #'kp/dired-open-directory-externally)))

(with-eval-after-load 'wdired
  (setq wdired-allow-to-change-permissions t
        wdired-create-parent-directories t))

(add-hook 'dired-mode-hook #'dired-hide-details-mode)
(add-hook 'dired-mode-hook #'hl-line-mode)

(use-package dired-subtree
  :defer t
  :after dired
  :config
  (setq dired-subtree-use-backgrounds nil)
  (define-key dired-mode-map (kbd "<tab>") #'dired-subtree-toggle)
  (define-key dired-mode-map (kbd "TAB") #'dired-subtree-toggle)
  (define-key dired-mode-map (kbd "<backtab>") #'dired-subtree-remove)
  (define-key dired-mode-map (kbd "S-TAB") #'dired-subtree-remove)
  (with-eval-after-load 'evil
    (evil-define-key 'normal dired-mode-map
      (kbd "<tab>") #'dired-subtree-toggle
      (kbd "TAB") #'dired-subtree-toggle
      (kbd "<backtab>") #'dired-subtree-remove
      (kbd "S-TAB") #'dired-subtree-remove)))

(use-package dired-preview
  :defer t
  :after dired
  :config
  (setq dired-preview-trigger-on-start nil
        dired-preview-delay 0.35
        dired-preview-max-size (* 10 1024 1024)
        dired-preview-ignored-extensions
        '("gz" "zst" "tar" "xz" "rar" "zip" "7z" "iso" "dmg" "pkg"
          "mp4" "mov" "mkv" "webm" "epub")
        dired-preview-display-action-alist #'dired-preview-display-action-alist-below)
  (define-key dired-mode-map (kbd "V") #'dired-preview-mode)
  (with-eval-after-load 'evil
    ;; Keep `V' for `evil-visual-line'; bind `P' for preview in normal state.
    (evil-define-key 'normal dired-mode-map
      (kbd "P") #'dired-preview-mode))
  (add-hook 'dired-mode-hook
            (lambda ()
              (when (string-match-p "/\\(Pictures\\|figures\\|screenshots\\)/" default-directory)
                (dired-preview-mode 1)))))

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

;; --- Compilation (built-in ANSI color filter) ---
(with-eval-after-load 'compile
  (require 'ansi-color)
  (add-hook 'compilation-filter-hook #'ansi-color-compilation-filter))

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
