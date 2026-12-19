#!/usr/bin/env bash
# Config linter for emacs_for_ai_agents — run after any config edit:
#   ./tests/check.sh
#
# Runs three checks without touching any running Emacs daemon:
#   1. Batch startup (early-init.el + init.el; fails if init-file-had-error is non-nil)
#   2. Byte-compile check across pre-early-init.el, post-init.el, lisp/*.el, tests/*.el
#      (catches syntax errors, wrong arity, obsolete APIs, unused lexical vars)
#   3. All ERT test suites (tests/test-*.el)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

EMACS_BIN="${EMACS:-}"
if [ -z "$EMACS_BIN" ]; then
  if [ -x /Applications/MacPorts/Emacs.app/Contents/MacOS/Emacs ]; then
    EMACS_BIN="/Applications/MacPorts/Emacs.app/Contents/MacOS/Emacs"
  else
    EMACS_BIN="$(command -v emacs)"
  fi
fi

echo "1. Batch startup check ($EMACS_BIN)"
"$EMACS_BIN" --batch -l early-init.el -l init.el --eval '
(when init-file-had-error
  (princ "FAIL: init-file-had-error is non-nil\n")
  (kill-emacs 1))
'
echo "  batch startup: OK"

echo "2. Byte-compile check (syntax, arity, obsolete APIs, unused vars)"
TMP_ELC="$(mktemp -d)"
trap 'rm -rf "$TMP_ELC"' EXIT
"$EMACS_BIN" --batch -l early-init.el -l init.el --eval "
(progn
  (require 'bytecomp)
  (setq byte-compile-warnings '(not free-vars unresolved docstrings)
        byte-compile-error-on-warn t
        byte-compile-dest-file-function
        (lambda (f) (expand-file-name (concat (file-name-base f) \".elc\") \"$TMP_ELC\")))
  (let ((failed nil))
    (dolist (f (append (list \"pre-early-init.el\" \"post-init.el\")
                       (sort (directory-files \"lisp\" t \"\\\\.el\\\\'\") #'string<)
                       (sort (directory-files \"tests\" t \"\\\\.el\\\\'\") #'string<)))
      (unless (byte-compile-file f)
        (push (file-relative-name f) failed)))
    (when failed
      (princ (format \"FAIL: byte-compile errors in: %s\n\" (string-join (nreverse failed) \", \")))
      (kill-emacs 1))))
"
echo "  byte-compile: OK"

echo "3. ERT test suites"
for t in tests/test-*.el; do
  echo "  --- $t ---"
  "$EMACS_BIN" --batch -l early-init.el -l init.el -l "$t" -f ert-run-tests-batch-and-exit
done

echo "All Emacs config checks passed."
