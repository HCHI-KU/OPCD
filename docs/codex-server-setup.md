# 새 서버에서 폴더 전용 Codex 환경 만들기

이 가이드는 현재 서버에서 사용한 방식과 동일하게, Codex의 로그인·설정·대화·기억·캐시를 특정 작업 폴더 안의 `.codex/`에 격리한다.

예시는 작업 폴더를 `$HOME/jihun`으로 사용한다. 다른 경로를 원하면 첫 번째 명령의 `WORKSPACE`만 바꾸면 된다.

## 1. Codex CLI 설치

Linux 또는 macOS에서 공식 설치 스크립트를 실행한다.

```bash
curl -fsSL https://chatgpt.com/codex/install.sh | sh
codex --version
```

Codex가 이미 설치되어 있으면 버전 확인만 하면 된다.

## 2. 저장소 준비

```bash
export WORKSPACE="$HOME/jihun"
git clone https://github.com/HCHI-KU/OPCD.git "$WORKSPACE"
cd "$WORKSPACE"
```

기존 폴더를 사용한다면 `git clone` 대신 그 폴더로 이동한다.

```bash
export WORKSPACE="$HOME/jihun"
mkdir -p "$WORKSPACE"
cd "$WORKSPACE"
```

## 3. 폴더 전용 Codex 홈 생성

```bash
mkdir -p "$WORKSPACE/.codex"

cat > "$WORKSPACE/.codex/.gitignore" <<'EOF'
# 인증 토큰과 모든 로컬 대화/상태 파일을 Git에 넣지 않는다.
*
!.gitignore
EOF

cat > "$WORKSPACE/.codex/config.toml" <<'EOF'
# 인증정보를 이 폴더의 CODEX_HOME/auth.json에 저장한다.
cli_auth_credentials_store = "file"

# 이 격리 환경 안에서 기억을 사용한다.
[features]
memories = true

[memories]
use_memories = true
generate_memories = true
EOF
```

저장소의 루트 `.gitignore`에도 다음 항목이 있어야 한다. 이 저장소에는 이미 추가되어 있다.

```gitignore
.codex/
wandb.env
```

## 4. 실행 래퍼 생성

아래 래퍼는 실행 위치와 관계없이 `CODEX_HOME`을 현재 작업 폴더의 `.codex`로 고정한다.

```bash
cat > "$WORKSPACE/jihun-env.sh" <<'EOF'
#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"

export CODEX_HOME="$SCRIPT_DIR/.codex"

# 선택 사항: 로컬 실험 자격증명. wandb.env는 절대 커밋하지 않는다.
if [ -f "$SCRIPT_DIR/wandb.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "$SCRIPT_DIR/wandb.env"
  set +a
fi

cd "$SCRIPT_DIR"

if [ "$#" -gt 0 ]; then
  exec "$@"
else
  echo "[jihun] isolated Codex environment: CODEX_HOME=$CODEX_HOME"
  echo "Run 'codex' to start; run 'exit' to leave."
  exec bash --norc -i
fi
EOF

chmod 700 "$WORKSPACE/jihun-env.sh"
```

래퍼 자체에는 비밀값이 없으므로 필요하면 추적할 수 있다. 다만 `wandb.env`와 `.codex/`는 항상 로컬에만 둔다.

## 5. 새 서버에서 로그인

브라우저가 없는 원격 서버에서는 device-code 로그인을 우선 사용한다.

```bash
cd "$WORKSPACE"
./jihun-env.sh codex login --device-auth
```

device-code 로그인이 계정 또는 워크스페이스에서 활성화되지 않았다면 일반 로그인을 사용한다.

```bash
./jihun-env.sh codex login
```

로그인 결과는 `$WORKSPACE/.codex/auth.json`에 저장된다. 이 파일은 비밀번호처럼 취급하며 복사·공유·커밋하지 않는다. 서버마다 새로 로그인하는 것이 기본 권장 방식이다.

## 6. Codex 실행

Codex를 바로 실행한다.

```bash
cd "$WORKSPACE"
./jihun-env.sh codex
```

또는 폴더 전용 셸에 들어간 뒤 여러 도구를 실행한다.

```bash
cd "$WORKSPACE"
./jihun-env.sh
codex
```

## 7. 격리 상태 확인

```bash
cd "$WORKSPACE"
./jihun-env.sh bash -lc 'printf "CODEX_HOME=%s\n" "$CODEX_HOME"; codex --version'
find "$WORKSPACE/.codex" -maxdepth 1 -mindepth 1 -printf '%f\n' | sort
git status --short --ignored .codex wandb.env jihun-env.sh
```

정상이라면 `CODEX_HOME`이 `$HOME/jihun/.codex`를 가리킨다. 실행 후 세션은 `.codex/sessions/`, 보관된 세션은 `.codex/archived_sessions/`, 파일 기반 로그인 캐시는 `.codex/auth.json`에 생긴다.

## 8. 대화 기록을 공유해야 할 때

원본 JSONL을 그대로 GitHub에 올리지 않는다. 다음 항목을 제거한 정제본만 Markdown으로 작성한다.

- 시스템 및 개발자 지침
- 내부 추론과 도구 호출
- API 키, 액세스 토큰, 쿠키 및 `auth.json`
- 개인 경로, 환경변수 값과 민감한 명령 출력

이 저장소의 예시는 [`codex-conversation.md`](./codex-conversation.md)를 참고한다.

## 공식 문서

- [Codex CLI 설치](https://developers.openai.com/codex/cli)
- [Codex 설정 기본](https://developers.openai.com/codex/config-basic)
- [고급 설정 및 CODEX_HOME](https://developers.openai.com/codex/config-advanced)
- [인증과 원격 서버 로그인](https://developers.openai.com/codex/auth)
- [문제 해결 및 세션 로그 위치](https://developers.openai.com/codex/app/troubleshooting)
