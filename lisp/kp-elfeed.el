;;; kp-elfeed.el --- Topic tags and a JSON Lines export for elfeed  -*- lexical-binding: t; -*-

;; Two additions to elfeed, both configured from outside this repository:
;;
;; Topic tags. A new entry whose title or abstract matches a topic gets the tags `hit' and the
;; topic's tag. Topics are grouped by area: an entry is checked only against the topics of the
;; areas it is tagged with (an area is a tag the feed list gives a group of feeds).
;;
;; Export. After each complete fetch, every entry is written as one JSON object per line to
;; `entries.jsonl' in the elfeed database directory, so that tools outside Emacs can search the
;; feeds without asking the running editor. Reading state (the `unread' tag) is left out.
;;
;; This file does not load elfeed: it is required at startup, and elfeed loads on first use.

;;; Code:

(require 'cl-lib)
(require 'dom)
(require 'seq)
(require 'subr-x)
(require 'xml)

(defvar elfeed-db-directory)
(defvar elfeed-db-entries)
(declare-function elfeed-db-ensure "elfeed-db")
(declare-function elfeed-deref "elfeed-db")
(declare-function elfeed-entry-content "elfeed-db")
(declare-function elfeed-entry-content-type "elfeed-db")
(declare-function elfeed-entry-date "elfeed-db")
(declare-function elfeed-entry-feed "elfeed-db")
(declare-function elfeed-entry-feed-id "elfeed-db")
(declare-function elfeed-entry-id "elfeed-db")
(declare-function elfeed-entry-link "elfeed-db")
(declare-function elfeed-entry-tags "elfeed-db")
(declare-function elfeed-entry-title "elfeed-db")
(declare-function elfeed-feed-title "elfeed-db")
(declare-function elfeed-queue-count-total "elfeed")
(declare-function elfeed-tag "elfeed-db")
(declare-function elfeed-update "elfeed")
(declare-function rmh-elfeed-org-process-advice "elfeed-org")

;;;; Topic tags

(defvar kp/elfeed-area-topics nil
  "Alist of (AREA-TAG . TOPICS), TOPICS an alist of (TOPIC-TAG . REGEXP).
A new entry tagged AREA-TAG whose title or content matches REGEXP gets the tags `hit' and
TOPIC-TAG. An entry is checked only against the topics of the areas among its tags. When this
is nil, `kp/elfeed-hit-scope' and `kp/elfeed-hit-topics' are used instead, as one area.")

(defvar kp/elfeed-hit-topics nil
  "Alist of (TAG . REGEXP), used when `kp/elfeed-area-topics' is nil.
A new entry matching REGEXP in its title or content gets the tags `hit' and TAG.")

(defvar kp/elfeed-hit-scope nil
  "A tag: only entries carrying it are checked against `kp/elfeed-hit-topics'.
nil checks every entry. Used only when `kp/elfeed-area-topics' is nil.")

(defun kp/elfeed--topics-for (tags)
  "The topics, an alist of (TOPIC-TAG . REGEXP), that apply to an entry carrying TAGS."
  (if kp/elfeed-area-topics
      (apply #'append (mapcar (lambda (area) (and (memq (car area) tags) (cdr area)))
                              kp/elfeed-area-topics))
    (when (or (null kp/elfeed-hit-scope) (memq kp/elfeed-hit-scope tags))
      kp/elfeed-hit-topics)))

(defvar kp/elfeed--bad-topics nil "Topics whose regexp failed to compile, reported once each.")

(defun kp/elfeed--topic-matches-p (topic text)
  "Non-nil if TOPIC's regexp matches TEXT. An invalid regexp is reported once and never matches,
so one bad pattern cannot stop new entries from being added."
  (condition-case err
      (string-match-p (cdr topic) text)
    (invalid-regexp
     (unless (member topic kp/elfeed--bad-topics)
       (push topic kp/elfeed--bad-topics)
       (message "kp/elfeed: topic `%s' has an invalid regexp and is skipped: %s" (car topic) (cadr err)))
     nil)))

(defun kp/elfeed-tag-hit (entry)
  "Tag ENTRY `hit' and each of its areas' topics that matches its title or content."
  (when-let* ((topics (kp/elfeed--topics-for (elfeed-entry-tags entry))))
    (let* ((case-fold-search t)
           (content (elfeed-deref (elfeed-entry-content entry)))
           (text (concat (or (elfeed-entry-title entry) "") "\n" (if (stringp content) content "")))
           (tags nil))
      (dolist (topic topics)
        (when (kp/elfeed--topic-matches-p topic text) (cl-pushnew (car topic) tags)))
      (when tags (apply #'elfeed-tag entry 'hit tags)))))

;;;; Export

(defvar kp/elfeed-export-file nil
  "File the export writes. nil means `entries.jsonl' in `elfeed-db-directory', read at call time.")

(defun kp/elfeed--squeeze (text)
  "TEXT with runs of whitespace made single spaces and the ends trimmed."
  (string-trim (replace-regexp-in-string "[ \t\n\r\f ]+" " " text)))

(defun kp/elfeed--dom-text (node)
  "Collect text leaves under DOM NODE separated by spaces, skipping script/style."
  (if (memq (dom-tag node) '(script style))
      ""
    (mapconcat
     (lambda (elem)
       (cond
        ((stringp elem) elem)
        ((consp elem) (kp/elfeed--dom-text elem))
        (t "")))
     (dom-children node)
     " ")))

(defun kp/elfeed--plain-text (html)
  "The text of HTML, markup removed and entities decoded, whitespace collapsed. nil gives \"\"."
  (if (or (null html) (string-empty-p html))
      ""
    (kp/elfeed--squeeze
     (if (and (fboundp 'libxml-available-p) (libxml-available-p))
         (with-temp-buffer
           (insert html)
           (let ((dom (libxml-parse-html-region (point-min) (point-max))))
             (if dom (kp/elfeed--dom-text dom) "")))
       (xml-substitute-special (replace-regexp-in-string "<[^>]*>" " " html))))))

(defconst kp/elfeed--doi-regexp "10\\.[0-9]\\{4,9\\}/[^ \t\n\"<>?#&]+"
  "A DOI as it appears in links and text; it stops at a URL's ?query or #fragment.")

(defun kp/elfeed--doi (string)
  "The first DOI in STRING, trailing punctuation removed, or nil."
  (when (and (stringp string) (string-match kp/elfeed--doi-regexp string))
    (replace-regexp-in-string "[.,;)]+\\'" "" (match-string 0 string))))

(defun kp/elfeed--entry-plist (entry)
  "ENTRY as a plist for `json-insert'."
  (let* ((feed (elfeed-entry-feed entry))
         (raw (elfeed-deref (elfeed-entry-content entry)))
         (raw (if (stringp raw) raw ""))
         (link (or (elfeed-entry-link entry) "")))
    (list :id (format "%s %s" (elfeed-entry-feed-id entry) (cdr (elfeed-entry-id entry)))
          :title (or (elfeed-entry-title entry) "")
          :link link
          :date (format-time-string "%FT%TZ" (elfeed-entry-date entry) t)
          :feed_title (or (and feed (elfeed-feed-title feed)) "")
          :feed_url (or (elfeed-entry-feed-id entry) "")
          :tags (vconcat (mapcar #'symbol-name (remq 'unread (elfeed-entry-tags entry))))
          :abstract (if (eq (elfeed-entry-content-type entry) 'html)
                        (kp/elfeed--plain-text raw)
                      (kp/elfeed--squeeze raw))
          :doi (or (kp/elfeed--doi link) (kp/elfeed--doi raw) :null))))

(defun kp/elfeed--valid-text (s)
  "S with raw bytes and lone surrogates, which JSON cannot hold, replaced by U+FFFD."
  (concat (mapcar (lambda (c) (if (or (> c #x10FFFF) (<= #xD800 c #xDFFF)) #xFFFD c)) s)))

(defun kp/elfeed--clean-plist (plist)
  "PLIST with every string, and every string in a vector, passed through `kp/elfeed--valid-text'."
  (cl-loop for (key value) on plist by #'cddr
           append (list key (cond ((stringp value) (kp/elfeed--valid-text value))
                                  ((vectorp value) (vconcat (mapcar #'kp/elfeed--valid-text value)))
                                  (t value)))))

(defun kp/elfeed--insert-entry (entry)
  "Insert ENTRY as one JSON line. Returns `ok', `cleaned' (invalid characters replaced) or `skipped'."
  (let ((plist (kp/elfeed--entry-plist entry))
        (start (point)))
    (condition-case nil
        (progn (json-insert plist) (insert "\n") 'ok)
      (error
       (delete-region start (point))
       (condition-case nil
           (progn (json-insert (kp/elfeed--clean-plist plist)) (insert "\n") 'cleaned)
         (error (delete-region start (point)) 'skipped))))))

(defun kp/elfeed-export (&optional file)
  "Write every elfeed entry as JSON Lines to FILE, by default `kp/elfeed-export-file'.
The file is written to a temporary name and renamed into place, so a reader never sees half
of it. Returns the number of entries written."
  (interactive)
  (require 'elfeed)
  (elfeed-db-ensure)
  (let* ((file (or file kp/elfeed-export-file
                   (expand-file-name "entries.jsonl" elfeed-db-directory)))
         (tmp (make-temp-file (expand-file-name ".entries-" (file-name-directory file)) nil ".tmp"))
         (n 0) (cleaned 0) (skipped 0))
    (unwind-protect
        (progn
          (with-temp-buffer
            (maphash (lambda (_id entry)
                       (pcase (kp/elfeed--insert-entry entry)
                         ('ok (setq n (1+ n)))
                         ('cleaned (setq n (1+ n) cleaned (1+ cleaned)))
                         ('skipped (setq skipped (1+ skipped)))))
                     elfeed-db-entries)
            (let ((coding-system-for-write 'utf-8-unix))
              (write-region nil nil tmp nil 'silent)))
          (rename-file tmp file t))
      (when (file-exists-p tmp) (delete-file tmp)))
    (when (> (+ cleaned skipped) 0)
      (message "kp/elfeed-export: %d entries had characters JSON cannot hold (replaced), %d skipped"
               cleaned skipped))
    (when (called-interactively-p 'interactive)
      (message "Exported %d entries to %s" n file))
    n))

(defun kp/elfeed-export-when-done (_url)
  "Export the entries once a fetch has finished, for `elfeed-update-hook'.
Elfeed runs that hook after each feed, failed ones included, and lowers its queue count
before it does, so the count is 0 only in the hook of the last feed."
  (when (zerop (elfeed-queue-count-total))
    (condition-case err
        (kp/elfeed-export)
      (error (message "kp/elfeed-export failed: %S" err)))))

(defun kp/elfeed-daily-update ()
  "Fetch every elfeed feed in the background.
elfeed-org reads the feed list only when the `elfeed' command runs, so in
a daemon where nobody has opened elfeed `elfeed-feeds' is empty: read it
first, the same way.  This also picks up feeds added to the Org file since
the last fetch."
  (require 'elfeed)
  (when (featurep 'elfeed-org)
    (rmh-elfeed-org-process-advice))
  (elfeed-update))

(provide 'kp-elfeed)
;;; kp-elfeed.el ends here
