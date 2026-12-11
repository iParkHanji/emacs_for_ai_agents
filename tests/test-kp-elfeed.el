;;; test-kp-elfeed.el --- Tests for kp-elfeed  -*- lexical-binding: t; -*-

;; Run from the repository root:
;;   emacs --batch --eval '(progn (setq package-user-dir (expand-file-name "elpa")) (package-initialize))' \
;;     -L lisp -l tests/test-kp-elfeed.el -f ert-run-tests-batch-and-exit

(require 'ert)
(require 'cl-lib)
(require 'elfeed)
(require 'kp-elfeed)

(defmacro kp-elfeed-test-with-db (&rest body)
  "Run BODY with a fresh, empty elfeed database in a temporary directory."
  (declare (indent 0))
  `(let* ((dir (make-temp-file "kp-elfeed-test-" t))
          (elfeed-db-directory dir)
          (elfeed-db nil) (elfeed-db-feeds nil) (elfeed-db-entries nil) (elfeed-db-index nil)
          (elfeed-new-entry-hook nil)
          (kp/elfeed-export-file nil))
     (unwind-protect
         (progn (elfeed-db-ensure) ,@body)
       (delete-directory dir t))))

(defun kp-elfeed-test-add (feed-url feed-title id title content date tags)
  "Add one entry to the test database; CONTENT nil, a string, or a ref."
  (setf (elfeed-feed-title (elfeed-db-get-feed feed-url)) feed-title)
  (elfeed-db-add
   (list (elfeed-entry--create
          :id (cons (elfeed-url-to-namespace feed-url) id)
          :title title :link (concat "https://example.org/" id) :date date
          :content (if (stringp content) (elfeed-ref content) content)
          :content-type 'html :tags tags :feed-id feed-url))))

(defun kp-elfeed-test-lines (file)
  "The lines of FILE, each parsed as JSON into an alist."
  (with-temp-buffer
    (insert-file-contents file)
    (mapcar (lambda (l) (json-parse-string l :object-type 'alist :null-object nil))
            (split-string (buffer-string) "\n" t))))

(ert-deftest kp-elfeed-plain-text ()
  (should (equal (kp/elfeed--plain-text "<p>A &amp; B</p>\n <b>C</b>") "A & B C"))
  (should (equal (kp/elfeed--plain-text nil) "")))

(ert-deftest kp-elfeed-doi ()
  (should (equal (kp/elfeed--doi "https://doi.org/10.1000/182") "10.1000/182"))
  (should (equal (kp/elfeed--doi "see doi:10.5555/12345678.") "10.5555/12345678"))
  (should (equal (kp/elfeed--doi "https://journal.example/doi/10.5555/12345678?af=R") "10.5555/12345678"))
  (should (equal (kp/elfeed--doi "https://journal.example/doi/10.5555/12345678#abstract") "10.5555/12345678"))
  (should (null (kp/elfeed--doi "http://arxiv.org/abs/2401.00001v1")))
  (should (null (kp/elfeed--doi nil))))

(ert-deftest kp-elfeed-export-writes-all-entries ()
  (kp-elfeed-test-with-db
    (kp-elfeed-test-add "https://a.example/feed" "Feed A" "e1" "Wafer gap" "<p>gap</p>" 1765000000.0 '(sim unread))
    (kp-elfeed-test-add "https://a.example/feed" "Feed A" "e2" "Second" "doi:10.1000/182" 1765100000.0 '(sim))
    (kp-elfeed-test-add "https://b.example/feed" "Feed B" "e3" "Third" "x" 1765200000.0 '(unread))
    (let ((file (expand-file-name "entries.jsonl" elfeed-db-directory)))
      (should (= (kp/elfeed-export) 3))
      (let ((lines (kp-elfeed-test-lines file)))
        (should (= (length lines) 3))
        (dolist (l lines)
          (should (equal (sort (mapcar #'car l) #'string<)
                         '(abstract date doi feed_title feed_url id link tags title)))
          (should-not (member "unread" (append (alist-get 'tags l) nil)))
          (should (string-match-p "\\`[0-9-]+T[0-9:]+Z\\'" (alist-get 'date l))))
        (let ((e2 (seq-find (lambda (l) (equal (alist-get 'title l) "Second")) lines)))
          (should (equal (alist-get 'doi e2) "10.1000/182"))
          (should (equal (alist-get 'feed_title e2) "Feed A"))
          (should (equal (alist-get 'feed_url e2) "https://a.example/feed")))))))

(ert-deftest kp-elfeed-export-handles-empty-entry ()
  (kp-elfeed-test-with-db
    (kp-elfeed-test-add "https://a.example/feed" "Feed A" "e1" nil nil 1765000000.0 nil)
    (kp-elfeed-test-add "https://a.example/feed" "Feed A" "e2" "Dangling" (elfeed-ref--create :id "0000missing")
                        1765000001.0 nil)
    (should (= (kp/elfeed-export) 2))
    (let ((lines (kp-elfeed-test-lines (expand-file-name "entries.jsonl" elfeed-db-directory))))
      (dolist (l lines)
        (should (equal (alist-get 'abstract l) "")))
      (should (seq-find (lambda (l) (equal (alist-get 'title l) "")) lines)))))

(ert-deftest kp-elfeed-export-utf8 ()
  (kp-elfeed-test-with-db
    (kp-elfeed-test-add "https://a.example/feed" "Feed A" "e1" "µ-bump wafer ΔT 웨이퍼" "–" 1765000000.0 nil)
    (kp/elfeed-export)
    (let ((l (car (kp-elfeed-test-lines (expand-file-name "entries.jsonl" elfeed-db-directory)))))
      (should (equal (alist-get 'title l) "µ-bump wafer ΔT 웨이퍼"))
      (should (equal (alist-get 'abstract l) "–")))))

(ert-deftest kp-elfeed-export-atomic ()
  (kp-elfeed-test-with-db
    (kp-elfeed-test-add "https://a.example/feed" "Feed A" "e1" "One" "x" 1765000000.0 nil)
    (let ((before (directory-files elfeed-db-directory)))
      (kp/elfeed-export)
      (should (equal (seq-difference (directory-files elfeed-db-directory) before) '("entries.jsonl"))))))

(ert-deftest kp-elfeed-export-only-when-queue-empty ()
  (let ((calls 0) (count 2))
    (cl-letf (((symbol-function 'elfeed-queue-count-total) (lambda () count))
              ((symbol-function 'kp/elfeed-export) (lambda (&rest _) (cl-incf calls))))
      (kp/elfeed-export-when-done "https://a.example/feed")
      (should (= calls 0))
      (setq count 0)
      (kp/elfeed-export-when-done "https://a.example/feed")
      (should (= calls 1)))))

(defun kp-elfeed-test-entry (title tags)
  "An entry outside any database, with TITLE and TAGS."
  (elfeed-entry--create :id (cons "a.example" title) :title title :content "" :tags (copy-sequence tags)))

(ert-deftest kp-elfeed-area-topics ()
  (let ((kp/elfeed-area-topics '((sim . ((etch . "etch"))) (or . ((sched . "scheduling")))))
        (kp/elfeed-hit-scope nil) (kp/elfeed-hit-topics nil))
    (let ((s (kp-elfeed-test-entry "wet etch of scheduling wafers" '(sim)))
          (o (kp-elfeed-test-entry "lot scheduling" '(or)))
          (q (kp-elfeed-test-entry "etch scheduling" '(eqp))))
      (mapc #'kp/elfeed-tag-hit (list s o q))
      (should (equal (sort (copy-sequence (elfeed-entry-tags s)) #'string<) '(etch hit sim)))
      (should (equal (sort (copy-sequence (elfeed-entry-tags o)) #'string<) '(hit or sched)))
      (should (equal (elfeed-entry-tags q) '(eqp))))))

(ert-deftest kp-elfeed-legacy-topics ()
  (let ((kp/elfeed-area-topics nil) (kp/elfeed-hit-scope 'sim) (kp/elfeed-hit-topics '((etch . "etch"))))
    (let ((s (kp-elfeed-test-entry "wet etch" '(sim)))
          (u (kp-elfeed-test-entry "wet etch" nil)))
      (mapc #'kp/elfeed-tag-hit (list s u))
      (should (equal (sort (copy-sequence (elfeed-entry-tags s)) #'string<) '(etch hit sim)))
      (should (null (elfeed-entry-tags u))))))

(ert-deftest kp-elfeed-export-survives-raw-bytes ()
  ;; A mis-encoded feed can leave raw bytes in a title; json-insert refuses them. The entry is written with
  ;; U+FFFD in their place and the rest of the export goes on.
  (kp-elfeed-test-with-db
    (kp-elfeed-test-add "https://a.example/feed" "Feed A" "e1" (string ?a #x3FFF80) "x" 1765000000.0 nil)
    (kp-elfeed-test-add "https://a.example/feed" "Feed A" "e2" "Fine" "y" 1765000001.0 nil)
    (should (= (kp/elfeed-export) 2))
    (let ((titles (mapcar (lambda (l) (alist-get 'title l))
                          (kp-elfeed-test-lines (expand-file-name "entries.jsonl" elfeed-db-directory)))))
      (should (member "a\uFFFD" titles))
      (should (member "Fine" titles)))))

(ert-deftest kp-elfeed-invalid-topic-regexp-is-skipped ()
  ;; One bad pattern must not stop new entries of every area from being added.
  (let ((kp/elfeed-area-topics '((sim . ((bad . "wafer \\(bow") (ok . "wafer")))))
        (kp/elfeed-hit-scope nil) (kp/elfeed-hit-topics nil)
        (e (kp-elfeed-test-entry "wafer bow" '(sim))))
    (kp/elfeed-tag-hit e)
    (should (equal (sort (copy-sequence (elfeed-entry-tags e)) #'string<) '(hit ok sim)))))

(ert-deftest kp-elfeed-daily-update-reads-feed-list-first ()
  "The daily fetch reads the elfeed-org feed list before fetching, as opening elfeed does.
In a daemon where nobody has opened elfeed, `elfeed-feeds' is still empty."
  (require 'elfeed-org)
  (let* ((org (make-temp-file "kp-elfeed-feeds-" nil ".org"
                              "* Feeds :elfeed:\n** https://feeds.example.org/one.xml :journal:\n"))
         (rmh-elfeed-org-files (list org))
         (rmh-elfeed-org-tree-id "elfeed")
         (elfeed-feeds nil)
         (elfeed-new-entry-hook nil)
         (seen 'not-called))
    (unwind-protect
        (cl-letf (((symbol-function 'elfeed-update) (lambda (&rest _) (setq seen elfeed-feeds))))
          (kp/elfeed-daily-update)
          (should (equal (mapcar (lambda (f) (if (consp f) (car f) f)) seen)
                         '("https://feeds.example.org/one.xml"))))
      (delete-file org))))

;;; test-kp-elfeed.el ends here
