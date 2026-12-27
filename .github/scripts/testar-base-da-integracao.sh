#!/usr/bin/env bash
# O CI publico do LeilôAI acha a base certa do commit que vai validar?
#
# A funcao e EXTRAIDA do workflow, e nao reescrita aqui: duas copias da mesma
# regra divergem sem ninguem notar. Tudo corre num repositorio de mentira, por
# `file://`, sem rede e sem segredo.
set -uo pipefail

AQUI="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WF="${1:-$AQUI/../workflows/leiloai-ci-publico.yml}"
# O workflow e guardado com CRLF; o YAML normaliza ao executar, o bash nao.
CORPO="$(sed -n '/>>> base-da-integracao/,/<<< base-da-integracao/p' "$WF" | tr -d '\r')"
[ -n "$CORPO" ] || { echo "  [FALHA] nao achei a funcao no workflow"; exit 1; }
eval "$CORPO"

passou=0; falhou=0
caso() {
  if [ "$2" = "$3" ]; then echo "  [ok]    $1"; passou=$((passou + 1))
  else echo "  [FALHA] $1: esperava [$2], veio [$3]"; falhou=$((falhou + 1)); fi
}

T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
O="$T/origem"
git init -q "$O"; git -C "$O" symbolic-ref HEAD refs/heads/feat/landing
git -C "$O" config uploadpack.allowFilter true
git -C "$O" config uploadpack.allowAnySHA1InWant true
git -C "$O" config core.autocrlf false
c() { # c <arquivo>: um commit que cria o arquivo; deixa o SHA em R
  echo "$1" > "$O/$1"; git -C "$O" add -A
  git -C "$O" -c user.email=t@local -c user.name=t commit -q --no-verify -m "$1"
  R="$(git -C "$O" rev-parse HEAD)"
}
junta() {
  git -C "$O" -c user.email=t@local -c user.name=t merge -q --no-ff --no-verify -m m "$1"
  R="$(git -C "$O" rev-parse HEAD)"
}
URL="file://$O"
command -v cygpath >/dev/null && URL="file:///$(cygpath -m "$O")"
base() { base_da_integracao "$URL" "$1" feat/landing; }

c raiz; RAIZ=$R
c i1; I1=$R
git -C "$O" checkout -q -b pr; c p1; P1=$R; c p2; c p3; P3=$R
git -C "$O" checkout -q feat/landing; c i2; I2=$R

caso "PR de tres commits: a bifurcacao, e nao HEAD~1" "$I1" "$(base "$P3")"

git -C "$O" checkout -q pr; junta feat/landing; PJ=$R
caso "PR que juntou a ponta: a ponta que ele juntou" "$I2" "$(base "$PJ")"

git -C "$O" checkout -q feat/landing; junta pr; M=$R
caso "ponta que e merge: o que havia antes dele" "$I2" "$(base "$M")"
c i3; I3=$R
caso "commit direto na ponta: o pai" "$M" "$(base "$I3")"
caso "ponta antiga, com a integracao ja adiante" "$I2" "$(base "$M")"
caso "branch ja mergeada: nao se compara consigo" "$I1" "$(base "$P3")"

caso "commit sem pai: sem base" "" "$(base "$RAIZ")"
caso "commit que nao existe: sem base" "" "$(base 0123456789abcdef0123456789abcdef01234567)"
caso "branch de integracao ausente: sem base" "" "$(base_da_integracao "$URL" "$P3" nao-existe)"
if base "$RAIZ" >/dev/null; then r=0; else r=1; fi
caso "sem base sai com erro" 1 "$r"

# O clone como o do CI: dois commits, mais a arvore da base.
K="$T/clone"; git init -q "$K"; cd "$K" || exit 2
git remote add origin "$URL"
git fetch -q --depth 2 origin "$P3"; git checkout -q FETCH_HEAD
caso "no clone raso a base nao existe antes" 1 "$(git cat-file -e "$I1" 2>/dev/null; [ $? -ne 0 ] && echo 1)"
git fetch -q --depth 1 --no-tags origin "$(base "$P3")"
caso "a arvore da base fica legivel" "i1 raiz" "$(git ls-tree --name-only "$I1" | tr '\n' ' ' | sed 's/ $//')"
caso "o arquivo do primeiro commit do PR aparece no delta" "p1 p2 p3" "$(git diff --name-only "$I1" HEAD | tr '\n' ' ' | sed 's/ $//')"
caso "HEAD~1 continua no clone" 0 "$(git rev-parse -q --verify HEAD~1 >/dev/null; echo $?)"
caso "a arvore de trabalho continua limpa" "" "$(git status --porcelain)"
cd "$T" || exit 2

echo "  passou: $passou    falhou: $falhou"
[ "$falhou" -eq 0 ]
