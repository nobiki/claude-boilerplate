#!/usr/bin/env bash
# 新しい Spec を始める（人間が、端末で実行する）。
# ユースケース、名前、機能の説明を聞き、claude を「/new-spec …」付きで起動する。
# ブランチやファイルは、ここでは作らない（/new-spec が行う）。
#
# 環境変数 ALLOW_NO_TTY=1 で、端末以外からの入力を許す（テスト用）
set -euo pipefail

die() { echo "make spec: $*" >&2; exit 1; }
ask() { # $1=表示する文 $2=変数名
  printf '%s' "$1" >&2
  IFS= read -r "$2" || die "中止しました"
}

cd "$(dirname "$0")/../.."

# 質問に答えた後で失敗しないよう、先に確認する
[ -t 0 ] || [ "${ALLOW_NO_TTY:-}" = 1 ] || die "端末で実行してください（Claude Code の中では /new-spec を使う）"
command -v claude >/dev/null 2>&1 || die "claude が見つかりません（make setup で確認してください）"
branch=$(git branch --show-current)
[ "$branch" = main ] || die "main で実行してください（現在: ${branch:-ブランチなし}）"
[ -z "$(git status --porcelain)" ] || die "未コミットの変更があります。コミットするか、退避してください"

# 選択肢は、一覧（usecase.md）ではなく、実際のファイルから作る（一覧への追記漏れに影響されないため）
ids=" "
list=""
while IFS= read -r f; do
  # 0 は「なし」の入力と重なり、先頭の 0 は重複を見落とすため、認めない
  [[ "$(basename "$f")" =~ ^UC-([1-9][0-9]*)-.+\.md$ ]] || die "ファイル名が UC-N-<名前>.md の形ではありません（N は 1 以上、先頭に 0 を付けない）: $f"
  n=${BASH_REMATCH[1]}
  case "$ids" in *" $n "*) die "UC-$n のファイルが複数あります" ;; esac
  ids="$ids$n "
  title=$(grep -m1 '^# ' "$f" | sed -E 's/^# +(UC-[0-9]+: *)?//') || title="（見出しなし）"
  list="$list  UC-$n  $title"$'\n'
done < <(find docs/steering/usecases -maxdepth 1 -name 'UC-*.md' 2>/dev/null | sort -V)

if [ -n "$list" ]; then
  printf 'ユースケース:\n%s' "$list" >&2
else
  echo "ユースケースは、まだありません（docs/steering/usecase.md の手順で追加できます）" >&2
fi
ask "番号（複数は空白区切り、なしは 0）: " answer

ucs=""
read -ra picks <<< "$answer"
[ "${#picks[@]}" -gt 0 ] || die "番号を入力してください"
if [ "${picks[*]}" = 0 ]; then
  ucs="ユースケースなし"
else
  for p in "${picks[@]}"; do
    n=${p#UC-}
    [[ "$n" =~ ^[0-9]+$ ]] && [[ "$ids" == *" $n "* ]] || die "一覧にない番号です: $p"
    ucs="${ucs:+$ucs }UC-$n"
  done
fi

ask "名前（英小文字とハイフン。例: user-login）: " name
[[ "$name" =~ ^[a-z]+(-[a-z]+)*$ ]] || die "名前は、英小文字とハイフンで入力してください: $name"
ask "機能の説明: " desc
[ -n "${desc//[[:space:]]/}" ] || die "機能の説明を入力してください"
# 複数行を貼り付けると、2行目以降が黙って落ちるため、入力が残っていれば止まる（-n 1 は、改行のない残りも検出するため）
if IFS= read -rs -n 1 -t 0.2 _; then
  while IFS= read -rs -n 1 -t 0.2 _; do :; done # 残りが、シェルに流れ込まないように読み捨てる
  die "機能の説明は、1行で入力してください（詳しい内容は、起動後に伝えてください）"
fi

exec claude "/new-spec $name $ucs: $desc"
