# Contributing

This is a personal Emacs configuration built on
[minimal-emacs.d](https://github.com/jamescherti/minimal-emacs.d). Issues and
pull requests are welcome, but there is no promise of a response or merge: the
config is tuned to one person's setup.

## Before you open a pull request

- Keep changes small and focused; one topic per pull request.
- Byte-check what you touched: `emacs --batch --eval '(check-parens)'` on the
  file, and start Emacs once to confirm it loads without errors.
- Do not add credentials, hostnames, personal paths or work material.
- By contributing you agree your work is released under the MIT License in
  `LICENSE`, except changes to `early-init.el` and `init.el`, which stay
  GPL-3.0-or-later like the upstream they derive from (see `COPYING`).

## AI assistance

Parts of this configuration and its documentation were written with the help of
an AI coding assistant (Claude Code). Every change was reviewed and committed by
the maintainer, who is accountable for it. Contributions that use AI tools are
fine, provided you have read and understood what you submit.
