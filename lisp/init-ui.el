;;; init-ui.el --- UI, theme, and editor defaults -*- lexical-binding: t; -*-

;; --- Theme ---
;; hanji-themes requires modus-themes (>= 5.2.0). Emacs 31 ships Modus only as
;; theme files under etc/themes, which `require' cannot load, so install the
;; package explicitly. The local checkout below gives package.el no dependency
;; information; without this line modus-themes is missing on a fresh machine.
(use-package modus-themes
  :ensure t
  :defer t)

;; Prefer the local emacs-hanji checkout; install from GitHub only when it is
;; absent. Loading hanji-themes adds its folder to `custom-theme-load-path'.
(let ((dir (expand-file-name "~/workspace/emacs-hanji")))
  (if (file-directory-p dir)
      (add-to-list 'load-path dir)
    (unless (package-installed-p 'hanji-themes)
      (package-vc-install
       '(hanji-themes :url "https://github.com/iParkHanji/emacs-hanji")))))
(use-package hanji-themes
  :ensure nil
  :demand t
  :config
  ;; Hanji is built on Modus Themes, so fonts and heading sizes come from the
  ;; modus-themes-* options; set them before the theme loads.
  (setq modus-themes-mixed-fonts t
        modus-themes-variable-pitch-ui nil
        modus-themes-headings
        '((0 . (variable-pitch 1.6))
          (1 . (variable-pitch 1.5))
          (2 . (variable-pitch 1.4))
          (3 . (variable-pitch 1.3))
          (4 . (variable-pitch 1.2))
          (t . (variable-pitch 1.1)))
        hanji-themes-to-toggle '(hanji-light hanji-dark)))

;; Built-in padding (replaces spacious-padding package)
(setq-default left-fringe-width 20
              right-fringe-width 20)
(modify-all-frames-parameters '((internal-border-width . 15)
                                (right-divider-width . 1)))

(defvar kp/last-system-appearance nil
  "Last OS appearance (`dark' or `light') applied by `kp/apply-appearance'.")

(defvar kp/appearance-check-process nil
  "In-flight async process polling macOS appearance.")

(defvar kp/appearance-timer nil
  "Repeating timer for async macOS appearance polling.")

(defun kp/sync-ns-frame-appearance (&rest _)
  "Sync macOS GUI frame titlebar appearance with the active Hanji theme."
  (when (eq system-type 'darwin)
    (let ((ns-mode (if (eq (car custom-enabled-themes) 'hanji-dark) 'dark 'light)))
      (setf (alist-get 'ns-appearance default-frame-alist) ns-mode)
      (dolist (f (frame-list))
        (when (eq (framep f) 'ns)
          (set-frame-parameter f 'ns-appearance ns-mode))))))

(defun kp/system-appearance-sync ()
  "Return `dark' or `light' for the current OS appearance.
Checks macOS appearance on `darwin'; other OSes default to `light'."
  (if (eq system-type 'darwin)
      (cond
       ((boundp 'ns-system-appearance)
        (if (eq (symbol-value 'ns-system-appearance) 'dark) 'dark 'light))
       ((executable-find "defaults")
        (if (zerop (call-process "defaults" nil nil nil "read" "-g" "AppleInterfaceStyle"))
            'dark
          'light))
       (t 'light))
    'light))

(defun kp/apply-appearance (appearance &optional force)
  "Switch between `hanji-dark' and `hanji-light' when APPEARANCE changes.
With non-nil FORCE (or when no theme is enabled yet), apply even if
APPEARANCE matches `kp/last-system-appearance'."
  (let ((mode (if (eq appearance 'dark) 'dark 'light)))
    (when (or force
              (null kp/last-system-appearance)
              (not (eq mode kp/last-system-appearance)))
      (setq kp/last-system-appearance mode)
      (let ((target (if (eq mode 'dark) 'hanji-dark 'hanji-light)))
        (unless (eq (car custom-enabled-themes) target)
          (mapc #'disable-theme custom-enabled-themes)
          (load-theme target :no-confirm))
        (kp/sync-ns-frame-appearance)))))

(defun kp/setup-theme (&optional force)
  "Sync the Emacs theme with OS appearance (`hanji-dark' or `hanji-light').
When called interactively or with non-nil FORCE, re-sync even after a
manual `hanji-themes-toggle'."
  (interactive "P")
  (kp/apply-appearance (kp/system-appearance-sync)
                       (or force (called-interactively-p 'any)
                           (null custom-enabled-themes))))

(defun kp/sync-theme-async (&rest _)
  "Check macOS appearance asynchronously and switch theme if it changed."
  (when (and (eq system-type 'darwin)
             (not (process-live-p kp/appearance-check-process))
             (executable-find "defaults"))
    (setq kp/appearance-check-process
          (make-process
           :name "kp-appearance-check"
           :command '("defaults" "read" "-g" "AppleInterfaceStyle")
           :noquery t
           :connection-type 'pipe
           :sentinel
           (lambda (proc _event)
             (when (memq (process-status proc) '(exit signal))
               (kp/apply-appearance
                (if (zerop (process-exit-status proc)) 'dark 'light))))))))

(defun kp/sync-theme-on-focus (&rest _)
  "Sync theme with macOS appearance when an Emacs frame gains focus."
  (when (catch 'focused
          (dolist (f (frame-list))
            (when (frame-focus-state f) (throw 'focused t))))
    (kp/sync-theme-async)))

(when (eq system-type 'darwin)
  (with-eval-after-load 'hanji-themes
    (advice-add 'hanji-themes-toggle :after #'kp/sync-ns-frame-appearance)))

(when (and (eq system-type 'darwin) (not noninteractive))
  (if (boundp 'ns-system-appearance-change-functions)
      (add-hook 'ns-system-appearance-change-functions #'kp/apply-appearance)
    (add-function :after after-focus-change-function #'kp/sync-theme-on-focus)
    (when (timerp kp/appearance-timer)
      (cancel-timer kp/appearance-timer))
    (setq kp/appearance-timer (run-with-timer 15 15 #'kp/sync-theme-async))))

;; macOS NS port limitation (bug#44794, related since 2004):
;; menu-bar-mode, default-frame-alist, and early-init.el are all
;; insufficient — the NS port forcibly re-enables the menu bar on
;; every new frame creation (nsterm.m/nsfns.m clobbers frame params).
;; The ONLY reliable fix is `set-frame-parameter' called AFTER the
;; frame exists, via `server-after-make-frame-hook'.
;; Track: https://lists.gnu.org/archive/html/bug-gnu-emacs/2020-12/msg01304.html
(defun kp/disable-menu-bar (&rest _)
  "Disable menu bar on the selected frame (macOS NS workaround)."
  (set-frame-parameter nil 'menu-bar-lines 0))

(menu-bar-mode -1)

(if (daemonp)
    (progn
      (add-hook 'server-after-make-frame-hook #'kp/setup-theme)
      (add-hook 'server-after-make-frame-hook #'kp/disable-menu-bar))
  (add-hook 'after-init-hook #'kp/setup-theme))

;; --- Fonts ---
(setq default-input-method "korean-hangul")

(defun kp/setup-fontsets ()
  "Set up hangul, emoji, and symbol fontsets for graphical frames."
  (when (display-graphic-p)
    (set-fontset-font "fontset-default" 'hangul (font-spec :family "Paperlogy"))
    (set-fontset-font "fontset-default" 'emoji (font-spec :family "Apple Color Emoji"))
    (set-fontset-font "fontset-default" 'symbol (font-spec :family "Symbols Nerd Font Mono") nil 'prepend)
    (let ((fp-fontset (if (query-fontset "fontset-fixedpitch")
                          "fontset-fixedpitch"
                        (create-fontset-from-fontset-spec
                         "-*-Iosevka SS14-*-*-*-*-18-*-*-*-*-*-fontset-fixedpitch"))))
      (set-fontset-font fp-fontset 'hangul (font-spec :family "NanumGothicCoding"))
      (set-fontset-font fp-fontset 'emoji (font-spec :family "Apple Color Emoji"))
      (set-fontset-font fp-fontset 'symbol (font-spec :family "Symbols Nerd Font Mono") nil 'prepend)
      (set-face-attribute 'fixed-pitch nil :fontset fp-fontset))))

(if (daemonp)
    (add-hook 'server-after-make-frame-hook #'kp/setup-fontsets)
  (add-hook 'after-init-hook #'kp/setup-fontsets))

;; --- Icons & Native Modeline (Prot-inspired, zero external deps) ---
(require 'kp-icons)
(require 'kp-modeline)

(defun kp/sync-ui-theme-faces (&rest _)
  "Keep `kp-icons' and `kp-modeline' synced with the active Hanji/Modus theme."
  (kp-icons-apply-theme-faces)
  (kp-modeline-apply-theme-faces))

(add-hook 'enable-theme-functions #'kp/sync-ui-theme-faces)
(kp-icons-dired-mode 1)
(kp-icons-xref-mode 1)
(kp-icons-tab-bar-mode 1)
(kp-modeline-mode 1)
(kp/sync-ui-theme-faces)

;; --- Editor defaults & Emacs 30/31 essentials ---
(setq display-line-numbers-type 'relative
      make-backup-files nil
      confirm-kill-emacs nil)
(global-display-line-numbers-mode 1)

(setq-default fill-column 120
              sentence-end-double-space nil
              tab-width 2)

(setq bookmark-save-flag 1
      bookmark-fringe-mark nil
      global-auto-revert-non-file-buffers t
      auto-revert-verbose nil
      delete-by-moving-to-trash t
      window-combination-resize t
      x-stretch-cursor t
      set-mark-command-repeat-pop t
      reb-re-syntax 'string
      undo-limit 80000000
      auto-save-default t
      truncate-string-ellipsis "…"
      password-cache-expiry nil
      scroll-margin 2
      help-window-select t
      help-window-keep-selected t
      kill-do-not-save-duplicates t
      save-interprogram-paste-before-kill t
      remote-file-name-inhibit-auto-save t
      remote-file-name-inhibit-delete-by-moving-to-trash t
      echo-keystrokes-help nil
      epa-keys-select-method 'minibuffer
      delete-pair-push-mark t
      repeat-exit-timeout 5
      repeat-exit-key "<escape>"
      repeat-echo-function #'ignore
      which-func-modes '(prog-mode org-mode)
      which-func-display 'mode
      which-func-unknown ""
      display-time-format " %a %m-%d %H:%M "
      display-time-default-load-average nil
      display-time-string-forms
      '((propertize (format-time-string display-time-format now)
                    'face '(kp-modeline-indicator-small display-time-date-and-time)
                    'help-echo (format-time-string "%a %b %e, %Y" now)))
      insert-directory-program (if (executable-find "gls") "gls" "ls"))

;; Deferred global modes
(add-hook 'after-init-hook
          (lambda ()
            (pixel-scroll-precision-mode 1)
            (unless noninteractive (xterm-mouse-mode 1))
            (global-visual-line-mode 1)
            (global-subword-mode 1)
            (repeat-mode 1)
            (which-function-mode 1)
            (display-time-mode 1)
            (file-name-shadow-mode 1)
            (savehist-mode 1)
            (recentf-mode 1)
            (run-with-idle-timer 2 nil #'global-auto-revert-mode 1)))

;; Persist registers and kill ring
(with-eval-after-load 'savehist
  (add-to-list 'savehist-additional-variables 'register-alist)
  (add-to-list 'savehist-additional-variables 'kill-ring))

;; --- Highlight TODO/FIXME/HACK keywords (built-in font-lock) ---
(defun kp/add-todo-keywords ()
  "Highlight TODO/FIXME/HACK/NOTE keywords in comments."
  (font-lock-add-keywords nil
    '(("\\<\\(TODO\\|FIXME\\|HACK\\|NOTE\\|XXX\\):" 1 'warning prepend))))
(add-hook 'prog-mode-hook #'kp/add-todo-keywords)

;; --- Diff-hl (vc gutter) ---
(defun kp/diff-hl-setup ()
  "Show git changes in this file buffer: fringe in a GUI frame, margin in a terminal.
A terminal has no fringe, so without the margin the signs would not show."
  (turn-on-diff-hl-mode)
  (when (and (bound-and-true-p diff-hl-mode) (not (display-graphic-p)))
    (diff-hl-margin-local-mode 1)))

(use-package diff-hl
  :defer t
  :hook ((find-file . kp/diff-hl-setup)
         (dired-mode . diff-hl-dired-mode)
         (magit-post-refresh . diff-hl-magit-post-refresh)
         (diff-hl-mode . evil-normalize-keymaps))
  :config
  (require 'diff-hl-margin)
  (setq diff-hl-draw-borders nil
        diff-hl-update-async t)
  (diff-hl-flydiff-mode 1)              ; signs follow unsaved edits, not only saves
  ;; Same keys as Neovim's gitsigns; only in buffers that show signs.
  (with-eval-after-load 'evil
    (evil-define-key 'normal diff-hl-mode-map
      (kbd "]g") #'diff-hl-next-hunk
      (kbd "[g") #'diff-hl-previous-hunk
      (kbd "gh") #'diff-hl-show-hunk
      (kbd "gs") #'diff-hl-stage-current-hunk)))

;; --- Pulse on navigation (built-in pulse.el) ---
(defun kp/pulse-line (&rest _)
  "Briefly highlight current line."
  (pulse-momentary-highlight-one-line (point)))
(dolist (fn '(recenter-top-bottom scroll-up-command scroll-down-command
              other-window windmove-do-window-select))
  (advice-add fn :after #'kp/pulse-line))

;; --- Tab-bar (workspaces) ---
(setq tab-bar-show 1)
(tab-bar-mode 1)

;; --- Shell environment (fix PATH for GUI / daemon) ---
;; Read cached PATH from file instead of spawning a full shell (saves ~5s).
;; Cache is written by shell rc: echo "$PATH" > ~/.config/emacs/path-cache
(let ((cache-file (expand-file-name "path-cache" user-emacs-directory)))
  (when (and (or (daemonp) (memq window-system '(mac ns x)))
             (file-exists-p cache-file))
    (let ((cached-path (string-trim
                        (with-temp-buffer
                          (insert-file-contents cache-file)
                          (buffer-string)))))
      (setenv "PATH" cached-path)
      (setq exec-path (append (parse-colon-path cached-path) (list exec-directory))))))

(let ((bash-path (or (executable-find "bash") "/bin/bash")))
  (setq shell-file-name bash-path
        explicit-shell-file-name bash-path))

;; --- Auth source ---
(with-eval-after-load 'auth-source
  (setq auth-sources (nreverse auth-sources)))

;; --- Server ---
(setq server-socket-dir (expand-file-name "server" user-emacs-directory))
(add-hook 'after-init-hook
          (lambda ()
            (unless (file-directory-p server-socket-dir)
              (make-directory server-socket-dir t))
            (set-file-modes server-socket-dir #o700)
            (require 'server)
            (unless (or (daemonp) (server-running-p))
              (server-start))))

;; --- Daemon warm-up: pre-init macOS GUI so first emacsclient -c is instant ---
;; Without this, first emacsclient -c is slow (~3-5s) because macOS
;; Cocoa stack + theme + fontsets all initialize on first GUI frame.
;; server-after-make-frame-hook only fires for emacsclient, so we call
;; the setup functions directly on the warm-up frame.
(when (and (daemonp) (eq system-type 'darwin))
  (run-with-timer 3 nil
    (lambda ()
      (unless (memq 'ns (mapcar #'framep (frame-list)))
        (condition-case err
            (let ((frame (make-frame '((window-system . ns)
                                       (visibility . nil)))))
              (with-selected-frame frame
                (kp/setup-theme)
                (kp/setup-fontsets))
              (run-with-timer 2 nil #'delete-frame frame))
          (error (message "Warm-up failed: %s" err)))))))

;; --- Color preview ---
(use-package rainbow-mode
  :ensure t
  :hook (prog-mode css-mode html-mode conf-mode))

(provide 'init-ui)
