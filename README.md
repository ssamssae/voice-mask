# 목소리 변조 (voice-mask)

말하는 동안 내 목소리를 낮게 또는 높게 바꿔 주는 작은 프로그램이에요. 게임 음성 채팅이나 통화 앱에서 써요. **윈도와 맥** 둘 다 있고, 같은 소리가 나와요.

| 컴퓨터 | 받기 | 필요한 것 |
|---|---|---|
| 윈도 10·11 (64비트) | [VoiceMask-windows.exe](https://github.com/ssamssae/voice-mask/releases/latest/download/VoiceMask-windows.exe) | 가상 마이크 [VB-CABLE](https://vb-audio.com/Cable/) |
| 맥 (macOS 13 이상, 애플 칩·인텔) | [VoiceMask-macos.dmg](https://github.com/ssamssae/voice-mask/releases/latest/download/VoiceMask-macos.dmg) | 가상 마이크 [BlackHole 2ch](https://existential.audio/blackhole/) |

## 쓰는 법

1. 가상 마이크를 공식 사이트에서 받아 깔아요. 바꾼 목소리를 다른 앱에 넘겨 주는 통로예요. 이 프로그램에는 들어 있지 않아요.
2. 목소리 변조를 켜고 「낮은 목소리」「높은 목소리」「원래 목소리」 중에서 골라요.
3. 헤드폰을 끼고 「내 귀로 들어 보기」를 켜면 어떻게 들리는지 알 수 있어요.
4. 게임이나 통화 앱의 마이크를 윈도는 「CABLE Output」, 맥은 「BlackHole 2ch」로 골라요.
5. 다 쓰면 그 앱의 마이크를 원래 것으로 되돌려요. 안 되돌리면 상대에게 아무 소리도 안 가요.

윈도는 처음 켤 때 「PC 보호」 창이 뜰 수 있어요. 코드 서명을 하지 않아서예요. 「추가 정보」 → 「실행」을 누르면 켜져요. 맥판은 애플 공증을 받았어요.

윈도에서 VB-CABLE 을 깐 뒤 스피커가 조용해지면, 소리 출력이 가상 마이크로 바뀐 거예요. 「설정 › 시스템 › 소리」에서 스피커로 되돌려 주세요.

## 알아 둘 것

- **누구인지 완전히 숨겨 주지는 않아요.** 높낮이와 굵기만 바꿔요. 말투는 그대로고, 되돌려 들을 수도 있어요. 신원을 꼭 숨겨야 하는 일에는 쓰지 마세요.
- 특정한 사람의 목소리를 흉내 내는 기능은 없어요.
- 게임 회사가 가상 마이크를 허용하는지는 게임마다 달라요. 쓰기 전에 그 게임의 규정을 확인해 주세요. 이 프로그램은 게임을 건드리지 않아요.
- 소리는 0.1초쯤 늦게 나가요.

## 개인정보

소리는 컴퓨터 안에서만 바꿔요. 녹음하지 않고, 인터넷에 연결하지 않아요. 저장하는 것은 마지막에 고른 목소리 번호 하나예요.

## 직접 만들기

- 윈도: `powershell -ExecutionPolicy Bypass -File windows\build.ps1` — 윈도에 들어 있는 컴파일러를 써서 따로 깔 것이 없어요.
- 맥: `mac/scripts/build-app.sh` — Xcode 가 필요해요.
- 두 판이 같은 소리를 내는지는 `tests/parity.py` 로 대조해요. GitHub Actions 가 고칠 때마다 확인해요.

소리를 바꾸는 방법은 주기 동기 겹쳐 더하기(Lent 1989)예요. 라이선스: MIT · 만든 곳: [Minus Beta Studio](https://kangdaejong.com)

---

# voice-mask (English)

A small app that makes your voice lower or higher while you speak, for game voice chat and calls. It runs on **Windows and macOS** and sounds the same on both.

| Computer | Download | You also need |
|---|---|---|
| Windows 10/11 (64-bit) | [VoiceMask-windows.exe](https://github.com/ssamssae/voice-mask/releases/latest/download/VoiceMask-windows.exe) | [VB-CABLE](https://vb-audio.com/Cable/) virtual microphone |
| Mac (macOS 13+, Apple silicon and Intel) | [VoiceMask-macos.dmg](https://github.com/ssamssae/voice-mask/releases/latest/download/VoiceMask-macos.dmg) | [BlackHole 2ch](https://existential.audio/blackhole/) virtual microphone |

1. Install the virtual microphone from its official site. It carries the changed voice to other apps and is not included here.
2. Open Voice Mask and pick Low voice, High voice or My voice.
3. Put on headphones and turn on "Listen to myself" to hear the result.
4. In your game or call app, choose "CABLE Output" (Windows) or "BlackHole 2ch" (Mac) as the microphone.
5. Switch the microphone back when you are done.

Windows may show "Windows protected your PC" because the file is not code-signed. Choose More info, then Run anyway. The Mac app is notarized by Apple.

**It does not fully hide who you are.** It only changes pitch and timbre, and the change can be partly undone. It cannot imitate a specific person. Whether a game allows virtual microphones depends on the game, so check its rules first. This app does not touch the game.

Audio is processed on your computer only. Nothing is recorded or sent. License: MIT.
