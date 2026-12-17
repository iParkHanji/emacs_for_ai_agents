;;; init-languages.el --- Language configurations -*- lexical-binding: t; -*-

;; --- Python ---
(with-eval-after-load 'python
  (setq python-indent-offset 4
        python-shell-interpreter "python3"
        python-shell-interpreter-args "-i")
  (add-hook 'python-ts-mode-hook #'kp/eglot-ensure-safe))

;; --- Java (jdtls via eglot) ---
;; The launcher is on PATH or in the manual install under ~/.local/share/jdtls.
;; jdtls needs JDK 21+; bin/jdtls-java in this repository finds one even when the
;; default `java' is older, and the launcher gets it as --java-executable.
(defconst kp/jdtls-java
  (expand-file-name "bin/jdtls-java"
                    (or (bound-and-true-p minimal-emacs-user-directory) user-emacs-directory))
  "Script that runs jdtls on the first JDK 21 or newer it finds.")

(defconst kp/jdk21-home
  (seq-find #'file-directory-p
            '("/opt/local/Library/Java/JavaVirtualMachines/jdk-21-eclipse-temurin.jdk/Contents/Home"
              "/usr/lib/jvm/java-21-openjdk-amd64"))
  "JDK 21 at the usual MacPorts or Debian/Ubuntu path, or nil.")

(defun kp/jdtls-executable ()
  "Return the jdtls launcher: PATH first, then the manual install."
  (or (executable-find "jdtls")
      (let ((manual (expand-file-name "~/.local/share/jdtls/bin/jdtls")))
        (and (file-executable-p manual) manual))))

(with-eval-after-load 'eglot
  (defun kp/jdtls-command (_interactive)
    "Return jdtls command with per-project workspace directory."
    (let* ((jdtls (or (kp/jdtls-executable)
                      (user-error "jdtls not found: not on PATH or in ~/.local/share/jdtls")))
           (project (project-current))
           (root (if project (project-root project) default-directory))
           (project-name (file-name-nondirectory (directory-file-name root)))
           (workspace-dir (expand-file-name project-name "~/.cache/emacs-jdtls")))
      `(,jdtls
        "--java-executable" ,kp/jdtls-java
        "--jvm-arg=-Xmx2G"
        "-data" ,workspace-dir)))

  (add-to-list 'eglot-server-programs '(java-mode . kp/jdtls-command))
  (add-to-list 'eglot-server-programs '(java-ts-mode . kp/jdtls-command)))

;; Per-buffer workspace settings for jdtls
(defun kp/java-eglot-workspace-config (server)
  "Return jdtls workspace configuration for SERVER."
  (ignore server)
  `(:java
    (:import
     (:gradle
      (:java
       (:home ,(or (getenv "JAVA_HOME") kp/jdk21-home))))
     :configuration
     (:runtimes
      ,(if kp/jdk21-home
           (vector (list :name "JavaSE-21" :path kp/jdk21-home :default t))
         [])))))

(setq-default eglot-workspace-configuration #'kp/java-eglot-workspace-config)

(add-hook 'java-ts-mode-hook #'kp/eglot-ensure-safe)

;; --- LaTeX ---
(use-package tex
  :ensure auctex
  :hook (LaTeX-mode . kp/eglot-ensure-safe)
  :hook (LaTeX-mode . turn-on-reftex)
  :hook (LaTeX-mode . auto-fill-mode)
  :hook (LaTeX-mode . TeX-PDF-mode)
  :config
  (setq-default TeX-engine 'xetex
                TeX-master t)
  (setq TeX-parse-self t
        TeX-auto-save t
        TeX-save-query nil
        TeX-show-compilation t
        TeX-command-extra-options "-shell-escape"
        TeX-source-correlate-mode t
        TeX-source-correlate-method 'synctex)
  (setq reftex-default-bibliography '("~/org/papers/bibliography.bib")
        reftex-plug-into-AUCTeX t
        reftex-enable-partial-scans t
        reftex-save-parse-info t
        reftex-use-multiple-selection-buffers t)
  (setq TeX-view-program-list
        '(("Skim" "/Applications/Skim.app/Contents/SharedSupport/displayline -r -b %n %o %b")
          ("Preview" "/usr/bin/open -a Preview.app %o")))
  (setq TeX-view-program-selection
        '((output-pdf "Preview") (output-dvi "Skim") (output-html "open")))
  (add-to-list 'TeX-command-list '("XeLaTeX" "%`xelatex%(mode)%' %(extraopts) %t" TeX-run-TeX nil t))
  (add-hook 'TeX-after-compilation-finished-functions #'TeX-revert-document-buffer))

(use-package cdlatex
  :defer t
  :hook (LaTeX-mode . cdlatex-mode)
  :config
  (setq cdlatex-env-alist
        '(("bmatrix" "\\begin{bmatrix}\n?\n\\end{bmatrix}" nil)
          ("equation*" "\\begin{equation*}\n?\n\\end{equation*}" nil)))
  (setq cdlatex-math-symbol-alist
        '((?_ ("\\downarrow"  ""           "\\inf"))
          (?2 ("^2"           "\\sqrt{?}"     ""     ))
          (?3 ("^3"           "\\sqrt[3]{?}"  ""     ))
          (?^ ("\\uparrow"    ""           "\\sup"))
          (?k ("\\kappa"      ""           "\\ker"))
          (?m ("\\mu"         ""           "\\lim"))
          (?c (""             "\\circ"     "\\cos"))
          (?d ("\\delta"      "\\partial"  "\\dim"))
          (?D ("\\Delta"      "\\nabla"    "\\deg"))
          (?F ("\\Phi"))
          (?. ("\\cdot" "\\dots"))
          (?: ("\\vdots" "\\ddots"))
          (?* ("\\times" "\\star" "\\ast")))
        cdlatex-math-modify-alist
        '((?B "\\mathbb"        nil          t    nil  nil)
          (?a "\\abs"           nil          t    nil  nil))))

(use-package laas
  :defer t
  :hook (LaTeX-mode . laas-mode))

;; --- SQL ---
(with-eval-after-load 'sql
  (setq sql-sqlite-program "/opt/local/bin/sqlite3"
        sql-oracle-program "sql"
        sql-sqlite-options '("-header" "-column" "-interactive")
        sql-use-indent-support t))
(add-hook 'sql-mode-hook #'kp/eglot-ensure-safe)

;; --- Markdown ---
(use-package markdown-mode
  :defer t
  :config
  (setq markdown-command "multimarkdown"
        markdown-enable-math t
        markdown-enable-highlighting-syntax t
        markdown-enable-wiki-links t
        markdown-fontify-code-blocks-natively t)
  (setq markdown-code-lang-modes
        (append '(("python" . python-mode)
                  ("sql" . sql-mode))
                markdown-code-lang-modes))
  ;; Align markdown code faces with org-mode
  ;; - code blocks: dark bg + native syntax highlighting (like org src blocks)
  ;; - inline code: default fg on dark bg (subdued)
  (custom-set-faces
   '(markdown-code-face ((t (:inherit org-block))))
   '(markdown-pre-face ((t (:inherit org-block))))
   '(markdown-inline-code-face ((t (:inherit org-code))))))

;; --- Rust (on-demand) ---
(use-package rustic
  :defer t
  :init
  ;; Use built-in eglot (via kp/eglot-ensure-safe), never lsp-mode.
  (setq rustic-lsp-setup-p nil
        rustic-lsp-client 'eglot)
  :config
  (setq rustic-format-on-save t
        rustic-indent-offset 2)
  (add-hook 'rustic-mode-hook #'kp/eglot-ensure-safe))

;; --- R (ESS + eglot) ---
(use-package ess
  :defer t
  :init
  ;; Prevent ESS from starting an inferior R process on mode activation.
  ;; Without this, opening an R src block in org (for fontification) or
  ;; visiting a .R file in daemon mode hangs Emacs.
  (setq ess-ask-for-ess-directory nil
        inferior-ess-r-program "R"
        ess-r-package-auto-enable-namespaced-evaluation nil
        ess-gen-proc-buffer-name-function #'ess-gen-proc-buffer-name:simple)
  :config
  (setq ess-use-flymake nil           ; use eglot instead
        ess-style 'RStudio))

(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs '(ess-r-mode . ("R" "--slave" "-e" "languageserver::run()"))))
(add-hook 'ess-r-mode-hook #'kp/eglot-ensure-safe)

;; --- C/C++ (on-demand) ---
(with-eval-after-load 'cc-mode
  (setq c-basic-offset 2))

;; --- Emacs Lisp ---
(add-hook 'emacs-lisp-mode-hook #'turn-on-eldoc-mode)

;; --- Prose check (silverplate) ---
;; https://github.com/ie-on-ai/silverplate
;; Flags words your lists mark in Org and Markdown files inside a folder that opts in
;; (.silverplate.toml or .jargon-terms.csv in it or a parent).  Prefers a
;; `silverplate-env' wrapper on PATH (loads env for the daemon), else `silverplate'.
;; eglot attaches every buffer of a project to a running server, so an automatic start
;; asks the server to skip documents outside opted-in folders (requireProject).
;; M-x eglot by hand checks any Org or Markdown buffer.
(defun kp/silverplate-executable ()
  "Return `silverplate-env' on PATH when present, else `silverplate'."
  (or (executable-find "silverplate-env")
      (executable-find "silverplate")))

(defun kp/silverplate-contact (interactive _project)
  "Eglot contact for silverplate; INTERACTIVE checks any Org/Markdown buffer."
  (let ((bin (or (kp/silverplate-executable) "silverplate")))
    (if interactive
        (list bin "lsp")
      (list bin "lsp" :initializationOptions '(:requireProject t)))))

(defun kp/silverplate-opted-in-p ()
  "Non-nil when the current file sits in a folder that opts in to silverplate."
  (and buffer-file-name
       (not (file-remote-p buffer-file-name))
       (locate-dominating-file
        buffer-file-name
        (lambda (dir)
          (or (file-exists-p (expand-file-name ".silverplate.toml" dir))
              (file-exists-p (expand-file-name ".jargon-terms.csv" dir)))))))

(defun kp/silverplate-maybe-ensure ()
  "Start silverplate via eglot in opted-in folders when installed."
  (when (and (kp/silverplate-executable) (kp/silverplate-opted-in-p))
    (kp/eglot-ensure-safe)))

(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs
               '((org-mode markdown-mode gfm-mode) . kp/silverplate-contact)))
(add-hook 'org-mode-hook #'kp/silverplate-maybe-ensure)
(add-hook 'markdown-mode-hook #'kp/silverplate-maybe-ensure)

(provide 'init-languages)
