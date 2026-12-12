# Windows audio output for tracks registered in the external library.
$script:auxPlayer = $null
$script:auxState = 'idle'
$script:auxNative = $false

function Initialize-AuxDecoder {
    if ('GoF2Re.Audio.PcmPlayer' -as [type]) { return }
    Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;

namespace GoF2Re.Audio
{
    public sealed class PcmPlayer : IDisposable
    {
        private const int SampleRate = 48000;
        private const int BufferBytes = SampleRate * 4 / 32;
        private const uint HeaderDone = 1;
        private readonly object audioGate = new object();
        private readonly Process decoder;
        private readonly Thread worker;
        private readonly byte[] pcm = new byte[BufferBytes];
        private IntPtr output;
        private volatile int gain;
        private volatile bool stopping, paused;
        private volatile string state = "loading";

        [StructLayout(LayoutKind.Sequential)]
        private struct WaveFormat
        {
            public ushort format, channels;
            public uint samplesPerSecond, bytesPerSecond;
            public ushort blockAlign, bitsPerSample, extraSize;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct WaveHeader
        {
            public IntPtr data;
            public uint bufferBytes, bytesRecorded;
            public UIntPtr user;
            public uint flags, loops;
            public IntPtr next;
            public UIntPtr reserved;
        }

        private sealed class Block
        {
            public IntPtr Header, Data;
            public bool Queued, Prepared;
        }

        private static readonly uint HeaderBytes = (uint)Marshal.SizeOf(typeof(WaveHeader));

        [DllImport("winmm.dll")]
        private static extern uint waveOutOpen(out IntPtr handle, UIntPtr device, ref WaveFormat format,
            IntPtr callback, IntPtr instance, uint flags);
        [DllImport("winmm.dll")]
        private static extern uint waveOutPrepareHeader(IntPtr handle, IntPtr header, uint size);
        [DllImport("winmm.dll")]
        private static extern uint waveOutUnprepareHeader(IntPtr handle, IntPtr header, uint size);
        [DllImport("winmm.dll")]
        private static extern uint waveOutWrite(IntPtr handle, IntPtr header, uint size);
        [DllImport("winmm.dll")]
        private static extern uint waveOutPause(IntPtr handle);
        [DllImport("winmm.dll")]
        private static extern uint waveOutRestart(IntPtr handle);
        [DllImport("winmm.dll")]
        private static extern uint waveOutReset(IntPtr handle);
        [DllImport("winmm.dll")]
        private static extern uint waveOutClose(IntPtr handle);

        public PcmPlayer(string ffmpeg, string path, double volume)
        {
            SetVolume(volume);
            string codec = Path.GetExtension(path).Substring(1).ToLowerInvariant();
            if (codec != "ogg" && codec != "mp3" && codec != "wav") throw new ArgumentException("Unknown audio format");
            var start = new ProcessStartInfo(ffmpeg) {
                Arguments = "-nostdin -hide_banner -loglevel quiet -protocol_whitelist file,pipe -stream_loop -1 -f " +
                    codec + " -i \"" + path + "\" -map 0:a:0 -vn -sn -dn -ac 2 -ar " + SampleRate + " -f s16le pipe:1",
                UseShellExecute = false,
                RedirectStandardOutput = true,
                CreateNoWindow = true
            };
            decoder = Process.Start(start);
            if (decoder == null) throw new InvalidOperationException("Could not start the audio decoder");
            worker = new Thread(Run) { IsBackground = true, Name = "GoF2 Re external audio" };
            worker.Start();
        }

        public string State { get { return state; } }
        public string Error { get; private set; }

        public void SetVolume(double volume)
        {
            gain = (int)(Math.Max(0, Math.Min(1, volume)) * 10000);
        }

        public void SetPaused(bool value)
        {
            lock (audioGate)
            {
                if (paused == value) return;
                paused = value;
                if (output == IntPtr.Zero) return;
                if (value) waveOutPause(output);
                else waveOutRestart(output);
            }
        }

        private static void Check(uint result)
        {
            if (result != 0) throw new InvalidOperationException("Windows audio output failed (" + result + ")");
        }

        private void OpenAudio()
        {
            var format = new WaveFormat { format = 1, channels = 2, samplesPerSecond = SampleRate,
                bytesPerSecond = SampleRate * 4, blockAlign = 4, bitsPerSample = 16 };
            lock (audioGate)
            {
                Check(waveOutOpen(out output, new UIntPtr(uint.MaxValue), ref format, IntPtr.Zero, IntPtr.Zero, 0));
                if (paused) waveOutPause(output);
            }
        }

        private void Prepare(Block block)
        {
            block.Header = Marshal.AllocHGlobal((int)HeaderBytes);
            block.Data = Marshal.AllocHGlobal(BufferBytes);
            Marshal.StructureToPtr(new WaveHeader { data = block.Data, bufferBytes = BufferBytes }, block.Header, false);
            Check(waveOutPrepareHeader(output, block.Header, HeaderBytes));
            block.Prepared = true;
        }

        private bool Fill(Stream stream, Block block)
        {
            while (block.Queued && !stopping)
            {
                var header = (WaveHeader)Marshal.PtrToStructure(block.Header, typeof(WaveHeader));
                if ((header.flags & HeaderDone) != 0) break;
                Thread.Sleep(4);
            }
            if (stopping) return false;
            int length = 0;
            while (length < pcm.Length && !stopping)
            {
                int read = stream.Read(pcm, length, pcm.Length - length);
                if (read == 0) throw new IOException("The decoder stopped producing audio");
                length += read;
            }
            if (stopping) return false;
            int level = gain;
            if (level != 10000)
            {
                for (int index = 0; index < length; index += 2)
                {
                    int sample = (short)(pcm[index] | (pcm[index + 1] << 8));
                    sample = sample * level / 10000;
                    pcm[index] = (byte)sample;
                    pcm[index + 1] = (byte)(sample >> 8);
                }
            }
            Marshal.Copy(pcm, 0, block.Data, length);
            Check(waveOutWrite(output, block.Header, HeaderBytes));
            block.Queued = true;
            state = "playing";
            return true;
        }

        private void Run()
        {
            var blocks = new[] { new Block(), new Block(), new Block(), new Block() };
            try
            {
                OpenAudio();
                foreach (Block block in blocks) Prepare(block);
                Stream stream = decoder.StandardOutput.BaseStream;
                int cursor = 0;
                while (Fill(stream, blocks[cursor])) cursor = (cursor + 1) % blocks.Length;
            }
            catch (Exception problem)
            {
                if (!stopping) { Error = problem.Message; state = "error"; }
            }
            finally
            {
                lock (audioGate)
                {
                    if (output != IntPtr.Zero) waveOutReset(output);
                    foreach (Block block in blocks)
                    {
                        if (block.Prepared) waveOutUnprepareHeader(output, block.Header, HeaderBytes);
                        if (block.Header != IntPtr.Zero) Marshal.FreeHGlobal(block.Header);
                        if (block.Data != IntPtr.Zero) Marshal.FreeHGlobal(block.Data);
                    }
                    if (output != IntPtr.Zero) { waveOutClose(output); output = IntPtr.Zero; }
                }
                CloseDecoder();
            }
        }

        private void CloseDecoder()
        {
            lock (decoder)
            {
                try { if (!decoder.HasExited) decoder.Kill(); }
                catch (InvalidOperationException) { }
                catch (System.ComponentModel.Win32Exception) { }
            }
        }

        public void Dispose()
        {
            if (stopping) return;
            stopping = true;
            CloseDecoder();
            if (worker.Join(1500)) decoder.Dispose();
        }
    }
}
'@
}

function Initialize-AuxNative {
    if ('GoF2Re.Audio.NativePlayer' -as [type]) { return }
    Add-Type -AssemblyName WindowsBase, PresentationCore
    $references = [AppDomain]::CurrentDomain.GetAssemblies() |
        Where-Object { $_.GetName().Name -in 'WindowsBase', 'PresentationCore' } |
        ForEach-Object { $_.Location }
    Add-Type -ReferencedAssemblies $references -ErrorAction Stop -TypeDefinition @'
using System;
using System.Windows.Media;
using System.Windows.Threading;

namespace GoF2Re.Audio
{
    public sealed class NativePlayer : IDisposable
    {
        private readonly MediaPlayer player = new MediaPlayer();
        private bool paused;
        public string State { get; private set; }
        public string Error { get; private set; }

        public NativePlayer(string path, double volume)
        {
            State = "loading";
            player.MediaOpened += OnOpened;
            player.MediaEnded += OnEnded;
            player.MediaFailed += OnFailed;
            SetVolume(volume);
            try { player.Open(new Uri(path, UriKind.Absolute)); }
            catch { player.Close(); throw; }
        }

        private void OnOpened(object sender, EventArgs args)
        {
            if (!player.HasAudio)
            {
                State = "error";
                Error = "Windows did not find a compatible audio stream";
                return;
            }
            State = "playing";
            if (!paused) player.Play();
        }

        private void OnEnded(object sender, EventArgs args)
        {
            player.Position = TimeSpan.Zero;
            if (!paused) player.Play();
        }

        private void OnFailed(object sender, ExceptionEventArgs args)
        {
            Error = args.ErrorException.Message;
            State = "error";
        }

        public void SetVolume(double volume) { player.Volume = Math.Max(0, Math.Min(1, volume)); }

        public void SetPaused(bool value)
        {
            if (paused == value) return;
            paused = value;
            if (State != "playing") return;
            if (value) player.Pause();
            else player.Play();
        }

        public static void Pump()
        {
            var frame = new DispatcherFrame();
            Dispatcher.CurrentDispatcher.BeginInvoke(DispatcherPriority.Background, new Action(() => frame.Continue = false));
            Dispatcher.PushFrame(frame);
        }

        public void Dispose()
        {
            player.MediaOpened -= OnOpened;
            player.MediaEnded -= OnEnded;
            player.MediaFailed -= OnFailed;
            player.Close();
        }
    }
}
'@
}

function Stop-AuxTrack {
    if ($script:auxPlayer) { $script:auxPlayer.Dispose() }
    $script:auxPlayer = $null
    $script:auxState = 'idle'
    $script:auxNative = $false
}

function Start-AuxTrack([string]$Path, [double]$Volume) {
    Stop-AuxTrack
    try {
        if (-not [IO.File]::Exists($Path) -or [IO.Path]::GetExtension($Path) -notin '.ogg', '.mp3', '.wav') {
            throw 'The external track is missing or not an OGG, MP3, or WAV file.'
        }
        $ffmpeg = Get-Command ffmpeg.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($ffmpeg) {
            Initialize-AuxDecoder
            $script:auxPlayer = [GoF2Re.Audio.PcmPlayer]::new($ffmpeg.Source, $Path, $Volume)
        }
        else {
            Initialize-AuxNative
            $script:auxNative = $true
            $script:auxPlayer = [GoF2Re.Audio.NativePlayer]::new($Path, $Volume)
        }
    }
    catch {
        $script:auxState = 'error'
        Write-Warning ("Could not open external music. {0}" -f $_.Exception.Message)
    }
}

function Set-AuxTrackPaused([bool]$Paused) {
    if ($script:auxPlayer) { $script:auxPlayer.SetPaused($Paused) }
}

function Set-AuxTrackVolume([double]$Volume) {
    if ($script:auxPlayer) { $script:auxPlayer.SetVolume($Volume) }
}

function Get-AuxTrackState {
    if ($script:auxPlayer) { return $script:auxPlayer.State }
    return $script:auxState
}

function Pump-AuxTrack {
    if ($script:auxNative -and $script:auxPlayer) { [GoF2Re.Audio.NativePlayer]::Pump() }
    if ($script:auxPlayer -and $script:auxPlayer.State -eq 'error') {
        Write-Warning ("Could not play external music. {0}" -f $script:auxPlayer.Error)
        Stop-AuxTrack
        $script:auxState = 'error'
    }
}
