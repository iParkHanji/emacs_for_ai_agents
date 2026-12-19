;;; init-agents.el --- Bridge to coding agents in T3 Code, Rex and tmux -*- lexical-binding: t; -*-

;; Hand code to an agent (Claude Code, Codex, a local model) and read its screen
;; back.  The target is found in priority order Rex > tmux > clipboard:
;;   Rex pane    inside Rex ($REX_BLOCK set and `rex' installed)
;;   tmux pane   inside tmux ($TMUX set and `tmux' installed)
;;   clipboard   everywhere else, e.g. T3 Code's terminal: paste with Cmd+V
;; Text is never submitted: you press Enter in the agent's prompt.
;; The same keys as in Neovim:
;;   SPC a a  choose the target (clipboard, a Rex pane or a tmux pane)
;;   SPC a r  send a reference: @file, plus the selected lines when a region is active
;;   SPC a s  send the region as a fenced code block
;;   SPC a x  send diagnostics: the buffer's, or those in the region (Flymake)
;;   SPC a h  send the git hunk at point
;;   SPC a d  pick changed files (git status)
;;   SPC a w  switch to another git worktree
;;   SPC a c  show the agent pane's screen and scrollback in *agent monitor*
;;   SPC a m  toggle live tailing of that buffer
;; A daemon has no terminal environment of its own, so rex and tmux run with
;; the client frame's environment (REX_BLOCK, TMUX, TMUX_PANE) when it has one.

(require 'json)
(require 'seq)
(require 'subr-x)

(eval-when-compile
  (when (bound-and-true-p byte-compile-current-file)
    (require 'magit-section nil t)
    (require 'magit-diff nil t)))
(declare-function flymake-diagnostics "flymake")
(declare-function magit-current-section "magit-section")
(declare-function magit-section-match "magit-section")
(declare-function magit-section-parent-value "magit-section")
(declare-function magit-toplevel "magit-git")
(declare-function flymake-diagnostic-beg "flymake")
(declare-function flymake-diagnostic-type "flymake")
(declare-function flymake-diagnostic-text "flymake")
(declare-function flymake-diagnostic-data "flymake")
(declare-function evil-visual-state-p "evil-states")
(declare-function evil-exit-visual-state "evil-states")
(declare-function project-switch-project "project")

(defvar kp/agent-target nil
  "The chosen agent target, a plist (:kind :id :label), or nil for automatic.")

(defconst kp/agent--clipboard '(:kind clipboard :label "Clipboard (T3 Code)")
  "The target that copies text for pasting into T3 Code.")

(defconst kp/agent--monitor "*agent monitor*"
  "Name of the buffer that shows the agent pane's screen.")

;;;; Running commands

(defun kp/agent--environment ()
  "The client frame's environment when it has one, else Emacs's own."
  (or (frame-parameter nil 'environment) process-environment))

(defun kp/agent--getenv (name)
  "The value of environment variable NAME as the client frame sees it."
  (let ((process-environment (kp/agent--environment)))
    (getenv name)))

(defun kp/agent--run (program input quiet &rest args)
  "Run PROGRAM with ARGS, feeding INPUT on stdin when non-nil.
Return the output, or nil on failure; unless QUIET, report the error."
  (when (executable-find program)
    (let ((process-environment (kp/agent--environment))
          (default-directory (expand-file-name "~/"))
          (coding-system-for-read 'utf-8)
          (coding-system-for-write 'utf-8))
      (with-temp-buffer
        (let ((status (condition-case err
                          (if input
                              (apply #'call-process-region input nil program nil t nil args)
                            (apply #'call-process program nil t nil args))
                        (error (error-message-string err)))))
          (if (eql status 0)
              (buffer-string)
            (unless quiet
              (message "%s %s: %s" program (or (car args) "")
                       (string-trim (if (stringp status) status (buffer-string)))))
            nil))))))

(defun kp/agent--json (program &rest args)
  "Run PROGRAM with ARGS and parse its JSON output, or return nil."
  (let ((out (apply #'kp/agent--run program nil t args)))
    (and out (condition-case nil
                 (json-parse-string out :object-type 'alist :array-type 'list)
               (error nil)))))

(defun kp/agent--last-line (text)
  "The last non-blank line of TEXT."
  (car (last (split-string (string-trim (or text "")) "\n"))))

;;;; Finding and choosing the target

(defun kp/agent--auto-kind ()
  "The kind of target to use when none has been chosen: rex, tmux, t3 or clipboard."
  (cond ((and (kp/agent--getenv "REX_BLOCK") (executable-find "rex")) 'rex)
        ((and (kp/agent--getenv "TMUX") (executable-find "tmux")) 'tmux)
        ((and (kp/agent--getenv "T3CODE_THREAD_ID") (executable-find "t3")) 't3)
        (t 'clipboard)))

(defun kp/agent--rex-panes ()
  "Every other block of every Rex session, this session first, as plists."
  (when (executable-find "rex")
    (let* ((self (kp/agent--getenv "REX_BLOCK"))
           (here (alist-get 'session_id (kp/agent--json "rex" "whoami" "--json")))
           (sessions (alist-get 'sessions (kp/agent--json "rex" "ls" "--json")))
           (ordered (append
                     (seq-filter (lambda (s) (equal (alist-get 'session_id s) here)) sessions)
                     (seq-remove (lambda (s) (equal (alist-get 'session_id s) here)) sessions)))
           items)
      (dolist (sess ordered)
        (let ((sid (alist-get 'session_id sess)))
          (dolist (b (alist-get 'blocks (kp/agent--json "rex" "block" "ls" "-s" sid "--json")))
            (let ((id (alist-get 'block_id b)))
              (unless (equal id self)
                (push (list :kind 'rex :id id :here (equal sid here)
                            :label (format "Rex %s %s %s"
                                           (truncate-string-to-width (or (alist-get 'label sess) "") 18)
                                           (or (alist-get 'label b) "")
                                           (substring id (max 0 (- (length id) 6))))
                            :last (kp/agent--last-line
                                   (kp/agent--run "rex" nil t "capture" "-s" id "-b" id "--trim")))
                      items))))))
      (nreverse items))))

(defun kp/agent--tmux-panes ()
  "Every other tmux pane, this session first, as plists."
  (when (and (kp/agent--getenv "TMUX") (executable-find "tmux"))
    (let* ((own (kp/agent--getenv "TMUX_PANE"))
           (here (string-trim
                  (or (kp/agent--run "tmux" nil t "display-message" "-p" "-t" (or own "")
                                     "#{session_name}")
                      "")))
           (fmt "#{pane_id}\t#{session_name}\t#{window_index}.#{pane_index}\t#{pane_current_command}")
           first rest)
      (dolist (line (split-string
                     (or (kp/agent--run "tmux" nil t "list-panes" "-a" "-F" fmt) "") "\n" t))
        (let ((f (split-string line "\t")))
          (when (and (>= (length f) 4) (not (equal (nth 0 f) own)))
            (let* ((id (nth 0 f))
                   (sess (nth 1 f))
                   (item (list :kind 'tmux :id id :here (equal sess here)
                               :label (format "tmux %s:%s %s"
                                              (truncate-string-to-width sess 18) (nth 2 f) (nth 3 f))
                               :last (kp/agent--last-line
                                      (kp/agent--run "tmux" nil t "capture-pane" "-p" "-t" id)))))
              (if (plist-get item :here) (push item first) (push item rest))))))
      (append (nreverse first) (nreverse rest)))))

(defun kp/agent--t3-threads ()
  "The T3 Code threads of this project, this one first, as plists.
Emacs usually runs in the terminal drawer of the thread whose agent made the
change, so that thread is a target too.  Sending to one submits the text as its
next turn; a busy thread queues it."
  (when (executable-find "t3")
    (let* ((self (kp/agent--getenv "T3CODE_THREAD_ID"))
           (root (expand-file-name
                  (or (when-let* ((pr (project-current))) (project-root pr))
                      default-directory)))
           (threads (kp/agent--json "t3" "thread" "list" "--json" "--project" root))
           items)
      (dolist (th threads)
        (let ((id (alist-get 'threadId th)))
          (push (list :kind 't3 :id id :here (equal id self)
                      :label (format "T3 %s" (truncate-string-to-width
                                              (or (alist-get 'title th) "") 34))
                      :last (format "%s %s" (or (alist-get 'status th) "")
                                    (or (alist-get 'model th) "")))
                items)))
      (setq items (nreverse items))
      (seq-take (append (seq-filter (lambda (i) (plist-get i :here)) items)
                        (seq-remove (lambda (i) (plist-get i :here)) items))
                15))))

(defun kp/agent--panes (&optional kind)
  "Panes of KIND (rex, tmux or t3), or of all three when KIND is nil."
  (pcase kind
    ('rex (kp/agent--rex-panes))
    ('tmux (kp/agent--tmux-panes))
    ('t3 (kp/agent--t3-threads))
    (_ (append (kp/agent--rex-panes) (kp/agent--tmux-panes) (kp/agent--t3-threads)))))

(defun kp/agent--label (item)
  "The picker line for ITEM."
  (if (eq (plist-get item :kind) 'clipboard)
      (concat "  " (plist-get item :label))
    (format "%s %-34s %s"
            (if (plist-get item :here) "●" " ")
            (plist-get item :label)
            (truncate-string-to-width (or (plist-get item :last) "") 50))))

(defun kp/agent--ordered (choices)
  "A completion table over CHOICES that keeps their order."
  (lambda (str pred action)
    (if (eq action 'metadata)
        '(metadata (display-sort-function . identity)
                   (cycle-sort-function . identity))
      (complete-with-action action choices str pred))))

(defun kp/agent--pick (&optional items)
  "Choose the target among the clipboard and ITEMS, remember it, return it.
When ITEMS is nil, offer every pane."
  (let* ((all (cons kp/agent--clipboard (or items (kp/agent--panes))))
         (choices (mapcar (lambda (it) (cons (kp/agent--label it) it)) all))
         (picked (cdr (assoc (completing-read "Agent target: "
                                              (kp/agent--ordered (mapcar #'car choices)) nil t)
                             choices))))
    (setq kp/agent-target (list :kind (plist-get picked :kind)
                                :id (plist-get picked :id)
                                :label (plist-get picked :label)))))

(defun kp/agent-pick ()
  "Choose the agent target: the clipboard, a Rex pane, a tmux pane or a T3 Code thread."
  (interactive)
  (message "Agent target: %s" (plist-get (kp/agent--pick) :label)))

(defun kp/agent--target ()
  "The target to use now, asking when there are panes to choose from."
  (let ((kind (kp/agent--auto-kind)))
    (cond (kp/agent-target kp/agent-target)
          ((eq kind 'clipboard) kp/agent--clipboard)
          (t (let ((items (kp/agent--panes kind)))
               ;; No agent pane yet: copy, and ask again next time.
               (if items (kp/agent--pick items) kp/agent--clipboard))))))

;;;; Delivering text

(defun kp/agent--deliver (target text)
  "Hand TEXT to TARGET.  Forget the target when its pane is gone."
  (let* ((kind (plist-get target :kind))
         (id (plist-get target :id))
         (ok (pcase kind
               ('clipboard
                (kill-new text)
                (message "Copied for T3 Code (paste with Cmd+V): %s"
                         (truncate-string-to-width
                          (or (car (split-string (string-trim text) "\n")) "") 60))
                t)
               ('t3
                ;; Unlike the panes, this submits: the thread takes it as its next turn.
                ;; The text is a fragment such as a file reference, so ask for the
                ;; instruction that goes with it; an empty note cancels.
                (let ((note (string-trim (read-string
                                          (format "Message to %s: " (plist-get target :label))))))
                  (if (string-empty-p note)
                      (progn (message "Not sent: no message") t)
                    (when (kp/agent--run "t3" (concat note "\n\n" text) nil
                                         "thread" "send" id "-")
                      (message "Sent to %s" (plist-get target :label))
                      t))))
               ('rex
                ;; Bracketed paste, so the agent takes newlines as text and does not submit.
                (kp/agent--run "rex" (if (string-search "\n" text)
                                         (concat "\e[200~" text "\e[201~")
                                       text)
                               nil "send" "-s" id "-b" id))
               (_
                (and (kp/agent--run "tmux" text nil "load-buffer" "-b" "agent" "-")
                     (kp/agent--run "tmux" nil nil "paste-buffer" "-p" "-d" "-b" "agent" "-t" id))))))
    (unless ok
      (setq kp/agent-target nil))))        ; the pane is gone; ask again next time

(defun kp/agent--send (text)
  "Send TEXT to the agent target."
  (kp/agent--deliver (kp/agent--target) text))

;;;; Describing the buffer

(defun kp/agent--file-name ()
  "This buffer's full file name, with ~ for home.
The agent runs in its own working directory, so a path relative to the
project or to Emacs could name a different file there."
  (abbreviate-file-name
   (or buffer-file-name (user-error "This buffer has no file"))))

(defun kp/agent--region-lines ()
  "First and last line of the region.
A region that ends at the start of a line ends on the line before."
  (let ((beg (region-beginning))
        (end (region-end)))
    (when (and (> end beg) (eq (char-before end) ?\n))
      (setq end (1- end)))
    (cons (line-number-at-pos beg) (line-number-at-pos end))))

(defun kp/agent--deactivate ()
  "Leave the region or Evil's visual state."
  (if (and (bound-and-true-p evil-local-mode) (evil-visual-state-p))
      (evil-exit-visual-state)
    (deactivate-mark)))

(defun kp/agent--range-label (a b)
  "\"line A\" or \"lines A-B\"."
  (if (= a b) (format "line %d" a) (format "lines %d-%d" a b)))

(defun kp/agent-reference (file &optional a b)
  "The text of a reference to FILE, with lines A to B when given."
  (concat "@" file " " (and a (concat (kp/agent--range-label a b) " "))))

;;;; Diagnostics

(defconst kp/agent--severities '("ERROR" "WARN" "INFO" "HINT"))

(defun kp/agent--severity (type)
  "The severity name for a Flymake diagnostic TYPE such as :error or eglot-warning."
  (let ((name (symbol-name type)))
    (cond ((string-match-p "error" name) "ERROR")
          ((string-match-p "warn" name) "WARN")
          (t "INFO"))))

(defun kp/agent--diagnostic-origin (diag)
  "\"source code\" of DIAG when its language server reported them, else nil."
  (ignore-errors
    (let* ((lsp (cdr (assq 'eglot-lsp-diag (flymake-diagnostic-data diag))))
           (parts (seq-remove (lambda (s) (or (null s) (string-empty-p s)))
                              (list (plist-get lsp :source)
                                    (and (plist-get lsp :code)
                                         (format "%s" (plist-get lsp :code)))))))
      (and parts (string-join parts " ")))))

(defun kp/agent--diagnostic-plists (diags)
  "Turn Flymake DIAGS of the current buffer into plists."
  (mapcar (lambda (d)
            (let ((beg (flymake-diagnostic-beg d)))
              (list :line (line-number-at-pos beg)
                    :col (save-excursion (goto-char beg) (current-column))
                    :severity (kp/agent--severity (flymake-diagnostic-type d))
                    :message (flymake-diagnostic-text d)
                    :origin (kp/agent--diagnostic-origin d))))
          diags))

(defun kp/agent--diagnostic< (x y)
  "Non-nil when diagnostic X comes before Y: by line, column, then severity."
  (let ((rank (lambda (d) (or (seq-position kp/agent--severities (plist-get d :severity)) 9))))
    (cond ((/= (plist-get x :line) (plist-get y :line)) (< (plist-get x :line) (plist-get y :line)))
          ((/= (plist-get x :col) (plist-get y :col)) (< (plist-get x :col) (plist-get y :col)))
          (t (< (funcall rank x) (funcall rank y))))))

(defun kp/agent-format-diagnostics (file diags)
  "One line per diagnostic in DIAGS (plists) for FILE, sorted by position."
  (mapconcat
   (lambda (d)
     (format "@%s:%d [%s] %s%s" file (plist-get d :line) (plist-get d :severity)
             (replace-regexp-in-string "[ \t]*\n[ \t]*" " " (plist-get d :message))
             (if (plist-get d :origin) (format " (%s)" (plist-get d :origin)) "")))
   (sort (copy-sequence diags) #'kp/agent--diagnostic<)
   "\n"))

;;;; Git hunks, changed files, worktrees

(defun kp/agent--parse-hunks (diff)
  "The hunks of a `git diff -U0' DIFF as plists (:a :b :head :lines)."
  (let (out)
    (dolist (line (split-string diff "\n"))
      (cond ((string-match "^@@ -[^ ]+ \\+\\([0-9]+\\),?\\([0-9]*\\) @@" line)
             (let* ((start (max (string-to-number (match-string 1 line)) 1))
                    (count (if (string-empty-p (match-string 2 line))
                               1
                             (string-to-number (match-string 2 line)))))
               (push (list :a start :b (+ start (max count 1) -1) :head line :lines nil) out)))
            ((and out (string-match-p "^[-+ ]" line))
             (setf (plist-get (car out) :lines)
                   (append (plist-get (car out) :lines) (list line))))))
    (nreverse out)))

(defun kp/agent--git-root ()
  "The top of the git repository of this buffer, or \"\" outside one."
  (string-trim
   (or (kp/agent--run "git" nil t "-C"
                      (expand-file-name (if buffer-file-name
                                            (file-name-directory buffer-file-name)
                                          default-directory))
                      "rev-parse" "--show-toplevel")
       "")))

;;;; Capturing the agent pane

(defun kp/agent--capture-command (target)
  "The command, as a list, that prints TARGET's screen and scrollback."
  (let ((id (plist-get target :id)))
    (pcase (plist-get target :kind)
      ('rex (list "rex" "capture" "-s" id "-b" id "--trim"))
      ('t3 (list "t3" "thread" "show" id "--messages" "8"))
      (_ (list "tmux" "capture-pane" "-p" "-J" "-S" "-2000" "-t" id)))))

(defun kp/agent--capture (target)
  "TARGET's screen and scrollback, or nil."
  (let ((cmd (kp/agent--capture-command target)))
    (apply #'kp/agent--run (car cmd) nil nil (cdr cmd))))

(defun kp/agent--pane-target ()
  "The chosen Rex or tmux pane or T3 thread; refuse the clipboard, which cannot be read back."
  (let ((target (kp/agent--target)))
    (when (eq (plist-get target :kind) 'clipboard)
      (user-error "Capture needs a Rex pane, tmux pane or T3 thread: choose one with SPC a a"))
    target))

(defun kp/agent--monitor-buffer ()
  "The monitor buffer, created on first use."
  (let ((buf (get-buffer-create kp/agent--monitor)))
    (with-current-buffer buf
      (unless (derived-mode-p 'special-mode)
        (special-mode)
        (add-hook 'kill-buffer-hook #'kp/agent--stop-tail nil t)))
    buf))

(defun kp/agent--set-monitor (buf out)
  "Replace the text of monitor BUF with OUT.
Point follows the end when it was there, or when the window is not selected."
  (with-current-buffer buf
    (let* ((win (get-buffer-window buf))
           (old (and win (window-point win)))
           (follow (or (null win)
                       (not (eq win (selected-window)))
                       (>= old (point-max))))
           (inhibit-read-only t))
      (erase-buffer)
      (insert (string-trim-right out))
      (when win
        (set-window-point win (if follow (point-max) (min old (point-max))))))))

(defun kp/agent--show-capture (target)
  "Show TARGET's screen in the monitor window and select it."
  (let ((out (kp/agent--capture target)))
    (unless out
      (setq kp/agent-target nil)
      (user-error "Could not read the agent pane"))
    (let* ((buf (kp/agent--monitor-buffer))
           (win (or (get-buffer-window buf)
                    (display-buffer buf '((display-buffer-in-direction)
                                          (direction . rightmost)
                                          (window-width . 0.4))))))
      (select-window win)
      (kp/agent--set-monitor buf out)
      (goto-char (point-max))
      t)))

(defun kp/agent-show ()
  "Show the agent pane's screen and scrollback in *agent monitor*."
  (interactive)
  (kp/agent--show-capture (kp/agent--pane-target)))

;; Live tail: a timer refreshes the monitor while its window is visible.  It exists
;; only while tailing, so the clipboard (T3 Code) target never runs one.
(defvar kp/agent--tail-timer nil)
(defvar kp/agent--tail-busy nil)
(defvar kp/agent--tail-target nil)
(defvar kp/agent--tail-env nil)

(defun kp/agent--stop-tail ()
  "Stop the live tail, if any."
  (when kp/agent--tail-timer
    (cancel-timer kp/agent--tail-timer))
  (setq kp/agent--tail-timer nil
        kp/agent--tail-busy nil
        kp/agent--tail-target nil
        kp/agent--tail-env nil))

(defun kp/agent--tail-tick ()
  "Refresh the monitor in the background; stop when its window is gone."
  (let ((buf (get-buffer kp/agent--monitor)))
    (cond
     ((or (null buf) (null (get-buffer-window buf t)))
      (kp/agent--stop-tail))
     (kp/agent--tail-busy nil)
     (t
      (setq kp/agent--tail-busy t)
      (let ((out (generate-new-buffer " *agent capture*" t))
            (process-environment kp/agent--tail-env)
            (default-directory (expand-file-name "~/")))
        (make-process
         :name "agent-capture" :buffer out :noquery t :connection-type 'pipe
         :coding 'utf-8
         :command (kp/agent--capture-command kp/agent--tail-target)
         :sentinel (lambda (proc _event)
                     (when (memq (process-status proc) '(exit signal))
                       (setq kp/agent--tail-busy nil)
                       (when (and (eql (process-exit-status proc) 0)
                                  (buffer-live-p buf)
                                  kp/agent--tail-timer)
                         (kp/agent--set-monitor
                          buf (with-current-buffer out (buffer-string))))
                       (kill-buffer out)))))))))

(defun kp/agent-toggle-monitor ()
  "Toggle live tailing of the agent pane in *agent monitor*."
  (interactive)
  (if kp/agent--tail-timer
      (progn (kp/agent--stop-tail)
             (message "Agent monitor: paused"))
    (let ((target (kp/agent--pane-target)))
      (kp/agent--show-capture target)
      (setq kp/agent--tail-target target
            kp/agent--tail-env (kp/agent--environment)
            kp/agent--tail-timer (run-with-timer 1.5 1.5 #'kp/agent--tail-tick))
      (add-hook 'kill-emacs-hook #'kp/agent--stop-tail)
      (message "Agent monitor: live"))))

;;;; Commands that send

(defun kp/agent-send-reference ()
  "Send @file to the agent, with the line range when a region is active."
  (interactive)
  (let ((file (kp/agent--file-name)))
    (if (use-region-p)
        (let ((lines (kp/agent--region-lines)))
          (kp/agent--deactivate)
          (kp/agent--send (kp/agent-reference file (car lines) (cdr lines))))
      (kp/agent--send (kp/agent-reference file)))))

(defun kp/agent-send-region ()
  "Send the region to the agent as a fenced code block with its file and lines."
  (interactive)
  (let ((file (kp/agent--file-name)))
    (unless (use-region-p)
      (user-error "No region"))
    (let* ((lines (kp/agent--region-lines))
           (body (string-trim-right
                  (buffer-substring-no-properties (region-beginning) (region-end))
                  "\n+"))
           (lang (string-remove-suffix
                  "-ts" (string-remove-suffix "-mode" (symbol-name major-mode)))))
      (kp/agent--deactivate)
      (kp/agent--send (format "@%s %s:\n```%s\n%s\n```\n"
                              file (kp/agent--range-label (car lines) (cdr lines)) lang body)))))

(defun kp/agent-send-diagnostics ()
  "Send the Flymake diagnostics of this buffer, or of the region, to the agent."
  (interactive)
  (let ((file (kp/agent--file-name)))
    (unless (bound-and-true-p flymake-mode)
      (user-error "Flymake is not running in this buffer"))
    (let ((diags (if (use-region-p)
                     (let* ((lines (kp/agent--region-lines))
                            (beg (save-excursion (goto-char (point-min))
                                                 (forward-line (1- (car lines)))
                                                 (point)))
                            (end (save-excursion (goto-char (point-min))
                                                 (forward-line (1- (cdr lines)))
                                                 (line-end-position))))
                       (kp/agent--deactivate)
                       (flymake-diagnostics beg end))
                   (flymake-diagnostics))))
      (unless diags
        (user-error "No diagnostics here"))
      (kp/agent--send
       (concat (kp/agent-format-diagnostics file (kp/agent--diagnostic-plists diags)) "\n")))))

(defun kp/agent--magit-hunk ()
  "The Magit hunk at point as (FILE FIRST LAST TEXT), or nil.
FILE is the full path with ~ for home; FIRST and LAST are the lines the
hunk covers after the change; TEXT is the hunk as Magit shows it."
  (when (and (derived-mode-p 'magit-mode) (fboundp 'magit-section-match))
    (let ((section (magit-current-section)))
      (when (and section (magit-section-match 'hunk section))
        (let* ((file (magit-section-parent-value section))
               (to (slot-value section 'to-range))
               (first (max (or (car to) 1) 1))
               (last (+ first (max (or (cadr to) 1) 1) -1)))
          (when (stringp file)
            (list (abbreviate-file-name (expand-file-name file (magit-toplevel)))
                  first last
                  (string-trim-right
                   (buffer-substring-no-properties (slot-value section 'start)
                                                   (slot-value section 'end))
                   "\n+"))))))))

(defun kp/agent-send-hunk ()
  "Send the git hunk at point to the agent.
In a Magit buffer it is the hunk Magit shows, staged, unstaged or from a
commit.  Elsewhere it is the change in this buffer against HEAD, unsaved
edits included, as the signs in the margin show it."
  (interactive)
  (if-let* ((m (kp/agent--magit-hunk)))
      (kp/agent--send
       (format "@%s %s\n```diff\n%s\n```\n" (nth 0 m)
               (kp/agent--range-label (nth 1 m) (nth 2 m)) (nth 3 m)))
    (kp/agent--send-file-hunk)))

(defun kp/agent--buffer-diff ()
  "A `git diff -U0' of this buffer's text, saved or not, against HEAD.
Its line numbers are the buffer's, so they match the signs diff-hl shows.
A file git does not know yet counts as all new."
  (let* ((path buffer-file-name)
         (old (make-temp-file "kp-agent-old-"))
         (new (make-temp-file "kp-agent-new-"))
         (coding-system-for-write 'utf-8-unix))
    (unwind-protect
        (progn
          (write-region nil nil new nil 'silent)
          ;; --filters gives the text git would check out (git-crypt, eol).
          (write-region (or (kp/agent--run "git" nil t "-C" (expand-file-name (file-name-directory path))
                                           "cat-file" "--filters"
                                           (concat "HEAD:./" (file-name-nondirectory path)))
                            "")
                        nil old nil 'silent)
          (with-temp-buffer
            ;; Exit status 1 only says the files differ.
            (call-process "git" nil t nil "diff" "--no-index" "-U0" "--no-color" "--" old new)
            (buffer-string)))
      (delete-file old)
      (delete-file new))))

(defun kp/agent--send-file-hunk ()
  "Send the git hunk at point of this file buffer to the agent."
  (let* ((file (kp/agent--file-name))
         (row (line-number-at-pos))
         (hunk (seq-find (lambda (h) (and (>= row (plist-get h :a)) (<= row (plist-get h :b))))
                         (kp/agent--parse-hunks (kp/agent--buffer-diff)))))
    (unless hunk
      (user-error "The cursor is not on a changed hunk"))
    (kp/agent--send
     (format "@%s %s\n```diff\n%s\n```\n" file
             (kp/agent--range-label (plist-get hunk :a) (plist-get hunk :b))
             (string-join (cons (plist-get hunk :head) (plist-get hunk :lines)) "\n")))))

(defun kp/agent-changed-files (&optional root)
  "Pick a file that git status lists as changed under ROOT, and open it.
ROOT defaults to the repository of this buffer."
  (interactive)
  (let ((root (or root (kp/agent--git-root))))
    (when (string-empty-p root)
      (user-error "Not inside a git repository"))
    (let ((parts (split-string
                  (or (kp/agent--run "git" nil nil "-C" root "status" "--porcelain=v1" "-z"
                                     "--untracked-files=all")
                      "")
                  "\0" t))
          choices)
      (while parts
        (let ((entry (pop parts)))
          (when (>= (length entry) 4)
            (let ((xy (substring entry 0 2)))
              (when (string-match-p "[RC]" xy)
                (pop parts))           ; a rename or copy is followed by the old name
              (push (cons (format "%s  %s" xy (substring entry 3))
                          (expand-file-name (substring entry 3) root))
                    choices)))))
      (setq choices (nreverse choices))
      (unless choices
        (user-error "No changed files"))
      (find-file (cdr (assoc (completing-read "Changed file: "
                                              (kp/agent--ordered (mapcar #'car choices)) nil t)
                             choices))))))

(defun kp/agent-switch-worktree ()
  "Switch to another git worktree of this repository.
A worktree with changes opens its changed-files list; a clean one opens the
project menu."
  (interactive)
  (let ((root (kp/agent--git-root))
        trees)
    (when (string-empty-p root)
      (user-error "Not inside a git repository"))
    (dolist (line (split-string
                   (or (kp/agent--run "git" nil nil "-C" root "worktree" "list" "--porcelain") "")
                   "\n"))
      (cond ((string-match "^worktree \\(.+\\)$" line)
             (push (list :path (match-string 1 line) :branch "(detached)") trees))
            ((and trees (string-match "^branch refs/heads/\\(.+\\)$" line))
             (setf (plist-get (car trees) :branch) (match-string 1 line)))
            ((and trees (equal line "bare"))
             (setf (plist-get (car trees) :branch) "(bare)"))))
    (setq trees (nreverse trees))
    (let* ((choices (mapcar (lambda (tr)
                              (cons (format "%s %-28s %s"
                                            (if (equal (plist-get tr :path) root) "●" " ")
                                            (plist-get tr :branch)
                                            (abbreviate-file-name (plist-get tr :path)))
                                    tr))
                            trees))
           (tree (cdr (assoc (completing-read "Worktree: "
                                              (kp/agent--ordered (mapcar #'car choices)) nil t)
                             choices)))
           (path (plist-get tree :path)))
      (message "Worktree: %s  %s" (plist-get tree :branch) (abbreviate-file-name path))
      (if (string-empty-p (string-trim
                           (or (kp/agent--run "git" nil t "-C" path "status" "--porcelain") "")))
          (project-switch-project path)
        (kp/agent-changed-files path)))))

(kp/leader-def
  "a" '(:ignore t :wk "agent")
  "aa" '(kp/agent-pick :wk "choose agent target")
  "ar" '(kp/agent-send-reference :wk "send reference")
  "as" '(kp/agent-send-region :wk "send region")
  "ax" '(kp/agent-send-diagnostics :wk "send diagnostics")
  "ah" '(kp/agent-send-hunk :wk "send git hunk")
  "ad" '(kp/agent-changed-files :wk "changed files")
  "aw" '(kp/agent-switch-worktree :wk "switch worktree")
  "ac" '(kp/agent-show :wk "show agent pane")
  "am" '(kp/agent-toggle-monitor :wk "toggle agent monitor"))

(provide 'init-agents)
;;; init-agents.el ends here
