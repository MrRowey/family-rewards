using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Net.NetworkInformation;
using System.Security.AccessControl;
using System.Security.Principal;
using System.ServiceProcess;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using Microsoft.Win32;

internal static partial class NativeInstall
{
    internal static bool IsMaintenanceCommand(string mode)
    {
        return mode == "--upgrade-unsigned" || mode == "--recover-unsigned" || mode == "--uninstall-preserve-data";
    }

    private static string QuotePath(string path) { return "\"" + path + "\""; }

    private static void AdministrativeRoot(string path)
    {
        if (!Exists(path)) { PrivateDirectory(path); return; }
        PlainParents(path);
        var acl = Directory.GetAccessControl(path);
        if (!acl.AreAccessRulesProtected || !acl.GetOwner(typeof(SecurityIdentifier)).Equals(Admin))
            throw new IOException("Maintenance directory is not administrator-owned and protected");
        foreach (FileSystemAccessRule rule in acl.GetAccessRules(true, true, typeof(SecurityIdentifier)))
            if (rule.AccessControlType != AccessControlType.Allow ||
                (!rule.IdentityReference.Equals(Admin) && !rule.IdentityReference.Equals(SystemSid)))
                throw new IOException("Unexpected maintenance directory permission");
    }

    private static SecurityIdentifier VerifyMaintenanceService(string name, string target, string data)
    {
        var serviceSid = (SecurityIdentifier)new NTAccount("NT SERVICE", name).Translate(typeof(SecurityIdentifier));
        string image = QuotePath(Path.Combine(target, "LhvService.exe")) + " " + name + " " +
            QuotePath(Path.Combine(data, "data")) + " " + InstallBuild.AppPort + " " + InstallBuild.DbPort;
        using (var key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Services\" + name))
        {
            if (key == null || !String.Equals(key.GetValue("ObjectName") as string, @"NT SERVICE\" + name, StringComparison.OrdinalIgnoreCase) ||
                !String.Equals(key.GetValue("ImagePath") as string, image, StringComparison.Ordinal) ||
                !Object.Equals(key.GetValue("Type"), 16))
                throw new IOException("Expected dedicated native service registration was not found");
        }
        return serviceSid;
    }

    private static void VerifyMaintenanceRoot(string path, SecurityIdentifier sid, bool readOnly)
    {
        PlainParents(path);
        var acl = Directory.GetAccessControl(path);
        if (!acl.AreAccessRulesProtected || !acl.GetOwner(typeof(SecurityIdentifier)).Equals(Admin))
            throw new IOException("Installation root ownership or ACL changed");
        var writeRights = FileSystemRights.Write | FileSystemRights.Delete | FileSystemRights.DeleteSubdirectoriesAndFiles |
            FileSystemRights.ChangePermissions | FileSystemRights.TakeOwnership;
        bool serviceAccess = false;
        foreach (FileSystemAccessRule entry in acl.GetAccessRules(true, true, typeof(SecurityIdentifier)))
        {
            bool service = entry.IdentityReference.Equals(sid);
            if (entry.AccessControlType != AccessControlType.Allow ||
                (!service && !entry.IdentityReference.Equals(Admin) && !entry.IdentityReference.Equals(SystemSid)) ||
                (service && readOnly && (entry.FileSystemRights & writeRights) != 0))
                throw new IOException("Installation root permission differs from the dedicated service policy");
            serviceAccess |= service;
        }
        if (!serviceAccess) throw new IOException("Dedicated service permission missing from installation root");
    }

    private static void WriteMaintenanceMarker(string path, string value)
    {
        byte[] bytes = Encoding.ASCII.GetBytes(value);
        string pending = path + "-" + Guid.NewGuid().ToString("N") + ".tmp";
        using (var stream = new FileStream(pending, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        {
            stream.Write(bytes, 0, bytes.Length);
            stream.Flush(true);
        }
        File.Move(pending, path);
    }

    private static string ReadMaintenanceId(string marker)
    {
        var file = new FileInfo(marker);
        if (file.Length != 32 || (file.Attributes & FileAttributes.ReparsePoint) != 0)
            throw new IOException("Invalid interrupted maintenance record");
        string text = File.ReadAllText(marker, Encoding.ASCII);
        Guid id;
        if (!Guid.TryParseExact(text, "N", out id)) throw new IOException("Invalid interrupted maintenance identifier");
        return id.ToString("N");
    }

    private static void ServiceStartup(string name, string mode)
    {
        Run(Path.Combine(Environment.SystemDirectory, "sc.exe"), "config " + name + " start= " + mode,
            Environment.SystemDirectory, 20000);
    }

    private static void StopForMaintenance(string name)
    {
        // Block automatic boot recovery until the program and database pair is consistent.
        ServiceStartup(name, "disabled");
        using (var service = new ServiceController(name))
        {
            var deadline = DateTime.UtcNow.AddMinutes(3);
            bool stopRequested = false;
            while (true)
            {
                service.Refresh();
                if (service.Status == ServiceControllerStatus.Stopped) break;
                if (DateTime.UtcNow >= deadline) throw new IOException("Owned service did not stop for maintenance");
                if (!stopRequested && (service.Status == ServiceControllerStatus.Running || service.Status == ServiceControllerStatus.Paused))
                {
                    service.Stop();
                    stopRequested = true;
                }
                Thread.Sleep(300);
            }
        }
        foreach (var listener in IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners())
            if (listener.Port == InstallBuild.AppPort || listener.Port == InstallBuild.DbPort)
                throw new IOException("An installation port is still occupied after the service stopped");
    }

    private static int CopyInBackupMode(string from, string to, bool compareOnly)
    {
        // Backup mode reads the private service-owned cluster without modifying its ACL.
        // Copy reparse objects as objects and never traverse their targets.
        string args = QuotePath(from) + " " + QuotePath(to) +
            " /E /B /COPYALL /DCOPY:DAT /SL /SJ /R:0 /W:0 /NFL /NDL /NJH /NJS /NP" +
            " /LOG+:" + QuotePath(Path.Combine(Path.GetDirectoryName(from), "copy.log")) +
            (compareOnly ? " /L" : "");
        return RunJobCopy(Path.Combine(Environment.SystemDirectory, "robocopy.exe"), args);
    }

    private static void CloneParkedData(string from, string to, SecurityIdentifier sid)
    {
        PrivateDirectory(to);
        int result = CopyInBackupMode(from, to, false);
        if (result > 1) throw new IOException("Private data copy failed (Robocopy " + result + ")");
        result = CopyInBackupMode(from, to, true);
        if (result != 0) throw new IOException("Private data copy differs from the parked original (Robocopy " + result + ")");
        var sections = AccessControlSections.Owner | AccessControlSections.Group | AccessControlSections.Access;
        var originalAcl = Directory.GetAccessControl(from, sections);
        var copiedAcl = new DirectorySecurity();
        copiedAcl.SetSecurityDescriptorBinaryForm(originalAcl.GetSecurityDescriptorBinaryForm(), sections);
        Directory.SetAccessControl(to, copiedAcl);
        VerifyMaintenanceRoot(to, sid, false);
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct CopyStartupInfo
    {
        public int Size;
        public IntPtr Reserved, Desktop, Title;
        public uint X, Y, Width, Height, CharactersWide, CharactersHigh, Fill, Flags;
        public ushort ShowWindow, ReservedBytes;
        public IntPtr ReservedBuffer, Input, Output, Error;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct CopyProcessInfo
    {
        public IntPtr Process, Thread;
        public uint ProcessId, ThreadId;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct CopyJobLimits
    {
        public long ProcessTime, JobTime;
        public uint Flags;
        public UIntPtr MinimumWorkingSet, MaximumWorkingSet;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint Priority, SchedulingClass;
        public ulong ReadOperations, WriteOperations, OtherOperations, ReadBytes, WriteBytes, OtherBytes;
        public UIntPtr ProcessMemory, JobMemory, PeakProcessMemory, PeakJobMemory;
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr CreateJobObject(IntPtr attributes, string name);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool SetInformationJobObject(IntPtr job, int kind, ref CopyJobLimits limits, uint size);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateProcess(string file, StringBuilder command, IntPtr processAttributes, IntPtr threadAttributes,
        bool inherit, uint flags, IntPtr environment, string cwd, ref CopyStartupInfo startup, out CopyProcessInfo child);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint ResumeThread(IntPtr thread);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool TerminateProcess(IntPtr process, uint status);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern uint WaitForSingleObject(IntPtr handle, uint milliseconds);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetExitCodeProcess(IntPtr process, out uint code);
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr handle);

    private static int RunJobCopy(string executable, string args)
    {
        const uint createSuspended = 4, noWindow = 0x08000000, killOnJobClose = 0x2000;
        const int extendedLimits = 9;
        IntPtr job = CreateJobObject(IntPtr.Zero, null);
        if (job == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
        CopyProcessInfo child = new CopyProcessInfo();
        bool assigned = false;
        try
        {
            var limits = new CopyJobLimits { Flags = killOnJobClose };
            if (!SetInformationJobObject(job, extendedLimits, ref limits, (uint)Marshal.SizeOf(typeof(CopyJobLimits))))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            var startup = new CopyStartupInfo { Size = Marshal.SizeOf(typeof(CopyStartupInfo)) };
            if (!CreateProcess(executable, new StringBuilder(QuotePath(executable) + " " + args), IntPtr.Zero, IntPtr.Zero,
                false, createSuspended | noWindow, IntPtr.Zero, Environment.SystemDirectory, ref startup, out child))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            assigned = AssignProcessToJobObject(job, child.Process);
            if (!assigned || ResumeThread(child.Thread) == UInt32.MaxValue) throw new Win32Exception(Marshal.GetLastWin32Error());
            if (WaitForSingleObject(child.Process, 15 * 60 * 1000) != 0) throw new IOException("Private data copy did not finish");
            uint status;
            if (!GetExitCodeProcess(child.Process, out status)) throw new Win32Exception(Marshal.GetLastWin32Error());
            return checked((int)status);
        }
        finally
        {
            if (child.Process != IntPtr.Zero && !assigned) TerminateProcess(child.Process, 1);
            CloseHandle(job);
            if (child.Process != IntPtr.Zero)
            {
                WaitForSingleObject(child.Process, 10000);
                CloseHandle(child.Process);
            }
            if (child.Thread != IntPtr.Zero) CloseHandle(child.Thread);
        }
    }

    private static void PrepareUpgradeBundle(string stage, string target, SecurityIdentifier sid)
    {
        string zip = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "lhv-payload.zip");
        PrivateDirectory(stage);
        using (var input = new FileStream(zip, FileMode.Open, FileAccess.Read, FileShare.Read))
        {
            if (!String.Equals(Hash(input), InstallBuild.Hash, StringComparison.Ordinal))
                throw new IOException("Payload SHA-256 mismatch");
            input.Position = 0;
            Extract(input, stage);
        }
        foreach (var required in new[] { "install-service.ps1", "run.ps1", "LhvService.exe", @"runtime\node.exe", @"postgres\bin\postgres.exe", @"app\server.js" })
            if (!File.Exists(Path.Combine(stage, required))) throw new IOException("Upgrade payload missing required file");

        string saved = Path.Combine(target, "lan-settings.json");
        if (Exists(saved))
        {
            var file = new FileInfo(saved);
            if (file.Length > 4096 || (file.Attributes & FileAttributes.ReparsePoint) != 0)
                throw new IOException("Unsafe saved LAN settings");
            File.Copy(saved, Path.Combine(stage, "lan-settings.json"), false);
        }
        var acl = Directory.GetAccessControl(stage);
        acl.AddAccessRule(new FileSystemAccessRule(sid, FileSystemRights.ReadAndExecute,
            InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
        Directory.SetAccessControl(stage, acl);
        foreach (var relative in new[] { "lan-policy.ps1", "lan-firewall.ps1", "lan-runtime.ps1", "windows-lan-entry.mjs",
            "windows-lan-proxy.mjs", "lan-settings.json", @"runtime\node.exe" })
        {
            string path = Path.Combine(stage, relative);
            if (!File.Exists(path)) continue;
            var fileAcl = File.GetAccessControl(path);
            fileAcl.SetOwner(Admin);
            File.SetAccessControl(path, fileAcl);
        }
        VerifyMaintenanceRoot(stage, sid, true);
    }

    private static void PutBackOriginal(string installed, string original, string rejected)
    {
        if (!Exists(original)) return;
        PlainParents(original);
        if (Exists(installed))
        {
            PlainParents(installed);
            MoveMaintenanceDirectory(installed, rejected);
        }
        MoveMaintenanceDirectory(original, installed);
    }

    private static void MoveMaintenanceDirectory(string source, string destination)
    {
        // SCM may report Stopped while the last service executable handle is
        // closing. Retry a bounded rename without overwriting either tree.
        for (int attempt = 0; ; attempt++)
        {
            try { Directory.Move(source, destination); return; }
            catch (UnauthorizedAccessException) { if (attempt == 20 || Exists(destination)) throw; }
            catch (IOException) { if (attempt == 20 || Exists(destination)) throw; }
            Thread.Sleep(250);
        }
    }

    private static void RecoverMaintenance(string name, string target, string data, string codeRoot, string dataRoot, string active)
    {
        string id = ReadMaintenanceId(active);
        string transaction = Path.Combine(codeRoot, id), privateTransaction = Path.Combine(dataRoot, id);
        PlainParents(transaction);
        PlainParents(privateTransaction);
        var sid = VerifyMaintenanceService(name, target, data);
        bool committed = Exists(Path.Combine(transaction, "ready"));
        if (!committed)
        {
            StopForMaintenance(name);
            PutBackOriginal(target, Path.Combine(transaction, "old-bundle"), Path.Combine(transaction, "rejected-bundle"));
            PutBackOriginal(data, Path.Combine(privateTransaction, "old-data"), Path.Combine(privateTransaction, "rejected-data"));
        }
        VerifyMaintenanceRoot(target, sid, true);
        VerifyMaintenanceRoot(data, sid, false);
        ServiceStartup(name, "demand");
        StartHealthy(name, 240, committed ? null : Path.Combine(data, "service.log"));
        if (!committed) Console.WriteLine("Native maintenance restored the original bundle and family data.");
        ServiceStartup(name, "auto");
        File.Delete(active);
    }

    private static void VerifyPlainProgramTree(string root)
    {
        var pending = new Stack<string>();
        pending.Push(root);
        while (pending.Count != 0)
        {
            foreach (var entry in new DirectoryInfo(pending.Pop()).EnumerateFileSystemInfos())
            {
                if ((entry.Attributes & FileAttributes.ReparsePoint) != 0) throw new IOException("Unexpected link in installed program tree");
                if ((entry.Attributes & FileAttributes.Directory) != 0) pending.Push(entry.FullName);
            }
        }
    }

    private static int ContinueUninstall(string name, string target, string data, string codeRoot, string marker)
    {
        string transaction = Path.Combine(codeRoot, ReadMaintenanceId(marker));
        PlainParents(transaction);
        PlainParents(data);
        bool registered;
        using (var key = Registry.LocalMachine.OpenSubKey(@"SYSTEM\CurrentControlSet\Services\" + name))
            registered = key != null;
        if (registered)
        {
            var sid = VerifyMaintenanceService(name, target, data);
            VerifyMaintenanceRoot(target, sid, true);
            VerifyMaintenanceRoot(data, sid, false);
            VerifyPlainProgramTree(target);
            Report(3);
            StopForMaintenance(name);
            string settings = Path.Combine(target, "lan-settings.ps1");
            string shell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            Run(shell, "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File " + QuotePath(settings) +
                " -Action Disable -Name " + name, target, 60000);
            Report(4);
            Run(Path.Combine(Environment.SystemDirectory, "sc.exe"), "delete " + name, Environment.SystemDirectory, 20000);
        }
        string removed = Path.Combine(transaction, "uninstalled-program");
        if (Exists(target))
        {
            PlainParents(target);
            VerifyPlainProgramTree(target);
            MoveMaintenanceDirectory(target, removed);
        }
        if (Exists(removed))
        {
            PlainParents(removed);
            VerifyPlainProgramTree(removed);
            Directory.Delete(removed, true);
        }
        File.Delete(marker);
        Report(7);
        Console.WriteLine("Native application uninstalled. Family data retained at " + data);
        return 0;
    }

    private static int Maintain(string mode, string program, string common, string name)
    {
        string target = Path.Combine(program, name), data = Path.Combine(common, name);
        string codeRoot = Path.Combine(program, name + "-maintenance"), dataRoot = Path.Combine(common, name + "-maintenance");
        AdministrativeRoot(codeRoot);
        string active = Path.Combine(codeRoot, "active");
        string uninstall = Path.Combine(codeRoot, "uninstall");
        if (mode == "--recover-unsigned")
        {
            if (!Exists(active)) throw new IOException("No interrupted native upgrade was recorded");
            AdministrativeRoot(dataRoot);
            RecoverMaintenance(name, target, data, codeRoot, dataRoot, active);
            return 0;
        }
        if (Exists(active)) throw new IOException("Recover the interrupted native upgrade before starting maintenance");
        if (Exists(uninstall))
        {
            if (mode != "--uninstall-preserve-data") throw new IOException("Complete the interrupted native uninstall before upgrading");
            return ContinueUninstall(name, target, data, codeRoot, uninstall);
        }
        var sid = VerifyMaintenanceService(name, target, data);
        VerifyMaintenanceRoot(target, sid, true);
        VerifyMaintenanceRoot(data, sid, false);
        string id = Guid.NewGuid().ToString("N");
        string transaction = Path.Combine(codeRoot, id);
        PrivateDirectory(transaction);

        if (mode == "--uninstall-preserve-data")
        {
            WriteMaintenanceMarker(uninstall, id);
            return ContinueUninstall(name, target, data, codeRoot, uninstall);
        }

        AdministrativeRoot(dataRoot);
        string privateTransaction = Path.Combine(dataRoot, id);
        PrivateDirectory(privateTransaction);
        string stage = Path.Combine(transaction, "new-bundle");
        Report(3);
        PrepareUpgradeBundle(stage, target, sid);
        WriteMaintenanceMarker(active, id);
        try
        {
            Report(4);
            StopForMaintenance(name);
            string parkedData = Path.Combine(privateTransaction, "old-data");
            MoveMaintenanceDirectory(data, parkedData);
            CloneParkedData(parkedData, data, sid);
            Report(5);
            MoveMaintenanceDirectory(target, Path.Combine(transaction, "old-bundle"));
            MoveMaintenanceDirectory(stage, target);
            ServiceStartup(name, "demand");
            Report(6);
            StartHealthy(name, InstallBuild.CiFixture ? 45 : 240, Path.Combine(data, "service.log"));
            WriteMaintenanceMarker(Path.Combine(transaction, "ready"), "ready");
            ServiceStartup(name, "auto");
            File.Delete(active);
            Report(7);
            Console.WriteLine("Native upgrade verified. Original family data and bundle retained for recovery.");
            return 0;
        }
        catch
        {
            try { RecoverMaintenance(name, target, data, codeRoot, dataRoot, active); }
            catch (Exception recovery)
            {
                Console.Error.WriteLine("Native rollback needs recovery: " + recovery.Message);
            }
            throw;
        }
    }
}
