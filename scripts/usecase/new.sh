#!/usr/bin/env bash
# 新しいユースケースを追加する（人間が、端末で実行する）。
# 名前とユースケース名を聞き、docs/steering/usecases/UC-N-<名前>.md を作る。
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
# 見出しに sed の置換を使わないのは、ユースケース名の / & \ が解釈されるため。noclobber は、上書きを防ぐため
( set -o noclobber; { printf '# %s: %s\n' "$id" "$title"; tail -n +2 "$template"; } > "$file" ) || die "ファイルを作成できません: $file"
echo "作成しました: $file" >&2
