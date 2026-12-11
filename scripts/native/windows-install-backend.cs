using System;
using System.IO;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Security.AccessControl;
using System.Security.Principal;
using System.ServiceProcess;
using System.Diagnostics;
using System.Collections.Generic;
using System.Net.NetworkInformation;
using System.Threading;
using System.Net;
using Microsoft.Win32;
using System.Runtime.InteropServices;

internal static partial class NativeInstall
{
    private static readonly SecurityIdentifier Admin = new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null);
    private static readonly SecurityIdentifier SystemSid = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);
    private static bool Elevated()
    {
        using (var id = WindowsIdentity.GetCurrent())
            return new WindowsPrincipal(id).IsInRole(WindowsBuiltInRole.Administrator);
    }
    private static bool Exists(string path)
    {
        try { File.GetAttributes(path); return true; }
        catch (FileNotFoundException) { return false; }
        catch (DirectoryNotFoundException) { return false; }
    }
    private static void PlainParents(string path)
    {
        for (var dir = new DirectoryInfo(path); dir != null; dir = dir.Parent)
            if ((File.GetAttributes(dir.FullName) & FileAttributes.ReparsePoint) != 0)
                throw new IOException("Unsafe directory");
    }
    private static void Fresh(string name, string target, string data)
    {
        if (Exists(target) || Exists(data)) throw new IOException("Existing installation or data refused");
        foreach (var service in ServiceController.GetServices())
            using (service) { if (String.Equals(service.ServiceName, name, StringComparison.OrdinalIgnoreCase)) throw new IOException("Existing service refused"); }
    }
    private static void PrivateDirectory(string path)
    {
        var acl = new DirectorySecurity();
        acl.SetAccessRuleProtection(true, false);
        acl.SetOwner(Admin);
        foreach (var sid in new[] { Admin, SystemSid })
            acl.AddAccessRule(new FileSystemAccessRule(sid, FileSystemRights.FullControl,
                InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
        Directory.CreateDirectory(path, acl);
        PlainParents(path);
        var actual = Directory.GetAccessControl(path);
        if (!actual.AreAccessRulesProtected || !actual.GetOwner(typeof(SecurityIdentifier)).Equals(Admin))
            throw new IOException("Protected staging ACL unavailable");
        foreach (FileSystemAccessRule rule in actual.GetAccessRules(true, true, typeof(SecurityIdentifier)))
            if (rule.AccessControlType != AccessControlType.Allow ||
                (!rule.IdentityReference.Equals(Admin) && !rule.IdentityReference.Equals(SystemSid)))
                throw new IOException("Unexpected staging ACL");
    }
    internal static void Extract(Stream source, string target)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        long total = 0;
        using (var archive = new ZipArchive(source, ZipArchiveMode.Read, true))
        {
            if (archive.Entries.Count > 100000) throw new IOException("Payload entry limit");
            foreach (var entry in archive.Entries)
            {
                string name = entry.FullName.Replace('\\', '/');
                bool dir = name.EndsWith("/", StringComparison.Ordinal);
                string relative = dir ? name.TrimEnd('/') : name;
                foreach (string part in relative.Split('/'))
                {
                    if (part.Length == 0 || part == "." || part == ".." || part.EndsWith(".") ||
                        part.EndsWith(" ") || part.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0)
                        throw new IOException("Unsafe payload path");
                    string stem = part.Split('.')[0].ToUpperInvariant();
                    if (stem == "CON" || stem == "PRN" || stem == "AUX" || stem == "NUL" ||
                        (stem.Length == 4 && (stem.StartsWith("COM") || stem.StartsWith("LPT")) && Char.IsDigit(stem[3])))
                        throw new IOException("Reserved payload path");
                }
                if (!seen.Add(relative)) throw new IOException("Duplicate payload path");
                string path = Path.GetFullPath(Path.Combine(target, relative.Replace('/', Path.DirectorySeparatorChar)));
                if (!path.StartsWith(target + Path.DirectorySeparatorChar, StringComparison.OrdinalIgnoreCase))
                    throw new IOException("Payload escapes staging");
                if (dir) { if (entry.Length != 0) throw new IOException("Invalid directory entry"); Directory.CreateDirectory(path); continue; }
                if (entry.Length < 0 || entry.Length > 3L * 1024 * 1024 * 1024 ||
                    (total += entry.Length) > 4L * 1024 * 1024 * 1024) throw new IOException("Payload size limit");
                Directory.CreateDirectory(Path.GetDirectoryName(path));
                using (var input = entry.Open())
                using (var output = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                {
                    byte[] buffer = new byte[65536]; long count = 0; int n;
                    while ((n = input.Read(buffer, 0, buffer.Length)) != 0)
                    {
                        count += n;
                        if (count > entry.Length) throw new IOException("Payload entry size mismatch");
                        output.Write(buffer, 0, n);
                    }
                    if (count != entry.Length) throw new IOException("Payload entry size mismatch");
                }
            }
        }
    }
    private static string Hash(Stream input)
    {
        using (var sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(input)).Replace("-", "").ToLowerInvariant();
    }
    private static void Run(string exe, string args, string cwd, int timeout)
    {
        var info = new ProcessStartInfo(exe, args) { UseShellExecute = false, WorkingDirectory = cwd };
        if (String.Equals(Path.GetFileName(exe), "powershell.exe", StringComparison.OrdinalIgnoreCase))
        {
            // A caller running PowerShell 7 may otherwise leak Core-only or
            // user-installed modules into the elevated Windows PowerShell child.
            string shellHome = Path.GetDirectoryName(exe);
            info.EnvironmentVariables["PSModulePath"] = Path.Combine(shellHome, "Modules");
            info.EnvironmentVariables["PATH"] = Environment.SystemDirectory + ";" + shellHome;
        }
        using (var proc = Process.Start(info))
        {
            if (!proc.WaitForExit(timeout)) { proc.Kill(); proc.WaitForExit(); throw new IOException("Installer subprocess timed out"); }
            if (proc.ExitCode != 0) throw new IOException("Installer subprocess failed: " + proc.ExitCode);
        }
    }
    [DllImport("kernel32.dll")]
    private static extern void GetNativeSystemInfo(out SYSTEM_INFO info);
    [StructLayout(LayoutKind.Sequential)]
    private struct SYSTEM_INFO
    {
        public ushort Architecture, Reserved;
        public uint PageSize;
        public IntPtr MinimumAddress, MaximumAddress, ActiveProcessorMask;
        public uint ProcessorCount, ProcessorType, AllocationGranularity;
        public ushort ProcessorLevel, ProcessorRevision;
    }
    private static void Revalidate(string program, string common)
    {
        SYSTEM_INFO info;
        GetNativeSystemInfo(out info);
        if (info.Architecture != 9 || !Environment.Is64BitProcess)
            throw new IOException("Native AMD64 required");
        using (var version = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion"))
        using (var product = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Control\ProductOptions"))
        {
            if ((int)version.GetValue("CurrentMajorVersionNumber") != 10 ||
                Int32.Parse((string)version.GetValue("CurrentBuildNumber")) < 22000 ||
                (!InstallBuild.CiFixture && !String.Equals((string)product.GetValue("ProductType"), "WinNT", StringComparison.OrdinalIgnoreCase)))
                throw new IOException("Windows 11 x64 required");
        }
        long gib = 1024L * 1024 * 1024;
        var a = new DriveInfo(Path.GetPathRoot(program));
        var b = new DriveInfo(Path.GetPathRoot(common));
        bool same = String.Equals(a.Name,b.Name,StringComparison.OrdinalIgnoreCase);
        if (a.AvailableFreeSpace < (same ? 5 : 3) * gib || b.AvailableFreeSpace < 2 * gib)
            throw new IOException("Insufficient installation storage");
    }
    private static bool FreshLauncherHealth(string log, long offset)
    {
        if (!Exists(log)) return false;
        if ((File.GetAttributes(log) & FileAttributes.ReparsePoint) != 0) throw new IOException("Unsafe service log path");
        using (var stream = new FileStream(log, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
        {
            if (stream.Length <= offset) return false;
            stream.Position = offset;
            using (var reader = new StreamReader(stream))
            {
                string expected = "Healthy at http://127.0.0.1:" + InstallBuild.AppPort;
                string line;
                while ((line = reader.ReadLine()) != null)
                    if (line.EndsWith(expected, StringComparison.Ordinal)) return true;
            }
        }
        return false;
    }

    private static void StartHealthy(string name, int timeoutSeconds = 240, string ownedServiceLog = null)
    {
        long offset = ownedServiceLog != null && Exists(ownedServiceLog) ? new FileInfo(ownedServiceLog).Length : 0;
        using (var service = new ServiceController(name))
        {
            if (service.Status == ServiceControllerStatus.Stopped) service.Start();
            var deadline = DateTime.UtcNow.AddSeconds(timeoutSeconds);
            while (DateTime.UtcNow < deadline)
            {
                service.Refresh();
                if (service.Status == ServiceControllerStatus.Running)
                {
                    try
                    {
                        var request = (HttpWebRequest)WebRequest.Create("http://127.0.0.1:" + InstallBuild.AppPort + "/api/health");
                        request.Proxy = null;
                        request.AllowAutoRedirect = false;
                        request.Timeout = 2000;
                        request.ReadWriteTimeout = 2000;
                        using (var response = (HttpWebResponse)request.GetResponse())
                            if (response.StatusCode == HttpStatusCode.OK &&
                                (ownedServiceLog == null || FreshLauncherHealth(ownedServiceLog, offset))) return;
                    }
                    catch (WebException) { }
                }
                Thread.Sleep(500);
            }
            // Preserve all evidence; request normal stop, no process killing or data deletion.
            service.Refresh();
            if (service.Status == ServiceControllerStatus.Running) service.Stop();
            throw new IOException("Installed service did not become healthy; installation retained for recovery");
        }
    }
    internal static Action<int> Progress;
    private static StreamWriter journal;
    private static int currentStage;
    private static void Report(int next)
    {
        currentStage = next;
        Console.WriteLine("INSTALL_STAGE " + next);
        if (journal != null) { journal.WriteLine(DateTime.UtcNow.ToString("o") + " stage=" + next); journal.Flush(); }
        if (Progress != null) Progress(next);
    }
    private static void OpenJournal(string program, string name)
    {
        string root = Path.Combine(program, name + "-installer-logs");
        if (!Exists(root)) PrivateDirectory(root);
        else {
            PlainParents(root);
            var acl = Directory.GetAccessControl(root);
            if (!acl.AreAccessRulesProtected || !acl.GetOwner(typeof(SecurityIdentifier)).Equals(Admin))
                throw new IOException("Unsafe installer diagnostic directory");
            foreach (FileSystemAccessRule rule in acl.GetAccessRules(true,true,typeof(SecurityIdentifier)))
                if (rule.AccessControlType != AccessControlType.Allow ||
                    (!rule.IdentityReference.Equals(Admin) && !rule.IdentityReference.Equals(SystemSid)))
                    throw new IOException("Unsafe installer diagnostic ACL");
        }
        string file = Path.Combine(root, DateTime.UtcNow.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N") + ".log");
        journal = new StreamWriter(new FileStream(file, FileMode.CreateNew, FileAccess.Write, FileShare.Read));
    }
    private static int Main(string[] args) { return Execute(args); }
    internal static int Execute(string[] args)
    {
        currentStage = 1;
        try
        {
            if (args.Length != 1 || (args[0] != "--install-unsigned" && !IsMaintenanceCommand(args[0]))) return 2;
            Report(1);
            if (!Elevated()) throw new IOException("Administrator approval required");
            // The CI build has a compile-time fixture name and ports. A release
            // build cannot choose arbitrary names, paths, hashes or commands.
            string name = InstallBuild.Name;
            string program = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            string common = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
            PlainParents(program); PlainParents(common);
            if (args[0] == "--install-unsigned" || args[0] == "--upgrade-unsigned") Revalidate(program, common);
            // Protected lock under Program Files serializes elevated installs
            // across sessions. Keep file after exit; never delete a live lock.
            string lockPath = Path.Combine(program, name + ".install.lock");
            if (Exists(lockPath) && (File.GetAttributes(lockPath) & FileAttributes.ReparsePoint) != 0)
                throw new IOException("Unsafe installation lock");
            using (var installLock = new FileStream(lockPath, FileMode.OpenOrCreate, FileAccess.ReadWrite, FileShare.None))
            {
            OpenJournal(program, name);
            Report(2);
            if (IsMaintenanceCommand(args[0])) return Maintain(args[0], program, common, name);
            string target = Path.Combine(program, name), data = Path.Combine(common, name);
            Fresh(name, target, data);
            foreach (var listener in IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners())
                if (listener.Port == InstallBuild.AppPort || listener.Port == InstallBuild.DbPort)
                    throw new IOException("Installation port occupied");
            Report(3);
            string zip = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "lhv-payload.zip");
            // Keep the same read handle for verification and extraction; deny
            // concurrent write/delete. Never execute from the source directory.
            using (var input = new FileStream(zip, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                if (!String.Equals(Hash(input), InstallBuild.Hash, StringComparison.Ordinal))
                    throw new IOException("Payload SHA-256 mismatch");
                input.Position = 0;
                Report(4);
                string stage = Path.Combine(program, name + "-stage-" + Guid.NewGuid().ToString("N"));
                PrivateDirectory(stage);
                Extract(input, stage);
                foreach (var file in new[] {"install-service.ps1", "run.ps1", "LhvService.exe"})
                    if (!File.Exists(Path.Combine(stage, file))) throw new IOException("Payload missing required file");
                Fresh(name, target, data);
                Directory.Move(stage, target);
            }
            Report(5);
            // Absolute system PowerShell path, fixed script in protected target.
            string shell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            Run(shell, "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" +
                Path.Combine(target, "install-service.ps1") + "\" -Name " + name +
                " -AppPort " + InstallBuild.AppPort + " -DbPort " + InstallBuild.DbPort +
                " -AcknowledgeUnsigned", target, 240000);
            Console.WriteLine("PASS: pinned payload staged and native service registered");
            if (InstallBuild.StartService) { Report(6); StartHealthy(name); Console.WriteLine("PASS: installed native service HTTP readiness verified"); }
            Report(7);
            return 0;
            }
        }
        catch (Exception e) {
            int code = 10 + currentStage;
            Console.Error.WriteLine("INSTALL_ERROR " + code + " " + e.Message);
            if (journal != null) { try { journal.WriteLine(DateTime.UtcNow.ToString("o") + " error=" + code + " type=" + e.GetType().Name); journal.Flush(); } catch (IOException) {} }
            return code;
        }
        finally { if (journal != null) { journal.Dispose(); journal = null; } }
    }
}
