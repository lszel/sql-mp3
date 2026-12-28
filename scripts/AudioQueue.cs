using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

// Only transport PCM to the Windows sound device. PostgreSQL does all decoding.
public sealed class SqlAudioQueue : IDisposable {
    [StructLayout(LayoutKind.Sequential, Pack=2)]
    struct Format {
        public ushort tag, channels;
        public uint hz, rate;
        public ushort align, bits, extra;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Header {
        public IntPtr data;
        public uint size, recorded;
        public IntPtr user;
        public uint flags, loops;
        public IntPtr next, reserved;
    }
    [DllImport("winmm.dll")] static extern int waveOutOpen(out IntPtr h, uint id, ref Format format, IntPtr callback, IntPtr data, uint flags);
    [DllImport("winmm.dll")] static extern int waveOutPrepareHeader(IntPtr h, IntPtr p, int size);
    [DllImport("winmm.dll")] static extern int waveOutUnprepareHeader(IntPtr h, IntPtr p, int size);
    [DllImport("winmm.dll")] static extern int waveOutWrite(IntPtr h, IntPtr p, int size);
    [DllImport("winmm.dll")] static extern int waveOutPause(IntPtr h);
    [DllImport("winmm.dll")] static extern int waveOutRestart(IntPtr h);
    [DllImport("winmm.dll")] static extern int waveOutReset(IntPtr h);
    [DllImport("winmm.dll")] static extern int waveOutClose(IntPtr h);
    [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int id);
    [DllImport("kernel32.dll")] static extern bool GetConsoleMode(IntPtr h, out uint mode);
    [DllImport("kernel32.dll")] static extern bool SetConsoleMode(IntPtr h, uint mode);
    readonly Queue<IntPtr> pending = new Queue<IntPtr>();
    readonly int size = Marshal.SizeOf(typeof(Header));
    readonly int flagsOffset = Marshal.OffsetOf(typeof(Header),"flags").ToInt32();
    IntPtr device;
    volatile bool started;
    uint original;
    IntPtr console;
    public int Underruns {get; private set;}
    static void Check(int result) {
        if (result!=0) throw new InvalidOperationException("waveOut error "+result);
    }
    public SqlAudioQueue(int channels) {
        bytesPerSample=channels*2;
        Format format = new Format { tag=1, channels=(ushort)channels, hz=44100,
            align=(ushort)(2*channels), bits=16, rate=(uint)(88200*channels) };
        Check(waveOutOpen(out device,UInt32.MaxValue,ref format,IntPtr.Zero,IntPtr.Zero,0));
        try { Check(waveOutPause(device)); } catch { waveOutClose(device); throw; }
    }
    public bool EnableColour() {
        IntPtr h=GetStdHandle(-11);
        if (!GetConsoleMode(h,out original) || !SetConsoleMode(h,original|4)) return false;
        console=h;
        return true;
    }
    // TIME_SAMPLES, with driver fallbacks for TIME_MS and TIME_BYTES.
    [StructLayout(LayoutKind.Sequential,Size=12)]
    struct Position { public uint type, value; }
    [DllImport("winmm.dll")] static extern int waveOutGetPosition(IntPtr h, ref Position pos, uint size);
    readonly Queue<KeyValuePair<long,string>> video = new Queue<KeyValuePair<long,string>>();
    readonly int bytesPerSample;
    Thread renderer;
    volatile bool stopping;
    long queuedSamples;
    public int Presented {get; private set;}
    public void Picture(long sample, string text) {
        lock(video) video.Enqueue(new KeyValuePair<long,string>(sample,text));
        if (renderer==null) {
            renderer=new Thread(Render);
            renderer.IsBackground=true;
            renderer.Start();
        }
    }
    void Render() {
        bool visible=false;
        try {
            while (!stopping) {
                Thread.Sleep(15);
                if (!started) continue;
                Position pos=new Position { type=2 };
                if (waveOutGetPosition(device,ref pos,12)!=0) return;
                long now;
                switch(pos.type) {
                    case 2: now=pos.value; break;
                    case 1: now=pos.value*441L/10; break;
                    case 4: now=pos.value/bytesPerSample; break;
                    default: return;
                }
                string frame=null;
                lock(video) {
                    while (video.Count>0 && video.Peek().Key<=now) frame=video.Dequeue().Value;
                }
                // Drop late pictures instead of delaying audio to catch up.
                if (frame==null || (Interlocked.Read(ref queuedSamples)-now<11025 && !completed)) continue;
                if (!Console.IsOutputRedirected && (Console.WindowWidth<93 || Console.WindowHeight<21)) continue;
                if (!visible) {
                    if (console!=IntPtr.Zero) Console.Write("\x1b[?1049h\x1b[?25l\x1b[2J");
                    visible=true;
                }
                if (console!=IntPtr.Zero) Console.Write("\x1b[H"+frame);
                else {
                    if (!Console.IsOutputRedirected) Console.SetCursorPosition(0,0);
                    Console.Write(frame);
                }
                Presented++;
            }
        } catch (System.IO.IOException) {
            // A closed terminal must not interrupt playback.
        } catch (ArgumentOutOfRangeException) {
            // Terminal resized during repaint.
        } finally {
            if (visible && console!=IntPtr.Zero) {
                try { Console.Write("\x1b[0m\x1b[?25h\x1b[?1049l"); } catch (System.IO.IOException) {}
            }
        }
    }
    volatile bool completed;
    public void Finish() { completed=true; }
    void Release() {
        IntPtr p=pending.Peek();
        Check(waveOutUnprepareHeader(device,p,size));
        pending.Dequeue();
        Marshal.FreeHGlobal(p);
    }
    void Reap() {
        while (pending.Count>0 && (Marshal.ReadInt32(pending.Peek(),flagsOffset)&1)!=0) Release();
    }
    public int Buffered {get {Reap(); return pending.Count;}}
    public void Start() {
        if (!started && pending.Count>0) { Check(waveOutRestart(device)); started=true; }
    }
    public void Add(byte[] bytes) {
        while (Buffered>=12) Thread.Sleep(10);
        if (started && pending.Count==0) Underruns++;
        IntPtr p=Marshal.AllocHGlobal(size+bytes.Length);
        bool prepared=false;
        try {
            Header header=new Header { data=IntPtr.Add(p,size), size=(uint)bytes.Length };
            Marshal.StructureToPtr(header,p,false);
            Marshal.Copy(bytes,0,header.data,bytes.Length);
            Check(waveOutPrepareHeader(device,p,size));
            prepared=true;
            Check(waveOutWrite(device,p,size));
            pending.Enqueue(p);
            Interlocked.Add(ref queuedSamples,bytes.Length/bytesPerSample);
        } catch {
            if (prepared) waveOutUnprepareHeader(device,p,size);
            Marshal.FreeHGlobal(p);
            throw;
        }
        if (pending.Count>=3) Start();
    }
    public void Dispose() {
        if (device==IntPtr.Zero) return;
        stopping=true;
        if (renderer!=null) renderer.Join();
        if (console!=IntPtr.Zero) SetConsoleMode(console,original);
        waveOutReset(device);
        while (pending.Count>0) Release();
        waveOutClose(device);
        device=IntPtr.Zero;
    }
}

