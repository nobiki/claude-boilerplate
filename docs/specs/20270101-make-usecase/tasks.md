# tasks.md — タスクの順番

<!-- 1タスク = 30分以内で終わり、それぞれ make check が通る粒度にする -->
<!-- （条件N）は、requirements.md の受け入れ条件の番号。各タスクで、テストを先に書く -->

- [x] 1. 検査と入力: `scripts/usecase/new.sh` に、実行前の検査と、名前とユースケース名の入力の検査を作る。この時点では、検査を通ったら「未実装」として 0 以外で終了する。`tests/usecase/run.sh` と、`Makefile` の `usecase-test`（`check` に含める）も作る（条件 13〜20、22）
- [x] 2. ファイルの作成: 番号を決め、雛形から `UC-N-<名前>.md` を作り、パスを表示する。`make spec` の選択肢に出ることも、テストで確認する（条件 1〜7）
- [x] 3. 一覧への追記: `docs/steering/usecase.md` の一覧に1行足す。書き込みに失敗したら、作成したファイルを消す（条件 8、9）
- [ ] 4. Claude Code への引き継ぎ: `.claude/commands/new-usecase.md` を作り、`new.sh` の最後で `/new-usecase UC-N` 付きで起動する（条件 10〜12）
- [ ] 5. 公開と文書: `Makefile` に `usecase` を追加し、`docs/steering/usecase.md` の「追加の手順」と `README.md` を更新する（条件 21、23）
- [ ] 6. 動作確認（人間が行う）: 端末で `make usecase` を実行し、対話で本文が埋まること、作成したファイルと一覧以外が変わらないことを確認する。確認で作ったユースケースは、不要なら消す（条件 11）
