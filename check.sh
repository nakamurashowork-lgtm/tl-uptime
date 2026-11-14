#!/usr/bin/env bash
# 外から TL-NET と LP を開き、期待どおりか確かめる（GitHub Actions から 1 時間ごと）。
# 秘密は使わない（公開の URL だけ）。本文は保存も表示もしない（メンテの印を探すだけ）。
#
# 使い方: check.sh "<名前>|<URL>|<期待する状態コードの正規表現>" ...
#   例: check.sh "TL-NET|https://trust-link-net.com/|^(2|3)[0-9][0-9]$"
# 環境変数:
#   ATTEMPTS（既定 3）・RETRY_SECONDS（既定 60）: 失敗したら、この回数までやり直してから判定する
#   FORCE_FAIL=true: 通知の確かめのため、わざと失敗にする
#   MAINTENANCE_MARKER: 503 の本文にこの文字があれば「メンテ中」として失敗にしない
set -u
ATTEMPTS="${ATTEMPTS:-3}"
RETRY_SECONDS="${RETRY_SECONDS:-60}"
MARKER="${MAINTENANCE_MARKER:-メンテナンス中 | TL-NET}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
BODY=$(mktemp)
trap 'rm -f "$BODY"' EXIT
failed=0

{
  echo "| 対象 | 結果 | 状態コード | 時間 | 試した回数 |"
  echo "|---|---|---|---|---|"
} >> "$SUMMARY"

for target in "$@"; do
  IFS='|' read -r name url expect <<< "$target"
  if [ -z "$url" ]; then
    echo "::notice title=${name}::URL が未設定なので見ていない"
    echo "| ${name} | 未設定 | — | — | 0 |" >> "$SUMMARY"
    continue
  fi
  result="NG"
  code="—"
  time="—"
  tries=0
  while [ "$tries" -lt "$ATTEMPTS" ]; do
    tries=$((tries + 1))
    out=$(curl -sS -o "$BODY" --max-time 20 --retry 0 -A "tl-uptime (GitHub Actions)" \
      -w '%{http_code} %{time_total}' "$url" 2>/dev/null) || out="000 0"
    code=${out%% *}
    time=${out##* }
    if [[ "$code" =~ $expect ]]; then
      result="OK"
      break
    fi
    if [ "$code" = "503" ] && grep -qF "$MARKER" "$BODY"; then
      result="メンテ中"
      break
    fi
    [ "$tries" -lt "$ATTEMPTS" ] && sleep "$RETRY_SECONDS"
  done
  if [ "${FORCE_FAIL:-false}" = "true" ]; then
    result="NG（わざと）"
  fi
  echo "| ${name} | ${result} | ${code} | ${time} 秒 | ${tries} |" >> "$SUMMARY"
  case "$result" in
    OK) echo "${name}: OK ${code} ${time}s" ;;
    メンテ中) echo "::notice title=${name}::メンテ中（503・メンテの画面）。失敗にしない" ;;
    *) echo "::error title=${name}::期待と違う（状態コード ${code}・${tries} 回試した）"; failed=1 ;;
  esac
done

exit "$failed"
