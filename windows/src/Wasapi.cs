// 윈도 소리 장치(WASAPI)를 찾고 여는 부분.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")]
class MMDeviceEnumerator { }

[ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator
{
    [PreserveSig] int EnumAudioEndpoints(int flow, int mask, out IMMDeviceCollection c);
    [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IMMDevice d);
}

[ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceCollection
{
    [PreserveSig] int GetCount(out int n);
    [PreserveSig] int Item(int i, out IMMDevice d);
}

[ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice
{
    [PreserveSig] int Activate(ref Guid iid, int ctx, IntPtr p, [MarshalAs(UnmanagedType.IUnknown)] out object o);
    [PreserveSig] int OpenPropertyStore(int mode, out IPropertyStore s);
    [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
    [PreserveSig] int GetState(out int s);
}

[StructLayout(LayoutKind.Sequential, Pack = 4)]
struct PropertyKey { public Guid Format; public int Id; }

[StructLayout(LayoutKind.Explicit, Size = 24)]
struct PropVariant { [FieldOffset(0)] public short Type; [FieldOffset(8)] public IntPtr Pointer; }

[ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPropertyStore
{
    [PreserveSig] int GetCount(out int n);
    [PreserveSig] int GetAt(int i, out PropertyKey k);
    [PreserveSig] int GetValue(ref PropertyKey k, out PropVariant v);
}

[StructLayout(LayoutKind.Sequential, Pack = 2)]
struct WaveFormat { public ushort Tag, Channels; public uint Rate, BytesPerSecond; public ushort BlockAlign, Bits, Extra; }

[ComImport, Guid("1CB9AD4C-DBFA-4C32-B178-C2F568A703B2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioClient
{
    [PreserveSig] int Initialize(int mode, uint flags, long duration, long period, ref WaveFormat f, IntPtr session);
    [PreserveSig] int GetBufferSize(out uint n);
    [PreserveSig] int GetStreamLatency(out long l);
    [PreserveSig] int GetCurrentPadding(out uint n);
    [PreserveSig] int IsFormatSupported(int mode, IntPtr f, out IntPtr c);
    [PreserveSig] int GetMixFormat(out IntPtr f);
    [PreserveSig] int GetDevicePeriod(out long a, out long b);
    [PreserveSig] int Start();
    [PreserveSig] int Stop();
    [PreserveSig] int Reset();
    [PreserveSig] int SetEventHandle(IntPtr h);
    [PreserveSig] int GetService(ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o);
}

[ComImport, Guid("C8ADBD64-E71E-48A0-A4DE-185C395CD317"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioCaptureClient
{
    [PreserveSig] int GetBuffer(out IntPtr p, out uint n, out uint flags, out ulong a, out ulong b);
    [PreserveSig] int ReleaseBuffer(uint n);
    [PreserveSig] int GetNextPacketSize(out uint n);
}

[ComImport, Guid("F294ACFC-3146-4483-A7BF-ADDCA7C260E2"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioRenderClient
{
    [PreserveSig] int GetBuffer(uint n, out IntPtr p);
    [PreserveSig] int ReleaseBuffer(uint n, uint flags);
}

public class Device { public string Id, Name; internal IMMDevice Raw; }

public static class Devices
{
    const int Playback = 0, Recording = 1;

    static IMMDeviceEnumerator Enumerator() { return (IMMDeviceEnumerator)new MMDeviceEnumerator(); }

    static Device Wrap(IMMDevice d)
    {
        Device r = new Device(); r.Raw = d;
        d.GetId(out r.Id);
        IPropertyStore s; PropVariant v; PropertyKey k = new PropertyKey();
        k.Format = new Guid("A45C254E-DF1C-4EFD-8020-67D146A850E0"); k.Id = 14; // 장치 이름
        d.OpenPropertyStore(0, out s); s.GetValue(ref k, out v);
        r.Name = Marshal.PtrToStringUni(v.Pointer) ?? "";
        return r;
    }

    static List<Device> List(int flow)
    {
        List<Device> l = new List<Device>(); IMMDeviceCollection c; int n;
        if (Enumerator().EnumAudioEndpoints(flow, 1, out c) < 0) return l;
        c.GetCount(out n);
        for (int i = 0; i < n; i++) { IMMDevice d; c.Item(i, out d); l.Add(Wrap(d)); }
        return l;
    }

    static Device Default(int flow) { IMMDevice d; return Enumerator().GetDefaultAudioEndpoint(flow, 0, out d) == 0 ? Wrap(d) : null; }

    static bool IsCable(Device d) { return d.Name.IndexOf("CABLE", StringComparison.OrdinalIgnoreCase) >= 0; }

    static Device Real(int flow)
    {
        Device d = Default(flow);
        if (d != null && !IsCable(d)) return d;
        foreach (Device q in List(flow)) if (!IsCable(q)) return q;
        return null;
    }

    static Device Named(int flow, string name)
    {
        foreach (Device q in List(flow)) if (q.Name.StartsWith(name, StringComparison.OrdinalIgnoreCase)) return q;
        return null;
    }

    public static Device Mic() { return Real(Recording); }
    public static Device Speaker() { return Real(Playback); }
    public static Device VirtualIn() { return Named(Playback, "CABLE Input"); }
    public static Device VirtualOut() { return Named(Recording, "CABLE Output"); }
    // 가상 마이크를 깔면 윈도 소리 출력이 가상 마이크로 바뀌는 일이 있다 — 그러면 스피커가 조용해진다
    public static bool SpeakerHijacked() { Device d = Default(Playback); return d != null && IsCable(d); }

    internal static void Check(int hr, string what) { if (hr < 0) throw new Exception(what + " (0x" + hr.ToString("X8") + ")"); }

    // 48kHz 1채널 float 로 연다. 장치가 다른 형식이면 윈도가 바꿔 준다(AUTOCONVERTPCM).
    internal static IAudioClient Open(Device d, long duration, EventWaitHandle ready)
    {
        object o; Guid g = typeof(IAudioClient).GUID;
        Check(d.Raw.Activate(ref g, 23, IntPtr.Zero, out o), Lang.S("장치를 못 열었어요", "Could not open the device"));
        IAudioClient c = (IAudioClient)o;
        WaveFormat f = new WaveFormat();
        f.Tag = 3; f.Channels = 1; f.Rate = 48000; f.Bits = 32; f.BlockAlign = 4; f.BytesPerSecond = 192000;
        uint flags = 0x88000000u | (ready != null ? 0x40000u : 0);
        Check(c.Initialize(0, flags, duration, 0, ref f, IntPtr.Zero), Lang.S("장치를 준비하지 못했어요: ", "Could not prepare the device: ") + d.Name);
        if (ready != null) Check(c.SetEventHandle(ready.SafeWaitHandle.DangerousGetHandle()), "event");
        return c;
    }
}
