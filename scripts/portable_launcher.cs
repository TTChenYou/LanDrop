using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("近传 LanDrop")]
[assembly: AssemblyDescription("轻量、私有的局域网文件与文字互传")]
[assembly: AssemblyCompany("ttchenyou")]
[assembly: AssemblyProduct("近传 LanDrop")]
[assembly: AssemblyCopyright("Copyright © 2026 ttchenyou. All rights reserved.")]
[assembly: AssemblyTrademark("ttchenyou@gmail.com")]
[assembly: AssemblyVersion("__LANDROP_VERSION__.0")]
[assembly: AssemblyFileVersion("__LANDROP_VERSION__.0")]
[assembly: AssemblyInformationalVersion("__LANDROP_VERSION__")]

internal static class Program
{
    private const string AppVersion = "__LANDROP_VERSION__";
    private const string PayloadResource = "LanDrop.Payload.zip";
    private const string ExecutableName = "lan_drop.exe";

    [STAThread]
    private static int Main(string[] args)
    {
        bool startHidden = HasArgument(args, "--start-hidden");
        bool ownsMutex;
        using (var mutex = new Mutex(true, @"Local\LanDropPortable", out ownsMutex))
        {
            if (!ownsMutex)
            {
                if (ActivateRunningApplication()) return 0;
                MessageBox.Show(
                    Translate(
                        "LanDrop 已经在运行，请查看窗口或右下角系统托盘。",
                        "LanDrop 已在執行，請查看視窗或右下角系統匣。",
                        "LanDrop はすでに起動しています。ウィンドウまたは右下の通知領域をご確認ください。",
                        "LanDrop is already running. Look for its window or the icon in the system tray.",
                        "LanDrop이 이미 실행 중입니다. 창이나 오른쪽 아래 시스템 트레이를 확인하세요."),
                    "LanDrop",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Information);
                return 0;
            }

            try
            {
                string appRoot = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "LanDrop");
                string versionRoot = Path.Combine(appRoot, "app-" + AppVersion);
                string appExecutable = Path.Combine(versionRoot, ExecutableName);

                if (!File.Exists(appExecutable))
                {
                    ExtractApplication(appRoot, versionRoot);
                }
                CleanOldVersions(appRoot, versionRoot);

                var startInfo = new ProcessStartInfo
                {
                    FileName = appExecutable,
                    WorkingDirectory = versionRoot,
                    UseShellExecute = false,
                    Arguments = startHidden ? "--start-hidden" : String.Empty,
                    WindowStyle = startHidden
                        ? ProcessWindowStyle.Hidden
                        : ProcessWindowStyle.Normal
                };
                using (Process process = Process.Start(startInfo))
                {
                    if (process == null)
                    {
                        throw new InvalidOperationException(ExecutableName);
                    }
                    process.WaitForExit();
                    return process.ExitCode;
                }
            }
            catch (Exception error)
            {
                MessageBox.Show(
                    Translate(
                        "LanDrop 启动失败。",
                        "LanDrop 啟動失敗。",
                        "LanDrop を起動できませんでした。",
                        "LanDrop could not be started.",
                        "LanDrop을 시작하지 못했습니다.") + "\r\n\r\n" + error.Message,
                    "LanDrop",
                    MessageBoxButtons.OK,
                    MessageBoxIcon.Error);
                return 1;
            }
        }
    }

    // Picks the text for the display language of Windows.
    private static string Translate(
        string simplifiedChinese,
        string traditionalChinese,
        string japanese,
        string english,
        string korean)
    {
        CultureInfo culture = CultureInfo.CurrentUICulture;
        switch (culture.TwoLetterISOLanguageName)
        {
            case "zh":
                for (CultureInfo item = culture; item.Name.Length > 0; item = item.Parent)
                {
                    if (item.Name == "zh-Hant") return traditionalChinese;
                }
                return simplifiedChinese;
            case "ja": return japanese;
            case "ko": return korean;
            default: return english;
        }
    }

    // Starting the application again makes the running one show its window.
    private static bool ActivateRunningApplication()
    {
        string executable = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "LanDrop",
            "app-" + AppVersion,
            ExecutableName);
        if (!File.Exists(executable)) return false;
        try
        {
            using (Process.Start(executable)) { }
            return true;
        }
        catch (Exception)
        {
            return false;
        }
    }

    private static bool HasArgument(string[] args, string expected)
    {
        foreach (string argument in args)
        {
            if (String.Equals(
                argument,
                expected,
                StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }
        }
        return false;
    }

    private static void ExtractApplication(string appRoot, string versionRoot)
    {
        Directory.CreateDirectory(appRoot);
        string temporaryRoot = Path.Combine(
            appRoot,
            "extract-" + AppVersion + "-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(temporaryRoot);

        try
        {
            Assembly assembly = Assembly.GetExecutingAssembly();
            using (Stream payload = assembly.GetManifestResourceStream(PayloadResource))
            {
                if (payload == null)
                {
                    throw new InvalidDataException("The application data is missing.");
                }
                using (var archive = new ZipArchive(payload, ZipArchiveMode.Read, false))
                {
                    string safeRoot = Path.GetFullPath(temporaryRoot)
                        .TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
                    foreach (ZipArchiveEntry entry in archive.Entries)
                    {
                        string relativePath = entry.FullName.Replace(
                            '/',
                            Path.DirectorySeparatorChar);
                        string destination = Path.GetFullPath(
                            Path.Combine(temporaryRoot, relativePath));
                        if (!destination.StartsWith(
                            safeRoot,
                            StringComparison.OrdinalIgnoreCase))
                        {
                            throw new InvalidDataException("The application data contains an unsafe path.");
                        }

                        if (String.IsNullOrEmpty(entry.Name))
                        {
                            Directory.CreateDirectory(destination);
                            continue;
                        }
                        string parent = Path.GetDirectoryName(destination);
                        if (!String.IsNullOrEmpty(parent))
                        {
                            Directory.CreateDirectory(parent);
                        }
                        using (Stream input = entry.Open())
                        using (FileStream output = File.Create(destination))
                        {
                            input.CopyTo(output);
                        }
                    }
                }
            }

            if (!File.Exists(Path.Combine(temporaryRoot, ExecutableName)))
            {
                throw new InvalidDataException("The application data is incomplete.");
            }
            if (Directory.Exists(versionRoot))
            {
                Directory.Delete(versionRoot, true);
            }
            Directory.Move(temporaryRoot, versionRoot);
        }
        finally
        {
            if (Directory.Exists(temporaryRoot))
            {
                try { Directory.Delete(temporaryRoot, true); }
                catch { }
            }
        }
    }

    private static void CleanOldVersions(string appRoot, string currentVersionRoot)
    {
        foreach (string directory in Directory.GetDirectories(appRoot, "app-*"))
        {
            if (String.Equals(
                Path.GetFullPath(directory),
                Path.GetFullPath(currentVersionRoot),
                StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }
            try { Directory.Delete(directory, true); }
            catch { }
        }
    }
}
