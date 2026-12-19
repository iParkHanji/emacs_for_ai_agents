;;; pre-early-init.el --- Pre early-init configuration -*- lexical-binding: t; -*-
;; Frame defaults (set before GUI init to avoid flicker; fontsets live in init-ui.el)
(setq default-frame-alist '((top . 1) (left . 1) (width . 115) (height . 50)
                             (font . "Iosevka SS14-18")
                             (ns-transparent-titlebar . t)))
(setq initial-frame-alist default-frame-alist)

;; Keep menu bar disabled, enable context menus
(setq minimal-emacs-ui-features '(context-menu))

;; Shared CA bundle for GnuTLS (Emacs ignores SSL_CERT_FILE). Package signatures
;; keep the default check (`allow-unsigned'): GNU ELPA is verified, MELPA is unsigned.
(with-eval-after-load 'gnutls
  (add-to-list 'gnutls-trustfiles
               (expand-file-name "~/.config/ssl/ca-bundle.pem")))
