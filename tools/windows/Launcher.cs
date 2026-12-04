// SPDX-License-Identifier: GPL-2.0-or-later
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Windows.Forms;

internal static class Launcher
{
    private static string Quote(string value)
    {
        // Windows command-line escaping, including trailing backslashes.
        var result = new StringBuilder("\"");
        int slashes = 0;
        foreach (char c in value) {
            if (c == '\\') { slashes++; continue; }
            if (c == '"') { result.Append('\\', slashes * 2 + 1); result.Append(c); }
            else { result.Append('\\', slashes); result.Append(c); }
            slashes = 0;
        }
        result.Append('\\', slashes * 2); result.Append('"');
        return result.ToString();
    }
    private static void PlainPath(string path)
    {
        for (string p = Path.GetFullPath(path); !String.IsNullOrEmpty(p); p = Path.GetDirectoryName(p))
            if ((Directory.Exists(p) || File.Exists(p)) && (File.GetAttributes(p) & FileAttributes.ReparsePoint) != 0)
                throw new IOException("Refusing a linked launcher extraction path.");
    }
    private static void Extract(string resource, string path)
    {
        PlainPath(path);
        using (var input = Assembly.GetExecutingAssembly().GetManifestResourceStream(resource))
        using (var output = new FileStream(path, FileMode.Create, FileAccess.Write, FileShare.None)) {
            if (input == null) throw new IOException("Missing packaged resource: " + resource);
            input.CopyTo(output);
        }
    }
    [STAThread]
    private static int Main(string[] args)
    {
        string runtime = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), BuildInfo.Standalone ? "BAR-lobby-test-data" : "BAR-lobby-test-player");
        string selected = null;
        bool prepare = false, offline = false;
        try {
            for (int i = 0; i < args.Length; i++) {
                if (args[i] == "--launcher" && i + 1 < args.Length) selected = args[++i];
                else if (args[i] == "--runtime" && i + 1 < args.Length) runtime = args[++i];
                else if (args[i] == "--prepare-only") prepare = true;
                else if (args[i] == "--offline") offline = true;
                else throw new ArgumentException("Unknown or incomplete argument: " + args[i]);
            }
            runtime = Path.GetFullPath(runtime);
            using (var mutex = new Mutex(false, "Local\\BARLobbyTest-" + (BuildInfo.Standalone ? "InstalledLauncher" : "PackagedLauncher"))) {
                bool owned;
                try { owned = mutex.WaitOne(0); } catch (AbandonedMutexException) { owned = true; }
                if (!owned) throw new IOException("This custom launcher is already running.");
                try {
                    string bundle = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "BAR-lobby-test-bundles", BuildInfo.Id);
                    PlainPath(bundle);
                    Directory.CreateDirectory(bundle);
                    string saved = Path.Combine(bundle, "installed-launcher.txt");
                    PlainPath(saved);
                    if (BuildInfo.Standalone) {
                        if (selected != null) throw new ArgumentException("The installed edition uses its bundled launcher service; --launcher is not supported.");
                        selected = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "support", "Beyond-All-Reason.exe");
                        if (!File.Exists(selected)) throw new IOException("The bundled launcher service is missing. Run the community lobby installer again to repair it.");
                    }
                    if (selected == null && File.Exists(saved)) selected = File.ReadAllText(saved).Trim();
                    if (selected == null) {
                        string adjacent = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Beyond-All-Reason.exe");
                        if (File.Exists(adjacent)) selected = adjacent;
                    }
                    if (selected == null || !File.Exists(selected)) {
                        if (prepare) throw new IOException("Pass --launcher with the installed Beyond-All-Reason.exe path.");
                        using (var dialog = new OpenFileDialog()) {
                            dialog.Title = "Select your installed Beyond-All-Reason.exe";
                            dialog.Filter = "BAR launcher (Beyond-All-Reason.exe)|Beyond-All-Reason.exe";
                            if (dialog.ShowDialog() != DialogResult.OK) return 1;
                            selected = dialog.FileName;
                        }
                    }
                    selected = Path.GetFullPath(selected);
                    if (!Path.GetFileName(selected).Equals("Beyond-All-Reason.exe", StringComparison.OrdinalIgnoreCase))
                        throw new IOException("Select the BAR launcher, not spring.exe.");
                    foreach (string file in new [] { "launch-packaged.ps1", "manifest.json", "content-seed.json", "lobby.sdz" })
                        Extract(file, Path.Combine(bundle, file));
                    string command = "-NoProfile -ExecutionPolicy Bypass -File " + Quote(Path.Combine(bundle, "launch-packaged.ps1"))
                        + " -Launcher " + Quote(selected) + " -Bundle " + Quote(bundle) + " -Runtime " + Quote(runtime)
                        + (prepare ? " -PrepareOnly" : "") + (offline ? " -Offline" : "");
                    var info = new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "WindowsPowerShell\\v1.0\\powershell.exe"), command);
                    info.UseShellExecute = false; info.CreateNoWindow = true;
                    // PowerShell 7's inherited module path can break Windows PowerShell modules.
                    info.EnvironmentVariables.Remove("PSModulePath");
                    info.RedirectStandardOutput = true; info.RedirectStandardError = true;
                    using (var child = Process.Start(info)) {
                        var errors = child.StandardError.ReadToEndAsync();
                        var output = child.StandardOutput.ReadToEndAsync();
                        child.WaitForExit();
                        string error = errors.Result;
                        string log = Path.Combine(bundle, "last-launch.txt");
                        PlainPath(log);
                        File.WriteAllText(log, output.Result + "\r\n" + error);
                        if (child.ExitCode != 0) throw new IOException(error.Length > 2500 ? error.Substring(0,2500) : error);
                    }
                    File.WriteAllText(saved, selected);
                    return 0;
                } finally { mutex.ReleaseMutex(); }
            }
        } catch (Exception ex) {
            if (prepare) Console.Error.WriteLine(ex.Message);
            else MessageBox.Show(ex.Message, "BAR-lobby-test could not start", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
