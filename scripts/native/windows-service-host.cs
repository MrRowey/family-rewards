// First-party SCM adapter. Compile using the installed .NET Framework;
// no third-party wrapper or bundled Microsoft runtime is required.
using System;
using System.Diagnostics;
using System.IO;
using System.ServiceProcess;
using System.Threading;

namespace Lhv.Native {
    sealed class ServiceHost : ServiceBase {
        readonly string data, appPort, dbPort, bundle;
        readonly object gate = new object();
        readonly object logGate = new object();
        EventWaitHandle stop;
        Process worker;
        bool stopping;
        readonly string logPath;

        ServiceHost(string[] args) {
            ServiceName = args[0];
            data = Path.GetFullPath(args[1]);
            appPort = args[2];
            dbPort = args[3];
            bundle = AppDomain.CurrentDomain.BaseDirectory;
            logPath = Path.Combine(Path.GetDirectoryName(data), "service.log");
            CanStop = true;
            CanShutdown = true;
            AutoLog = false;
        }

        static string Quote(string value) {
            if (value.IndexOf('"') >= 0 || value.EndsWith("\\"))
                throw new ArgumentException("Unsupported command argument");
            return "\"" + value + "\"";
        }

        void Log(string message) {
            lock (logGate) {
                try {
                    // Bound logs; no credentials are passed as arguments.
                    if (File.Exists(logPath) && new FileInfo(logPath).Length > 5 * 1024 * 1024) {
                        string previous = logPath + ".previous";
                        if (File.Exists(previous)) File.Delete(previous);
                        File.Move(logPath, previous);
                    }
                    File.AppendAllText(logPath, DateTime.UtcNow.ToString("o") + " " + message + Environment.NewLine);
                } catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }

        protected override void OnStart(string[] ignored) {
            string eventName = "Local\\LhvStop-" + Guid.NewGuid().ToString("N");
            stop = new EventWaitHandle(false, EventResetMode.ManualReset, eventName);
            string shell = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell\\v1.0\\powershell.exe");
            var info = new ProcessStartInfo(shell);
            info.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File " +
                Quote(Path.Combine(bundle, "run.ps1")) + " -DataDirectory " + Quote(data) +
                " -AppPort " + appPort + " -DbPort " + dbPort +
                " -AcknowledgeUnsigned -ServiceStopEvent " + Quote(eventName) +
                " -ServiceHostPid " + Process.GetCurrentProcess().Id +
                " -ServiceHostStartTicks " + Process.GetCurrentProcess().StartTime.ToUniversalTime().Ticks;
            info.WorkingDirectory = bundle;
            info.UseShellExecute = false;
            info.CreateNoWindow = true;
            info.RedirectStandardOutput = true;
            info.RedirectStandardError = true;
            worker = new Process();
            worker.StartInfo = info;
            worker.OutputDataReceived += delegate(object sender, DataReceivedEventArgs e) {
                if (e.Data != null) Log(e.Data);
            };
            worker.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs e) {
                if (e.Data != null) Log(e.Data);
            };
            if (!worker.Start()) throw new InvalidOperationException("Launcher did not start");
            worker.BeginOutputReadLine();
            worker.BeginErrorReadLine();
            Log("Launcher started; HTTP health determines readiness.");
            var monitor = new Thread(MonitorWorker);
            monitor.IsBackground = true;
            monitor.Start();
        }

        void MonitorWorker() {
            worker.WaitForExit();
            lock (gate) {
                if (stopping) return;
                Log("Unexpected launcher exit: " + worker.ExitCode + "; requesting SCM recovery.");
                Environment.Exit(1);
            }
        }

        void StopWorker(bool reportProgress) {
            lock (gate) {
                if (stopping) return;
                stopping = true;
            }
            if (stop != null) stop.Set();
            if (worker != null) {
                for (int i = 0; i < 24; i++) {
                    if (reportProgress) RequestAdditionalTime(10000);
                    if (worker.WaitForExit(5000)) {
                        if (worker.ExitCode != 0) {
                            Log("Launcher shutdown reported failure: " + worker.ExitCode);
                            ExitCode = 1;
                        }
                        worker.WaitForExit(); // Drain redirected streams.
                        worker.Dispose();
                        worker = null;
                        if (stop != null) stop.Dispose();
                        Log("Launcher stopped.");
                        return;
                    }
                }
                // Never terminate a discovered PostgreSQL PID. Leave the
                // verified recovery mechanism to the next startup.
                Log("Launcher stop timed out; terminating only our launcher.");
                worker.Kill();
                worker.WaitForExit(10000);
                ExitCode = 1;
            }
            if (stop != null) stop.Dispose();
        }

        protected override void OnStop() { StopWorker(true); }
        protected override void OnShutdown() { StopWorker(false); }

        static int Main(string[] args) {
            int a, d;
            if (args.Length != 4 ||
                !System.Text.RegularExpressions.Regex.IsMatch(args[0], "^LhvNative(?:CI[0-9]+)?$") ||
                !Int32.TryParse(args[2], out a) || !Int32.TryParse(args[3], out d) ||
                a < 1024 || a > 65535 || d < 1024 || d > 65535 || a == d)
                return 2;
            ServiceBase.Run(new ServiceHost(args));
            return 0;
        }
    }
}
