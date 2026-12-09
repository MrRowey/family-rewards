using System;
using System.Drawing;
using System.IO;
using System.Net.NetworkInformation;
using System.Security.Principal;
using System.ServiceProcess;
using System.Collections.Generic;
using Microsoft.Win32;
using System.Windows.Forms;

namespace LittleHeroesVillage.Setup
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            if (args.Length == 1 && args[0] == "--self-test")
                return SelfTest();
            if (args.Length != 0) return 2;
            using (var form = new SetupForm()) Application.Run(form);
            return 0;
        }

        private static int SelfTest()
        {
            var healthy = new CheckResult("Synthetic prerequisite", true, "Ready");
            var blocked = new CheckResult("Synthetic prerequisite", false, "Blocked");
            using (var form = new SetupForm(delegate { return new[] { healthy }; }))
            {
                if (form.CurrentPage != 0 || form.BackButton.Enabled ||
                    form.NextButton.Enabled || form.AcceptBox.Checked) return 10;
                form.AcceptBox.Checked = true;
                form.Advance();
                if (form.CurrentPage != 1 || !form.BackButton.Enabled || !form.NextButton.Enabled) return 11;
                form.Advance();
                if (form.CurrentPage != 2 || form.NextButton.Enabled) return 12;
                form.GoBack();
                form.GoBack();
                form.AcceptBox.Checked = false;
                if (form.CurrentPage != 0 || form.NextButton.Enabled) return 13;
            }
            using (var form = new SetupForm(delegate { return new[] { blocked }; }))
            {
                form.AcceptBox.Checked = true;
                form.Advance();
                form.Advance();
                if (form.CurrentPage != 1 || form.NextButton.Enabled) return 14;
            }
            using (var form = new SetupForm(delegate { throw new IOException("synthetic"); }))
            {
                form.AcceptBox.Checked = true;
                form.Advance();
                if (form.NextButton.Enabled) return 15;
            }
            if (!Prerequisites.SupportedWindows("WinNT", 10, 0, 22000, 1, "AMD64") ||
                Prerequisites.SupportedWindows("WinNT", 10, 0, 19045, 1, "AMD64") ||
                Prerequisites.SupportedWindows("WinNT", 10, 0, 26100, 3, "AMD64") ||
                Prerequisites.SupportedWindows("WinNT", 10, 0, 26100, 1, "ARM64")) return 16;
            var actual = Prerequisites.Read();
            if (actual.Length != 7) return 17;
            return 0;
        }
    }

    internal sealed class CheckResult
    {
        internal readonly string Name, Detail;
        internal readonly bool Ready;
        internal CheckResult(string name, bool ready, string detail)
        { Name = name; Ready = ready; Detail = detail; }
    }

    internal static class Prerequisites
    {
        internal static bool SupportedWindows(string platform, int major, int minor, int build, int productType, string arch)
        {
            return platform == "WinNT" && major == 10 && minor == 0 && build >= 22000 &&
                productType == 1 && String.Equals(arch, "AMD64", StringComparison.OrdinalIgnoreCase);
        }

        private static CheckResult Check(string name, Func<CheckResult> probe)
        {
            try { return probe(); }
            catch (Exception) { return new CheckResult(name, false, "Could not verify safely. Contact your administrator."); }
        }

        private static bool Missing(string path)
        {
            try { File.GetAttributes(path); return false; }
            catch (FileNotFoundException) { return true; }
            catch (DirectoryNotFoundException) { return true; }
        }

        private static bool PlainDirectory(string path)
        {
            if (!Path.IsPathRooted(path) || path.StartsWith(@"\\", StringComparison.Ordinal)) return false;
            var info = new DirectoryInfo(path);
            while (info != null)
            {
                var attributes = File.GetAttributes(info.FullName);
                if ((attributes & FileAttributes.ReparsePoint) != 0 ||
                    (attributes & FileAttributes.Directory) == 0) return false;
                info = info.Parent;
            }
            return true;
        }

        internal static CheckResult[] Read()
        {
            var results = new List<CheckResult>();
            string program = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            string data = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
            results.Add(Check("Windows 11 x64", delegate {
                using (var key = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
                using (var type = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\ProductOptions"))
                {
                    int build = Int32.Parse((string)key.GetValue("CurrentBuildNumber"));
                    int major = (int)key.GetValue("CurrentMajorVersionNumber");
                    int minor = (int)key.GetValue("CurrentMinorVersionNumber");
                    int product = String.Equals((string)type.GetValue("ProductType"), "WinNT", StringComparison.OrdinalIgnoreCase) ? 1 : 3;
                    bool ok = Environment.Is64BitOperatingSystem && SupportedWindows("WinNT", major, minor, build, product, Environment.GetEnvironmentVariable("PROCESSOR_ARCHITECTURE"));
                    return new CheckResult("Windows 11 x64", ok, ok ? "Supported workstation" : "Windows 11 x64 required; Server and ARM64 are not supported.");
                }
            }));
            results.Add(Check("Installation paths", delegate {
                bool ok = PlainDirectory(program) && PlainDirectory(data);
                return new CheckResult("Installation paths", ok, ok ? "Local directories verified" : "Unsafe or unavailable installation directory.");
            }));
            results.Add(Check("Available storage", delegate {
                var p = new DriveInfo(Path.GetPathRoot(program));
                var q = new DriveInfo(Path.GetPathRoot(data));
                long gib = 1024L * 1024 * 1024;
                bool same = String.Equals(p.Name, q.Name, StringComparison.OrdinalIgnoreCase);
                bool ok = p.AvailableFreeSpace >= (same ? 5 : 3) * gib && q.AvailableFreeSpace >= 2 * gib;
                return new CheckResult("Available storage", ok, ok ? "Preview minimum met (5 GiB total)" : "Free 5 GiB on shared drive, or 3 GiB program and 2 GiB data.");
            }));
            results.Add(Check("Existing installation", delegate {
                bool found = false;
                foreach (var svc in ServiceController.GetServices())
                    using (svc) { if (String.Equals(svc.ServiceName, "LhvNative", StringComparison.OrdinalIgnoreCase)) found = true; }
                bool ok = !found && Missing(Path.Combine(program, "LhvNative")) && Missing(Path.Combine(data, "LhvNative"));
                return new CheckResult("Existing installation", ok, ok ? "No native installation detected" : "Existing service or files detected. Upgrade is not enabled.");
            }));
            results.Add(Check("Application port 3301", delegate { return Port(3301, "Application port 3301"); }));
            results.Add(Check("Database port 55432", delegate { return Port(55432, "Database port 55432"); }));
            results.Add(Check("Administrator access", delegate {
                using (var id = WindowsIdentity.GetCurrent())
                {
                    bool admin = new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator);
                    return new CheckResult("Administrator access", true, admin ? "Already elevated" : "Not elevated; administrator approval required later.");
                }
            }));
            return results.ToArray();
        }

        private static CheckResult Port(int port, string name)
        {
            foreach (var endpoint in IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners())
                if (endpoint.Port == port) return new CheckResult(name, false, "Port already in use.");
            return new CheckResult(name, true, "No active TCP listener detected.");
        }
    }

    internal sealed class SetupForm : Form
    {
        internal int CurrentPage { get; private set; }
        internal readonly CheckBox AcceptBox;
        internal readonly Button BackButton;
        internal readonly Button NextButton;
        private readonly Label heading;
        private readonly Label body;

        private readonly Func<CheckResult[]> probe;
        private readonly Button refresh;
        private CheckResult[] checks = new CheckResult[0];
        internal SetupForm() : this(Prerequisites.Read) { }
        internal SetupForm(Func<CheckResult[]> probe)
        {
            this.probe = probe;
            Text = "Little Heroes Village Setup - development preview";
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(780, 560);
            MinimumSize = new Size(720, 520);
            AutoScaleMode = AutoScaleMode.Font;
            Font = new Font("Segoe UI", 10);
            var layout = new TableLayoutPanel { Dock = DockStyle.Fill,
                Padding = new Padding(24), ColumnCount = 1, RowCount = 6 };
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            heading = new Label { AutoSize = true, Font = new Font(Font.FontFamily, 20, FontStyle.Bold),
                ForeColor = Color.FromArgb(32, 74, 91), Margin = new Padding(0, 0, 0, 18) };
            body = new Label { Dock = DockStyle.Fill, AutoSize = false };
            AcceptBox = new CheckBox { AutoSize = true, Text = "I understand this unsigned development preview does not install anything." };
            AcceptBox.CheckedChanged += delegate { RenderPage(); };
            refresh = new Button { Text = "Recheck system", AutoSize = true };
            refresh.Click += delegate { RunChecks(); RenderPage(); };
            var notice = new Label { AutoSize = true, Text = "Development preview - installation is not enabled." };
            var buttons = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, FlowDirection = FlowDirection.RightToLeft };
            var cancel = new Button { Text = "Close", AutoSize = true, DialogResult = DialogResult.Cancel };
            NextButton = new Button { Text = "Next", AutoSize = true };
            BackButton = new Button { Text = "Back", AutoSize = true };
            NextButton.Click += delegate { Advance(); };
            BackButton.Click += delegate { GoBack(); };
            buttons.Controls.Add(cancel);
            buttons.Controls.Add(NextButton);
            buttons.Controls.Add(BackButton);
            layout.Controls.Add(heading, 0, 0);
            layout.Controls.Add(body, 0, 1);
            layout.Controls.Add(AcceptBox, 0, 2);
            layout.Controls.Add(refresh, 0, 3);
            layout.Controls.Add(notice, 0, 4);
            layout.Controls.Add(buttons, 0, 5);
            Controls.Add(layout);
            CancelButton = cancel;
            AcceptButton = NextButton;
            RenderPage();
        }

        private bool Ready()
        {
            if (checks.Length == 0) return false;
            foreach (var check in checks) if (!check.Ready) return false;
            return true;
        }

        private void RunChecks()
        {
            try { checks = probe(); }
            catch (Exception) { checks = new[] { new CheckResult("System checks", false, "Verification failed safely.") }; }
        }

        internal void Advance()
        {
            if (CurrentPage == 0 && AcceptBox.Checked) { CurrentPage = 1; RunChecks(); }
            else if (CurrentPage == 1 && Ready()) CurrentPage = 2;
            RenderPage();
        }

        internal void GoBack()
        {
            if (CurrentPage > 0) CurrentPage--;
            RenderPage();
        }

        private void RenderPage()
        {
            heading.Text = CurrentPage == 0 ? "1 of 3 - Welcome to Little Heroes Village" :
                CurrentPage == 1 ? "2 of 3 - System checks" : "3 of 3 - Installation overview";
            if (CurrentPage == 0)
                body.Text = "A local home for family chores, rewards and little achievements.\r\n\r\nThis unsigned preview makes no installation changes. No Docker Desktop is required by the planned native installer.";
            else if (CurrentPage == 1)
            {
                var lines = new List<string>();
                foreach (var check in checks) lines.Add((check.Ready ? "OK: " : "BLOCKED: ") + check.Name + " - " + check.Detail);
                body.Text = String.Join("\r\n\r\n", lines.ToArray());
            }
            else body.Text = "Planned fresh installation: local application on port 3301 and private PostgreSQL on port 55432.\r\n\r\nSystem checks are snapshots only and will be repeated by the future elevated backend. Installation is not yet enabled.";
            AcceptBox.Visible = CurrentPage == 0;
            refresh.Visible = CurrentPage == 1;
            BackButton.Enabled = CurrentPage > 0;
            NextButton.Enabled = (CurrentPage == 0 && AcceptBox.Checked) || (CurrentPage == 1 && Ready());
            NextButton.Text = CurrentPage == 2 ? "Install (unavailable)" : "Next";
        }
    }
}
