#!/usr/bin/env bash
# Verificação rápida antes de um commit: backend e frontend EM PARALELO.
#
#   scripts/check.sh          só verifica as partes com alterações por commitar
#   scripts/check.sh --all    verifica tudo
#
# Backend:  tipos (tsc), lint (eslint), formatação (prettier) e testes (vitest)
# Frontend: flutter analyze, flutter test e os testes que só correm no browser
#           (código web, com @TestOn('browser')) via `dart test -p chrome`
#
# Sai com código 0 se tudo passar, 1 se alguma coisa falhar.
# O CI no GitHub corre sempre tudo, por isso nada fica por verificar.
set -uo pipefail

# Raiz do repositório. No Windows, forçar a letra da drive em maiúscula: com "c:"
# minúsculo o Vitest carrega-se duas vezes e todos os testes falham.
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
if [[ "$ROOT" =~ ^([a-zA-Z]):(.*)$ ]]; then
  ROOT="${BASH_REMATCH[1]^^}:${BASH_REMATCH[2]}"
fi
cd "$ROOT" || exit 1

LOGS="$(mktemp -d)"
trap 'rm -rf "$LOGS"' EXIT

# --- O que verificar -------------------------------------------------------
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

# --- Tarefas ---------------------------------------------------------------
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

# Testes do código que só existe no browser (ex.: arrastar-e-largar). Não usam o
# Flutter, por isso correm com o executor do Dart, num Chrome sem janela.
browser_tests() {
  local files
  files=$(grep -rl "@TestOn('browser')" test || true)
  [[ -z "$files" ]] && return 0
  echo "== testes no browser =="
  # shellcheck disable=SC2086 # lista de ficheiros, um por palavra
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

# --- Resultados ------------------------------------------------------------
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
