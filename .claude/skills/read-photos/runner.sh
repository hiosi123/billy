#!/usr/bin/env bash
# 빌리 읽기 요청을 집고(claim) 답을 올리는 길. 키는 환경의 네트워크 비밀이 붙여 준다(BILLY_RUNNER_TOKEN 이 있으면 그것을 쓴다).
#   runner.sh claim                     요청 하나 집기 → 폴더에 request.json 과 photo_1.jpg …
#   runner.sh check  <폴더>             answer.json 검산만
#   runner.sh result <폴더>             answer.json 올리기
#   runner.sh fail   <폴더> "<까닭>"    못 읽음
set -euo pipefail
API="${BILLY_API:-https://billy-backend.up.railway.app/api/v1}/runner/read-requests"
ROOT="${BILLY_WORK:-/tmp/billy-read}"

# 상태 코드가 4xx·5xx 여도 서버가 적어 준 까닭을 보여 준다.
post() {
  local auth=() out code
  [ -n "${BILLY_RUNNER_TOKEN:-}" ] && auth=(-H "authorization: Bearer $BILLY_RUNNER_TOKEN")
  out=$(mktemp)
  code=$(curl -sS --max-time 60 --retry 3 -o "$out" -w '%{http_code}' -X POST "${auth[@]}" -H 'content-type: application/json' --data-binary @- "$API/$1")
  cat "$out"; rm -f "$out"
  [ "$code" -lt 400 ] || { echo; echo "HTTP $code" >&2; return 1; }
}

body() { jq -n --slurpfile r "$1/request.json" --slurpfile a "$1/answer.json" '{leaseToken: $r[0].leaseToken, answer: $a[0]}'; }

case "${1:-}" in
  claim)
    res=$(echo '{}' | post claim)
    if [ "$(jq -r '.request == null' <<<"$res")" = true ]; then echo '읽을 것 없음'; exit 0; fi
    dir="$ROOT/$(jq -r .request.requestId <<<"$res")"
    rm -rf "$dir"; mkdir -p "$dir"
    jq .request <<<"$res" > "$dir/request.json"
    get() { jq -r "$1 // [] | .[]" "$dir/request.json" | { i=0; while read -r url; do i=$((i+1)); curl -sSf --max-time 60 --retry 3 -o "$dir/$2_$i.jpg" "$url"; done; }; }
    get .photos photo
    get .examples.water.photos example_water
    get .examples.electricity.photos example_electricity
    echo "$dir"; ls "$dir"
    jq 'del(.photos, .leaseToken, .examples.water.photos?, .examples.electricity.photos?)' "$dir/request.json"
    ;;
  check|result)
    id=$(jq -r .requestId "$2/request.json"); body "$2" | post "$id/$1" ;;
  fail)
    id=$(jq -r .requestId "$2/request.json")
    jq -n --slurpfile r "$2/request.json" --arg reason "$3" '{leaseToken: $r[0].leaseToken, reason: $reason}' | post "$id/fail" ;;
  *) sed -n '2,7p' "$0"; exit 1 ;;
esac
