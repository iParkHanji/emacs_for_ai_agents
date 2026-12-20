;;; test-kp-ui.el --- Tests for init-ui theme auto-sync -*- lexical-binding: t; -*-

;; From the repository root:
;;   emacs --batch -l early-init.el -l init.el -l tests/test-kp-ui.el \
;;     -f ert-run-tests-batch-and-exit

(require 'ert)

(defun kp-ui-test-loaded-p ()
  "Non-nil when `init-ui' and `hanji-themes' are loaded."
  (and (featurep 'init-ui) (featurep 'hanji-themes)))

(ert-deftest kp-ui-apply-appearance-switches-themes ()
  (skip-unless (kp-ui-test-loaded-p))
  (let ((orig-last kp/last-system-appearance)
        (orig-themes (copy-sequence custom-enabled-themes)))
    (unwind-protect
        (progn
          (setq kp/last-system-appearance nil)
          (kp/apply-appearance 'dark t)
          (should (eq kp/last-system-appearance 'dark))
          (should (eq (car custom-enabled-themes) 'hanji-dark))
          (kp/apply-appearance 'light)
          (should (eq kp/last-system-appearance 'light))
          (should (eq (car custom-enabled-themes) 'hanji-light)))
      (setq kp/last-system-appearance orig-last)
      (mapc #'disable-theme custom-enabled-themes)
      (dolist (th (reverse orig-themes))
        (load-theme th :no-confirm)))))

(ert-deftest kp-ui-respects-manual-toggle-until-os-changes ()
  (skip-unless (kp-ui-test-loaded-p))
  (let ((orig-last kp/last-system-appearance)
        (orig-themes (copy-sequence custom-enabled-themes)))
    (unwind-protect
        (progn
          (kp/apply-appearance 'light t)
          (hanji-themes-toggle)
          (should (eq (car custom-enabled-themes) 'hanji-dark))
          ;; Same OS appearance must not clobber the manual toggle.
          (kp/apply-appearance 'light)
          (should (eq (car custom-enabled-themes) 'hanji-dark))
          ;; Explicit force re-syncs to OS appearance.
          (kp/apply-appearance 'light t)
          (should (eq (car custom-enabled-themes) 'hanji-light)))
      (setq kp/last-system-appearance orig-last)
      (mapc #'disable-theme custom-enabled-themes)
      (dolist (th (reverse orig-themes))
        (load-theme th :no-confirm)))))

(ert-deftest kp-ui-system-appearance-prefers-ns-var ()
  (skip-unless (kp-ui-test-loaded-p))
  (dlet ((system-type 'darwin)
         (ns-system-appearance 'dark))
    (should (eq (kp/system-appearance-sync) 'dark)))
  (dlet ((system-type 'darwin)
         (ns-system-appearance 'light))
    (should (eq (kp/system-appearance-sync) 'light))))

(ert-deftest kp-ui-non-darwin-safe-defaults ()
  (skip-unless (kp-ui-test-loaded-p))
  (let ((orig-last kp/last-system-appearance)
        (orig-themes (copy-sequence custom-enabled-themes))
        (orig-alist (copy-alist default-frame-alist)))
    (unwind-protect
        (dolist (os '(gnu/linux windows-nt))
          (dlet ((system-type os))
            (setq default-frame-alist (assq-delete-all 'ns-appearance (copy-alist default-frame-alist)))
            (should (eq (kp/system-appearance-sync) 'light))
            (should-not (kp/sync-theme-async))
            (kp/apply-appearance 'dark t)
            (should-not (assq 'ns-appearance default-frame-alist))))
      (setq kp/last-system-appearance orig-last
            default-frame-alist orig-alist)
      (mapc #'disable-theme custom-enabled-themes)
      (dolist (th (reverse orig-themes))
        (load-theme th :no-confirm)))))

(ert-deftest kp-ui-icons-styles-and-file-mapping ()
  (skip-unless (featurep 'kp-icons))
  (dolist (style '(symbolic nerd alphabetic))
    (let ((kp-icons-style style))
      (should (= (length (kp-icons-get-icon 'prog-mode)) 2))
      (should (= (length (kp-icons-get-file-icon "demo/")) 2))
      (should (= (length (kp-icons-get-file-icon "main.rs")) 2))
      (should (= (length (kp-icons-get-file-icon "notes.org")) 2))
      (should (= (length (kp-icons-get-file-icon "report.pdf")) 2))))
  (let ((kp-icons-style 'alphabetic))
    (should (string= (kp-icons-get-file-icon "src/") "|*"))
    (should (string= (kp-icons-get-file-icon "lib.py") ">P"))
    (should (string= (kp-icons-get-file-icon "readme.org") ">T"))
    (should (string-prefix-p ">P " (kp-icons-magit-format-file 'file "app.cpp" 'default)))))

(ert-deftest kp-ui-modeline-active-and-truncation ()
  (skip-unless (featurep 'kp-modeline))
  (should (bound-and-true-p kp-modeline-mode))
  (should (memq 'mode-line-format-right-align (default-value 'mode-line-format)))
  (should (memq 'kp-modeline-evil-state (default-value 'mode-line-format)))
  (should (memq 'kp-modeline-which-func (default-value 'mode-line-format)))
  (let ((kp-modeline-string-truncate-length 8))
    (cl-letf (((symbol-function 'kp-modeline--window-narrow-p) (lambda () t)))
      (should (string= (kp-modeline-string-cut-end "feature-branch-name") "feature-…"))
      (should (string= (kp-modeline-string-cut-middle "very-long-buffer-name.el") "very…e.el"))
      (should (string= (kp-modeline-string-abbreviate-but-last "emacs-lisp-ts-mode" 2) "e-l-ts-mode")))))

(ert-deftest kp-ui-setup-fontsets-uses-valid-primitives ()
  (skip-unless (featurep 'init-ui))
  ;; Verify `kp/setup-fontsets' runs cleanly in non-graphic mode and references real Emacs primitives.
  (should (fboundp 'query-fontset))
  (should-not (fboundp 'fontset-exist-p))
  (cl-letf (((symbol-function 'display-graphic-p) (lambda (&optional _f) nil)))
    (should-not (kp/setup-fontsets))))

(ert-deftest kp-ui-modeline-eglot-construct-renders-without-error ()
  (skip-unless (featurep 'kp-modeline))
  (require 'eglot)
  (kp-modeline--capture-eglot-construct)
  (should (consp kp-modeline--eglot-construct))
  (should-not (assq 'eglot--managed-mode mode-line-misc-info))
  (dlet ((eglot--managed-mode t))
    (should (stringp (format-mode-line kp-modeline-eglot)))))
