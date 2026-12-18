;;; init-completion.el --- Completion framework -*- lexical-binding: t; -*-

;; Vertico — vertical completion UI
(use-package vertico
  :demand t
  :config
  (vertico-mode 1))

;; Orderless — flexible matching (space-separated components)
(use-package orderless
  :demand t
  :custom
  (completion-styles '(orderless basic))
  (completion-category-overrides '((file (styles basic partial-completion)))))

;; A single Esc cancels any minibuffer prompt, as C-g does.  Evil turns a lone Esc
;; in a terminal into <escape>; without this binding only ESC ESC ESC quits.
(define-key minibuffer-local-map (kbd "<escape>") #'abort-minibuffers)

;; Marginalia — rich annotations in minibuffer
(use-package marginalia
  :demand t
  :config
  (marginalia-mode 1))

;; Corfu — in-buffer completion popup
(use-package corfu
  :demand t
  :custom
  (corfu-auto t)
  (corfu-auto-delay 0.2)
  :config
  (global-corfu-mode 1))

;; Cape — completion-at-point extensions (dabbrev, file, etc.)
(use-package cape
  :demand t
  :init
  (add-hook 'completion-at-point-functions #'cape-dabbrev)
  (add-hook 'completion-at-point-functions #'cape-file))

;; Consult — enhanced search/navigation commands
(use-package consult
  :defer t
  :commands (consult-org-agenda consult-buffer consult-dir consult-git-grep
             consult-outline consult-ripgrep consult-flymake consult-fd
             consult-mark consult-line consult-imenu consult-recent-file))

(use-package consult-dir
  :after consult)

;; Embark — contextual actions on completion candidates
(use-package embark
  :defer t
  :commands (embark-act embark-dwim embark-collect embark-export embark-live)
  :config
  (setq embark-quit-after-action nil
        embark-confirm-act-all nil))

(use-package embark-consult
  :after (embark consult))

(provide 'init-completion)
