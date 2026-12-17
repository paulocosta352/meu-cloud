#!/usr/bin/env bash
# Quick pre-commit check: backend and frontend IN PARALLEL.
#
#   scripts/check.sh          checks only the parts with uncommitted changes
#   scripts/check.sh --all    checks everything
#
# Backend:  types (tsc), lint (eslint), formatting (prettier) and tests (vitest)
# Frontend: flutter analyze, flutter test and the browser-only tests
#           (web code, with @TestOn('browser')) via `dart test -p chrome`
#
# Exits 0 if everything passes, 1 if anything fails.
# GitHub CI always runs everything, so nothing goes unchecked.
set -uo pipefail

# Repository root. On Windows, force an uppercase drive letter: with a lowercase "c:"
# Vitest gets loaded twice and every test fails.
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
if [[ "$ROOT" =~ ^([a-zA-Z]):(.*)$ ]]; then
  ROOT="${BASH_REMATCH[1]^^}:${BASH_REMATCH[2]}"
fi
cd "$ROOT" || exit 1

LOGS="$(mktemp -d)"
trap 'rm -rf "$LOGS"' EXIT

# --- What to check ----------------------------------------------------------
run_backend=false
run_frontend=false
if [[ "${1:-}" == "--all" ]]; then
  run_backend=true
  run_frontend=true
else
  changed="$(git status --porcelain --untracked-files=all | cut -c4-)"
  grep -q '^backend/' <<<"$changed" && run_backend=true
  grep -q '^frontend/' <<<"$changed" && run_frontend=true
fi

if ! $run_backend && ! $run_frontend; then
  echo "Sem alterações no backend nem no frontend. (Usa --all para verificar tudo.)"
  exit 0
fi

# --- Tasks -- ---------------------------------------------------------------
backend() {
  cd "$ROOT/backend" &&
    npx tsc --noEmit &&
    npx eslint . &&
    npx prettier --check . &&
    npx vitest run
}

frontend() {
  cd "$ROOT/frontend" &&
    flutter analyze &&
    flutter test &&
    browser_tests
}

# Tests for browser-only code (e.g. drag-and-drop). They don't use
# Flutter, so they run with the Dart test runner in headless Chrome.
browser_tests() {
  local files
  files=$(grep -rl "@TestOn('browser')" test || true)
  [[ -z "$files" ]] && return 0
  echo "== testes no browser =="
  # shellcheck disable=SC2086 # file list, one per word
  dart test -p chrome $files
}

start=$SECONDS
pids=()
names=()
if $run_backend; then
  backend >"$LOGS/backend.log" 2>&1 &
  pids+=($!)
  names+=(backend)
fi
if $run_frontend; then
  frontend >"$LOGS/frontend.log" 2>&1 &
  pids+=($!)
  names+=(frontend)
fi
echo "A verificar: ${names[*]} (em paralelo)..."

# --- Results -- ------------------------------------------------------------
failed=0
for i in "${!pids[@]}"; do
  name="${names[$i]}"
  if wait "${pids[$i]}"; then
    case "$name" in
      backend) summary="$(grep -E '^ +Tests ' "$LOGS/backend.log" | tail -1 | xargs)" ;;
      frontend)
        summary="$(grep -oE '\+[0-9]+: All tests passed!' "$LOGS/frontend.log" | head -1)"
        web="$(sed -n '/== testes no browser ==/,$p' "$LOGS/frontend.log" |
          grep -oE '\+[0-9]+: All tests passed!' | tail -1)"
        [[ -n "$web" ]] && summary="$summary · browser ${web%%:*}"
        ;;
    esac
    echo "✅ $name ${summary:+— $summary}"
  else
    failed=1
    echo "❌ $name falhou. Últimas linhas:"
    tail -n 40 "$LOGS/$name.log" | sed 's/^/   /'
  fi
done

echo "Tempo: $((SECONDS - start)) s"
exit $failed
