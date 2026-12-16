// 마이크 → 변조 → 가상 마이크(와 헤드폰)로 흘려보내는 부분.
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Threading;

class Player
{
    readonly IAudioClient client; readonly IAudioRenderClient render; readonly uint size;
    readonly float[] silence = new float[960];
    public int Drops, Gaps;

    public Player(Device d)
    {
        client = Devices.Open(d, 1000000, null);
        object o; Guid g = typeof(IAudioRenderClient).GUID;
        Devices.Check(client.GetService(ref g, out o), "render"); render = (IAudioRenderClient)o;
        client.GetBufferSize(out size);
        Put(silence, 960);
        Devices.Check(client.Start(), "start");
    }

    void Put(float[] b, int n)
    {
        IntPtr p;
        if (render.GetBuffer((uint)n, out p) < 0) return;
        Marshal.Copy(b, 0, p, n);
        render.ReleaseBuffer((uint)n, 0);
    }

    // 비었으면 0.02초를 채워 끊김을 막고, 0.06초 넘게 밀리면 버려서 늦어지지 않게 한다
    public void Write(float[] b, int n)
    {
        uint pad;
        Devices.Check(client.GetCurrentPadding(out pad), Lang.S("소리 장치가 빠졌어요", "The audio device was removed"));
        if (pad == 0) { Put(silence, 960); Gaps++; }
        if (pad > 2880 || pad + n + 960 > size) { Drops++; return; }
        Put(b, n);
    }

    public void Stop() { try { client.Stop(); } catch { } }
}

public class Engine
{
    Thread thread; volatile bool run;
    public readonly Shifter Shifter;
    public volatile bool Bypass, Monitor;
    public volatile float InLevel, OutLevel;
    public volatile string Error, MicId, MicName, OutName;
    public int Drops, Gaps, Hops;
    public double MsMax, MsSum;

    public Engine(Preset p) { Shifter = new Shifter(p); }
    public bool Running { get { return run; } }

    public void Start()
    {
        if (run) return;
        Error = null; run = true;
        thread = new Thread(Loop);
        thread.IsBackground = true; thread.Priority = ThreadPriority.Highest;
        thread.SetApartmentState(ApartmentState.MTA);
        thread.Start();
    }

    public void Stop()
    {
        run = false;
        if (thread != null) thread.Join(1500);
        thread = null; InLevel = OutLevel = 0;
    }

    static float Peak(float[] b, int at, int n) { float m = 0; for (int i = 0; i < n; i++) m = Math.Max(m, Math.Abs(b[at + i])); return m; }

    void Loop()
    {
        const int H = Shifter.Hop;
        IAudioClient mic = null; Player cable = null, ear = null;
        try
        {
            Device md = Devices.Mic();
            if (md == null) throw new Exception(Lang.S("마이크를 못 찾았어요", "No microphone found"));
            MicId = md.Id; MicName = md.Name;
            Device od = Devices.VirtualIn();
            OutName = od == null ? null : od.Name;
            AutoResetEvent ready = new AutoResetEvent(false);
            mic = Devices.Open(md, 400000, ready);
            object o; Guid g = typeof(IAudioCaptureClient).GUID;
            Devices.Check(mic.GetService(ref g, out o), "capture");
            IAudioCaptureClient cap = (IAudioCaptureClient)o;
            if (od != null) cable = new Player(od);
            float[] q = new float[48000], dst = new float[H];
            int have = 0;
            Devices.Check(mic.Start(), Lang.S("마이크를 못 켰어요", "Could not start the microphone"));
            Stopwatch sw = new Stopwatch();
            while (run)
            {
                uint n;
                if (!ready.WaitOne(1000))
                {
                    Devices.Check(mic.GetCurrentPadding(out n), Lang.S("마이크가 빠졌어요", "The microphone was removed"));
                    continue;
                }
                while (cap.GetNextPacketSize(out n) >= 0 && n > 0)
                {
                    IntPtr p; uint flags; ulong t1, t2;
                    Devices.Check(cap.GetBuffer(out p, out n, out flags, out t1, out t2), Lang.S("마이크를 못 읽었어요", "Could not read the microphone"));
                    if (have + n <= q.Length)
                    {
                        if ((flags & 2) != 0) Array.Clear(q, have, (int)n); else Marshal.Copy(p, q, have, (int)n);
                        have += (int)n;
                    }
                    cap.ReleaseBuffer(n);
                }
                int used = 0;
                for (; have - used >= H; used += H)
                {
                    InLevel = Math.Max(Peak(q, used, H), InLevel * 0.9f);
                    sw.Restart();
                    Shifter.Process(q, used, dst, 0);
                    double ms = sw.Elapsed.TotalMilliseconds;
                    Hops++; MsSum += ms; if (Hops > 50) MsMax = Math.Max(MsMax, ms);
                    if (Bypass) Array.Copy(q, used, dst, 0, H);
                    OutLevel = Math.Max(Peak(dst, 0, H), OutLevel * 0.9f);
                    if (cable != null) { cable.Write(dst, H); Drops = cable.Drops; Gaps = cable.Gaps; }
                    if (Monitor)
                    {
                        if (ear == null) { Device s = Devices.Speaker(); if (s != null) ear = new Player(s); }
                        if (ear != null) ear.Write(dst, H);
                    }
                    else if (ear != null) { ear.Stop(); ear = null; }
                }
                if (used > 0) { have -= used; Array.Copy(q, used, q, 0, have); }
            }
        }
        catch (Exception e) { Error = e.Message; }
        finally
        {
            run = false;
            try { if (mic != null) mic.Stop(); } catch { }
            if (cable != null) cable.Stop();
            if (ear != null) ear.Stop();
        }
    }
}
