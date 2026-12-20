;;; kp-modeline.el --- Minimal native Emacs 30+ mode line (Prot-inspired) -*- lexical-binding: t; -*-

;;; Commentary:
;; Zero-dependency native mode line inspired by Protesilaos's `prot-modeline.el'
;; and `spacious-padding', tailored for Hanji themes (`modus-themes-with-colors')
;; and Evil mode:
;; - Focused-window discipline: unfocused windows show only buffer name + mode.
;; - Sizing: main text at 1.0, secondary info (`which-func', clock) at 0.8,
;;   monochrome 2-cell icons, and 6px vertical box padding with a subtle overline.
;; - Native Emacs 30/31 `mode-line-format-right-align'.

;;; Code:

(require 'cl-lib)
(require 'kp-icons)

(declare-function vc-git--symbolic-ref "vc-git" (file))
(declare-function vc-working-revision "vc-hooks" (file &optional backend))
(declare-function vc-backend "vc-hooks" (file-or-list))
(declare-function vc-state "vc-hooks" (file &optional backend))
(declare-function flymake--severity "flymake" (type))
(declare-function flymake-diagnostic-type "flymake" (diag))
(declare-function flymake-diagnostics "flymake" (&optional beg end))
(defvar evil-state)
(defvar which-func-table)
(defvar which-func-unknown)
(defvar eglot--managed-mode)

(defgroup kp-modeline nil
  "Minimal native mode line synced with Hanji/Modus themes."
  :group 'mode-line)

(defcustom kp-modeline-string-truncate-length 12
  "Maximum length for truncated mode-line segments in narrow windows."
  :type 'natnum)

(defcustom kp-modeline-narrow-window-width 80
  "Window width below which mode-line segments are shortened."
  :type 'natnum)

(defcustom kp-modeline-small-window-width 60
  "Window width below which secondary segments (VC branch) are hidden."
  :type 'natnum)

;;;; Faces

(defface kp-modeline-indicator-button
  '((t :box (:line-width (-1 . -1) :style flat-button)))
  "Base pill face for active state badges."
  :group 'kp-modeline)

(defface kp-modeline-indicator-small
  '((t :height 0.8))
  "Smaller face (0.8x) for secondary right-aligned indicators."
  :group 'kp-modeline)

(defface kp-modeline-indicator-gray
  '((t :inherit (bold shadow)))
  "Monochrome muted face for modeline icons and prefixes."
  :group 'kp-modeline)

(defface kp-modeline-indicator-red
  '((t :inherit bold :foreground "#aa3232"))
  "Red modeline indicator."
  :group 'kp-modeline)

(defface kp-modeline-indicator-green
  '((t :inherit bold :foreground "#107010"))
  "Green modeline indicator."
  :group 'kp-modeline)

(defface kp-modeline-indicator-yellow
  '((t :inherit bold :foreground "#6f4000"))
  "Yellow modeline indicator."
  :group 'kp-modeline)

(defface kp-modeline-indicator-blue
  '((t :inherit bold :foreground "#00228a"))
  "Blue modeline indicator."
  :group 'kp-modeline)

(defface kp-modeline-indicator-magenta
  '((t :inherit bold :foreground "#6a1aaf"))
  "Magenta modeline indicator."
  :group 'kp-modeline)

(defface kp-modeline-indicator-cyan
  '((t :inherit bold :foreground "#004060"))
  "Cyan modeline indicator."
  :group 'kp-modeline)

(defface kp-modeline-indicator-neutral-bg
  '((t :inherit (bold kp-modeline-indicator-button) :inverse-video t))
  "Neutral pill indicator (Evil Normal)."
  :group 'kp-modeline)

(defface kp-modeline-indicator-red-bg
  '((t :inherit (bold kp-modeline-indicator-button) :background "#aa1111" :foreground "white"))
  "Red pill indicator (Evil Replace, remote)."
  :group 'kp-modeline)

(defface kp-modeline-indicator-green-bg
  '((t :inherit (bold kp-modeline-indicator-button) :background "#207b20" :foreground "white"))
  "Green pill indicator (Evil Insert, Hangul input)."
  :group 'kp-modeline)

(defface kp-modeline-indicator-yellow-bg
  '((t :inherit (bold kp-modeline-indicator-button) :background "#805000" :foreground "white"))
  "Yellow pill indicator (Evil Visual)."
  :group 'kp-modeline)

(defface kp-modeline-indicator-blue-bg
  '((t :inherit (bold kp-modeline-indicator-button) :background "#00228a" :foreground "white"))
  "Blue pill indicator (KMacro)."
  :group 'kp-modeline)

(defface kp-modeline-indicator-magenta-bg
  '((t :inherit (bold kp-modeline-indicator-button) :background "#6f0f9f" :foreground "white"))
  "Magenta pill indicator (Evil Operator)."
  :group 'kp-modeline)

(defface kp-modeline-indicator-cyan-bg
  '((t :inherit (bold kp-modeline-indicator-button) :background "#006080" :foreground "white"))
  "Cyan pill indicator (Narrow, Evil Emacs)."
  :group 'kp-modeline)

(defface kp-modeline-indicator-gray-bg
  '((t :inherit (bold kp-modeline-indicator-button) :background "gray45" :foreground "white"))
  "Gray pill indicator (dedicated window)."
  :group 'kp-modeline)

;;;; Theme face & spacious padding sync (works natively with Hanji/Modus)

(defun kp-modeline-apply-theme-faces ()
  "Sync modeline faces, subtle overline, and 6px padding with Hanji/Modus."
  (when (fboundp 'modus-themes-get-color-value)
    (let ((fg-main    (modus-themes-get-color-value 'fg-main))
          (fg-dim     (modus-themes-get-color-value 'fg-dim))
          (bg-main    (modus-themes-get-color-value 'bg-main))
          (bg-dim     (modus-themes-get-color-value 'bg-dim))
          (bg-active  (modus-themes-get-color-value 'bg-mode-line-active))
          (bg-inact   (modus-themes-get-color-value 'bg-mode-line-inactive))
          (fg-active  (modus-themes-get-color-value 'fg-mode-line-active))
          (fg-inact   (modus-themes-get-color-value 'fg-mode-line-inactive))
          (border-act (modus-themes-get-color-value 'border-mode-line-active))
          (border-in  (modus-themes-get-color-value 'border-mode-line-inactive))
          (red        (modus-themes-get-color-value 'red))
          (green      (modus-themes-get-color-value 'green))
          (yellow     (modus-themes-get-color-value 'yellow))
          (blue       (modus-themes-get-color-value 'blue))
          (magenta    (modus-themes-get-color-value 'magenta))
          (cyan       (modus-themes-get-color-value 'cyan))
          (bg-red     (modus-themes-get-color-value 'bg-red-subtle))
          (bg-green   (modus-themes-get-color-value 'bg-green-subtle))
          (bg-yellow  (modus-themes-get-color-value 'bg-yellow-subtle))
          (bg-blue    (modus-themes-get-color-value 'bg-blue-subtle))
          (bg-magenta (modus-themes-get-color-value 'bg-magenta-subtle))
          (bg-cyan    (modus-themes-get-color-value 'bg-cyan-subtle)))
      (when (and (stringp fg-main) (stringp bg-main))
        ;; Prot's spacious-padding subtle overline + 6px vertical breathing room:
        ;; keeps text at 1.0 height while giving the bar crisp Hanji paper balance.
        (let ((act-bg (if (stringp bg-active) bg-active bg-dim))
              (in-bg  (if (stringp bg-inact) bg-inact bg-main))
              (act-fg (if (stringp fg-active) fg-active fg-main))
              (in-fg  (if (stringp fg-inact) fg-inact fg-dim))
              (ov-act (if (stringp border-act) border-act fg-dim))
              (ov-in  (if (stringp border-in) border-in bg-dim)))
          (set-face-attribute 'mode-line-active nil
                              :background act-bg
                              :foreground act-fg
                              :height 1.0
                              :overline ov-act
                              :box (when (stringp act-bg)
                                     (list :line-width '(1 . 6) :color act-bg)))
          (set-face-attribute 'mode-line-inactive nil
                              :background in-bg
                              :foreground in-fg
                              :height 1.0
                              :overline ov-in
                              :box (when (stringp in-bg)
                                     (list :line-width '(1 . 6) :color in-bg))))
        (set-face-attribute 'kp-modeline-indicator-gray nil :foreground fg-dim)
        (set-face-attribute 'kp-modeline-indicator-red nil :foreground red)
        (set-face-attribute 'kp-modeline-indicator-green nil :foreground green)
        (set-face-attribute 'kp-modeline-indicator-yellow nil :foreground yellow)
        (set-face-attribute 'kp-modeline-indicator-blue nil :foreground blue)
        (set-face-attribute 'kp-modeline-indicator-magenta nil :foreground magenta)
        (set-face-attribute 'kp-modeline-indicator-cyan nil :foreground cyan)
        (set-face-attribute 'kp-modeline-indicator-neutral-bg nil
                            :background (or bg-dim bg-main) :foreground fg-main :inverse-video nil)
        (set-face-attribute 'kp-modeline-indicator-red-bg nil
                            :background bg-red :foreground fg-main)
        (set-face-attribute 'kp-modeline-indicator-green-bg nil
                            :background bg-green :foreground fg-main)
        (set-face-attribute 'kp-modeline-indicator-yellow-bg nil
                            :background bg-yellow :foreground fg-main)
        (set-face-attribute 'kp-modeline-indicator-blue-bg nil
                            :background bg-blue :foreground fg-main)
        (set-face-attribute 'kp-modeline-indicator-magenta-bg nil
                            :background bg-magenta :foreground fg-main)
        (set-face-attribute 'kp-modeline-indicator-cyan-bg nil
                            :background bg-cyan :foreground fg-main)
        (set-face-attribute 'kp-modeline-indicator-gray-bg nil
                            :background (or bg-dim bg-main) :foreground fg-dim)))))

;;;; Narrow-window truncation helpers

(defun kp-modeline--window-narrow-p ()
  "Return non-nil when the selected window is narrower than threshold."
  (and (< (window-total-width) kp-modeline-narrow-window-width)
       (not (one-window-p :no-minibuffer))))

(defun kp-modeline--window-small-p ()
  "Return non-nil when the selected window is too small for secondary info."
  (and (< (window-total-width) kp-modeline-small-window-width)
       (not (one-window-p :no-minibuffer))))

(defun kp-modeline--truncate-p (str)
  "Return non-nil if STR should be shortened in a narrow window."
  (and (stringp str)
       (not (string-blank-p str))
       (kp-modeline--window-narrow-p)
       (> (length str) kp-modeline-string-truncate-length)))

(defun kp-modeline-string-cut-end (str)
  "Shorten STR at the end when in a narrow window."
  (if (kp-modeline--truncate-p str)
      (concat (substring str 0 kp-modeline-string-truncate-length) "…")
    str))

(defun kp-modeline-string-cut-middle (str)
  "Shorten STR in the middle when in a narrow window."
  (if (kp-modeline--truncate-p str)
      (let ((half (max 3 (floor kp-modeline-string-truncate-length 2))))
        (concat (substring str 0 half) "…" (substring str (- half))))
    str))

(defun kp-modeline-string-abbreviate-but-last (str nthlast)
  "Abbreviate hyphen/underscore segments in STR, keeping NTHLAST segments."
  (if (kp-modeline--truncate-p str)
      (let* ((parts (split-string str "[_-]" t))
             (head (nbutlast (copy-sequence parts) nthlast))
             (tail (last parts nthlast))
             (abbr (mapconcat (lambda (s) (substring s 0 1)) head "-"))
             (rest (mapconcat #'identity tail "-")))
        (if (string-empty-p abbr) rest (concat abbr "-" rest)))
    str))

;;;; Evil state badge (focused window only)

(defvar-local kp-modeline-evil-state
  '(:eval
    (when (and (mode-line-window-selected-p)
               (bound-and-true-p evil-local-mode)
               (boundp 'evil-state))
      (pcase evil-state
        ('normal   (propertize " N " 'face 'kp-modeline-indicator-neutral-bg))
        ('insert   (propertize " I " 'face 'kp-modeline-indicator-green-bg))
        ('visual   (propertize " V " 'face 'kp-modeline-indicator-yellow-bg))
        ('replace  (propertize " R " 'face 'kp-modeline-indicator-red-bg))
        ('operator (propertize " O " 'face 'kp-modeline-indicator-magenta-bg))
        ('motion   (propertize " M " 'face 'kp-modeline-indicator-neutral-bg))
        ('emacs    (propertize " E " 'face 'kp-modeline-indicator-cyan-bg))
        (_ nil))))
  "Compact Evil state pill for the selected window.")

;;;; Transient state badges (shown only when active)

(defvar-local kp-modeline-kbd-macro
  '(:eval
    (when (and (mode-line-window-selected-p) defining-kbd-macro)
      (concat " " (propertize " KMacro " 'face 'kp-modeline-indicator-blue-bg))))
  "Indicator shown while recording a keyboard macro.")

(defvar-local kp-modeline-narrow
  '(:eval
    (when (and (mode-line-window-selected-p)
               (buffer-narrowed-p)
               (not (derived-mode-p 'Info-mode 'help-mode 'special-mode)))
      (concat " " (propertize " Narrow " 'face 'kp-modeline-indicator-cyan-bg))))
  "Indicator shown when the buffer is narrowed.")

(defvar-local kp-modeline-input-method
  '(:eval
    (when (and (mode-line-window-selected-p) current-input-method-title)
      (concat " " (propertize (format " %s " current-input-method-title)
                              'face 'kp-modeline-indicator-green-bg
                              'mouse-face 'mode-line-highlight))))
  "Indicator shown when an input method (e.g. Hangul) is active.")

(defvar-local kp-modeline-remote-status
  '(:eval
    (when (file-remote-p default-directory)
      (concat " " (propertize " @ " 'face 'kp-modeline-indicator-red-bg))))
  "Indicator shown for remote TRAMP buffers.")

(defvar-local kp-modeline-dedicated-status
  '(:eval
    (when (window-dedicated-p)
      (concat " " (propertize " = " 'face 'kp-modeline-indicator-gray-bg))))
  "Indicator shown for dedicated windows.")

;;;; Buffer name, modified italic, read-only icon

(defun kp-modeline--buffer-face ()
  "Return face for buffer name (bold when selected, italic when modified)."
  (let ((file (buffer-file-name))
        (selected (mode-line-window-selected-p)))
    (cond
     ((and selected file (buffer-modified-p)) '(italic mode-line-buffer-id))
     ((and file (buffer-modified-p)) 'italic)
     (selected 'mode-line-buffer-id))))

(defun kp-modeline--buffer-help-echo ()
  "Return tooltip string for the current buffer."
  (concat (propertize (buffer-name) 'face 'mode-line-buffer-id)
          "\n"
          (or (buffer-file-name)
              (format "Directory: %s" default-directory))))

(defvar-local kp-modeline-buffer-identification
  '(:eval
    (let* ((name (propertize (kp-modeline-string-cut-middle (buffer-name))
                             'face (kp-modeline--buffer-face)
                             'mouse-face 'mode-line-highlight
                             'help-echo (kp-modeline--buffer-help-echo)))
           (ro (when buffer-read-only
                 (kp-icons-get-icon
                  'read-only
                  (if (mode-line-window-selected-p)
                      'kp-modeline-indicator-red
                    'kp-modeline-indicator-gray)))))
      (if ro (format "%s %s" ro name) name)))
  "Buffer name with modified italic and read-only icon.")

;;;; Major mode (monochrome 2-cell icon + clean name)

(defun kp-modeline--major-mode-name ()
  "Return clean capitalized `major-mode' name."
  (capitalize (string-replace "-mode" "" (symbol-name major-mode))))

(defvar-local kp-modeline-major-mode
  (list
   (propertize "%[" 'face 'kp-modeline-indicator-red)
   '(:eval
     (concat
      (kp-icons-get-icon major-mode 'kp-modeline-indicator-gray)
      " "
      (propertize (kp-modeline-string-abbreviate-but-last
                   (kp-modeline--major-mode-name) 2)
                  'mouse-face 'mode-line-highlight
                  'help-echo (format "Major mode: `%s'" major-mode))))
   (propertize "%]" 'face 'kp-modeline-indicator-red))
  "Monochrome icon + clean major mode name.")

(defvar-local kp-modeline-process
  '("" mode-line-process)
  "Running process indicator.")

;;;; Git VC branch (focused non-small window only)

(defvar kp-modeline-vc-map
  (let ((map (make-sparse-keymap)))
    (define-key map [mode-line down-mouse-1] #'vc-diff)
    (define-key map [mode-line down-mouse-3] #'vc-root-diff)
    map)
  "Mouse keymap on the VC branch indicator.")

(defconst kp-modeline--vc-faces
  '((added      . vc-locally-added-state)
    (edited     . vc-edited-state)
    (removed    . vc-removed-state)
    (missing    . vc-missing-state)
    (conflict   . vc-conflict-state)
    (locked     . vc-locked-state)
    (up-to-date . vc-up-to-date-state))
  "Mapping from `vc-state' symbols to faces.")

(defun kp-modeline--vc-branch ()
  "Return formatted Git branch construct for the selected window."
  (when-let* ((_ (mode-line-window-selected-p))
              (_ (not (kp-modeline--window-small-p)))
              (file (buffer-file-name))
              (backend (vc-backend file))
              (_ (eq backend 'Git))
              (rev (vc-working-revision file backend))
              (branch (or (and (fboundp 'vc-git--symbolic-ref)
                               (vc-git--symbolic-ref file))
                          (substring rev 0 (min 7 (length rev))))))
    (let ((face (alist-get (vc-state file backend) kp-modeline--vc-faces 'vc-up-to-date-state)))
      (format "%s %s"
              (kp-icons-get-icon 'git 'kp-modeline-indicator-gray)
              (propertize (kp-modeline-string-cut-end branch)
                          'face face
                          'mouse-face 'mode-line-highlight
                          'help-echo (format "Git revision: %s\nmouse-1: vc-diff\nmouse-3: vc-root-diff" rev)
                          'local-map kp-modeline-vc-map)))))

(defvar-local kp-modeline-vc-branch
  '(:eval (kp-modeline--vc-branch))
  "Git branch segment for the selected window.")

;;;; Flymake compact diagnostics (focused window only)

(defvar kp-modeline-flymake-map
  (let ((map (make-sparse-keymap)))
    (define-key map [mode-line down-mouse-1] #'flymake-show-buffer-diagnostics)
    (define-key map [mode-line down-mouse-3] #'flymake-show-project-diagnostics)
    map)
  "Mouse keymap on Flymake counters.")

(defun kp-modeline--flymake-count (type)
  "Count Flymake diagnostics matching severity TYPE."
  (let ((sev (flymake--severity type))
        (count 0))
    (dolist (d (flymake-diagnostics))
      (when (= sev (flymake--severity (flymake-diagnostic-type d)))
        (cl-incf count)))
    (when (> count 0)
      (number-to-string count))))

(defun kp-modeline--flymake-segment (type prefix face)
  "Render one Flymake counter for TYPE with monochrome PREFIX and FACE."
  (when-let* ((n (kp-modeline--flymake-count type)))
    (concat
     (propertize prefix 'face 'kp-modeline-indicator-gray)
     (propertize n
                 'face face
                 'mouse-face 'mode-line-highlight
                 'local-map kp-modeline-flymake-map
                 'help-echo "mouse-1: buffer diagnostics\nmouse-3: project diagnostics")
     " ")))

(defvar-local kp-modeline-flymake
  '(:eval
    (when (and (bound-and-true-p flymake-mode)
               (mode-line-window-selected-p))
      (concat
       (kp-modeline--flymake-segment :error   "×" 'kp-modeline-indicator-red)
       (kp-modeline--flymake-segment :warning "!" 'kp-modeline-indicator-yellow)
       (kp-modeline--flymake-segment :note    "·" 'kp-modeline-indicator-green))))
  "Compact Flymake diagnostic counts.")

;;;; Eglot (focused window only)

(defvar kp-modeline--eglot-construct nil
  "Eglot mode-line construct extracted from `mode-line-misc-info'.")

(defun kp-modeline--capture-eglot-construct ()
  "Capture Eglot's native mode-line construct across Emacs 29-31+."
  (when-let* ((entry (assq 'eglot--managed-mode mode-line-misc-info)))
    (setq kp-modeline--eglot-construct entry
          mode-line-misc-info (delq entry mode-line-misc-info))))

(with-eval-after-load 'eglot
  (kp-modeline--capture-eglot-construct))

(defvar-local kp-modeline-eglot
  '(:eval
    (when (and (featurep 'eglot)
               (bound-and-true-p eglot--managed-mode)
               (mode-line-window-selected-p))
      (unless kp-modeline--eglot-construct
        (kp-modeline--capture-eglot-construct))
      kp-modeline--eglot-construct))
  "Eglot status in the selected window.")

;;;; Right-aligned `which-function-mode' (0.8x height, focused window only)

(with-eval-after-load 'which-func
  (setq mode-line-misc-info
        (delete (assq 'which-function-mode mode-line-misc-info) mode-line-misc-info)))

(defvar-local kp-modeline-which-func
  '(:eval
    (when (and (bound-and-true-p which-function-mode)
               (mode-line-window-selected-p)
               (not (kp-modeline--window-small-p))
               (derived-mode-p 'prog-mode 'org-mode)
               (boundp 'which-func-table))
      (when-let* ((name (gethash (selected-window) which-func-table))
                  (_ (and (stringp name) (not (string-empty-p name)))))
        (concat
         (propertize (kp-modeline-string-cut-end name)
                     'face '(kp-modeline-indicator-small which-func)
                     'mouse-face 'mode-line-highlight
                     'help-echo (format "Current definition: %s" name))
         "  "))))
  "Current function or Org heading shown quietly at 0.8x on the right.")

;;;; Right-aligned misc info (clock, etc., focused window only)

(defvar-local kp-modeline-misc-info
  '(:eval
    (when (mode-line-window-selected-p)
      mode-line-misc-info))
  "Selected-window `mode-line-misc-info'.")

;;;; Mark all constructs risky-local-variable

(dolist (sym '(kp-modeline-evil-state
               kp-modeline-kbd-macro
               kp-modeline-narrow
               kp-modeline-input-method
               kp-modeline-remote-status
               kp-modeline-dedicated-status
               kp-modeline-buffer-identification
               kp-modeline-major-mode
               kp-modeline-process
               kp-modeline-vc-branch
               kp-modeline-eglot
               kp-modeline-flymake
               kp-modeline-which-func
               kp-modeline-misc-info))
  (put sym 'risky-local-variable t))

;;;; Global mode activation

;;;###autoload
(define-minor-mode kp-modeline-mode
  "Enable Kay's minimal Prot-inspired native mode line."
  :global t
  (when kp-modeline-mode
    (setq mode-line-compact nil
          mode-line-right-align-edge 'right-margin)
    (setq-default mode-line-format
                  '("%e"
                    kp-modeline-evil-state
                    kp-modeline-kbd-macro
                    kp-modeline-narrow
                    kp-modeline-remote-status
                    kp-modeline-dedicated-status
                    kp-modeline-input-method
                    "  "
                    kp-modeline-buffer-identification
                    "  "
                    kp-modeline-major-mode
                    kp-modeline-process
                    "  "
                    kp-modeline-vc-branch
                    "  "
                    kp-modeline-eglot
                    "  "
                    kp-modeline-flymake
                    mode-line-format-right-align
                    kp-modeline-which-func
                    kp-modeline-misc-info))
    (kp-modeline-apply-theme-faces)))

(provide 'kp-modeline)
;;; kp-modeline.el ends here
