// 목소리 변조 — 창과 시작점. C# 5 문법이라 윈도에 들어 있는 csc.exe 로 바로 만들 수 있다.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("목소리 변조")]
[assembly: AssemblyProduct("VoiceMask")]
[assembly: AssemblyCompany("Minus Beta Studio")]
[assembly: AssemblyCopyright("MIT License, Kang Daejong")]
[assembly: AssemblyVersion("1.0.2.0")]
[assembly: AssemblyFileVersion("1.0.2.0")]

public static class Lang
{
    static readonly bool Korean = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "ko";
    public static string S(string ko, string en) { return Korean ? ko : en; }
}

public class MainForm : Form
{
    const string CableUrl = "https://vb-audio.com/Cable/";
    public static readonly Preset[] Presets =
    {
        new Preset(Lang.S("낮은 목소리", "Low voice"), 0.61, 0.69),
        new Preset(Lang.S("높은 목소리", "High voice"), 1.85, 1.62),
    };
    public static readonly string Title = Lang.S("목소리 변조", "Voice Mask");
    static readonly string SavePath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "VoiceMask", "last.txt");

    readonly Engine engine;
    readonly Button[] buttons = new Button[3];
    readonly ProgressBar micBar = new ProgressBar(), outBar = new ProgressBar();
    readonly Label status = new Label();
    readonly LinkLabel hint = new LinkLabel();
    readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
    string hintUrl; int tick = 0, picked = 0;

    public MainForm()
    {
        Text = Title;
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        Font = new Font("Malgun Gothic", 11);
        AutoScaleMode = AutoScaleMode.None;
        ClientSize = new Size(420, 336);
        FormBorderStyle = FormBorderStyle.FixedSingle; MaximizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;

        string[] names = { Presets[0].Name, Presets[1].Name, Lang.S("원래 목소리", "My voice") };
        for (int i = 0; i < 3; i++)
        {
            int k = i;
            Button b = buttons[i] = new Button();
            b.Text = names[i]; b.SetBounds(15 + i * 132, 15, 126, 56); b.FlatStyle = FlatStyle.Flat;
            b.Click += delegate { Pick(k); };
            Controls.Add(b);
        }
        CheckBox ear = new CheckBox();
        ear.Text = Lang.S("내 귀로 들어 보기 (헤드폰으로)", "Listen to myself (use headphones)");
        ear.SetBounds(18, 84, 390, 28);
        ear.CheckedChanged += delegate { engine.Monitor = ear.Checked; };
        Controls.Add(ear);
        AddBar(Lang.S("마이크", "Mic"), micBar, 124);
        AddBar(Lang.S("변조 뒤", "Output"), outBar, 150);
        // 마이크 이름이 길면 셋째·넷째 줄까지 간다. 그보다 길면 끝을 …로 줄인다.
        status.SetBounds(15, 186, 395, 84); status.AutoEllipsis = true; Controls.Add(status);
        hint.SetBounds(15, 274, 395, 56); Controls.Add(hint);
        hint.LinkClicked += delegate { if (hintUrl != null) try { Process.Start(hintUrl); } catch { } };

        try { picked = int.Parse(File.ReadAllText(SavePath)); } catch { }
        if (picked < 0 || picked > 2) picked = 0;
        engine = new Engine(Presets[picked > 1 ? 0 : picked]);
        Pick(picked);
        engine.Start();
        timer.Interval = 80; timer.Tick += delegate { Refresh_(); }; timer.Start();
    }

    void AddBar(string name, ProgressBar bar, int y)
    {
        Label l = new Label(); l.Text = name; l.SetBounds(15, y, 80, 24); Controls.Add(l);
        bar.SetBounds(100, y + 2, 300, 16); Controls.Add(bar);
    }

    void Pick(int k)
    {
        picked = k; engine.Bypass = k == 2;
        if (k < 2) engine.Shifter.Preset = Presets[k];
        for (int i = 0; i < 3; i++)
        {
            buttons[i].BackColor = i == k ? Color.FromArgb(49, 130, 246) : Color.White;
            buttons[i].ForeColor = i == k ? Color.White : Color.Black;
        }
        try { Directory.CreateDirectory(Path.GetDirectoryName(SavePath)); File.WriteAllText(SavePath, k.ToString()); } catch { }
    }

    void Hint(string text, string link, string url)
    {
        hintUrl = url;
        string full = link == null ? text : text + "\n" + link;
        if (hint.Text == full) return;
        hint.Text = full;
        hint.LinkArea = link == null ? new LinkArea(0, 0) : new LinkArea(text.Length + 1, link.Length);
    }

    void Refresh_()
    {
        micBar.Value = (int)Math.Min(100, engine.InLevel * 140);
        outBar.Value = (int)Math.Min(100, engine.OutLevel * 110);
        if (engine.Error != null) status.Text = engine.Error + "\n" + Lang.S("다시 연결하는 중이에요", "Reconnecting…");
        else if (engine.OutName == null) status.Text = Lang.S("가상 마이크(VB-CABLE)가 아직 없어요.\n지금은 들어 보기만 돼요.", "No virtual microphone (VB-CABLE) yet.\nYou can only listen for now.");
        else status.Text = Lang.S("켜져 있어요\n", "On\n") + engine.MicName + " → " + engine.OutName;

        if (tick++ % 25 != 0) return; // 아래는 2초에 한 번
        if (engine.Error == null && engine.OutName == null)
            Hint(Lang.S("상대에게 들려주려면 가상 마이크가 필요해요.", "Others can hear you only through a virtual microphone."), Lang.S("VB-CABLE 공식 사이트에서 받기", "Get VB-CABLE from its official site"), CableUrl);
        else if (Devices.SpeakerHijacked())
            Hint(Lang.S("윈도 소리가 가상 마이크로 나가고 있어요.", "Windows is playing sound into the virtual microphone."), Lang.S("소리 설정에서 스피커로 되돌리기", "Open sound settings and pick your speakers"), "ms-settings:sound");
        else Hint(Lang.S("쓸 앱의 마이크를 「CABLE Output」으로 골라 주세요.\n다 쓰면 원래 마이크로 되돌려 주세요.", "Choose \"CABLE Output\" as the microphone in your app.\nSwitch it back when you are done."), null, null);

        if (!engine.Running) { engine.Start(); return; }
        Device mic = Devices.Mic(); // 마이크를 바꿔 끼웠거나 가상 마이크를 새로 깔았으면 다시 연결
        if ((mic != null && mic.Id != engine.MicId) || (engine.OutName == null && Devices.VirtualIn() != null)) { engine.Stop(); engine.Start(); }
    }

    protected override void OnFormClosing(FormClosingEventArgs e) { timer.Stop(); engine.Stop(); base.OnFormClosing(e); }
}

static class Program
{
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string c, string t);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int n);
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);

    [STAThread]
    static int Main(string[] a)
    {
        // 시험용: --wav 넣을파일 나올파일 높낮이 굵기 (48kHz 1채널 16비트)
        if (a.Length == 5 && a[0] == "--wav")
        {
            float[] x = Wav.Read(a[1]); int n = x.Length / Shifter.Hop * Shifter.Hop; float[] y = new float[n];
            Shifter s = new Shifter(new Preset("", double.Parse(a[3], CultureInfo.InvariantCulture), double.Parse(a[4], CultureInfo.InvariantCulture)));
            for (int i = 0; i < n; i += Shifter.Hop) s.Process(x, i, y, i);
            Wav.Write(a[2], y); return 0;
        }
        // 시험용: --probe 결과파일 초 — 창 없이 마이크를 켜 보고 숫자만 적는다
        if (a.Length == 3 && a[0] == "--probe")
        {
            Engine e = new Engine(MainForm.Presets[0]); e.Start(); Thread.Sleep(int.Parse(a[2]) * 1000);
            string r = "running=" + e.Running + " error=" + e.Error + " mic=" + e.MicName + " out=" + e.OutName + " hops=" + e.Hops
                + " msAvg=" + (e.MsSum / Math.Max(1, e.Hops)).ToString("F3") + " msMax=" + e.MsMax.ToString("F2") + " drops=" + e.Drops + " gaps=" + e.Gaps;
            e.Stop(); File.WriteAllText(a[1], r); return 0;
        }
        bool first;
        using (Mutex one = new Mutex(true, "MinusBetaStudio-VoiceMask", out first))
        {
            if (!first) // 이미 켜져 있으면 그 창을 앞으로
            {
                IntPtr h = FindWindow(null, MainForm.Title);
                if (h != IntPtr.Zero) { ShowWindow(h, 9); SetForegroundWindow(h); }
                return 0;
            }
            Application.EnableVisualStyles();
            MainForm f = new MainForm();
            if (a.Length == 2 && a[0] == "--shot") // 시험용: 창 그림 저장
            {
                f.StartPosition = FormStartPosition.Manual; f.Location = new Point(-3000, -3000); f.ShowInTaskbar = false; f.Show();
                DateTime end = DateTime.Now.AddSeconds(5);
                while (DateTime.Now < end) { Application.DoEvents(); Thread.Sleep(20); }
                Bitmap b = new Bitmap(f.Width, f.Height);
                f.DrawToBitmap(b, new Rectangle(0, 0, f.Width, f.Height)); b.Save(a[1]); f.Close();
                return 0;
            }
            Application.Run(f);
        }
        return 0;
    }
}

static class Wav
{
    public static float[] Read(string path)
    {
        byte[] d = File.ReadAllBytes(path); int i = 12;
        while (BitConverter.ToInt32(d, i) != 0x61746164) i += 8 + BitConverter.ToInt32(d, i + 4);
        int n = Math.Min(BitConverter.ToInt32(d, i + 4), d.Length - i - 8) / 2;
        float[] r = new float[n];
        for (int k = 0; k < n; k++) r[k] = BitConverter.ToInt16(d, i + 8 + 2 * k) / 32768f;
        return r;
    }

    public static void Write(string path, float[] s)
    {
        using (BinaryWriter w = new BinaryWriter(File.Create(path)))
        {
            int n = s.Length;
            w.Write(Encoding.ASCII.GetBytes("RIFF")); w.Write(36 + 2 * n); w.Write(Encoding.ASCII.GetBytes("WAVEfmt "));
            w.Write(16); w.Write((short)1); w.Write((short)1); w.Write(48000); w.Write(96000); w.Write((short)2); w.Write((short)16);
            w.Write(Encoding.ASCII.GetBytes("data")); w.Write(2 * n);
            foreach (float v in s) w.Write((short)Math.Max(-32768, Math.Min(32767, v * 32767)));
        }
    }
}
