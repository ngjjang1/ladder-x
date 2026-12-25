#!/usr/bin/env bash
# LADDER X: reuse verified publishable key without repetitive input.
set -euo pipefail
umask 077
ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RUNNER="$ROOT/ladder_x_v211_online_auth/run.sh"
STORE="$HOME/.config/ladder-x"
CACHE="$STORE/publishable_key"
URL='https://kqstqvnkdwjbkfvbgusm.supabase.co/auth/v1/settings'

if [[ ! -f "$RUNNER" ]]; then
  echo '이 파일을 ladder-x 프로젝트 최상위 폴더에 넣어 주세요.'
  exit 1
fi
if ! command -v curl >/dev/null 2>&1; then
  echo 'curl을 찾을 수 없습니다. Codespaces 터미널에서 실행해 주세요.'
  exit 1
fi

declare -a candidates=()
add_candidate() {
  local line="$1" old
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  [[ "$line" =~ ^sb_publishable_[A-Za-z0-9_-]+$ ]] || return 0
  for old in "${candidates[@]}"; do
    [[ "$old" != "$line" ]] || return 0
  done
  candidates+=("$line")
}
read_candidates() {
  local path="$1" line=''
  [[ -f "$path" && -r "$path" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    add_candidate "$line"
  done < "$path"
}

add_candidate "${SUPABASE_PUBLISHABLE_KEY:-}"
read_candidates "$CACHE"
# Read lines as text; never execute the user's old file.
read_candidates "$ROOT/bash"

if (( ${#candidates[@]} == 0 )); then
  echo '기존 bash 파일에서 사용할 게시 가능 키를 찾지 못했습니다.'
  echo '기존 bash 파일을 저장(Ctrl+S)했는지 확인해 주세요.'
  exit 1
fi

echo '저장된 키로 Supabase 연결을 확인합니다. 키 입력은 필요 없습니다.'
for candidate in "${candidates[@]}"; do
  if ! status="$(curl --silent --show-error --connect-timeout 8 --max-time 20 \
       --output /dev/null --write-out '%{http_code}' \
       --header "apikey: $candidate" "$URL")"; then
    echo 'Supabase에 연결하지 못했습니다. 저장된 키는 변경하지 않았습니다.'
    exit 1
  fi
  case "$status" in
    200)
      mkdir -p -- "$STORE"
      chmod 700 -- "$STORE"
      temp="$(mktemp "$STORE/.key.XXXXXX")"
      trap 'rm -f -- "$temp"' EXIT
      printf '%s\n' "$candidate" > "$temp"
      chmod 600 -- "$temp"
      mv -f -- "$temp" "$CACHE"
      trap - EXIT
      echo '연결 확인 성공 (HTTP 200). 키를 저장했습니다. 앱을 실행합니다.'
      export SUPABASE_PUBLISHABLE_KEY="$candidate"
      exec bash "$RUNNER"
      ;;
    401|403)
      # Try any other distinct saved publishable key.
      ;;
    *)
      printf 'Supabase 응답 HTTP %s. 저장된 키는 변경하지 않았습니다.\n' "$status"
      exit 1
      ;;
  esac
done

echo '저장된 게시 가능 키가 서버에서 거부되었습니다 (HTTP 401/403).'
echo '키를 반복 입력하지 말고, 이 프로젝트의 올바른 Publishable key를 확인해야 합니다.'
echo '기존 데이터와 저장된 키는 변경하지 않았습니다.'
exit 1
