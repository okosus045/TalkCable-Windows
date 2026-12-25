# TalkCable

TalkCable is a lightweight command-line Windows text-to-speech bridge for a virtual audio input. Typed text is synthesized with an installed Windows voice and sent to the VB-CABLE playback endpoint. There is no cloud API, account or audio recording in the script.

[Русский](README.ru.md)

## Requirements
- Windows 10/11 with Windows PowerShell 5.1 (not PowerShell 7).
- A locally installed Windows speech voice. A Russian voice is preferred if available.
- [VB-CABLE Virtual Audio Device](https://vb-audio.com/Cable/) installed separately from its vendor. The driver is not included in this repository.

## Use
1. Install VB-CABLE according to its vendor instructions. Do not set the cable as the system's default audio output unless you explicitly want all system audio routed into the cable.
2. In your call application's **input** settings choose CABLE Output. Leave its output set to your normal headset or speakers.
3. In Windows PowerShell, from the extracted directory, run:

```powershell
powershell.exe -NoProfile -File .\TalkCable.ps1 -Check
powershell.exe -NoProfile -File .\TalkCable.ps1
```

The check synthesizes speech in memory but does not play audio. Running the interactive script prompts for text; ordinary non-empty text is sent to CABLE Input. If Windows reports that scripts are disabled, consult your administrator or the official execution-policy documentation; the script does not change policy.

Commands:
- `/voices`: list installed voices
- `/voice 2`: select voice #2 (use the actual index from the list)
- `/test`: speak a test phrase into VB-CABLE, only when you want to send audio
- `/bye` or `/exit`: exit

The script accepts up to 1500 characters per message. It does not record real microphones, transmit text to an online service or save voice clips. It does not modify sound preferences. If CABLE Input is not available, it fails rather than falling back to speakers. Inform other call participants that synthesized speech is being used.

## Implementation
Windows.Media.SpeechSynthesis renders an in-memory WAV stream; a small embedded C# WinMM adapter plays PCM into the named VB-CABLE endpoint and releases unmanaged resources when playback finishes. No extra software libraries or API keys are bundled.

## Verification
Original existing Windows script parsed with zero PowerShell syntax errors. Source package corrects the advertised `/voice NUMBER` command's regular expression. See QA.md for what was and was not tested.

Third-party driver and Windows voice rights remain with their vendors. No license for this project's source is selected.
