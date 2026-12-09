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

internal static class NativeInstall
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
    private static void Extract(Stream source, string target)
    {
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        long total = 0;
        using (var archive = new ZipArchive(source, ZipArchiveMode.Read, true))
        {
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
                if (dir) { Directory.CreateDirectory(path); continue; }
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
        using (var proc = Process.Start(info))
        {
            if (!proc.WaitForExit(timeout)) { proc.Kill(); proc.WaitForExit(); throw new IOException("Installer subprocess timed out"); }
            if (proc.ExitCode != 0) throw new IOException("Installer subprocess failed: " + proc.ExitCode);
        }
    }
    private static int Main(string[] args)
    {
        try
        {
            if (args.Length != 1 || args[0] != "--install-unsigned") return 2;
            if (!Elevated()) throw new IOException("Administrator approval required");
            // The CI build has a compile-time fixture name and ports. A release
            // build cannot choose arbitrary names, paths, hashes or commands.
            string name = InstallBuild.Name;
            string program = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
            string common = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
            PlainParents(program); PlainParents(common);
            string target = Path.Combine(program, name), data = Path.Combine(common, name);
            Fresh(name, target, data);
            foreach (var listener in IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners())
                if (listener.Port == InstallBuild.AppPort || listener.Port == InstallBuild.DbPort)
                    throw new IOException("Installation port occupied");
            string zip = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "lhv-payload.zip");
            // Keep the same read handle for verification and extraction; deny
            // concurrent write/delete. Never execute from the source directory.
            using (var input = new FileStream(zip, FileMode.Open, FileAccess.Read, FileShare.Read))
            {
                if (!String.Equals(Hash(input), InstallBuild.Hash, StringComparison.Ordinal))
                    throw new IOException("Payload SHA-256 mismatch");
                input.Position = 0;
                string stage = Path.Combine(program, name + "-stage-" + Guid.NewGuid().ToString("N"));
                PrivateDirectory(stage);
                Extract(input, stage);
                foreach (var file in new[] {"install-service.ps1", "run.ps1", "LhvService.exe"})
                    if (!File.Exists(Path.Combine(stage, file))) throw new IOException("Payload missing required file");
                Fresh(name, target, data);
                Directory.Move(stage, target);
            }
            // Absolute system PowerShell path, fixed script in protected target.
            string shell = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
            Run(shell, "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" +
                Path.Combine(target, "install-service.ps1") + "\" -Name " + name +
                " -AppPort " + InstallBuild.AppPort + " -DbPort " + InstallBuild.DbPort +
                " -AcknowledgeUnsigned", target, 240000);
            Console.WriteLine("PASS: pinned payload staged and native service registered");
            return 0;
        }
        catch (Exception e) { Console.Error.WriteLine(e.Message); return 1; }
    }
}
