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
