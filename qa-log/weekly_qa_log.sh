#!/usr/bin/env bash
# 주간 QA 로그 생성기.
#   1) generate_qa_log.py 로 프로젝트별·주별 원문 섹션을 쓴다 (진행 중인 이번 주는 제외).
#   2) 요약이 비어 있는 주 문서는 claude 헤드리스로 요약을 채운다.
# 매주 월요일 systemd user timer(qa-log.timer)가 실행. 그 날 컴퓨터가 꺼져 있었으면
# Persistent=true 덕분에 다음 부팅 시점에 밀린 주차까지 한 번에 처리된다.
set -uo pipefail

ROOT="$HOME/qa-log"
STATE="$ROOT/.state"
LOG="$STATE/run.log"
CLAUDE="${CLAUDE_BIN:-$HOME/.local/bin/claude}"
MODEL="${QA_LOG_MODEL:-opus}"
# 요약을 누가 쓰나: claude(기본) 또는 codex. 집(개인 GPT 계정) 머신은 QA_LOG_SUMMARIZER=codex.
SUMMARIZER="${QA_LOG_SUMMARIZER:-claude}"
CODEX="${CODEX_BIN:-$(command -v codex || echo "$HOME/.local/bin/codex")}"
mkdir -p "$STATE"

log() { printf '%s %s\n' "$(date '+%F %T')" "$*" | tee -a "$LOG"; }

rm -f "$STATE/LAST_FAILURE"   # 이전 실행의 실패 표식 해제 (실패하면 아래에서 다시 쓴다)
log "=== 주간 QA 로그 생성 시작 ==="

# 1) 원문 생성 + 요약 미작성 목록 수집
# ( 프로세스 치환 뒤의 $? 는 mapfile 것이므로, 종료코드를 보려면 파일로 받아야 한다 )
OUT="$STATE/todo.txt"
if ! python3 "$ROOT/generate_qa_log.py" --list-todo >"$OUT" 2>>"$LOG"; then
  rc=$?
  log "[에러] generate_qa_log.py 실패 (rc=$rc). 중단."
  exit "$rc"
fi
mapfile -t TODOS < <(sed -n 's/^TODO\t//p' "$OUT")
log "원문 생성 완료. 요약 필요: ${#TODOS[@]}건"

if [ "${#TODOS[@]}" -eq 0 ]; then
  log "=== 완료 (요약할 주차 없음) ==="
  exit 0
fi

if [ "$SUMMARIZER" = codex ]; then BIN="$CODEX"; else BIN="$CLAUDE"; fi
if [ ! -x "$BIN" ]; then
  log "[경고] $SUMMARIZER 실행 파일을 찾을 수 없음: $BIN"
  log "       원문은 생성됐고 요약은 비어 있습니다. 다음 실행 때 다시 시도합니다."
  printf '%s\n' "QA 로그: $SUMMARIZER 실행 파일 없음" "$BIN — CLAUDE_BIN/CODEX_BIN 확인" \
    > "$STATE/LAST_FAILURE"
  exit 1
fi

# 요약기 호출. 둘 다 "프롬프트 하나 주면 파일을 편집하고 끝나는" 헤드리스 실행.
run_summarizer() {  # $1=prompt  → stdout/stderr 는 호출자가 받는다
  if [ "$SUMMARIZER" = codex ]; then
    # codex exec: 비대화 실행. 작업 디렉터리를 ~/qa-log 로 두고 그 안의 파일만 고치게 한다.
    # (집 머신에서 첫 실행 때 `codex exec --help` 로 플래그 이름을 한 번 확인할 것)
    "$CODEX" exec -C "$ROOT" --sandbox workspace-write "$1"
  else
    "$CLAUDE" -p "$1" \
        --model "$MODEL" \
        --permission-mode acceptEdits \
        --allowedTools "Read Edit" \
        --add-dir "$ROOT"
  fi
}

# 2) 주 문서별로 요약 채우기
fail=0
authfail=0
done_n=0
for f in "${TODOS[@]}"; do
  wk="$(basename "$f" .md)"
  proj="$(basename "$(dirname "$f")")"
  log "요약 작성 중: $proj/$wk"

  prompt="파일 $f 는 '$proj' 프로젝트의 $wk 주차 QA 로그다.
'## 2. 메시지 원문' 섹션에 그 주 동안 사용자가 Claude/Codex 에게 보낸 메시지 원문이 시간순으로 들어 있다.

이 원문을 처음부터 끝까지 읽고, 파일 안의 <!-- SUMMARY:BEGIN --> 과 <!-- SUMMARY:END --> 사이 내용을
아래 형식의 한국어 요약으로 **교체**해라 (파일 편집 도구 사용). 마커 두 줄 자체는 지우지 말 것.

형식:
1) 첫 줄은 '> ' 로 시작하는 인용 한 문단 — 그 주가 어떤 주였는지 3~4문장 한 줄 요약.
   (이 줄이 색인 표에 그대로 실린다)
2) 그 다음 주제별로 '### 소제목' 섹션. 헤딩 레벨은 반드시 ### 를 쓸 것 (## 는 쓰지 말 것).
   각 섹션은 '- 무엇을:', '- 문제/질문:', '- 결론:' 같은 불릿으로,
   '무엇을 하려 했고 / 무엇이 막혔고 / 어떻게 결론났는지' 가 드러나게 써라.
3) 시간순 나열이 아니라 주제별로 묶어라. 파일명·경로·수치·장비명 같은 구체적 사실은 살려라.
4) 사용자가 실제로 물어본 것과 지시한 것 위주로. 추측으로 없는 사실을 만들지 말 것.

'## 2. 메시지 원문' 섹션은 절대 수정하지 마라. 다른 파일도 건드리지 마라.
작업이 끝나면 '완료: $wk' 한 줄만 출력해라."

  # claude 출력을 따로 받아 원인(특히 인증 만료)을 식별한 뒤 로그에 합친다
  err="$STATE/last-claude.out"
  if run_summarizer "$prompt" >"$err" 2>&1; then
    cat "$err" >>"$LOG"
    if grep -q "TODO: 요약 미작성" "$f"; then
      log "[경고] $proj/$wk — claude 는 끝났지만 요약이 채워지지 않음. 다음 실행 때 재시도."
      fail=$((fail+1))
    else
      log "요약 완료: $proj/$wk"
    fi
  else
    cat "$err" >>"$LOG"
    # OAuth 세션 만료는 재시도해도 절대 안 풀린다 → 사람이 `claude` 로 로그인해야 함
    if grep -qiE "OAuth session expired|Failed to authenticate|Invalid API key|Please run .?/login" "$err"; then
      authfail=1
      log "[중단] 인증 만료 — 터미널에서 '$SUMMARIZER' 실행 후 로그인하세요. 남은 주차는 건너뜁니다."
      fail=$((fail + ${#TODOS[@]} - done_n))
      break
    fi
    log "[경고] $proj/$wk 요약 실패. 다음 실행 때 재시도."
    fail=$((fail+1))
  fi
  done_n=$((done_n+1))
done

# 3) 색인의 한 줄 요약을 새로 쓴 요약으로 갱신
python3 "$ROOT/generate_qa_log.py" >>"$LOG" 2>&1

log "=== 완료 (요약 ${#TODOS[@]}건 중 실패 ${fail}건) ==="

# 실패를 조용히 삼키면 몇 주가 지나도 모른다 → 바탕화면 알림 + 종료코드로 드러낸다.
if [ "$fail" -gt 0 ]; then
  if [ "$authfail" -eq 1 ]; then
    headline="QA 로그: 인증 만료"
    detail="터미널에서 claude 실행 후 /login 하세요. 요약 ${fail}건 보류."
  else
    headline="QA 로그: 요약 실패 ${fail}건"
    detail="~/qa-log/.state/run.log 확인"
  fi
  printf '%s\n' "$headline" "$detail" > "$STATE/LAST_FAILURE"
  # WSL → Windows 토스트 (없거나 실패해도 본 작업에는 영향 없음)
  if command -v powershell.exe >/dev/null 2>&1; then
    powershell.exe -NoProfile -NonInteractive -Command "
      try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType=WindowsRuntime]
        \$t=[Windows.UI.Notifications.ToastNotificationManager]::GetTemplateContent(
             [Windows.UI.Notifications.ToastTemplateType]::ToastText02)
        \$n=\$t.GetElementsByTagName('text')
        \$n.Item(0).AppendChild(\$t.CreateTextNode('$headline')) | Out-Null
        \$n.Item(1).AppendChild(\$t.CreateTextNode('$detail')) | Out-Null
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('QA 로그').Show(
          [Windows.UI.Notifications.ToastNotification]::new(\$t))
      } catch {}" >/dev/null 2>&1 || true
  fi
  exit 1
fi
exit 0
