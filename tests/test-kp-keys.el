;;; test-kp-keys.el --- Key-binding checks for the whole config  -*- lexical-binding: t; -*-

;; A lint for the keys people reach for without thinking: cancelling a prompt,
;; the agent and git leader keys, and standard keys the config must not take over.
;; It needs the full configuration, so load that first.  From the repository root:
;;   emacs --batch -l early-init.el -l init.el -l tests/test-kp-keys.el \
;;     -f ert-run-tests-batch-and-exit
;; The tests are skipped when the configuration is not loaded.

(require 'ert)
(require 'cl-lib)

(defun kp-keys-test-loaded-p ()
  "Non-nil when the whole configuration is loaded."
  (and (featurep 'init-evil) (featurep 'init-completion) (featurep 'init-agents)))

(defun kp-keys-test-aborts-p (command)
  "Non-nil when COMMAND is one of Emacs's ways of leaving a prompt."
  (memq command '(abort-minibuffers abort-recursive-edit keyboard-quit keyboard-escape-quit
                                    minibuffer-keyboard-quit)))

(ert-deftest kp-keys-every-minibuffer-prompt-cancels-with-esc-and-cg ()
  (skip-unless (kp-keys-test-loaded-p))
  (dolist (name '(minibuffer-local-map minibuffer-local-ns-map minibuffer-local-completion-map
                  minibuffer-local-must-match-map vertico-map))
    (when (boundp name)
      (let ((map (symbol-value name)))
        (dolist (key '("C-g" "<escape>"))
          (should (or (kp-keys-test-aborts-p (lookup-key map (kbd key)))
                      (ert-fail (format "%s does not cancel in %s" key name)))))))))

(ert-deftest kp-keys-standard-keys-keep-their-meaning ()
  (skip-unless (kp-keys-test-loaded-p))
  (should (eq (key-binding (kbd "C-g")) 'keyboard-quit))
  ;; gx opens the link at point; Neovim's gitsigns uses it for reset, Emacs must not.
  (should (eq (lookup-key evil-normal-state-map (kbd "gx")) 'browse-url-at-point)))

(ert-deftest kp-keys-leader-keys-are-bound ()
  (skip-unless (kp-keys-test-loaded-p))
  (with-temp-buffer
    (evil-local-mode 1)
    (evil-normal-state)
    (dolist (spec '(("SPC a a" . kp/agent-pick) ("SPC a r" . kp/agent-send-reference)
                    ("SPC a s" . kp/agent-send-region) ("SPC a x" . kp/agent-send-diagnostics)
                    ("SPC a h" . kp/agent-send-hunk) ("SPC a d" . kp/agent-changed-files)
                    ("SPC a w" . kp/agent-switch-worktree) ("SPC a c" . kp/agent-show)
                    ("SPC a m" . kp/agent-toggle-monitor)
                    ("SPC g g" . magit-status) ("SPC g s" . diff-hl-stage-current-hunk)
                    ("SPC g x" . diff-hl-revert-hunk)))
      (let ((bound (key-binding (kbd (car spec)))))
        (should (or (eq bound (cdr spec))
                    (ert-fail (format "%s is %S, expected %S" (car spec) bound (cdr spec)))))))))

(ert-deftest kp-keys-git-hunk-keys-live-only-where-signs-show ()
  (skip-unless (and (kp-keys-test-loaded-p) (executable-find "git")))
  (let* ((root (file-name-as-directory (file-truename (make-temp-file "kp-keys-" t))))
         (file (expand-file-name "f.txt" root))
         (env '("GIT_CONFIG_GLOBAL=/dev/null" "GIT_CONFIG_SYSTEM=/dev/null"
                "GIT_AUTHOR_NAME=t" "GIT_AUTHOR_EMAIL=t@example.org"
                "GIT_COMMITTER_NAME=t" "GIT_COMMITTER_EMAIL=t@example.org")))
    (unwind-protect
        (let ((default-directory root)
              (process-environment (append env process-environment)))
          (with-temp-file file (insert "one\ntwo\n"))
          (call-process "git" nil nil nil "init" "-q")
          (call-process "git" nil nil nil "add" "f.txt")
          (call-process "git" nil nil nil "commit" "-q" "-m" "init")
          (with-temp-buffer
            (evil-local-mode 1)
            (evil-normal-state)
            (dolist (key '("]g" "[g" "gh" "gs"))
              (should-not (key-binding (kbd key)))))   ; not taken in ordinary buffers
          (with-current-buffer (find-file-noselect file)
            (unwind-protect
                (progn
                  (evil-normal-state)
                  (should (eq (key-binding (kbd "]g")) 'diff-hl-next-hunk))
                  (should (eq (key-binding (kbd "[g")) 'diff-hl-previous-hunk))
                  (should (eq (key-binding (kbd "gh")) 'diff-hl-show-hunk))
                  (should (eq (key-binding (kbd "gs")) 'diff-hl-stage-current-hunk)))
              (kill-buffer))))
      (delete-directory root t))))

;;; test-kp-keys.el ends here
