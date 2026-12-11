using System;
using System.Drawing;
using System.Diagnostics;
using System.ComponentModel;
using System.Threading.Tasks;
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
#if INTEGRATED
            if (args.Length == 1 && args[0] == "--install-unsigned")
                return InstallBuild.CiFixture ? NativeInstall.Execute(args) : ElevatedProgress.Run(args);
            if (args.Length == 1 && NativeInstall.IsMaintenanceCommand(args[0]))
                return NativeInstall.Execute(args);
            if (args.Length == 1 && args[0] == "--integration-test")
                return IntegrationTest();
#endif
            if (args.Length != 0) return 2;
#if INTEGRATED
            using (var form = new SetupForm(Prerequisites.Read, Elevation.Install)) Application.Run(form);
#else
            using (var form = new SetupForm()) Application.Run(form);
#endif
            return 0;
        }

#if INTEGRATED
        private static int IntegrationTest()
        {
            var ok = new CheckResult("Synthetic", true, "Ready");
            int calls = 0;
            using (var form = new SetupForm(delegate { return new[] { ok }; }, delegate { calls++; return 1223; }))
            {
                // Show the actual form so Visible reflects page state rather than a hidden ancestor.
                form.Show();
                if (form.Visible == false) return 41;
                if (!form.GraphicalContract()) return 42;
                form.Size = form.MinimumSize;
                form.PerformLayout();
                if (!form.GraphicalContract()) return 44;
                form.Advance();
                if (calls != 0 || form.CurrentPage != 0) return 20;
                form.AcceptBox.Checked = true;
                form.Advance(); form.Advance();
                if (!form.NextButton.Enabled || !form.CanInstall()) return 21;
                form.AcceptBox.Checked = false;
                if (form.CanInstall()) return 22;
                form.AcceptBox.Checked = true;
                form.InstallBusy = true;
                if (form.CanInstall()) return 23;
                form.InstallBusy = false;
                if (!form.CanInstall()) return 24;
                if (Elevation.ResultText(1223).IndexOf("cancelled", StringComparison.OrdinalIgnoreCase) < 0) return 25;
                if (Elevation.ResultText(1).IndexOf("failed", StringComparison.OrdinalIgnoreCase) < 0) return 26;
                if (calls != 0) return 27;
                if (form.CurrentPage != 2 || form.OpenButton.Visible || form.IsCompleted) return 31;
                form.CompleteInstallation(1223);
                if (form.IsCompleted || form.CurrentPage != 2 || form.OpenButton.Visible) return 32;
                form.CompleteInstallation(1);
                if (form.IsCompleted || form.CurrentPage == 3 || form.OpenButton.Visible) return 33;
                form.Advance(); // Failure returns to checks; recover to install overview before testing success.
                if (form.CurrentPage != 2) return 38;
                form.CompleteInstallation(0);
                if (!form.IsCompleted || form.CurrentPage != 3 || !form.OpenButton.Visible ||
                    !form.OpenButton.Enabled || form.BackButton.Enabled || form.NextButton.Enabled || form.CanInstall()) return 34;
                form.GoBack(); form.Advance(); form.CompleteInstallation(1223);
                if (!form.IsCompleted || form.CurrentPage != 3) return 35;
                if (!form.CompletionText.Contains("http://127.0.0.1:3301/") ||
                    !form.CompletionText.Contains("starts automatically") ||
                    !form.CompletionText.Contains("Closing this installer")) return 36;
                if (calls != 0) return 39;
                if (!form.GraphicalContract()) return 43;
                if (!form.TrySelectCompletionAddress()) return 45;
                if (form.AcceptBox.Visible || form.NextButton.Enabled || form.BackButton.Enabled ||
                    !form.OpenButton.Visible) return 40;
            }
            if (Elevation.LaunchInfo().Verb != "runas" || !Elevation.LaunchInfo().UseShellExecute ||
                Elevation.LaunchInfo().FileName != Application.ExecutablePath ||
                Elevation.LaunchInfo().Arguments != "--install-unsigned") return 28;
            for (int i=1;i<=7;i++) if (ElevatedProgress.StageText(i).Contains("unavailable")) return 29;
            if (!Elevation.ResultText(13).Contains("LHV-13") || !Elevation.ResultText(16).Contains("PostgreSQL")) return 30;
            if (ApplicationLaunch.Address != "http://127.0.0.1:3301/" ||
                ApplicationLaunch.LaunchInfo().FileName != ApplicationLaunch.Address ||
                ApplicationLaunch.LaunchInfo().Verb == "runas" ||
                !ApplicationLaunch.LaunchInfo().UseShellExecute ||
                !String.IsNullOrEmpty(ApplicationLaunch.LaunchInfo().Arguments)) return 37;
            return 0;
        }
#endif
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

#if INTEGRATED
    internal sealed class ElevatedProgress : Form
    {
        private readonly Label status;
        private readonly ProgressBar bar;
        private bool finished;
        private int result = 1;
        private ElevatedProgress(string[] args)
        {
            Text = "Little Heroes Village - Installing (administrator)";
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(620, 230);
            Font = new Font("Segoe UI", 11);
            status = new Label { Dock = DockStyle.Fill, Padding = new Padding(20), Text = "Preparing installation..." };
            bar = new ProgressBar { Dock = DockStyle.Bottom, Height = 28, Minimum = 0, Maximum = 7, Style = ProgressBarStyle.Marquee };
            Controls.Add(status); Controls.Add(bar);
            FormClosing += delegate(object sender, FormClosingEventArgs e) { if (!finished) e.Cancel = true; };
            Shown += async delegate {
                NativeInstall.Progress = delegate(int stage) {
                    BeginInvoke(new Action(delegate { status.Text = StageText(stage); bar.Style = ProgressBarStyle.Blocks; bar.Value = Math.Max(0,stage-1); }));
                };
                try { result = await Task.Run(delegate { return NativeInstall.Execute(args); }); }
                catch (Exception) { result = 1; }
                finally { NativeInstall.Progress = null; }
                finished = true;
                if (result == 0) bar.Value = 7;
                status.Text = Elevation.ResultText(result);
                Close();
            };
        }
        internal static string StageText(int stage)
        {
            switch(stage) {
                case 1: return "Checking administrator permissions, system requirements and installation lock...";
                case 2: return "Checking existing installation and network ports...";
                case 3: return "Verifying installation payload integrity...";
                case 4: return "Extracting verified application files into protected storage...";
                case 5: return "Registering the dedicated Windows background service...";
                case 6: return "Starting PostgreSQL and Little Heroes Village; waiting for application health...";
                case 7: return "Installation operations completed.";
                default: return "Installation status unavailable.";
            }
        }
        internal static int Run(string[] args)
        {
            using (var form = new ElevatedProgress(args)) { Application.Run(form); return form.result; }
        }
    }

    internal static class Elevation
    {
        internal static ProcessStartInfo LaunchInfo()
        {
            return new ProcessStartInfo(Application.ExecutablePath, "--install-unsigned") {
                UseShellExecute = true, Verb = "runas",
                WorkingDirectory = Path.GetDirectoryName(Application.ExecutablePath)
            };
        }
        internal static int Install()
        {
            try {
                using (var child = Process.Start(LaunchInfo())) {
                    if (child == null) return 1;
                    child.WaitForExit();
                    return child.ExitCode;
                }
            } catch (Win32Exception e) { return e.NativeErrorCode == 1223 ? 1223 : 1; }
            catch (Exception) { return 1; }
        }
        internal static string ResultText(int code)
        {
            if (code == 1223) return "Administrator approval cancelled. No installation was started.";
            if (code == 0) return "Installation completed and application health verified.";
            if (code >= 11 && code <= 17) return "Installation failed (LHV-" + code + "). " + ElevatedProgress.StageText(code-10) + " Existing or partial data is retained. Administrator diagnostics: Program Files\\LhvNative-installer-logs.";
            return "Installation failed or could not be started. Existing or partial data is retained; check the service diagnostics before retrying.";
        }
    }
#endif
#if INTEGRATED
    internal static class ApplicationLaunch
    {
        internal const string Address = "http://127.0.0.1:3301/";
        // Invoked only by the original non-elevated setup process, never by the
        // administrator backend. The fixed URL is not user-controlled.
        internal static ProcessStartInfo LaunchInfo()
        {
            return new ProcessStartInfo(Address) { UseShellExecute = true };
        }
        internal static bool Open()
        {
            try {
                using (var identity = WindowsIdentity.GetCurrent())
                    if (new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator)) return false;
                using (var browser = Process.Start(LaunchInfo())) { return true; }
            }
            catch (Exception) { return false; }
        }
    }
#endif
    internal sealed class SetupForm : Form
    {
        internal int CurrentPage { get; private set; }
        internal readonly CheckBox AcceptBox;
        internal readonly Button BackButton;
        internal readonly Button NextButton;
        internal readonly Button OpenButton;
        internal bool IsCompleted { get { return installed; } }
        internal string CompletionText { get { return body.Text; } }
        private readonly Label heading;
        private readonly TextBox body;

        private readonly Func<CheckResult[]> probe;
        private readonly Button refresh;
        private readonly Func<int> install;
        internal bool InstallBusy;
        private bool installed;
        private readonly Label notice;
        private readonly Button closeButton;
        private readonly TableLayoutPanel layout;
        private CheckResult[] checks = new CheckResult[0];
        internal SetupForm() : this(Prerequisites.Read) { }
        internal SetupForm(Func<CheckResult[]> probe) : this(probe, null) { }
        internal SetupForm(Func<CheckResult[]> probe, Func<int> install)
        {
            this.probe = probe;
            this.install = install;
            Text = "Little Heroes Village Setup - internal candidate";
            StartPosition = FormStartPosition.CenterScreen;
            ClientSize = new Size(780, 560);
            MinimumSize = new Size(720, 520);
            AutoScaleMode = AutoScaleMode.Font;
            Font = new Font("Segoe UI", 10);
            layout = new TableLayoutPanel { Dock = DockStyle.Fill,
                Padding = new Padding(24), ColumnCount = 1, RowCount = 6 };
            layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
            heading = new Label { AutoSize = true, Font = new Font(Font.FontFamily, 20, FontStyle.Bold),
                ForeColor = SystemColors.WindowText, Margin = new Padding(0, 0, 0, 18),
                AccessibleName = "Setup stage", AccessibleRole = AccessibleRole.StaticText };
            body = new TextBox { Dock = DockStyle.Fill, Multiline = true, ReadOnly = true,
                WordWrap = true, ScrollBars = ScrollBars.Vertical, BorderStyle = BorderStyle.None,
                BackColor = SystemColors.Window, ForeColor = SystemColors.WindowText,
                AccessibleName = "Setup instructions", TabIndex = 0 };
            AcceptBox = new CheckBox { AutoSize = true, Text = install == null ? "I understand this unsigned preview does not install anything." : "I trust the source of this unsigned internal candidate and approve a fresh installation." };
            AcceptBox.AccessibleName = "Installation acknowledgement";
            AcceptBox.TabIndex = 1;
            AcceptBox.CheckedChanged += delegate { RenderPage(); };
            refresh = new Button { Text = "&Recheck system", AutoSize = true, TabIndex = 2 };
            refresh.Click += delegate { RunChecks(); RenderPage(); };
            notice = new Label { AutoSize = true, Text = install == null ? "Development preview - installation is not enabled." : "Unsigned internal candidate - not approved for public distribution." };
            var buttons = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, FlowDirection = FlowDirection.RightToLeft };
            closeButton = new Button { Text = "&Close", AutoSize = true, TabIndex = 3 };
            closeButton.Click += delegate { Close(); };
            OpenButton = new Button { Text = "Open Little Heroes Village", AutoSize = true, Visible = false };
            OpenButton.Click += delegate {
#if INTEGRATED
                if (installed && !ApplicationLaunch.Open())
                    MessageBox.Show(this, "Could not open your browser automatically. Open " + ApplicationLaunch.Address + " manually.", "Little Heroes Village", MessageBoxButtons.OK, MessageBoxIcon.Information);
#endif
            };
            NextButton = new Button { Text = "Next", AutoSize = true, TabIndex = 1 };
            BackButton = new Button { Text = "&Back", AutoSize = true, TabIndex = 0 };
            OpenButton.TabIndex = 2;
            buttons.TabIndex = 3;
            NextButton.Click += delegate { Advance(); };
            BackButton.Click += delegate { GoBack(); };
            buttons.Controls.Add(closeButton);
            buttons.Controls.Add(OpenButton);
            buttons.Controls.Add(NextButton);
            buttons.Controls.Add(BackButton);
            layout.Controls.Add(heading, 0, 0);
            layout.Controls.Add(body, 0, 1);
            layout.Controls.Add(AcceptBox, 0, 2);
            layout.Controls.Add(refresh, 0, 3);
            layout.Controls.Add(notice, 0, 4);
            layout.Controls.Add(buttons, 0, 5);
            Controls.Add(layout);
            FormClosing += delegate(object sender, FormClosingEventArgs e) { if (InstallBusy) e.Cancel = true; };
            CancelButton = closeButton;
            layout.SizeChanged += delegate { UpdateTextWidth(); };
            UpdateTextWidth();
            AcceptButton = NextButton;
            RenderPage();
        }

        private void UpdateTextWidth()
        {
            int width = Math.Max(100, layout.ClientSize.Width - layout.Padding.Horizontal - 12);
            heading.MaximumSize = new Size(width, 0);
            AcceptBox.MaximumSize = new Size(width, 0);
            notice.MaximumSize = new Size(width, 0);
        }

        internal bool GraphicalContract()
        {
            return body.Multiline && body.ReadOnly && body.WordWrap && body.ScrollBars == ScrollBars.Vertical &&
                body.TabStop && body.AccessibleName == "Setup instructions" &&
                AcceptBox.AccessibleName == "Installation acknowledgement" &&
                closeButton.Enabled == !InstallBusy &&
                (installed ? AcceptButton == OpenButton : AcceptButton == NextButton) &&
                body.Width > 0 && body.Height > 0 && closeButton.Width > 0 && closeButton.Height > 0;
        }

        internal bool TrySelectCompletionAddress()
        {
            if (!installed) return false;
            const string address = "http://127.0.0.1:3301/";
            int index = body.Text.IndexOf(address, StringComparison.Ordinal);
            if (index < 0) return false;
            body.Select(index, address.Length);
            return body.SelectedText == address;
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

        internal bool CanInstall()
        {
            return install != null && CurrentPage == 2 && AcceptBox.Checked && Ready() && !InstallBusy && !installed;
        }
        private async void BeginInstallation()
        {
            if (!CanInstall()) return;
            RunChecks();
            if (!CanInstall()) { CurrentPage = 1; RenderPage(); return; }
            InstallBusy = true;
            RenderPage();
            notice.Text = "Administrator approval may be required. Follow progress in the elevated installation window.";
            int code;
            try { code = await Task.Run(install); }
            catch (Exception) { code = 1; }
            InstallBusy = false;
            CompleteInstallation(code);
        }
        internal void CompleteInstallation(int code)
        {
            if (installed) return; // A successful installation is terminal.
            if (code == 0)
            {
                installed = true;
                CurrentPage = 3;
            }
            else if (code != 1223)
            {
                CurrentPage = 1;
                RunChecks();
            }
            RenderPage();
#if INTEGRATED
            notice.Text = Elevation.ResultText(code);
#endif
        }
        internal void Advance()
        {
            if (InstallBusy || installed) return;
            if (CurrentPage == 2) { BeginInstallation(); return; }
            if (CurrentPage == 0 && AcceptBox.Checked) { CurrentPage = 1; RunChecks(); }
            else if (CurrentPage == 1 && Ready()) CurrentPage = 2;
            RenderPage();
        }

        internal void GoBack()
        {
            if (!InstallBusy && !installed && CurrentPage > 0) CurrentPage--;
            RenderPage();
        }

        private void RenderPage()
        {
            heading.Text = installed ? "Installation complete - Little Heroes Village" :
                CurrentPage == 0 ? "1 of 3 - Welcome to Little Heroes Village" :
                CurrentPage == 1 ? "2 of 3 - System checks" : "3 of 3 - Installation overview";
            if (installed)
                body.Text = "Little Heroes Village is installed and the Windows background service is registered. The application passed its local health check.\r\n\r\nThe service starts automatically with Windows, including before you sign in. Closing this installer does not stop Little Heroes Village.\r\n\r\nOpen http://127.0.0.1:3301/ to use your family dashboard. If your browser cannot be opened here, copy that address into any browser on this computer. Fresh families complete setup in the existing web onboarding wizard.";
            else if (CurrentPage == 0)
                body.Text = "A local home for family chores, rewards and little achievements.\r\n\r\nThis unsigned internal candidate requires trusted source verification. No Docker Desktop is required.";
            else if (CurrentPage == 1)
            {
                var lines = new List<string>();
                foreach (var check in checks) lines.Add((check.Ready ? "OK: " : "BLOCKED: ") + check.Name + " - " + check.Detail);
                body.Text = String.Join("\r\n\r\n", lines.ToArray());
            }
            else body.Text = "Fresh installation: local application on port 3301 and private PostgreSQL on port 55432.\r\n\r\nSystem checks are snapshots and will be repeated by the elevated backend." + (install == null ? " Installation is not enabled." : " Windows will request administrator approval.");
            AcceptBox.Visible = CurrentPage == 0;
            refresh.Visible = CurrentPage == 1 && !installed;
            refresh.Enabled = !InstallBusy;
            closeButton.Enabled = !InstallBusy;
            AcceptButton = installed ? OpenButton : NextButton;
            OpenButton.Visible = installed;
            OpenButton.Enabled = installed && !InstallBusy;
            BackButton.Enabled = CurrentPage > 0 && !InstallBusy && !installed;
            NextButton.Enabled = !InstallBusy && !installed && ((CurrentPage == 0 && AcceptBox.Checked) || (CurrentPage == 1 && Ready()) || CanInstall());
            NextButton.Text = installed ? "Installed" : CurrentPage == 2 ? (install == null ? "Install (unavailable)" : "&Install") : "&Next";
            body.SelectionStart = 0;
            body.SelectionLength = 0;
            if (body.IsHandleCreated) body.ScrollToCaret();
        }
    }
}
