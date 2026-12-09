using System;
using System.IO;
using System.IO.Compression;

internal static class ArchiveRegression
{
    private static int Main()
    {
        string root = Path.Combine(Path.GetTempPath(), "lhv-archive-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        try
        {
            string[][] cases = { new[]{"../escape.txt"}, new[]{"/absolute.txt"}, new[]{"C:/absolute.txt"},
                new[]{"same.txt","SAME.txt"}, new[]{"NUL.txt"}, new[]{"file.txt:stream"},
                new[]{"trailing. "}, new[]{"a/../b"} };
            foreach (var names in cases)
            {
                string target = Path.Combine(root, Guid.NewGuid().ToString("N"));
                Directory.CreateDirectory(target);
                using (var stream = new MemoryStream())
                {
                    using (var zip = new ZipArchive(stream, ZipArchiveMode.Create, true))
                        foreach (string name in names)
                            using (var writer = new StreamWriter(zip.CreateEntry(name).Open())) writer.Write("synthetic");
                    stream.Position = 0;
                    bool refused = false;
                    try { NativeInstall.Extract(stream,target); }
                    catch (IOException) { refused = true; }
                    if (!refused) return 1;
                }
            }
            if (File.Exists(Path.Combine(root,"escape.txt"))) return 2;
            Console.WriteLine("PASS: traversal, absolute paths, case duplicates, reserved names and ADS archive entries refused");
            return 0;
        }
        finally { Directory.Delete(root,true); }
    }
}
