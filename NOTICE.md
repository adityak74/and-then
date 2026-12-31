# What the MIT licence does not cover

The [MIT licence](LICENSE) covers the code of And Then. It does not cover the following.

**The And Then typeface and the app icon.** Copyright (c) 2026 Aditya Karnam. All rights reserved. This means `Resources/Fonts/AndThen-*.ttf`, everything in `fonts/`, `scripts/icon.swift` and `docs/images/logo.png`. You may use them to build and run And Then from this repository. Any other use, including in another app, needs permission.

**Work by other people**, which keeps its own licence:

- Klee One: SIL Open Font License, `Resources/Fonts/KleeOne-OFL.txt`
- Nanum Pen Script: SIL Open Font License, `Resources/Fonts/NanumPenScript-OFL.txt`
- The dictionary: Open English WordNet (CC BY 4.0) and Princeton WordNet, `Resources/Words/NOTICE.txt`
- The speech library in `voice/tinyasr` and its models, by Dmytro Karaush and Telegram Messenger: Apache License 2.0, `voice/tinyasr/LICENSE`
- Silero VAD, which tells speech from silence, by the Silero Team: MIT

**In the Windows app** (`windows/`), which carries these beside the program:

- Windows App SDK and WinUI 3, by Microsoft: the Microsoft Software License Terms for the Windows App SDK, which allow it to be shipped with an app
- .NET, by the .NET Foundation and contributors: MIT
- The Swift runtime, Foundation, Dispatch and swift-foundation-icu, by the Swift project: Apache License 2.0 with Runtime Library Exception, and the Unicode License for ICU
- The installer is made with Inno Setup by Jordan Russell and Martijn Laan, under the Inno Setup License
