;;; post-init.el --- User configuration -*- lexical-binding: t; -*-

;; Auto-install packages via use-package
(setq use-package-always-ensure t)

;; Add lisp/ to load path
(add-to-list 'load-path (expand-file-name "lisp" user-emacs-directory))

;; Private settings kept outside this repo (for example where the feed list lives), loaded if the file exists.
(load (expand-file-name "emacs-private" (or (getenv "XDG_CONFIG_HOME") "~/.config")) t t)

;; Core modules
(require 'init-evil)
(require 'init-completion)
(require 'init-ui)
(require 'init-tools)
(require 'init-languages)
(require 'init-org)
(require 'init-latex-classes)
(require 'init-agents)

(provide 'post-init)
