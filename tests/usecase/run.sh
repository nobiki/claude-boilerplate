#!/usr/bin/env bash
# scripts/usecase/new.sh のテスト。使い捨てのリポジトリと、引数を記録するだけの偽の claude を使う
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

mkdir "$work/bin" "$work/no-claude"
export CLAUDE_LOG="$work/claude.log"
printf '#!/bin/sh\nprintf "%%s:%%s\\n" "$#" "$1" >> "$CLAUDE_LOG"\n' > "$work/bin/claude"
chmod +x "$work/bin/claude"
# 本物の claude がある環境でも、「claude がない」状態を作るため、必要なコマンドだけを置く
for c in bash dirname; do ln -s "$(command -v "$c")" "$work/no-claude/$c"; done
test_path="$work/bin:$PATH"

commit() { git -C "$1" add . && git -C "$1" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false commit -qm t; }
new_repo() { # $1=名前。UC-1、UC-2、UC-10 と、本物の雛形を持つリポジトリを作る
  r="$work/$1"
  mkdir -p "$r/scripts/usecase" "$r/docs/steering/usecases"
  cp "$root/scripts/usecase/new.sh" "$r/scripts/usecase/"
  cp "$root/docs/steering/usecases/_template.md" "$r/docs/steering/usecases/"
  printf '# 一覧のファイル\n\n## 一覧\n-\n\n## 追加の手順\n1. 手順\n' > "$r/docs/steering/usecase.md"
  echo '# UC-1: デプロイする' > "$r/docs/steering/usecases/UC-1-deploy.md"
  echo '# UC-2: 原因を特定する' > "$r/docs/steering/usecases/UC-2-alarm.md"
  echo '# UC-10: 十番目' > "$r/docs/steering/usecases/UC-10-tenth.md"
  git init -q -b main "$r" && commit "$r"
}
run() { rm -f "$CLAUDE_LOG"; printf "$1" | ALLOW_NO_TTY=1 PATH="$test_path" "$r/scripts/usecase/new.sh" 2>&1; }
check_ng() { # $1=テスト名 $2=終了コード $3=出力 $4=含むはずのエラー。何も変更せずに止まったことを確かめる
  if [ "$2" -eq 0 ]; then ng "$1" "失敗するはずが成功した: $3"
  elif [ -e "$CLAUDE_LOG" ]; then ng "$1" "claude が起動された: $3"
  elif [ -n "$(git -C "$r" status --porcelain)" ]; then ng "$1" "ファイルが変更された: $(git -C "$r" status --porcelain)"
  elif printf '%s' "$3" | grep -qF -- "$4"; then ok "$1"; else ng "$1" "期待するエラーがない: $3"; fi
}
expect_ng() { # $1=テスト名 $2=入力 $3=含むはずのエラー
  got=$(run "$2"); check_ng "$1" $? "$got" "$3"
}
expect_precheck_ng() { # $1=テスト名 $2=含むはずのエラー。質問を始める前に止まることも確かめる
  got=$(run 'abc\n説明\n'); code=$?
  case "$got" in *"名前（"*) ng "$1" "質問の後に止まった: $got" ;; *) check_ng "$1" "$code" "$got" "$2" ;; esac
}

new_repo base
expect_ng "name/uppercase" 'Abc\n説明\n' '名前は、英小文字とハイフン'
expect_ng "name/space" 'a b\n説明\n' '名前は、英小文字とハイフン'
expect_ng "name/path" '../a\n説明\n' '名前は、英小文字とハイフン'
expect_ng "name/digit" 'abc1\n説明\n' '名前は、英小文字とハイフン'
expect_ng "name/trailing-hyphen" 'abc-\n説明\n' '名前は、英小文字とハイフン'
expect_ng "name/empty" '\n説明\n' '名前は、英小文字とハイフン'
expect_ng "title/empty" 'abc\n\n' 'ユースケース名を入力してください'
expect_ng "title/blank" 'abc\n \t\n' 'ユースケース名を入力してください'
expect_ng "title/multi-line" 'abc\n一行目\n二行目\n' 'ユースケース名は、1行で'
expect_ng "title/multi-line-no-newline" 'abc\n一行目\n二行目' 'ユースケース名は、1行で'
expect_ng "input/eof-name" '' '中止しました'
expect_ng "input/eof-title" 'abc\n' '中止しました'

rm -f "$CLAUDE_LOG"
got=$(PATH="$test_path" "$r/scripts/usecase/new.sh" </dev/null 2>&1)
check_ng "precheck/no-tty" $? "$got" '端末で実行してください'

saved_path=$test_path
test_path="$work/no-claude"
expect_precheck_ng "precheck/no-claude" 'claude が見つかりません'
test_path=$saved_path

new_repo no-template
git -C "$r" rm -q docs/steering/usecases/_template.md; commit "$r"
expect_precheck_ng "precheck/no-template" '雛形がありません'

new_repo bad-template
echo '本文だけ' > "$r/docs/steering/usecases/_template.md"; commit "$r"
expect_precheck_ng "precheck/template-without-heading" '雛形の1行目が、見出しではありません'

new_repo no-index
git -C "$r" rm -q docs/steering/usecase.md; commit "$r"
expect_precheck_ng "precheck/no-index" '「## 一覧」の見出しがありません'

new_repo no-heading
echo '# 一覧の見出しなし' > "$r/docs/steering/usecase.md"; commit "$r"
expect_precheck_ng "precheck/no-index-heading" '「## 一覧」の見出しがありません'

new_repo dup
echo '# UC-1: 重複' > "$r/docs/steering/usecases/UC-1-dup.md"; commit "$r"
expect_precheck_ng "precheck/duplicate" 'UC-1 のファイルが複数あります'

for bad in UC-0-zero UC-01-padded UC-3 UC-x-name; do
  new_repo "$bad"
  echo '# ファイル名の形が不正' > "$r/docs/steering/usecases/$bad.md"; commit "$r"
  expect_precheck_ng "precheck/$bad" "ファイル名が UC-N-<名前>.md の形ではありません（N は 1 以上、先頭に 0 を付けない）: docs/steering/usecases/$bad.md"
done

expect_created() { # $1=テスト名 $2=入力 $3=作られるはずのファイル名 $4=見出しに入るはずのユースケース名
  file="docs/steering/usecases/$3"
  if ! got=$(run "$2"); then ng "$1" "成功するはずが失敗した: $got"; return; fi
  id=$(printf '%s' "$3" | grep -oE '^UC-[0-9]+')
  { printf '# %s: %s\n' "$id" "$4"; tail -n +2 "$root/docs/steering/usecases/_template.md"; } > "$work/want"
  if ! diff "$work/want" "$r/$file" >/dev/null 2>&1; then ng "$1" "内容が違う、またはファイルがない: $(diff "$work/want" "$r/$file" 2>&1)"
  elif ! printf '%s' "$got" | grep -qF "$file"; then ng "$1" "パスが表示されない: $got"
  elif [ "$(cat "$CLAUDE_LOG" 2>&1)" != "1:/new-usecase $id" ]; then ng "$1" "claude への指示が違う、または1回ではない: $(cat "$CLAUDE_LOG" 2>&1)"
  else ok "$1"; fi
}

new_repo create
expect_created "create/max-plus-one" 'deploy-change\n開発者が、変更をデプロイする\n' UC-11-deploy-change.md '開発者が、変更をデプロイする'
name="create/stays-on-main"
branches=$(git -C "$r" branch --format='%(refname:short)')
current=$(git -C "$r" branch --show-current)
if [ "$branches" = main ] && [ "$current" = main ]; then ok "$name"; else ng "$name" "ブランチが変わった: $branches（現在: $current）"; fi
# 未コミットの変更が残っていても、続けて作れること
expect_created "create/next" 'second\n次\n' UC-12-second.md '次'

name="create/listed-by-make-spec"
mkdir "$r/scripts/spec" && cp "$root/scripts/spec/new.sh" "$r/scripts/spec/" && commit "$r"
got=$(printf '' | ALLOW_NO_TTY=1 PATH="$test_path" "$r/scripts/spec/new.sh" 2>&1)
if printf '%s\n' "$got" | grep -qxF '  UC-11  開発者が、変更をデプロイする'; then ok "$name"; else ng "$name" "$got"; fi

new_repo first
git -C "$r" rm -q 'docs/steering/usecases/UC-*.md'; commit "$r"
expect_created "create/first" 'abc\n最初\n' UC-1-abc.md '最初'

new_repo special
expect_created "create/special-chars" 'abc\n50%% a/b & \\1 \\n $(date) `id` "x" *\n' UC-11-abc.md '50% a/b & \1 \n $(date) `id` "x" *'

expect_index() { # $1=テスト名 $2=入力 $3=元の usecase.md $4=期待する usecase.md（$3 と $4 は printf の書式）
  printf "$3" > "$r/docs/steering/usecase.md"
  printf "$4" > "$work/want"
  if ! got=$(run "$2"); then ng "$1" "成功するはずが失敗した: $got"
  elif got=$(diff "$work/want" "$r/docs/steering/usecase.md"); then ok "$1"; else ng "$1" "一覧が違う: $got"; fi
  git -C "$r" checkout -q . && git -C "$r" clean -qfd
}

new_repo index
head='# 題\n\n- 一覧の外の項目\n\n## 一覧\n<!-- 例: - UC-1: 例（usecases/UC-1-x.md） -->\n'
tail='\n## 追加の手順\n1. 手順\n-\n'
item='- UC-11: 新しい（usecases/UC-11-abc.md）\n'
expect_index "index/replace-empty-item" 'abc\n新しい\n' "$head-\n$tail" "$head$item$tail"
expect_index "index/append-after-last" 'abc\n新しい\n' "$head- UC-1: 一\n- UC-2: 二\n$tail" "$head- UC-1: 一\n- UC-2: 二\n$item$tail"
expect_index "index/no-item" 'abc\n新しい\n' "$head$tail" "$head$item$tail"
expect_index "index/last-section" 'abc\n新しい\n' "$head- UC-1: 一\n" "$head- UC-1: 一\n$item"
expect_index "index/trailing-blank-lines" 'abc\n新しい\n' "$head-\n$tail\n\n" "$head$item$tail\n\n"
expect_index "index/special-chars" 'abc\na/b & \\1 \\n $(date)\n' "$head-\n$tail" "$head"'- UC-11: a/b & \\1 \\n $(date)（usecases/UC-11-abc.md）\n'"$tail"

name="index/twice"
run 'abc\n一つ目\n' >/dev/null; run 'def\n二つ目\n' >/dev/null
got=$(grep '^- UC-' "$r/docs/steering/usecase.md")
want=$(printf -- '- UC-11: 一つ目（usecases/UC-11-abc.md）\n- UC-12: 二つ目（usecases/UC-12-def.md）')
if [ "$got" = "$want" ]; then ok "$name"; else ng "$name" "$got"; fi

new_repo readonly-index
chmod a-w "$r/docs/steering/usecase.md"
if [ -w "$r/docs/steering/usecase.md" ]; then echo "skip precheck/readonly-index（root では、書き込めない状態を再現できない）"
else expect_precheck_ng "precheck/readonly-index" '一覧に書き込めません'; fi

name="index/keeps-mode"
new_repo index-mode
chmod 640 "$r/docs/steering/usecase.md"
run 'abc\n説明\n' >/dev/null
got=$(ls -l "$r/docs/steering/usecase.md" | cut -c1-10)
if [ "$got" = "-rw-r-----" ] && grep -q '^- UC-11' "$r/docs/steering/usecase.md"; then ok "$name"; else ng "$name" "$got"; fi

# 書き込みが途中で失敗しても、一覧を壊さず、不完全なファイルも残さないこと（容量不足などの代わりに、失敗するコマンドに差し替える）
fail_at() { # $1=テスト名 $2=差し替えるコマンド $3=その中身 $4=含むはずのエラー
  new_repo "fail-$2"
  mkdir "$work/fail-$2-bin"
  printf '#!/bin/sh\n%s\n' "$3" > "$work/fail-$2-bin/$2"
  chmod +x "$work/fail-$2-bin/$2"
  test_path="$work/fail-$2-bin:$saved_path"
  expect_ng "$1" 'abc\n説明\n' "$4"
  test_path=$saved_path
}
fail_at "write-failure/new-file" tail 'echo 途中まで; exit 1' 'ファイルの内容を作れません'
fail_at "write-failure/new-index" awk 'echo 途中まで; exit 1' '一覧の内容を作れません'
fail_at "write-failure/replace-index" mv 'for last; do :; done; case "$last" in */usecase.md) exit 1 ;; esac; exec '"$(command -v mv)"' "$@"' '一覧に追記できません'

name="launch/command-exists"
if [ -f .claude/commands/new-usecase.md ]; then ok "$name"; else ng "$name" "起動時に渡すコマンドの定義がない"; fi

# claude が失敗しても、作成したものを残し、終了コードをそのまま返すこと
name="launch/claude-fails"
new_repo claude-fails
mkdir "$work/fail-bin"
printf '#!/bin/sh\nexit 7\n' > "$work/fail-bin/claude"
chmod +x "$work/fail-bin/claude"
got=$(printf 'abc\n説明\n' | ALLOW_NO_TTY=1 PATH="$work/fail-bin:$PATH" "$r/scripts/usecase/new.sh" 2>&1)
code=$?
if [ "$code" -ne 7 ]; then ng "$name" "終了コードが違う: $code: $got"
elif [ ! -f "$r/docs/steering/usecases/UC-11-abc.md" ]; then ng "$name" "ファイルが残っていない"
elif ! grep -q '^- UC-11: 説明' "$r/docs/steering/usecase.md"; then ng "$name" "一覧の追記が残っていない"
else ok "$name"; fi

# exec すると trap が動かないため、起動の前に消していること
name="launch/no-temp-left"
got=$(git -C "$r" status --porcelain)
want=$(printf ' M docs/steering/usecase.md\n?? docs/steering/usecases/UC-11-abc.md')
if [ "$got" = "$want" ]; then ok "$name"; else ng "$name" "作成したファイルと一覧以外が変わった: $got"; fi

name="make/help"
if got=$(make -s help 2>&1) && printf '%s' "$got" | grep -qE 'usecase +[^ ]* *新しいユースケースを追加する'; then ok "$name"; else ng "$name" "make help に usecase がない: $got"; fi

name="make/runs-script"
if got=$(make -s -n usecase 2>&1) && [ "$got" = scripts/usecase/new.sh ]; then ok "$name"; else ng "$name" "$got"; fi

echo "--- usecase: 成功 $pass / 失敗 $fail"
[ "$fail" -eq 0 ]
