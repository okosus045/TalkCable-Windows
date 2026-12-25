# QA

- Supplied source recovered from the existing Windows file, UTF-8 BOM preserved. Only code change: fix the advertised `/voice NUMBER` regex (`^/voice\s+([0-9]{1,6})$`).
- Actual Windows PowerShell Desktop 5.1.26100.10248 AST parser: zero errors for the patched source. PowerShell regex cases passed 8/8. Cloud and Windows candidate SHA256 match.
- Direct non-audible `-Check` entry-point attempt was stopped by Windows execution policy before the script ran. No policy changes, bypasses, audio playback, microphone recording, or sound-device settings were performed. VB-CABLE and installed voices are not freshly runtime-verified for this candidate.
- Source only; no driver, recorded voices, user configuration, credentials or runtime logs are distributed.
