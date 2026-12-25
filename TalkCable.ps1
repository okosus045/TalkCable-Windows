#requires -Version 5.1
param([switch]$Check, [switch]$Test)
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -ne 'Desktop') {
    throw 'Run this script with Windows PowerShell (powershell.exe), not pwsh.'
}
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media.SpeechSynthesis, ContentType=WindowsRuntime]
$null = [Windows.Media.SpeechSynthesis.SpeechSynthesisStream, Windows.Media.SpeechSynthesis, ContentType=WindowsRuntime]
$asTask = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.IsGenericMethodDefinition -and
    $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq ('IAsyncOperation' + [char]96 + '1')
} | Select-Object -First 1
if (-not $asTask) { throw 'Windows speech bridge was not found.' }
$asTask = $asTask.MakeGenericMethod([Windows.Media.SpeechSynthesis.SpeechSynthesisStream])

Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

public static class TalkCableAudio {
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    struct Caps {
        public ushort mid, pid;
        public uint version;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst=32)] public string name;
        public uint formats;
        public ushort channels, reserved;
        public uint support;
    }
    [StructLayout(LayoutKind.Sequential, Pack=2)]
    struct Format {
        public ushort tag, channels;
        public uint rate, bytesPerSecond;
        public ushort align, bits, extra;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Header {
        public IntPtr data;
        public uint length, recorded;
        public UIntPtr user;
        public uint flags, loops;
        public IntPtr next;
        public UIntPtr reserved;
    }
    [DllImport("winmm.dll")] static extern uint waveOutGetNumDevs();
    [DllImport("winmm.dll", CharSet=CharSet.Unicode)]
    static extern uint waveOutGetDevCapsW(UIntPtr id, out Caps c, uint size);
    [DllImport("winmm.dll")]
    static extern uint waveOutOpen(out IntPtr h, uint id, ref Format f, IntPtr callback, IntPtr instance, uint flags);
    [DllImport("winmm.dll")] static extern uint waveOutPrepareHeader(IntPtr h, IntPtr p, uint size);
    [DllImport("winmm.dll")] static extern uint waveOutWrite(IntPtr h, IntPtr p, uint size);
    [DllImport("winmm.dll")] static extern uint waveOutReset(IntPtr h);
    [DllImport("winmm.dll")] static extern uint waveOutUnprepareHeader(IntPtr h, IntPtr p, uint size);
    [DllImport("winmm.dll")] static extern uint waveOutClose(IntPtr h);

    static uint FindCable() {
        for (uint i=0; i<waveOutGetNumDevs(); i++) {
            Caps c;
            if (waveOutGetDevCapsW(new UIntPtr(i), out c, (uint)Marshal.SizeOf(typeof(Caps))) == 0 &&
                c.name != null && (c.name.Equals("CABLE Input", StringComparison.OrdinalIgnoreCase) ||
                c.name.StartsWith("CABLE Input (", StringComparison.OrdinalIgnoreCase))) return i;
        }
        throw new InvalidOperationException("CABLE Input not found. No audio was sent to speakers.");
    }
    public static void CheckCable() { FindCable(); }
    static void Check(uint code, string step) {
        if (code != 0) throw new InvalidOperationException(step + " failed: WinMM " + code);
    }
    public static void Play(byte[] wav) {
        var f = new Format();
        byte[] pcm = null;
        using (var r = new BinaryReader(new MemoryStream(wav))) {
            if (r.ReadUInt32() != 0x46464952) throw new InvalidDataException("Expected RIFF.");
            r.ReadUInt32();
            if (r.ReadUInt32() != 0x45564157) throw new InvalidDataException("Expected WAVE.");
            while (r.BaseStream.Position + 8 <= r.BaseStream.Length) {
                uint id = r.ReadUInt32(), len = r.ReadUInt32();
                long end = r.BaseStream.Position + len;
                if (end > r.BaseStream.Length) throw new InvalidDataException("Truncated WAV chunk.");
                if (id == 0x20746D66 && len >= 16) {
                    f.tag=r.ReadUInt16(); f.channels=r.ReadUInt16(); f.rate=r.ReadUInt32();
                    f.bytesPerSecond=r.ReadUInt32(); f.align=r.ReadUInt16(); f.bits=r.ReadUInt16();
                } else if (id == 0x61746164) pcm = r.ReadBytes((int)len);
                r.BaseStream.Position = end + (len & 1);
            }
        }
        if (f.tag != 1 || f.bytesPerSecond == 0 || pcm == null || pcm.Length == 0)
            throw new InvalidDataException("Missing PCM speech audio.");
        IntPtr h = IntPtr.Zero, data = IntPtr.Zero, hdr = IntPtr.Zero;
        bool prepared = false;
        uint size = (uint)Marshal.SizeOf(typeof(Header));
        try {
            Check(waveOutOpen(out h, FindCable(), ref f, IntPtr.Zero, IntPtr.Zero, 0), "Opening VB-CABLE");
            data = Marshal.AllocHGlobal(pcm.Length);
            Marshal.Copy(pcm, 0, data, pcm.Length);
            hdr = Marshal.AllocHGlobal((int)size);
            Marshal.StructureToPtr(new Header { data=data, length=(uint)pcm.Length }, hdr, false);
            Check(waveOutPrepareHeader(h,hdr,size),"Preparing audio");
            prepared = true;
            Check(waveOutWrite(h,hdr,size),"Playing to VB-CABLE");
            var timer = System.Diagnostics.Stopwatch.StartNew();
            double limit = 5000.0 + 1000.0 * pcm.Length / f.bytesPerSecond;
            while ((((Header)Marshal.PtrToStructure(hdr,typeof(Header))).flags & 1) == 0) {
                if (timer.ElapsedMilliseconds > limit) throw new TimeoutException("VB-CABLE playback timed out.");
                Thread.Sleep(20);
            }
        } finally {
            if (h != IntPtr.Zero) {
                waveOutReset(h);
                if (prepared) waveOutUnprepareHeader(h,hdr,size);
                waveOutClose(h);
            }
            if (hdr != IntPtr.Zero) Marshal.FreeHGlobal(hdr);
            if (data != IntPtr.Zero) Marshal.FreeHGlobal(data);
        }
    }
}
'@

function Get-SpeechBytes([string]$Text) {
    $task = $asTask.Invoke($null, @($synth.SynthesizeTextToStreamAsync($Text)))
    $clip = $task.GetAwaiter().GetResult()
    try {
        $inputStream = $clip.GetInputStreamAt(0)
        $stream = [System.IO.WindowsRuntimeStreamExtensions]::AsStreamForRead($inputStream)
        try {
            $memory = New-Object System.IO.MemoryStream
            try {
                $stream.CopyTo($memory)
                return ,($memory.ToArray())
            } finally { $memory.Dispose() }
        } finally { $stream.Dispose() }
    } finally { $clip.Dispose() }
}
function Send-Speech([string]$Text) {
    [TalkCableAudio]::Play((Get-SpeechBytes $Text))
}

[TalkCableAudio]::CheckCable()
$synth = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer
try {
    $voices = @([Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices)
    $ru = $voices | Where-Object Language -like 'ru-*' | Select-Object -First 1
    $pavel = $voices | Where-Object { $_.Language -like 'ru-*' -and $_.DisplayName -match 'Pavel' } | Select-Object -First 1
    if ($pavel) { $synth.Voice = $pavel } elseif ($ru) { $synth.Voice = $ru }
    if ($Check) {
        $wav = Get-SpeechBytes 'Проверка синтеза.'
        Write-Output "CABLE Input found; $($synth.Voice.DisplayName); WAV bytes: $($wav.Length)"
        return
    }
    if ($Test) { Send-Speech 'Проверка виртуального микрофона.'; Write-Output 'Sent to CABLE Input.'; return }

    Write-Host "`n TALK CABLE  |  $($synth.Voice.DisplayName)" -ForegroundColor Cyan
    Write-Host ' Вывод: CABLE Input  ->  микрофон звонка: CABLE Output'
    Write-Host ' /voices  /voice НОМЕР  /test  /bye'
    while ($true) {
        $line = Read-Host '>>>'
        if ($null -eq $line) { break }
        $line = $line.Trim()
        if (-not $line) { continue }
        if ($line -in '/bye','/exit') { break }
        if ($line -eq '/voices') {
            for ($i=0; $i -lt $voices.Count; $i++) {
                Write-Host ('  {0}. {1} ({2})' -f ($i+1),$voices[$i].DisplayName,$voices[$i].Language)
            }
            continue
        }
        if ($line -match '^/voice\s+([0-9]{1,6})$') {
            $n=[int]$Matches[1]-1
            if ($n -ge 0 -and $n -lt $voices.Count) {
                $synth.Voice=$voices[$n]; Write-Host $synth.Voice.DisplayName
            } else { Write-Host 'Нет такого номера. Введи /voices.' -ForegroundColor Yellow }
            continue
        }
        if ($line -eq '/test') { $line='Привет, проверка виртуального микрофона.' }
        if ($line.Length -gt 1500) {
            Write-Host 'До 1500 символов за раз.' -ForegroundColor Yellow
            continue
        }
        try { Send-Speech $line } catch {
            Write-Host $_.Exception.Message -ForegroundColor Red
        }
    }
} finally { $synth.Dispose() }

