;;; init-evil.el --- Evil mode + leader keys -*- lexical-binding: t; -*-

;; Evil mode — Vim keybindings
(use-package evil
  ;; NonGNU ELPA still serves 1.15.0 (2022), which reads `evil-mode-buffers`;
  ;; Emacs 31 no longer defines it, so every startup logs a void-variable
  ;; error from `evil-normal-post-command`. MELPA tracks upstream, which fixed it.
  :pin melpa
  :demand t
  :init
  (setq evil-want-integration t
        evil-want-keybinding nil  ; let evil-collection handle it
        evil-want-C-u-scroll t
        evil-want-C-d-scroll t
        evil-want-C-i-jump nil   ; free TAB for org-cycle in terminal
        evil-split-window-below t
        evil-vsplit-window-right t
        evil-ex-substitute-global t
        evil-move-cursor-back nil
        evil-kill-on-visual-paste nil
        evil-want-fine-undo t
        evil-undo-system 'undo-redo)
  :config
  (evil-mode 1))

;; Evil-collection — evil bindings for 80+ modes (eval-after-load, not eager)
(use-package evil-collection
  :after evil
  :demand t
  :config
  (evil-collection-init))

;; General.el — SPC leader key (preserves Doom muscle memory)
(use-package general
  :demand t
  :config
  (general-create-definer kp/leader-def
    :states '(normal visual motion)
    :keymaps 'override
    :prefix "SPC")
  (general-create-definer kp/local-leader-def
    :states '(normal visual motion)
    :keymaps 'override
    :prefix "SPC m")

  ;; Top-level leader bindings
  ;; Keybindings aligned with Neovim (LazyVim) where possible.
  (kp/leader-def
    "SPC" '(execute-extended-command :wk "M-x")
    "/" '(consult-ripgrep :wk "grep project")   ; matches nvim SPC /
    ":" '(eval-expression :wk "eval")
    "." '(find-file :wk "find file")
    "," '(consult-buffer :wk "switch buffer")

    ;; Buffers
    "b" '(:ignore t :wk "buffer")
    "bb" '(consult-buffer :wk "switch")
    "bn" '(next-buffer :wk "next")
    "bp" '(previous-buffer :wk "previous")
    "bd" '(kill-current-buffer :wk "kill")
    "bm" '(bookmark-set :wk "bookmark set")
    "bs" '(save-buffer :wk "save")
    "bS" '(save-some-buffers :wk "save all")

    ;; Code (LSP) — matches nvim SPC c
    "c" '(:ignore t :wk "code")
    "ca" '(eglot-code-actions :wk "actions")
    "cr" '(eglot-rename :wk "rename")

    ;; Embark (SPC a is the agent bridge, as in Neovim; see init-agents.el)
    "'" '(embark-dwim :wk "embark dwim")
    "e" '(:ignore t :wk "embark")
    "ea" '(embark-act :wk "act")
    "ec" '(embark-collect :wk "collect")
    "ee" '(embark-export :wk "export")
    "el" '(embark-live :wk "live")

    ;; Files
    "f" '(:ignore t :wk "file")
    "ff" '(find-file :wk "find")
    "fd" '(consult-dir :wk "directory")
    "fr" '(consult-recent-file :wk "recent")
    "fs" '(save-buffer :wk "save")
    "fR" '(rename-visited-file :wk "rename")

    ;; Git
    "g" '(:ignore t :wk "git")
    "gg" '(magit-status :wk "status")
    "gl" '(magit-log-current :wk "log")
    "gb" '(magit-blame :wk "blame")
    "gB" '(vc-annotate :wk "vc annotate")
    "gd" '(kp/vc-diff-dwim :wk "diff dwim")
    "ge" '(kp/ediff-visible-buffers :wk "ediff visible")
    "gr" '(magit-list-repositories :wk "repositories")
    "gs" '(diff-hl-stage-current-hunk :wk "stage hunk")
    "gx" '(diff-hl-revert-hunk :wk "revert hunk")

    ;; Help
    "h" '(:ignore t :wk "help")
    "hf" '(describe-function :wk "function")
    "hv" '(describe-variable :wk "variable")
    "hk" '(describe-key :wk "key")

    ;; Insert
    "i" '(:ignore t :wk "insert")

    ;; Open
    "o" '(:ignore t :wk "open")
    "oa" '(consult-org-agenda :wk "agenda")
    "op" '(project-dired :wk "project dired")

    ;; Project
    "p" '(:ignore t :wk "project")
    "pp" '(project-switch-project :wk "switch")
    "pf" '(project-find-file :wk "find file")
    "ps" '(consult-ripgrep :wk "search")

    ;; Search — aligned with nvim SPC s
    "s" '(:ignore t :wk "search")
    "sb" '(consult-bookmark :wk "bookmark")
    "sd" '(consult-flymake :wk "diagnostics")       ; was SPC dd
    "sD" '(flymake-show-diagnostics-buffer :wk "buf diagnostics") ; was SPC dl
    "sF" '(consult-fd :wk "fd find")
    "sg" '(consult-ripgrep :wk "grep")              ; matches nvim SPC sg
    "sG" '(consult-git-grep :wk "git grep")         ; was SPC sg
    "si" '(consult-imenu :wk "imenu")
    "sm" '(consult-mark :wk "mark")
    "sM" '(consult-global-mark :wk "global mark")
    "so" '(consult-outline :wk "outline")
    "sr" '(project-query-replace-regexp :wk "search replace") ; matches nvim SPC sr
    "ss" '(consult-line :wk "line")
    "st" '(consult-ripgrep-todo :wk "todo")          ; matches nvim SPC st

    ;; Toggle
    "t" '(:ignore t :wk "toggle")
    "tf" '(visual-line-mode :wk "word wrap")
    "tl" '(display-line-numbers-mode :wk "line numbers")

    ;; Diagnostics list — matches nvim SPC x
    "x" '(:ignore t :wk "trouble/diagnostics")
    "xx" '(consult-flymake :wk "diagnostics")
    "xX" '(flymake-show-diagnostics-buffer :wk "buf diagnostics")

    ;; Quit
    "q" '(:ignore t :wk "quit")
    "qq" '(save-buffers-kill-terminal :wk "quit client")
    "qQ" '(kill-emacs :wk "quit emacs")
    "qr" '(kp/restart-daemon :wk "restart daemon")
    "qf" '(delete-frame :wk "delete frame")

    ;; Window
    "w" '(:ignore t :wk "window")
    "wd" '(delete-window :wk "delete")
    "ws" '(split-window-below :wk "split below")
    "wv" '(split-window-right :wk "split right")
    "wm" '(delete-other-windows :wk "maximize"))

  ;; Clipboard (system) — GUI uses NS clipboard, terminal uses pbcopy or OSC 52.
  ;; Must wrap default functions because daemon sets gui-select-text after init.
  (defun kp/interprogram-cut (text)
    "Copy TEXT to system clipboard. GUI: NS clipboard. Terminal: pbcopy or OSC 52."
    (if (display-graphic-p)
        (gui-select-text text)
      (if (executable-find "pbcopy")
          (let ((proc (make-process :name "pbcopy"
                                    :command '("pbcopy")
                                    :connection-type 'pipe
                                    :noquery t)))
            (process-send-string proc text)
            (process-send-eof proc))
        ;; SSH: OSC 52
        (send-string-to-terminal
         (concat "\e]52;c;"
                 (base64-encode-string (encode-coding-string text 'utf-8) t)
                 "\e\\")))))
  (defun kp/interprogram-paste ()
    "Paste from system clipboard. GUI: NS clipboard. Terminal: pbpaste."
    (if (display-graphic-p)
        (gui-selection-value)
      (when (executable-find "pbpaste")
        (let ((clip (shell-command-to-string "pbpaste")))
          (unless (string= clip (car kill-ring))
            clip)))))
  ;; Set after init to override NS defaults; also hook for daemon frames
  (setq interprogram-cut-function #'kp/interprogram-cut
        interprogram-paste-function #'kp/interprogram-paste)
  (add-hook 'after-init-hook
            (lambda ()
              (setq interprogram-cut-function #'kp/interprogram-cut
                    interprogram-paste-function #'kp/interprogram-paste)))
  (kp/leader-def
    "y" '(:ignore t :wk "clipboard"))
  (general-define-key
   :states 'visual
   :keymaps 'override
   :prefix "SPC"
   "y" '("clipboard yank" . (lambda () (interactive) (evil-use-register ?+) (call-interactively #'evil-yank))))
  (general-define-key
   :states 'normal
   :keymaps 'override
   :prefix "SPC"
   "y"  '(:ignore t :wk "clipboard")
   "yp" '("paste after" . (lambda () (interactive) (evil-paste-after 1 ?+)))
   "yP" '("paste before" . (lambda () (interactive) (evil-paste-before 1 ?+)))))

;; Which-key — shows available keybindings (built-in since Emacs 30)
(use-package which-key
  :ensure nil
  :demand t
  :config
  (setq which-key-idle-delay 0.3
        which-key-prefix-prefix "◉ "
        which-key-min-display-lines 3)
  (which-key-mode 1))

;; Terminal cursor shape: block (normal), bar (insert), underline (replace)
;; Required for emacsclient -nw — Evil doesn't send ANSI cursor sequences by default.
(use-package evil-terminal-cursor-changer
  :unless (display-graphic-p)
  :after evil
  :config
  (evil-terminal-cursor-changer-activate))

;; Search TODO/FIXME/HACK across project (matches nvim SPC st)
(defun consult-ripgrep-todo ()
  "Search for TODO/FIXME/HACK comments across project."
  (interactive)
  (consult-ripgrep nil "TODO|FIXME|HACK"))

;; macOS modifier keys
(setq mac-command-modifier       'super
      mac-option-modifier        'meta
      mac-right-command-modifier 'super
      mac-right-option-modifier  'meta
      mac-pass-control-to-system nil)

;; Restart daemon: under macOS launchd (KeepAlive), kill-emacs lets launchd
;; respawn cleanly; otherwise spawn a fresh daemon before exiting.
(defun kp/restart-daemon ()
  "Kill running Emacs daemon and start a fresh one."
  (interactive)
  (when (daemonp)
    (let ((managed-by-launchd
           (and (eq system-type 'darwin)
                (zerop (call-process "launchctl" nil nil nil
                                     "print"
                                     (format "gui/%d/org.gnu.emacs.daemon" (user-uid)))))))
      (unless managed-by-launchd
        (let ((default-directory (expand-file-name "~/")))
          (start-process "emacs-daemon" nil "emacs" "--daemon")))
      (kill-emacs))))

;; Window zoom toggle (matches tmux C-b z, nvim C-w z)
(defvar kp/window-zoom-config nil "Saved window config for zoom toggle.")
(defun kp/window-zoom-toggle ()
  "Toggle zoom on current window (like tmux C-b z)."
  (interactive)
  (if (and kp/window-zoom-config (> (length (window-list)) 1))
      (progn (set-window-configuration kp/window-zoom-config)
             (setq kp/window-zoom-config nil))
    (if (> (length (window-list)) 1)
        (progn (setq kp/window-zoom-config (current-window-configuration))
               (delete-other-windows))
      (when kp/window-zoom-config
        (set-window-configuration kp/window-zoom-config)
        (setq kp/window-zoom-config nil)))))
(define-key evil-window-map "z" #'kp/window-zoom-toggle)


;; --- Terminal pane navigation: C-h/j/k/l cross Emacs windows and terminal panes ---
;; At the edge of Emacs the keys move on to the neighbouring pane: the tmux pane
;; when the frame's terminal runs tmux, else the Rex block when it runs in Rex.
;; A daemon's own environment has neither, so read the client frame's environment.
(defun kp/terminal-navigate (direction)
  "Select the window in DIRECTION, or the terminal pane beyond Emacs's edge.
DIRECTION is \"left\", \"down\", \"up\" or \"right\"."
  (condition-case nil
      (funcall (intern (concat "windmove-" direction)))
    (error
     (unless (display-graphic-p)
       (let ((process-environment (or (frame-parameter nil 'environment)
                                      process-environment)))
         (cond
          ((getenv "TMUX")
           ;; Stop at the tmux edge instead of wrapping to the far side.
           (call-process "tmux" nil 0 nil "if-shell" "-F"
                         (format "#{pane_at_%s}"
                                 (pcase direction ("up" "top") ("down" "bottom") (d d)))
                         ""
                         (concat "select-pane -"
                                 (pcase direction ("left" "L") ("down" "D") ("up" "U") ("right" "R")))))
          ((and (getenv "REX_BLOCK") (executable-find "rex"))
           (call-process "rex" nil 0 nil "focus" direction))))))))

(evil-define-key 'normal 'global
  (kbd "C-h") (lambda () (interactive) (kp/terminal-navigate "left"))
  (kbd "C-j") (lambda () (interactive) (kp/terminal-navigate "down"))
  (kbd "C-k") (lambda () (interactive) (kp/terminal-navigate "up"))
  (kbd "C-l") (lambda () (interactive) (kp/terminal-navigate "right")))

;; --- gc / gcc commenting (matches Neovim built-in) ---
(evil-define-operator kp/evil-comment-toggle (beg end)
  "Toggle comment on region (like Neovim gc)."
  :move-point nil
  (interactive "<r>")
  (comment-or-uncomment-region beg end))

(evil-define-key 'normal 'global
  "gc" 'kp/evil-comment-toggle)
(evil-define-key 'visual 'global
  "gc" 'kp/evil-comment-toggle)

;; --- ] / [ bracket motions: unified navigation across all modes ---
;; Heading navigation (org, markdown, outline)
(with-eval-after-load 'org
  (evil-define-key 'normal org-mode-map
    "]]" #'org-next-visible-heading
    "[[" #'org-previous-visible-heading
    "]h" #'org-next-visible-heading
    "[h" #'org-previous-visible-heading
    "]s" #'org-forward-heading-same-level
    "[s" #'org-backward-heading-same-level
    "]u" #'outline-up-heading))

(with-eval-after-load 'markdown-mode
  (evil-define-key 'normal markdown-mode-map
    "]]" #'markdown-outline-next
    "[[" #'markdown-outline-previous
    "]h" #'markdown-outline-next
    "[h" #'markdown-outline-previous
    "]u" #'markdown-up-heading))

;; Function navigation (all programming modes via beginning/end-of-defun)
;; Class navigation via treesit (covers python, java, typescript, rust, etc.)
(defun kp/treesit-class-p (node)
  "Return non-nil if NODE is a class-like definition."
  (string-match-p
   (rx (or "class_definition" "class_declaration"
           "interface_declaration" "struct_item" "impl_item"
           "enum_declaration" "enum_item"))
   (treesit-node-type node)))

(defun kp/next-class ()
  "Jump to next class definition."
  (interactive)
  (if (treesit-parser-list)
      (let ((node (treesit-search-forward
                   (treesit-node-at (point)) #'kp/treesit-class-p)))
        (if node (goto-char (treesit-node-start node))
          (user-error "No next class")))
    (user-error "No treesit parser in this buffer")))

(defun kp/prev-class ()
  "Jump to previous class definition."
  (interactive)
  (if (treesit-parser-list)
      (let ((node (treesit-search-forward
                   (treesit-node-at (point)) #'kp/treesit-class-p t)))
        (if node (goto-char (treesit-node-start node))
          (user-error "No previous class")))
    (user-error "No treesit parser in this buffer")))

(evil-define-key 'normal prog-mode-map
  "]f" #'end-of-defun
  "[f" #'beginning-of-defun
  "]c" #'kp/next-class
  "[c" #'kp/prev-class)

(provide 'init-evil)
