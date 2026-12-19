;;; test-kp-agents.el --- Tests for init-agents  -*- lexical-binding: t; -*-

;; Run from the repository root:
;;   emacs --batch --eval '(progn (setq package-user-dir (expand-file-name "elpa")) (package-initialize))' \
;;     -L lisp -l tests/test-kp-agents.el -f ert-run-tests-batch-and-exit
;; The tmux tests start a private tmux server (socket kp-agent-test) and stop it
;; again; they are skipped when tmux is not installed.

(require 'ert)
(require 'cl-lib)
(require 'flymake)
(unless (fboundp 'kp/leader-def)
  (defun kp/leader-def (&rest _) nil))
(require 'init-agents)

(defun kp-agents-test-git (dir &rest args)
  "Run git with ARGS in DIR with a throwaway identity; return its output."
  (let ((default-directory (file-name-as-directory dir))
        (process-environment (append '("GIT_CONFIG_GLOBAL=/dev/null" "GIT_CONFIG_SYSTEM=/dev/null"
                                       "GIT_AUTHOR_NAME=t" "GIT_AUTHOR_EMAIL=t@example.org"
                                       "GIT_COMMITTER_NAME=t" "GIT_COMMITTER_EMAIL=t@example.org")
                                     process-environment)))
    (with-temp-buffer
      (apply #'call-process "git" nil t nil args)
      (buffer-string))))

(defmacro kp-agents-test-with-repo (&rest body)
  "Run BODY in a temporary git repository holding a committed file f.txt of ten lines."
  (declare (indent 0))
  `(let* ((root (file-name-as-directory (file-truename (make-temp-file "kp-agents-test-" t))))
          (default-directory root))
     (unwind-protect
         (progn
           (kp-agents-test-git root "init" "-q")
           (with-temp-file (expand-file-name "f.txt" root)
             (dotimes (i 10) (insert (format "line %d\n" (1+ i)))))
           (kp-agents-test-git root "add" "f.txt")
           (kp-agents-test-git root "commit" "-q" "-m" "init")
           ,@body)
       (delete-directory root t))))

;;;; Text built for the agent

(ert-deftest kp-agents-range-label ()
  (should (equal (kp/agent--range-label 4 4) "line 4"))
  (should (equal (kp/agent--range-label 4 9) "lines 4-9")))

(ert-deftest kp-agents-reference ()
  (should (equal (kp/agent-reference "~/a/b.py") "@~/a/b.py "))
  (should (equal (kp/agent-reference "~/a/b.py" 3 3) "@~/a/b.py line 3 "))
  (should (equal (kp/agent-reference "~/a/b.py" 3 8) "@~/a/b.py lines 3-8 ")))

(ert-deftest kp-agents-severity ()
  (should (equal (kp/agent--severity :error) "ERROR"))
  (should (equal (kp/agent--severity 'eglot-error) "ERROR"))
  (should (equal (kp/agent--severity 'eglot-warning) "WARN"))
  (should (equal (kp/agent--severity :warning) "WARN"))
  (should (equal (kp/agent--severity :note) "INFO"))
  (should (equal (kp/agent--severity 'eglot-note) "INFO")))

(ert-deftest kp-agents-format-diagnostics-sorts-and-flattens ()
  (let ((text (kp/agent-format-diagnostics
               "~/p/x.lua"
               (list (list :line 9 :col 0 :severity "WARN" :message "unused\n  variable" :origin nil)
                     (list :line 2 :col 4 :severity "INFO" :message "later column" :origin nil)
                     (list :line 2 :col 4 :severity "ERROR" :message "same spot, worse" :origin "lua_ls undefined-global")
                     (list :line 2 :col 1 :severity "WARN" :message "earlier column" :origin nil)))))
    (should (equal (split-string text "\n")
                   '("@~/p/x.lua:2 [WARN] earlier column"
                     "@~/p/x.lua:2 [ERROR] same spot, worse (lua_ls undefined-global)"
                     "@~/p/x.lua:2 [INFO] later column"
                     "@~/p/x.lua:9 [WARN] unused variable")))))

(ert-deftest kp-agents-diagnostic-plists-from-flymake-objects ()
  (with-temp-buffer
    (insert "alpha\nbeta\ngamma\n")
    (let* ((d1 (flymake-make-diagnostic (current-buffer) 8 10 :warning "beta is odd"))
           (d2 (flymake-make-diagnostic (current-buffer) 1 3 :error "alpha is wrong"))
           (plists (kp/agent--diagnostic-plists (list d1 d2))))
      (should (equal (mapcar (lambda (p) (plist-get p :line)) plists) '(2 1)))
      (should (equal (mapcar (lambda (p) (plist-get p :severity)) plists) '("WARN" "ERROR")))
      (should (equal (plist-get (cadr plists) :col) 0))
      (should (equal (plist-get (car plists) :col) 1))
      (should-not (plist-get (car plists) :origin)))))

(ert-deftest kp-agents-send-diagnostics-needs-flymake ()
  (let ((file (make-temp-file "kp-agents-test-")))
    (unwind-protect
        (with-temp-buffer
          (setq buffer-file-name file)
          (should-error (kp/agent-send-diagnostics) :type 'user-error))
      (delete-file file))))

;;;; Git

(ert-deftest kp-agents-parse-hunks ()
  (let ((hunks (kp/agent--parse-hunks
                (concat "diff --git a/f b/f\n--- a/f\n+++ b/f\n"
                        "@@ -2 +2 @@\n-old two\n+new two\n"
                        "@@ -7,2 +7,0 @@\n-gone seven\n-gone eight\n"
                        "@@ -10,0 +11,2 @@\n+added a\n+added b\n\\ No newline at end of file\n"))))
    (should (= (length hunks) 3))
    (should (equal (mapcar (lambda (h) (cons (plist-get h :a) (plist-get h :b))) hunks)
                   '((2 . 2) (7 . 7) (11 . 12))))
    (should (equal (plist-get (nth 0 hunks) :lines) '("-old two" "+new two")))
    (should (equal (plist-get (nth 2 hunks) :lines) '("+added a" "+added b")))
    (should (equal (plist-get (nth 1 hunks) :head) "@@ -7,2 +7,0 @@"))))

(ert-deftest kp-agents-send-hunk ()
  (skip-unless (executable-find "git"))
  (kp-agents-test-with-repo
    (let ((file (expand-file-name "f.txt" root))
          sent)
      (with-temp-file file
        (dotimes (i 10) (insert (if (= i 4) "line five CHANGED\n" (format "line %d\n" (1+ i))))))
      (cl-letf (((symbol-function 'kp/agent--send) (lambda (text) (setq sent text))))
        (with-current-buffer (find-file-noselect file)
          (unwind-protect
              (progn
                (goto-char (point-min))
                (forward-line 4)
                (kp/agent-send-hunk)
                (should (string-match-p "\\`@.*f\\.txt line 5\n```diff\n@@ " sent))
                (should (string-match-p "\\+line five CHANGED\n```\n\\'" sent))
                (goto-char (point-min))
                (should-error (kp/agent-send-hunk) :type 'user-error))
            (kill-buffer)))))))

(ert-deftest kp-agents-send-hunk-sees-unsaved-edits ()
  (skip-unless (executable-find "git"))
  (kp-agents-test-with-repo
    (let ((file (expand-file-name "f.txt" root))
          sent)
      (cl-letf (((symbol-function 'kp/agent--send) (lambda (text) (setq sent text))))
        (with-current-buffer (find-file-noselect file)
          (unwind-protect
              (progn
                (goto-char (point-min))
                (forward-line 2)
                (insert "typed, not saved ")
                (should (buffer-modified-p))
                (kp/agent-send-hunk)
                (should (string-match-p "f\\.txt line 3\n```diff\n@@ " sent))
                (should (string-match-p "\\+typed, not saved line 3\n" sent))
                (set-buffer-modified-p nil))
            (kill-buffer)))))))

(ert-deftest kp-agents-send-hunk-in-magit ()
  (skip-unless (and (executable-find "git") (require 'magit nil t)))
  (kp-agents-test-with-repo
    (let ((file (expand-file-name "f.txt" root))
          (magit-save-repository-buffers nil)
          sent)
      (with-temp-file file
        (dotimes (i 10) (insert (if (= i 4) "line five CHANGED\n" (format "line %d\n" (1+ i))))))
      (cl-letf (((symbol-function 'kp/agent--send) (lambda (text) (setq sent text))))
        (let ((buf (progn (magit-diff-unstaged) (current-buffer))))
          (unwind-protect
              (progn
                (goto-char (point-min))
                (re-search-forward "^\\+line five CHANGED")
                (kp/agent-send-hunk)
                (should (string-match-p "\\`@.*f\\.txt lines 2-8\n```diff\n@@ " sent))
                (should (string-match-p "\\+line five CHANGED\n" sent))
                (should (string-match-p "\n```\n\\'" sent)))
            (kill-buffer buf)))))))

(ert-deftest kp-agents-changed-files-handles-renames-and-untracked ()
  (skip-unless (executable-find "git"))
  (kp-agents-test-with-repo
    (kp-agents-test-git root "mv" "f.txt" "g.txt")
    (with-temp-file (expand-file-name "new file.txt" root) (insert "x\n"))
    (let (offered opened)
      (cl-letf (((symbol-function 'completing-read)
                 (lambda (_prompt table &rest _)
                   (setq offered (all-completions "" table))
                   (car offered)))
                ((symbol-function 'find-file) (lambda (f &rest _) (setq opened f))))
        (kp/agent-changed-files root))
      (should (= (length offered) 2))
      (should (cl-some (lambda (s) (string-match-p "\\`R   g\\.txt\\'" s)) offered))
      (should (cl-some (lambda (s) (string-match-p "\\`\\?\\?  new file\\.txt\\'" s)) offered))
      (should (string-suffix-p "g.txt" opened)))))

(ert-deftest kp-agents-changed-files-outside-a-repo ()
  (let ((dir (file-name-as-directory (make-temp-file "kp-agents-test-" t))))
    (unwind-protect
        (should-error (kp/agent-changed-files dir) :type 'user-error)
      (delete-directory dir t))))

;;;; Choosing the target

(ert-deftest kp-agents-auto-kind ()
  (let ((process-environment '("HOME=/tmp")))
    (cl-letf (((symbol-function 'executable-find) (lambda (_) "/bin/x")))
      (should (eq (kp/agent--auto-kind) 'clipboard))
      (let ((process-environment (cons "TMUX=/tmp/s,1,0" process-environment)))
        (should (eq (kp/agent--auto-kind) 'tmux))
        (let ((process-environment (cons "REX_BLOCK=b1" process-environment)))
          (should (eq (kp/agent--auto-kind) 'rex))))
      (let ((process-environment (cons "T3CODE_THREAD_ID=th-self" process-environment)))
        (should (eq (kp/agent--auto-kind) 't3))))
    (cl-letf (((symbol-function 'executable-find) (lambda (_) nil)))
      (let ((process-environment '("REX_BLOCK=b1" "TMUX=/tmp/s,1,0")))
        (should (eq (kp/agent--auto-kind) 'clipboard))))))

(ert-deftest kp-agents-target-defaults-to-clipboard-outside-panes ()
  (let ((kp/agent-target nil)
        (process-environment '("HOME=/tmp")))
    (should (eq (plist-get (kp/agent--target) :kind) 'clipboard))
    (should-not kp/agent-target)))             ; a default is not remembered

(ert-deftest kp-agents-t3-threads-put-this-one-first ()
  (let ((process-environment '("T3CODE_THREAD_ID=th-self")) seen)
    (cl-letf (((symbol-function 'executable-find) (lambda (_) "/bin/t3"))
              ((symbol-function 'kp/agent--json)
               (lambda (&rest args)
                 (setq seen args)
                 '(((threadId . "th-2") (title . "Review the diff") (status . "idle") (model . "m2"))
                   ((threadId . "th-self") (title . "This one") (status . "running") (model . "m1"))))))
      (let ((items (kp/agent--t3-threads)))
        (should (equal (mapcar (lambda (i) (plist-get i :id)) items) '("th-self" "th-2")))
        (should (plist-get (car items) :here))
        (should-not (plist-get (cadr items) :here))
        (should (eq (plist-get (cadr items) :kind) 't3))
        (should (string-match-p "Review the diff" (plist-get (cadr items) :label)))
        (should (equal (plist-get (cadr items) :last) "idle m2"))
        (should (equal (seq-take seen 4) '("t3" "thread" "list" "--json")))
        (should (member "--project" seen))))))

(ert-deftest kp-agents-t3-delivery-submits-note-and-fragment ()
  (let (call (kp/agent-target '(:kind t3 :id "th-2" :label "T3 x")))
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "  please fix this "))
              ((symbol-function 'kp/agent--run)
               (lambda (program input quiet &rest args)
                 (setq call (list program input quiet args))
                 "ok")))
      (kp/agent--deliver kp/agent-target "@~/a.py line 3 ")
      (should (equal call '("t3" "please fix this\n\n@~/a.py line 3 " nil
                            ("thread" "send" "th-2" "-"))))
      (should kp/agent-target))
    ;; A failed send forgets the target so the next send asks again.
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "note"))
              ((symbol-function 'kp/agent--run) (lambda (&rest _) nil)))
      (kp/agent--deliver kp/agent-target "x")
      (should-not kp/agent-target))))

(ert-deftest kp-agents-t3-empty-note-sends-nothing ()
  (let ((kp/agent-target '(:kind t3 :id "th-2" :label "T3 x")) (ran nil))
    (cl-letf (((symbol-function 'read-string) (lambda (&rest _) "   "))
              ((symbol-function 'kp/agent--run) (lambda (&rest _) (setq ran t) "ok")))
      (kp/agent--deliver kp/agent-target "@f ")
      (should-not ran)
      (should kp/agent-target))))

(ert-deftest kp-agents-t3-capture-reads-the-latest-messages ()
  (should (equal (kp/agent--capture-command '(:kind t3 :id "th-2"))
                 '("t3" "thread" "show" "th-2" "--messages" "8"))))

(ert-deftest kp-agents-clipboard-delivery ()
  (let ((interprogram-cut-function nil)
        (kill-ring nil)
        (kp/agent-target nil))
    (kp/agent--deliver kp/agent--clipboard "@~/a.py line 2 ")
    (should (equal (car kill-ring) "@~/a.py line 2 "))))

(ert-deftest kp-agents-monitor-buffer-trims-and-follows ()
  (let ((buf (kp/agent--monitor-buffer)))
    (unwind-protect
        (progn
          (kp/agent--set-monitor buf "one\ntwo\n\n  \n")
          (with-current-buffer buf
            (should (equal (buffer-string) "one\ntwo"))
            (should (derived-mode-p 'special-mode))))
      (kill-buffer buf))))

;;;; A real tmux server

(defmacro kp-agents-test-with-tmux (&rest body)
  "Run BODY with PANE1, PANE2 and process-environment pointing at a private tmux server."
  (declare (indent 0))
  `(progn
     (skip-unless (executable-find "tmux"))
     (let ((tmux (lambda (&rest args)
                   (with-temp-buffer
                     (apply #'call-process "tmux" nil t nil "-L" "kp-agent-test" "-f" "/dev/null" args)
                     (string-trim (buffer-string))))))
       (funcall tmux "kill-server")
       (unwind-protect
           (progn
             (funcall tmux "new-session" "-d" "-s" "one" "-x" "100" "-y" "30" "cat")
             (funcall tmux "new-session" "-d" "-s" "two" "-x" "100" "-y" "30" "cat")
             (let* ((pane1 (funcall tmux "list-panes" "-t" "one" "-F" "#{pane_id}"))
                    (pane2 (funcall tmux "list-panes" "-t" "two" "-F" "#{pane_id}"))
                    (sock (funcall tmux "display-message" "-p" "#{socket_path}"))
                    (process-environment
                     (append (list (format "TMUX=%s,1,0" sock)
                                   (format "TMUX_PANE=%s" pane1))
                             (seq-remove (lambda (e)
                                           (or (string-prefix-p "REX_BLOCK=" e)
                                               (string-prefix-p "T3CODE_THREAD_ID=" e)
                                               (string-prefix-p "TMUX=" e)
                                               (string-prefix-p "TMUX_PANE=" e)))
                                         process-environment))))
               ,@body))
         (funcall tmux "kill-server")))))

(ert-deftest kp-agents-tmux-panes-lists-others-with-own-session-first ()
  (kp-agents-test-with-tmux
    (let ((items (kp/agent--tmux-panes)))
      (should (equal (mapcar (lambda (i) (plist-get i :id)) items) (list pane2)))
      (should (eq (plist-get (car items) :kind) 'tmux))
      (should-not (plist-get (car items) :here))
      (should (string-match-p "\\`tmux two:0\\.0 " (plist-get (car items) :label))))
    (should (eq (kp/agent--auto-kind) 'tmux))))

(ert-deftest kp-agents-tmux-delivery-and-capture-round-trip ()
  (kp-agents-test-with-tmux
    (let ((target (list :kind 'tmux :id pane2 :label "two"))
          (kp/agent-target nil))
      (kp/agent--deliver target "first line of text\nsecond line of text\n")
      (sleep-for 0.6)
      (let ((screen (kp/agent--capture target)))
        (should (string-match-p "first line of text" screen))
        (should (string-match-p "second line of text" screen))))))

(ert-deftest kp-agents-delivery-to-a-gone-pane-forgets-the-target ()
  (kp-agents-test-with-tmux
    (ignore pane1 pane2)
    (let ((kp/agent-target (list :kind 'tmux :id "%999" :label "gone")))
      (kp/agent--deliver kp/agent-target "hello")
      (should-not kp/agent-target))))

(provide 'test-kp-agents)
;;; test-kp-agents.el ends here
