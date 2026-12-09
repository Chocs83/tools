# 집 PC 세팅 — GPT/Codex 에게 시킬 일

이 저장소(`tools`)를 집 PC 에 받은 뒤, Codex 에게 이 파일을 읽히고 순서대로 진행시킨다.
목표: **LLM 사용량(ai-usage)과 대화 기록(qa-log)을 집에서는 Claude·Codex 가리지 않고 전부 남긴다.**

## 전제
- Ubuntu, systemd user 세션. `python3`, `jq`, `node`(nvm) 설치돼 있음. 없으면 설치부터.
- 이 저장소 위치: `~/project/tools` (다르면 아래 경로를 전부 바꾼다).
- `~/.codex/sessions/` 가 있으면 Codex CLI 를 쓴 흔적이 있는 것. `~/.claude/projects/` 는 있을 수도 없을 수도.

## 1. ai-usage (사용량 일일 기록)
1. `ai-usage/ai-usage.service` 를 `~/.config/systemd/user/` 로 복사하고 ExecStart 를 이렇게 바꾼다:
   ```
   ExecStart=%h/project/tools/ai-usage/daily_usage.sh --agent all --artifact %h/ai-usage/artifact.html
   ```
   `--agent all` 이 핵심이다. 회사 PC 는 `claude` 인데 집은 전부 기록한다.
2. `ai-usage.timer` 도 복사. 그리고:
   ```
   systemctl --user daemon-reload
   systemctl --user enable --now ai-usage.timer
   loginctl enable-linger $USER
   ```
3. 한 번 직접 돌려서 확인: `~/project/tools/ai-usage/daily_usage.sh --agent all`
   - `~/ai-usage/daily.csv` 가 생기고 `agents` 열에 `codex`(와 쓰고 있다면 `claude`)가 보이면 성공.
   - ccusage 가 없다고 하면 `npx ccusage --version` 으로 받아지는지 확인. nvm 경로 문제면 `daily_usage.sh` 상단 주석 참고.

## 2. qa-log (주간 대화 기록)
1. `qa-log/generate_qa_log.py`, `qa-log/weekly_qa_log.sh` 를 `~/qa-log/` 에 복사 (실행 권한 유지).
2. `qa-log/qa-log.service`, `qa-log.timer` 를 `~/.config/systemd/user/` 로 복사하고 service 의 `[Service]` 에 추가:
   ```
   Environment=QA_LOG_SUMMARIZER=codex
   ```
   ExecStart 는 `%h/qa-log/weekly_qa_log.sh` 로.
3. `systemctl --user daemon-reload && systemctl --user enable --now qa-log.timer`
4. **Codex 세션 파싱 검증** (가장 중요):
   ```
   python3 ~/qa-log/generate_qa_log.py
   ```
   - stderr 에 `codex: N건` 이 나오고 `~/qa-log/<프로젝트>/YYYY-Www.md` 의 원문에 `` `codex` `` 표식 줄이 있으면 성공.
   - N 이 0 이거나 내가 친 메시지가 빠져 있으면: `~/.codex/sessions` 의 rollout 파일 하나를 열어
     사용자 메시지 줄의 `type`/`payload.type`/`payload.role`/`content[].type` 이 스크립트의
     `collect_codex()` 가 기대하는 모양(`response_item`/`message`/`user`/`input_text`)과 다른 부분을 찾아 맞춘다.
     형식이 비공식이라 버전마다 다를 수 있다. 고쳤으면 이 저장소에도 반영해 커밋한다.
   - 주입 텍스트(AGENTS.md 전문, `<permissions instructions`, 스킬 본문)가 원문에 섞여 들어오면 `CODEX_BAD` 접두사에 추가.
5. **요약기 검증**: `codex exec --help` 로 `-C`(작업 디렉터리)와 `--sandbox workspace-write` 플래그 이름이 맞는지 확인.
   다르면 `weekly_qa_log.sh` 의 `run_summarizer()` 만 고친다. 그 다음 `~/qa-log/weekly_qa_log.sh` 를 한 번 돌려
   요약이 채워지는지 본다 (`~/qa-log/.state/run.log`).

## 3. 하지 말 것
- `~/qa-log/` 산출물(`*.md`)과 `~/ai-usage/*.csv` 는 저장소에 올리지 않는다. 원문에 비밀번호·호스트가 섞일 수 있다.
- 회사 PC 설정(`--agent claude`, 요약기 claude)을 집 기준으로 바꿔서 커밋하지 않는다. 집 전용 값은 systemd unit 에만 둔다.
- 스크립트 자체를 고쳤으면 `~/qa-log/` 설치본과 저장소 `qa-log/` 를 같은 내용으로 맞춘 뒤 커밋한다.

## 4. 끝나면
아래 두 줄 출력이 정상이면 끝:
```
systemctl --user list-timers ai-usage.timer qa-log.timer
tail -3 ~/ai-usage/.state/run.log
```
