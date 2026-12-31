# Voice notes

`andthen-hear` turns one recording into words, on the person's own computer. The app runs it for a moment after each voice note.

- `src/main.rs` is ours.
- `tinyasr/` is an unchanged copy of the library [tinyasr](https://github.com/dkaraush/tinyasr) at commit `c2e03f26442ab2e4b9e14c3919a85eede2f86d84` (Apache License 2.0, `tinyasr/LICENSE`), without its models and web demo. Versions before `ded454f` were under the GPL: do not go back to one.
- The models come from [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) (Apache License 2.0). `scripts/voice.sh` fetches them at a fixed revision and checks them. The speech detector among them is [Silero VAD](https://github.com/snakers4/silero-vad) (MIT).

`scripts/voice.sh` builds everything into `.build/voice`, where a copy of the app run from the source folder finds it. It needs Rust.
