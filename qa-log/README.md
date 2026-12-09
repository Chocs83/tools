# qa-log — 주간 작업 리포트

Claude Code · Codex CLI 세션에서 **내가 보낸 요청**을 프로젝트별·주 단위로 모아 문서로 만든다.
무엇을 왜 요청했는지가 남으므로, 나중에 결정의 경위를 되짚을 때 쓴다.

| 파일 | 하는 일 |
|---|---|
| `generate_qa_log.py` | `~/.claude/projects/*/*.jsonl` 과 `~/.codex/sessions/**/rollout-*.jsonl` 에서 사용자 메시지를 뽑아 `~/qa-log/<프로젝트>/YYYY-Www.md` 생성. Codex 메시지는 `codex` 표식 |
| `weekly_qa_log.sh` | 위를 돌리고, 요약이 비어 있는 주 문서를 claude(기본) 또는 codex 헤드리스로 채운다 (`QA_LOG_SUMMARIZER=codex`) |
| `qa-log.service` / `qa-log.timer` | systemd **user** 타이머. 매주 월요일 10:00 (KST) |

## 설치

```bash
cp qa-log.service qa-log.timer ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now qa-log.timer
systemctl --user list-timers qa-log.timer     # 상태 확인
```

`ExecStart` 는 `~/qa-log/weekly_qa_log.sh` 를 가리키므로, 스크립트 두 개는
`~/qa-log/` 에 두고 이 repo를 원본으로 삼아 갱신한다.

`Persistent=true` 라서 월요일에 컴퓨터가 꺼져 있었어도 **다음 부팅 시점**에
밀린 주차까지 한 번에 생성된다. 진행 중인 이번 주는 일부러 제외한다 — 주가 끝나야
그 주의 기록이 완성되기 때문.

## 산출물은 여기 올라오지 않는다

생성된 `~/qa-log/<프로젝트>/*.md` 는 작업 세션의 **원문**이라 호스트 주소나
sudo 비밀번호가 섞여 들어간 적이 있다. 이 repo는 public이므로 `.gitignore` 로
산출물을 막아두었다. 올라오는 것은 **도구뿐**이다.

## 집(개인) 머신 — Claude 와 Codex 둘 다 기록

집에서는 개인 GPT 계정의 Codex 를 주로 쓰지만 나중에 Claude 로 돌아올 수도 있어 **둘 다** 기록한다.
`generate_qa_log.py` 는 두 소스를 자동으로 합치므로 설치는 같고, 요약기만 바꾼다:

```ini
# ~/.config/systemd/user/qa-log.service 의 [Service] 에
Environment=QA_LOG_SUMMARIZER=codex
```

- Codex rollout 형식은 비공식이라 `response_item/message/role=user` 를 우선 읽고, 그게 없는 옛 파일만
  `event_msg/user_message` 로 대체한다. AGENTS.md 재주입·권한 블록·스킬 본문은 제외.
- `codex exec` 플래그(`-C`, `--sandbox workspace-write`)는 집에서 첫 실행 때 `codex exec --help` 로 확인.
- 회사 노트북은 Claude 전용이라 Codex 세션 폴더가 없고, 있어도 `--no-codex` 로 끌 수 있다.

