#!/usr/bin/env bash
# 新しいユースケースを追加する（人間が、端末で実行する）。
# 名前とユースケース名を聞き、docs/steering/usecases/UC-N-<名前>.md を作り、usecase.md の一覧に1行足す。
# 続けて、本文を対話で埋めるため、claude を「/new-usecase UC-N」付きで起動する。
# ブランチは作らない（main でも止めない）。コミットもしない。
#
# 環境変数 ALLOW_NO_TTY=1 で、端末以外からの入力を許す（テスト用）
set -euo pipefail

die() { echo "make usecase: $*" >&2; exit 1; }
ask() { # $1=表示する文 $2=変数名
  printf '%s' "$1" >&2
  IFS= read -r "$2" || die "中止しました"
}

cd "$(dirname "$0")/../.."
dir=docs/steering/usecases
template="$dir/_template.md"
index=docs/steering/usecase.md

# 質問に答えた後で失敗しないよう、先に確認する
[ -t 0 ] || [ "${ALLOW_NO_TTY:-}" = 1 ] || die "端末で実行してください"
command -v claude >/dev/null 2>&1 || die "claude が見つかりません（make setup で確認してください）"
[ -f "$template" ] || die "雛形がありません: $template"
# 1行目を、ユースケース名の見出しに置き換えるため
head -n 1 "$template" | grep -q '^# ' || die "雛形の1行目が、見出しではありません: $template"
grep -qx '## 一覧' "$index" 2>/dev/null || die "「## 一覧」の見出しがありません: $index"
[ -w "$index" ] || die "一覧に書き込めません: $index"

# 規則は scripts/spec/new.sh と同じ。ここで見逃すと、後で make spec が止まる
ids=" "
max=0
while IFS= read -r f; do
  [[ "$(basename "$f")" =~ ^UC-([1-9][0-9]*)-.+\.md$ ]] || die "ファイル名が UC-N-<名前>.md の形ではありません（N は 1 以上、先頭に 0 を付けない）: $f"
  n=${BASH_REMATCH[1]}
  case "$ids" in *" $n "*) die "UC-$n のファイルが複数あります" ;; esac
  ids="$ids$n "
  [ "$n" -le "$max" ] || max=$n
done < <(find "$dir" -maxdepth 1 -name 'UC-*.md' | sort -V)

ask "名前（英小文字とハイフン。例: deploy-change）: " name
[[ "$name" =~ ^[a-z]+(-[a-z]+)*$ ]] || die "名前は、英小文字とハイフンで入力してください: $name"
ask "ユースケース名（例: 開発者が、変更をデプロイする）: " title
[ -n "${title//[[:space:]]/}" ] || die "ユースケース名を入力してください"
# 複数行を貼り付けると、2行目以降が黙って落ちるため、入力が残っていれば止まる（-n 1 は、改行のない残りも検出するため）
if IFS= read -rs -n 1 -t 0.2 _; then
  while IFS= read -rs -n 1 -t 0.2 _; do :; done # 残りが、シェルに流れ込まないように読み捨てる
  die "ユースケース名は、1行で入力してください（詳しい内容は、起動後に伝えてください）"
fi

# 欠番は埋めない。番号を使い回すと、過去の Spec が別のユースケースを指してしまうため（最大の番号を消した場合だけは、防げない）
id="UC-$((max + 1))"
file="$dir/$id-$name.md"

[ ! -e "$file" ] || die "ファイルが既にあります: $file"

# 途中で失敗しても、不完全な内容を残さないため、両方を一時ディレクトリに作り終えてから、mv で置く
# 一時ディレクトリを /tmp ではなく docs/steering に作るのは、mv を、途中の状態がない置き換えにするため
tmp=$(mktemp -d docs/steering/.new-usecase.XXXXXX) || die "一時ディレクトリを作れません"
trap 'rm -rf "$tmp"' EXIT

# 見出しに sed の置換を使わないのは、ユースケース名の / & \ が解釈されるため
{ printf '# %s: %s\n' "$id" "$title" && tail -n +2 "$template"; } > "$tmp/file" || die "ファイルの内容を作れません: $file"

cp -p "$index" "$tmp/index" || die "一覧の内容を作れません: $index" # 元のファイルの権限を引き継ぐため
# 「一覧」の節の最後の行が、空の項目（-）なら置き換え、それ以外なら次に足す。-v ではなく ENVIRON で渡すのは、\ が解釈されるため
ITEM="- $id: $title（usecases/$id-$name.md）" awk '
  /^## / { in_list = ($0 == "## 一覧" && !last) }
  in_list && /[^ \t]/ { last = NR }
  { lines[NR] = $0 }
  END {
    for (i = 1; i <= NR; i++) {
      if (i != last || lines[i] !~ /^-[ \t]*$/) print lines[i]
      if (i == last) print ENVIRON["ITEM"]
    }
  }' "$index" > "$tmp/index" || die "一覧の内容を作れません: $index"

mv -f "$tmp/file" "$file" || die "ファイルを作成できません: $file"
mv -f "$tmp/index" "$index" || { rm -f "$file"; die "一覧に追記できません（作成したファイルは消しました）: $index"; }
echo "作成しました: $file" >&2

rm -rf "$tmp" # exec すると trap が動かないため、ここで消す
exec claude "/new-usecase $id"
