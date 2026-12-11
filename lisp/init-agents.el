;;; init-agents.el --- Rex bridge to terminal agents -*- lexical-binding: t; -*-

;; Hand code to an agent (Claude Code, Codex, a local model) running in a Rex
;; pane, and read the agent's screen back in Emacs. Text is pasted into the
;; agent's prompt and never submitted: you press Enter in the agent pane.
;; The same keys as in Neovim:
;;   SPC a a  choose the agent pane (asked once, then remembered)
;;   SPC a r  send a reference: @file, plus the selected lines when a region is active
;;   SPC a s  send the region as a fenced code block
;;   SPC a c  show the agent pane's screen and scrollback in *rex agent*
;; A daemon has no Rex environment of its own, so rex runs with the client
;; frame's environment (REX_SERVER, REX_BLOCK) when the frame has one.

(require 'json)

(defvar kp/rex-agent-block nil
  "Rex block ID of the agent pane, set by `kp/rex-agent-pick'.")

(defun kp/rex--environment ()
  "The client frame's environment when it has one, else Emacs's own."
  (or (frame-parameter nil 'environment) process-environment))

(defun kp/rex--run (input &rest args)
  "Run rex with ARGS, feeding INPUT on stdin when non-nil.
Return the output, or nil after reporting the error."
  (let ((process-environment (kp/rex--environment))
        (default-directory (expand-file-name "~/"))
        (coding-system-for-read 'utf-8)
        (coding-system-for-write 'utf-8))
    (with-temp-buffer
      (let ((status (if input
                        (apply #'call-process-region input nil "rex" nil t nil args)
                      (apply #'call-process "rex" nil t nil args))))
        (if (eql status 0)
            (buffer-string)
          (message "rex %s: %s" (car args) (string-trim (buffer-string)))
          nil)))))

(defun kp/rex--last-line (text)
  "The last non-blank line of TEXT."
  (car (last (split-string (string-trim (or text "")) "\n"))))

(defun kp/rex--json (&rest args)
  "Run rex with ARGS and parse its JSON output, or return nil."
  (let ((out (apply #'kp/rex--run nil args)))
    (and out (json-parse-string out :object-type 'alist :array-type 'list))))

(defun kp/rex-agent-pick ()
  "Choose the agent pane among the blocks of every Rex session.
The session this frame runs in comes first and is marked with a bullet."
  (interactive)
  (let* ((self (let ((process-environment (kp/rex--environment)))
                 (getenv "REX_BLOCK")))
         (here (alist-get 'session_id (kp/rex--json "whoami" "--json")))
         (sessions (alist-get 'sessions (kp/rex--json "ls" "--json")))
         (sessions (append (seq-filter (lambda (s) (equal (alist-get 'session_id s) here)) sessions)
                           (seq-remove (lambda (s) (equal (alist-get 'session_id s) here)) sessions)))
         (choices nil))
    (dolist (sess sessions)
      (let ((sid (alist-get 'session_id sess)))
        (dolist (b (alist-get 'blocks (kp/rex--json "block" "ls" "-s" sid "--json")))
          (let ((id (alist-get 'block_id b)))
            (unless (equal id self)
              (push (cons (format "%s %-18s %-8s %s  %s"
                                  (if (equal sid here) "●" " ")
                                  (truncate-string-to-width (or (alist-get 'label sess) "") 18)
                                  (or (alist-get 'label b) "")
                                  (substring id (max 0 (- (length id) 6)))
                                  (truncate-string-to-width
                                   (or (kp/rex--last-line
                                        (kp/rex--run nil "capture" "-s" id "-b" id "--trim"))
                                       "")
                                   50))
                          id)
                    choices))))))
    (setq choices (nreverse choices))
    (unless choices
      (user-error "No other pane in any Rex session"))
    (setq kp/rex-agent-block
          (cdr (assoc (completing-read
                       "Agent pane: "
                       (lambda (str pred action)   ; keep the order: this session first
                         (if (eq action 'metadata)
                             '(metadata (display-sort-function . identity)
                                        (cycle-sort-function . identity))
                           (complete-with-action action choices str pred)))
                       nil t)
                      choices)))))

(defun kp/rex--send (text)
  "Paste TEXT into the agent pane, choosing the pane first if needed."
  (unless kp/rex-agent-block
    (kp/rex-agent-pick))
  (unless (kp/rex--run text "send" "-s" kp/rex-agent-block "-b" kp/rex-agent-block)
    (setq kp/rex-agent-block nil)))     ; the pane is gone; ask again next time

(defun kp/rex--file-name ()
  "This buffer's full file name, with ~ for home.
The agent runs in its own working directory, so a path relative to the
project or to Emacs could name a different file there."
  (abbreviate-file-name
   (or buffer-file-name (user-error "This buffer has no file"))))

(defun kp/rex--region-lines ()
  "First and last line of the region; a region ending at a line start ends before it."
  (let ((beg (region-beginning))
        (end (region-end)))
    (when (and (> end beg) (eq (char-before end) ?\n))
      (setq end (1- end)))
    (cons (line-number-at-pos beg) (line-number-at-pos end))))

(defun kp/rex--deactivate ()
  "Leave the region or Evil's visual state."
  (if (and (bound-and-true-p evil-local-mode) (evil-visual-state-p))
      (evil-exit-visual-state)
    (deactivate-mark)))

(defun kp/rex-agent-send-reference ()
  "Send @file to the agent, with the line range when a region is active."
  (interactive)
  (let ((text (concat "@" (kp/rex--file-name) " ")))
    (when (use-region-p)
      (let ((lines (kp/rex--region-lines)))
        (setq text (concat text
                           (if (= (car lines) (cdr lines))
                               (format "line %d " (car lines))
                             (format "lines %d-%d " (car lines) (cdr lines)))))
        (kp/rex--deactivate)))
    (kp/rex--send text)))

(defun kp/rex-agent-send-region ()
  "Send the region to the agent as a fenced code block with its file and lines."
  (interactive)
  (unless (use-region-p)
    (user-error "No region"))
  (let* ((lines (kp/rex--region-lines))
         (body (string-trim-right
                (buffer-substring-no-properties (region-beginning) (region-end))
                "\n+"))
         (lang (string-remove-suffix
                "-ts" (string-remove-suffix "-mode" (symbol-name major-mode))))
         (text (format "%s lines %d-%d:\n```%s\n%s\n```\n"
                       (kp/rex--file-name) (car lines) (cdr lines) lang body)))
    (kp/rex--deactivate)
    ;; Bracketed paste, so the agent takes the newlines as text and does not submit.
    (kp/rex--send (concat "\e[200~" text "\e[201~"))))

(defun kp/rex-agent-show ()
  "Show the agent pane's screen and scrollback in *rex agent*."
  (interactive)
  (unless kp/rex-agent-block
    (kp/rex-agent-pick))
  (let ((out (kp/rex--run nil "capture" "-s" kp/rex-agent-block "-b" kp/rex-agent-block "--trim")))
    (unless out
      (setq kp/rex-agent-block nil)
      (user-error "Could not read the agent pane"))
    (with-current-buffer (get-buffer-create "*rex agent*")
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert out))
      (special-mode)
      (goto-char (point-max))
      (pop-to-buffer (current-buffer)))))

(kp/leader-def
  "a" '(:ignore t :wk "agent (Rex)")
  "aa" '(kp/rex-agent-pick :wk "choose agent pane")
  "ar" '(kp/rex-agent-send-reference :wk "send reference")
  "as" '(kp/rex-agent-send-region :wk "send region")
  "ac" '(kp/rex-agent-show :wk "show agent pane"))

(provide 'init-agents)
;;; init-agents.el ends here
