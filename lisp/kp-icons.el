;;; kp-icons.el --- Minimal zero-dependency icons (Prot-inspired) -*- lexical-binding: t; -*-

;;; Commentary:
;; Coarse-grained, fixed-width (2-cell) icons inspired by Protesilaos's
;; `prot-icons.el'.  Every glyph in the default `symbolic' style is verified
;; present in Iosevka SS14 (no tofu boxes in GUI or terminal frames), while
;; `nerd' uses Symbols Nerd Font Mono and `alphabetic' uses plain ASCII/text.

;;; Code:

(require 'cl-lib)
(require 'text-property-search)

(declare-function dired-next-line "dired" (arg))
(declare-function dired-get-filename "dired" (&optional localp no-error-if-not-filep))
(declare-function dired-move-to-filename "dired" (&optional raise-error eol))
(declare-function tab-bar-tab-name-current "tab-bar" ())
(defvar tab-bar-tab-name-function)

(defgroup kp-icons nil
  "Minimal fixed-width icons for modeline, Dired, Xref, Magit, and tab-bar."
  :group 'convenience)

(defcustom kp-icons-style 'symbolic
  "Style used for icons.
- `symbolic': clean geometric Unicode glyphs (all verified in Iosevka SS14).
- `nerd': Symbols Nerd Font Mono glyphs.
- `alphabetic': plain 2-character badges (works in any terminal)."
  :type '(choice
          (const :tag "Geometric Unicode symbols" symbolic)
          (const :tag "Symbols Nerd Font Mono" nerd)
          (const :tag "Plain alphabetic badges" alphabetic)))

(defface kp-icons-icon
  '((t :inherit (bold fixed-pitch)))
  "Base face for icons."
  :group 'kp-icons)

(defface kp-icons-red
  '((default :inherit kp-icons-icon)
    (((class color) (min-colors 88) (background light)) :foreground "#aa3232")
    (((class color) (min-colors 88) (background dark))  :foreground "#f06464")
    (t :foreground "red"))
  "Red icon face."
  :group 'kp-icons)

(defface kp-icons-green
  '((default :inherit kp-icons-icon)
    (((class color) (min-colors 88) (background light)) :foreground "#107010")
    (((class color) (min-colors 88) (background dark))  :foreground "#33bb33")
    (t :foreground "green"))
  "Green icon face."
  :group 'kp-icons)

(defface kp-icons-yellow
  '((default :inherit kp-icons-icon)
    (((class color) (min-colors 88) (background light)) :foreground "#605000")
    (((class color) (min-colors 88) (background dark))  :foreground "#e0a055")
    (t :foreground "yellow"))
  "Yellow icon face."
  :group 'kp-icons)

(defface kp-icons-blue
  '((default :inherit kp-icons-icon)
    (((class color) (min-colors 88) (background light)) :foreground "#223399")
    (((class color) (min-colors 88) (background dark))  :foreground "#5599ff")
    (t :foreground "blue"))
  "Blue icon face."
  :group 'kp-icons)

(defface kp-icons-magenta
  '((default :inherit kp-icons-icon)
    (((class color) (min-colors 88) (background light)) :foreground "#8f2270")
    (((class color) (min-colors 88) (background dark))  :foreground "#ee70aa")
    (t :foreground "magenta"))
  "Magenta icon face."
  :group 'kp-icons)

(defface kp-icons-cyan
  '((default :inherit kp-icons-icon)
    (((class color) (min-colors 88) (background light)) :foreground "#226067")
    (((class color) (min-colors 88) (background dark))  :foreground "#77b0c0")
    (t :foreground "cyan"))
  "Cyan icon face."
  :group 'kp-icons)

(defface kp-icons-gray
  '((default :inherit kp-icons-icon)
    (((class color) (min-colors 88) (background light)) :foreground "gray35")
    (((class color) (min-colors 88) (background dark))  :foreground "gray65")
    (t :foreground "gray"))
  "Neutral icon face."
  :group 'kp-icons)

(defface kp-icons-directory
  '((t :inherit (kp-icons-icon dired-directory)))
  "Directory icon face."
  :group 'kp-icons)

;; Every glyph in `kp-icons-symbolic' is verified in Iosevka SS14's cmap.
(defvar kp-icons-symbolic
  '((dired-mode   "▸" kp-icons-directory)
    (archive-mode "⊞" kp-icons-directory)
    (diff-mode    "⇄" kp-icons-yellow)
    (prog-mode    "ƒ" kp-icons-magenta)
    (conf-mode    "⚙" kp-icons-gray)
    (text-mode    "¶" kp-icons-green)
    (comint-mode  "›" kp-icons-gray)
    (read-only    "" kp-icons-red)
    (document     "▤" kp-icons-red)
    (audio        "♪" kp-icons-cyan)
    (image        "◈" kp-icons-yellow)
    (video        "▶" kp-icons-blue)
    (frame        "□" kp-icons-gray)
    (git          "" kp-icons-gray)
    (t            "·" kp-icons-gray))
  "Geometric Unicode icon table.")

;; Every glyph in `kp-icons-nerd' is verified in Symbols Nerd Font Mono.
(defvar kp-icons-nerd
  `((dired-mode   ,(char-to-string #xf07b) kp-icons-directory)
    (archive-mode ,(char-to-string #xf410) kp-icons-directory)
    (diff-mode    ,(char-to-string #xf440) kp-icons-yellow)
    (prog-mode    ,(char-to-string #xf121) kp-icons-magenta)
    (conf-mode    ,(char-to-string #xf013) kp-icons-gray)
    (text-mode    ,(char-to-string #xf15c) kp-icons-green)
    (comint-mode  ,(char-to-string #xf120) kp-icons-gray)
    (read-only    ,(char-to-string #xe0a2) kp-icons-red)
    (document     ,(char-to-string #xf02d) kp-icons-red)
    (audio        ,(char-to-string #xf001) kp-icons-cyan)
    (image        ,(char-to-string #xf03e) kp-icons-yellow)
    (video        ,(char-to-string #xf03d) kp-icons-blue)
    (frame        ,(char-to-string #xf2d0) kp-icons-gray)
    (git          ,(char-to-string #xe0a0) kp-icons-gray)
    (t            ,(char-to-string #xf15b) kp-icons-gray))
  "Symbols Nerd Font Mono icon table.")

(defvar kp-icons-alphabetic
  '((dired-mode   "|*" kp-icons-directory)
    (archive-mode "|@" kp-icons-directory)
    (diff-mode    ">D" kp-icons-yellow)
    (prog-mode    ">P" kp-icons-magenta)
    (conf-mode    ">C" kp-icons-gray)
    (text-mode    ">T" kp-icons-green)
    (comint-mode  ">_" kp-icons-gray)
    (read-only    "|!" kp-icons-red)
    (document     ">S" kp-icons-red)
    (audio        ">A" kp-icons-cyan)
    (image        ">I" kp-icons-yellow)
    (video        ">V" kp-icons-blue)
    (frame        "[]" kp-icons-gray)
    (git          "|-" kp-icons-gray)
    (t            ">." kp-icons-gray))
  "Plain ASCII 2-character icon table.")

(defconst kp-icons--file-type-regexps
  '((archive  . "\\.\\(tar\\|tgz\\|tbz2?\\|txz\\|tzst\\|zip\\|7z\\|rar\\|gz\\|bz2\\|xz\\|zst\\|dmg\\|pkg\\|iso\\)\\'")
    (text     . "\\.\\(org\\|md\\|markdown\\|txt\\|rst\\|tex\\|bib\\|adoc\\)\\'")
    (image    . "\\.\\(png\\|jpe?g\\|gif\\|webp\\|svg\\|ico\\|tiff?\\|bmp\\|heic\\)\\'")
    (audio    . "\\.\\(mp3\\|m4a\\|wav\\|flac\\|ogg\\|opus\\|aac\\)\\'")
    (video    . "\\.\\(mp4\\|mkv\\|mov\\|webm\\|avi\\|m4v\\)\\'")
    (document . "\\.\\(pdf\\|epub\\|docx?\\|xlsx?\\|pptx?\\|odt\\|ods\\|odp\\|djvu\\)\\'")
    (diff     . "\\.\\(diff\\|patch\\)\\'")
    (program  . "\\.\\(el\\|py\\|rs\\|c\\|cc\\|cpp\\|cxx\\|h\\|hh\\|hpp\\|java\\|js\\|mjs\\|cjs\\|ts\\|tsx\\|jsx\\|go\\|lua\\|sh\\|bash\\|zsh\\|R\\|r\\|sql\\|rb\\|zig\\|jl\\)\\'")
    (config   . "\\.\\(jsonc?\\|ya?ml\\|toml\\|ini\\|conf\\|cfg\\|env\\|xml\\|csv\\|tsv\\|lock\\)\\'"))
  "Case-insensitive file extension regexps mapped to coarse icon categories.")

(defun kp-icons--table ()
  "Return the active icon table for `kp-icons-style'."
  (pcase kp-icons-style
    ('nerd kp-icons-nerd)
    ('alphabetic kp-icons-alphabetic)
    (_ kp-icons-symbolic)))

(defun kp-icons--lookup (thing)
  "Look up icon entry `(STRING FACE)' for symbol THING."
  (let ((table (kp-icons--table))
        (sym thing))
    (when (and (symbolp sym)
               (string-suffix-p "-mode" (symbol-name sym)))
      (while-let ((parent (get sym 'derived-mode-parent)))
        (setq sym parent)))
    (or (alist-get sym table)
        (alist-get t table))))

(defun kp-icons-get-icon (thing &optional face)
  "Return a 2-cell propertized icon string for symbol THING.
When FACE is non-nil, override the icon's default face."
  (pcase-let* ((`(,glyph ,default-face) (kp-icons--lookup thing))
               (chosen (or face default-face)))
    (format "%2s" (propertize glyph 'font-lock-face chosen 'face chosen))))

(defun kp-icons-get-file-icon (file)
  "Return a 2-cell propertized icon for FILE path."
  (let ((case-fold-search t))
    (cond
     ((or (null file) (string-empty-p file))
      (kp-icons-get-icon nil))
     ((string-suffix-p "/" file)
      (kp-icons-get-icon 'dired-mode))
     ((string-match-p (alist-get 'archive kp-icons--file-type-regexps) file)
      (kp-icons-get-icon 'archive-mode))
     ((string-match-p (alist-get 'text kp-icons--file-type-regexps) file)
      (kp-icons-get-icon 'text-mode))
     ((string-match-p (alist-get 'image kp-icons--file-type-regexps) file)
      (kp-icons-get-icon 'image))
     ((string-match-p (alist-get 'audio kp-icons--file-type-regexps) file)
      (kp-icons-get-icon 'audio))
     ((string-match-p (alist-get 'video kp-icons--file-type-regexps) file)
      (kp-icons-get-icon 'video))
     ((string-match-p (alist-get 'document kp-icons--file-type-regexps) file)
      (kp-icons-get-icon 'document))
     ((string-match-p (alist-get 'diff kp-icons--file-type-regexps) file)
      (kp-icons-get-icon 'diff-mode))
     ((string-match-p (alist-get 'program kp-icons--file-type-regexps) file)
      (kp-icons-get-icon 'prog-mode))
     ((string-match-p (alist-get 'config kp-icons--file-type-regexps) file)
      (kp-icons-get-icon 'conf-mode))
     (t (kp-icons-get-icon nil)))))

;;;; Modus / Hanji theme palette synchronization

(defun kp-icons-apply-theme-faces ()
  "Sync `kp-icons' faces with the active Modus/Hanji theme palette."
  (when (fboundp 'modus-themes-get-color-value)
    (let ((fg-dim  (modus-themes-get-color-value 'fg-dim))
          (accent  (modus-themes-get-color-value 'accent-0))
          (red     (modus-themes-get-color-value 'red))
          (green   (modus-themes-get-color-value 'green-warmer))
          (yellow  (modus-themes-get-color-value 'yellow))
          (blue    (modus-themes-get-color-value 'blue-cooler))
          (magenta (modus-themes-get-color-value 'magenta-cooler))
          (cyan    (modus-themes-get-color-value 'cyan)))
      (when (stringp fg-dim)
        (set-face-attribute 'kp-icons-directory nil :foreground (if (stringp accent) accent blue))
        (set-face-attribute 'kp-icons-gray      nil :foreground fg-dim)
        (set-face-attribute 'kp-icons-red       nil :foreground red)
        (set-face-attribute 'kp-icons-green     nil :foreground green)
        (set-face-attribute 'kp-icons-yellow    nil :foreground yellow)
        (set-face-attribute 'kp-icons-blue      nil :foreground blue)
        (set-face-attribute 'kp-icons-magenta   nil :foreground magenta)
        (set-face-attribute 'kp-icons-cyan      nil :foreground cyan)))))

;;;; Icons for Dired

(defun kp-icons-dired--add-overlay (pos string)
  "Display icon STRING before POS in a Dired buffer."
  (let ((overlay (make-overlay (1- pos) pos)))
    (overlay-put overlay 'kp-icons-overlay t)
    (overlay-put overlay 'evaporate t)
    (overlay-put overlay 'before-string (propertize string 'display string))
    (overlay-put overlay 'after-string (propertize " " 'display '(space :align-to 1)))))

(defun kp-icons-dired--remove-overlays ()
  "Remove all `kp-icons' overlays in the current buffer."
  (save-restriction
    (widen)
    (remove-overlays nil nil 'kp-icons-overlay t)))

(defun kp-icons-dired--annotate ()
  "Add icons to all files in the current Dired buffer."
  (save-excursion
    (goto-char (point-min))
    (while (and (dired-next-line 1) (not (eobp)))
      (when-let* ((file (dired-get-filename nil :no-error))
                  (pos (dired-move-to-filename))
                  (icon (kp-icons-get-file-icon
                         (if (file-directory-p file) (concat file "/") file))))
        (kp-icons-dired--add-overlay pos icon)))))

(defun kp-icons-dired--refresh (&rest _)
  "Refresh Dired icons in the current buffer."
  (when (derived-mode-p 'dired-mode)
    (kp-icons-dired--remove-overlays)
    (kp-icons-dired--annotate)))

(defun kp-icons-dired--setup ()
  "Initialize Dired buffer for `kp-icons-dired-mode'."
  (setq-local tab-width 1)
  (kp-icons-dired--refresh))

;;;###autoload
(define-minor-mode kp-icons-dired-mode
  "Display minimal fixed-width icons in Dired buffers."
  :global t
  (if kp-icons-dired-mode
      (progn
        (add-hook 'dired-mode-hook #'kp-icons-dired--setup)
        (add-hook 'dired-after-readin-hook #'kp-icons-dired--refresh)
        (advice-add #'dired-do-redisplay :after #'kp-icons-dired--refresh)
        (advice-add #'wdired-abort-changes :after #'kp-icons-dired--refresh))
    (dolist (buf (buffer-list))
      (with-current-buffer buf
        (when (derived-mode-p 'dired-mode)
          (kp-icons-dired--remove-overlays))))
    (remove-hook 'dired-mode-hook #'kp-icons-dired--setup)
    (remove-hook 'dired-after-readin-hook #'kp-icons-dired--refresh)
    (advice-remove #'dired-do-redisplay #'kp-icons-dired--refresh)
    (advice-remove #'wdired-abort-changes #'kp-icons-dired--refresh)))

;;;; Icons for Xref

(defun kp-icons-xref--add-icons ()
  "Add icons to Xref file group headings."
  (save-excursion
    (goto-char (point-min))
    (let (prop)
      (while (setq prop (text-property-search-forward 'xref-group))
        (when-let* ((start (prop-match-beginning prop))
                    (end (prop-match-end prop))
                    (file (string-trim (buffer-substring-no-properties start end)))
                    (icon (kp-icons-get-file-icon file)))
          (let ((ov (make-overlay start (1+ start))))
            (overlay-put ov 'kp-icons-overlay t)
            (overlay-put ov 'evaporate t)
            (overlay-put ov 'before-string (format "%s " (propertize icon 'display icon)))))))))

;;;###autoload
(define-minor-mode kp-icons-xref-mode
  "Display minimal fixed-width icons on Xref headings."
  :global t
  (if kp-icons-xref-mode
      (add-hook 'xref-after-update-hook #'kp-icons-xref--add-icons)
    (remove-hook 'xref-after-update-hook #'kp-icons-xref--add-icons)))

;;;; Icons for `tab-bar-mode'

(defvar kp-icons--prev-tab-bar-name-fn nil
  "Saved `tab-bar-tab-name-function' prior to `kp-icons-tab-bar-mode'.")

(defun kp-icons-tab-bar-name ()
  "Format current tab name with a subtle major-mode icon."
  (let* ((name (tab-bar-tab-name-current))
         (buf (get-buffer name))
         (mode (and buf (with-current-buffer buf major-mode)))
         (icon (kp-icons-get-icon mode 'kp-icons-gray)))
    (format "%s %s" icon name)))

;;;###autoload
(define-minor-mode kp-icons-tab-bar-mode
  "Display minimal fixed-width icons in `tab-bar-mode' tab names."
  :global t
  (if kp-icons-tab-bar-mode
      (progn
        (setq kp-icons--prev-tab-bar-name-fn tab-bar-tab-name-function
              tab-bar-tab-name-function #'kp-icons-tab-bar-name))
    (when kp-icons--prev-tab-bar-name-fn
      (setq tab-bar-tab-name-function kp-icons--prev-tab-bar-name-fn))))

;;;; Helper for Magit

(defun kp-icons-magit-format-file (_kind file face &rest _)
  "Format FILE with a fixed-width icon for `magit-format-file-function'."
  (let ((icon (kp-icons-get-file-icon file)))
    (format "%s %s" icon (propertize file 'font-lock-face face))))

(provide 'kp-icons)
;;; kp-icons.el ends here
