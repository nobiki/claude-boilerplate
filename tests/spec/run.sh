#!/usr/bin/env bash
# scripts/spec/new.sh のテスト。使い捨てのリポジトリと、引数を記録するだけの偽の claude を使う
set -u
# hook などから GIT_DIR が渡されると、git -C より優先され、本物のリポジトリを操作してしまうため、消す
unset $(git rev-parse --local-env-vars)
cd "$(dirname "$0")/../.."
root=$PWD
pass=0
fail=0
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

ok() { pass=$((pass + 1)); echo "ok   $1"; }
ng() { fail=$((fail + 1)); echo "FAIL $1: $2"; }

mkdir "$work/bin"
export CLAUDE_LOG="$work/claude.log"
printf '#!/bin/sh\nprintf "%%s:%%s" "$#" "$1" > "$CLAUDE_LOG"\n' > "$work/bin/claude"
chmod +x "$work/bin/claude"

commit() { git -C "$1" add . && git -C "$1" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -qm t; }
new_repo() { # $1=名前。UC-1、UC-2、UC-10 と、雛形を持つリポジトリを作る
  r="$work/$1"
  mkdir -p "$r/scripts/spec" "$r/docs/steering/usecases"
  cp "$root/scripts/spec/new.sh" "$r/scripts/spec/"
  echo '# UC-N: 雛形' > "$r/docs/steering/usecases/_template.md"
  echo '# UC-1: デプロイする' > "$r/docs/steering/usecases/UC-1-deploy.md"
  echo '# UC-2: 原因を特定する' > "$r/docs/steering/usecases/UC-2-alarm.md"
  echo '# UC-10: 十番目' > "$r/docs/steering/usecases/UC-10-tenth.md"
  git init -q -b main "$r" && commit "$r"
}
run() { rm -f "$CLAUDE_LOG"; printf "$1" | ALLOW_NO_TTY=1 PATH="$work/bin:$PATH" "$r/scripts/spec/new.sh" 2>&1; }
expect_ok() { # $1=テスト名 $2=入力 $3=claude に渡るはずの指示
  if ! got=$(run "$2"); then ng "$1" "成功するはずが失敗した: $got"
  elif [ "$(cat "$CLAUDE_LOG")" = "1:$3" ]; then ok "$1"; else ng "$1" "claude への指示が違う: $(cat "$CLAUDE_LOG")"; fi
}
expect_ng() { # $1=テスト名 $2=入力 $3=含むはずのエラー
  if got=$(run "$2"); then ng "$1" "失敗するはずが成功した: $got"
  elif [ -e "$CLAUDE_LOG" ]; then ng "$1" "claude が起動された: $got"
  elif printf '%s' "$got" | grep -qF -- "$3"; then ok "$1"; else ng "$1" "期待するエラーがない: $got"; fi
}

new_repo base
expect_ok "select/one" '1\nplan-summary\n差分を要約する\n' '/new-spec plan-summary UC-1: 差分を要約する'
expect_ok "select/many" '1 UC-10\nabc\n説明\n' '/new-spec abc UC-1 UC-10: 説明'
expect_ok "select/none" '0\nabc\n説明\n' '/new-spec abc ユースケースなし: 説明'
expect_ok "desc/special-chars" '2\nabc\n"a" $(date) `id` ; b\n' '/new-spec abc UC-2: "a" $(date) `id` ; b'
expect_ng "select/unknown" '3\nabc\n説明\n' '一覧にない番号です: 3'
expect_ng "select/none-with-other" '0 1\nabc\n説明\n' '一覧にない番号です: 0'
expect_ng "select/empty" '\nabc\n説明\n' '番号を入力してください'
expect_ng "name/uppercase" '1\nAbc\n説明\n' '名前は、英小文字とハイフン'
expect_ng "name/space" '1\na b\n説明\n' '名前は、英小文字とハイフン'
expect_ng "desc/empty" '1\nabc\n \n' '機能の説明を入力してください'
expect_ng "desc/multi-line" '1\nabc\n一行目\n二行目\n' '機能の説明は、1行で'
expect_ng "desc/multi-line-no-newline" '1\nabc\n一行目\n二行目' '機能の説明は、1行で'
expect_ng "input/eof" '1\n' '中止しました'

name="list/order-and-no-template"
got=$(run '1\nabc\n説明\n' | grep -E '^  UC-')
want=$(printf '  UC-1  デプロイする\n  UC-2  原因を特定する\n  UC-10  十番目')
if [ "$got" = "$want" ]; then ok "$name"; else ng "$name" "$got"; fi

name="precheck/no-tty"
if got=$(PATH="$work/bin:$PATH" "$r/scripts/spec/new.sh" </dev/null 2>&1); then ng "$name" "$got"
elif printf '%s' "$got" | grep -qF '端末で実行してください'; then ok "$name"; else ng "$name" "$got"; fi

echo x > "$r/dirty"
expect_ng "precheck/dirty" '1\nabc\n説明\n' '未コミットの変更があります'
rm "$r/dirty"
git -C "$r" switch -qc other
expect_ng "precheck/not-main" '1\nabc\n説明\n' 'main で実行してください（現在: other）'

new_repo dup
echo '# UC-1: 重複' > "$r/docs/steering/usecases/UC-1-dup.md"; commit "$r"
expect_ng "list/duplicate" '1\nabc\n説明\n' 'UC-1 のファイルが複数あります'

for bad in UC-0-zero UC-01-padded; do
  new_repo "$bad"
  echo '# 番号の形が不正' > "$r/docs/steering/usecases/$bad.md"; commit "$r"
  expect_ng "list/$bad" '0\nabc\n説明\n' 'ファイル名が UC-N-<名前>.md の形ではありません'
done

new_repo empty
git -C "$r" rm -q 'docs/steering/usecases/UC-*.md'; commit "$r"
expect_ok "list/empty" '0\nabc\n説明\n' '/new-spec abc ユースケースなし: 説明'

# git の hook などから GIT_DIR が渡されても、そのリポジトリを操作しないこと（このテスト自身を、もう一度実行して確かめる）
if [ -z "${SPEC_TEST_NESTED:-}" ]; then
  name="isolation/git-dir"
  new_repo victim
  before=$(git -C "$r" log --all --format=%H; git -C "$r" branch --show-current)
  SPEC_TEST_NESTED=1 GIT_DIR="$r/.git" tests/spec/run.sh >/dev/null 2>&1
  after=$(git -C "$r" log --all --format=%H; git -C "$r" branch --show-current)
  if [ "$before" = "$after" ]; then ok "$name"; else ng "$name" "渡されたリポジトリが変更された"; fi
fi

echo "--- spec: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
