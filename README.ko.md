# HeatGuard (合蓋不睡)

[繁體中文](README.md) | [English](README.en.md) | [日本語](README.ja.md) | 한국어

macOS 메뉴 막대 앱입니다. 켜면 덮개를 닫아도 맥이 계속 작업합니다. 과열, CPU 과부하, 배터리 부족 시에는 잠자기를 복원합니다.

> **암호 없는 권한이 없으면 안전 자동 끄기가 잠자기를 자동으로 복원할 수 없습니다.** 먼저 권한을 설치하고, 작동 중인 맥을 가방에 넣지 마세요.

## 설치

- macOS 13 이상 (Apple Silicon, Intel).
- [GitHub Releases](https://github.com/IaMuSC/HeatGuard/releases)에서 내려받습니다.
- Apple 공증을 받지 않아 처음 열 때 차단됩니다. "시스템 설정" → "개인정보 보호 및 보안"에서 "그래도 열기"를 누르세요.

## 사용

메뉴 막대에서 "덮개 닫아도 잠들지 않기 켜기"를 고르면 켜지고, 다시 고르면 꺼집니다. 기준값, 자동화, 알림, 언어는 "설정…"에서 바꿉니다.

## 안전 자동 끄기

| 항목 | 기본값 |
| --- | --- |
| CPU | 75% 경고. 85% 끄기는 온도를 읽을 수 없을 때만 |
| 온도 | 65°C 경고, 80°C 끄기 (Intel에서는 측정 불가) |
| 시스템 열 상태 | serious / critical이면 즉시 끄기 |
| 배터리 | 배터리 사용 중 20% 이하면 끄기 |
| 전원 분리, 타이머 | 기본 사용 안 함 |

자동으로 꺼진 뒤에는 다시 켜지지 않습니다. 하드웨어 안전을 보장하지는 않습니다.

## 자동 켜기와 끄기

"설정… → 자동 켜기"에서 감시할 도구를 고릅니다. 도구가 실행되는 동안 자동으로 켜집니다. 도구가 종료되거나 타이머가 끝나면 10초 동안 묻고, 응답이 없으면 끕니다. 암호 없는 권한이 필요합니다.

## CPU를 많이 쓰는 프로그램

메뉴에 CPU 사용량 상위 3개(Mac 전체 대비 비율)가 표시됩니다. 앱과 백그라운드 프로그램은 확인 후 종료할 수 있고, 시스템 프로세스는 종료할 수 없습니다. 저장하지 않은 작업은 사라질 수 있습니다.

## 암호 없는 권한

설정에서 "설치…"를 누르고 관리자 암호를 한 번 입력합니다. 규칙은 `/etc/sudoers.d/heat-guard-off`에 저장되며 아래 두 명령만 허용합니다.

```
<user> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1, /usr/bin/pmset -a disablesleep 0
```

제거는 설정의 "제거…"에서 합니다.

## 업데이트

"설정 → 일반"에서 확인합니다. 새 버전이 있으면 "지금 내려받아 업데이트"를 고릅니다. 먼저 끄세요. 1.1.3에서는 한 번 직접 내려받아야 합니다.

## 개인정보와 기부

개인정보를 수집하지 않습니다. 통신은 GitHub 업데이트 확인뿐이며 끌 수 있습니다. 기부 메뉴는 [芒草心 자선협회](https://www.homelesstaiwan.org/) 링크일 뿐이며 HeatGuard는 돈을 다루지 않습니다.

## 제거

1. 끄고, 로그인 시 자동 실행을 해제합니다.
2. 설정에서 암호 없는 권한을 제거합니다.
3. `HeatGuard.app`을 휴지통으로 옮깁니다.

충돌 복구 도구를 설치했다면 대신 소스 폴더에서 `sudo bash scripts/uninstall.sh`를 실행하세요.

## 개발

```sh
./Tests/run-tests.sh
./build.sh
./release.sh
```

충돌 복구(선택): `bash scripts/install-watchdog.sh`. AI 에이전트 안내: `skills/heatguard-agent/SKILL.md`.

[MIT License](LICENSE). 온도 읽기에는 [macmon](https://github.com/vladkens/macmon)을 사용합니다. `THIRD_PARTY_NOTICES.md`를 참고하세요.
