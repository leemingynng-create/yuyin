#!/usr/bin/env bash
# Before publishing: scan for secrets (gitleaks) and for your own private strings.
# Put one private string per line (your keys, home IP, real names, domains…) in a file OUTSIDE the repo,
# e.g. ~/.config/yuyin-private-patterns, and point YUYIN_PRIVATE_PATTERNS at it. The list is never printed.
set -uo pipefail
cd "$(dirname "$0")/.."
fail=0
if command -v gitleaks >/dev/null; then
  gitleaks dir . --no-banner --redact -l warn || fail=1
else
  echo "(install gitleaks for a full secret scan: brew install gitleaks)"
fi
P="${YUYIN_PRIVATE_PATTERNS:-$HOME/.config/yuyin-private-patterns}"
if [ -s "$P" ]; then
  hits="$(git ls-files -co --exclude-standard -z | xargs -0 grep -I -l -F -f "$P" 2>/dev/null || true)"
  if [ -n "$hits" ]; then echo "✗ private strings found in:"; echo "$hits"; fail=1; else echo "✓ no private strings"; fi
fi
exit $fail
