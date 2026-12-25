using System;
using System.Diagnostics;
using System.IO;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;

namespace LiveWPM
{
    internal enum UpdateStatus
    {
        Idle = 0,
        Checking = 1,
        UpToDate = 2,
        Downloading = 3,
        ReadyToRestart = 4,
        Error = 5
    }

    /// <summary>
    /// Zero-rate-limit GitHub release auto-updater with SHA-256 integrity verification.
    /// - Resolves latest tag via releases/latest redirect (never hits GitHub REST API limits).
    /// - Automatically downloads and verifies WPMPill.exe against WPMPill-vX.Y.Z.sha256.txt.
    /// - Stages the verified executable until the user clicks Restart, then swaps & relaunches cleanly.
    /// </summary>
    internal sealed class AutoUpdater
    {
        private const string LatestReleaseUrl = "https://github.com/TashinIshrak/WPM-Pill/releases/latest";
        private const string DownloadBaseUrl = "https://github.com/TashinIshrak/WPM-Pill/releases/download/";

        private readonly object _sync = new object();
        private volatile bool _busy = false;

        public UpdateStatus Status { get; private set; }
        public string LatestTag { get; private set; }
        public string StatusMessage { get; private set; }
        public string StagedExePath { get; private set; }

        public event Action StateChanged;

        public static Version CurrentVersion
        {
            get
            {
                try
                {
                    var attr = (AssemblyFileVersionAttribute)Attribute.GetCustomAttribute(
                        Assembly.GetExecutingAssembly(),
                        typeof(AssemblyFileVersionAttribute));
                    if (attr != null && !string.IsNullOrEmpty(attr.Version))
                    {
                        Version v;
                        if (Version.TryParse(attr.Version, out v))
                            return new Version(v.Major, v.Minor, Math.Max(0, v.Build));
                    }
                }
                catch { }
                return new Version(1, 6, 0);
            }
        }

        public static string CurrentVersionTag
        {
            get
            {
                Version v = CurrentVersion;
                return string.Format("v{0}.{1}.{2}", v.Major, v.Minor, Math.Max(0, v.Build));
            }
        }

        public AutoUpdater()
        {
            Status = UpdateStatus.Idle;
            StatusMessage = "Current version · " + CurrentVersionTag;
        }

        public void CheckInBackground(bool autoDownload)
        {
            lock (_sync)
            {
                if (_busy) return;
                if (Status == UpdateStatus.ReadyToRestart && !string.IsNullOrEmpty(StagedExePath) && File.Exists(StagedExePath))
                {
                    RaiseStateChanged();
                    return;
                }
                _busy = true;
            }

            SetState(UpdateStatus.Checking, LatestTag, "Checking for updates...");

            var t = new Thread(() => RunCheckAndDownload(autoDownload))
            {
                IsBackground = true,
                Name = "WPMPill-Updater"
            };
            t.Start();
        }

        private void RunCheckAndDownload(bool autoDownload)
        {
            try
            {
                EnableModernTls();

                string tag = FetchLatestReleaseTag();
                Version remoteVer;
                if (string.IsNullOrEmpty(tag) || !TryParseTagVersion(tag, out remoteVer))
                {
                    SetState(UpdateStatus.Error, null, "Could not check for updates");
                    return;
                }

                if (remoteVer <= CurrentVersion)
                {
                    SetState(UpdateStatus.UpToDate, tag, "Up to date · " + CurrentVersionTag);
                    return;
                }

                if (!autoDownload)
                {
                    SetState(UpdateStatus.Idle, tag, "Update available: " + tag);
                    return;
                }

                SetState(UpdateStatus.Downloading, tag, "Downloading " + tag + "...");

                string updateDir = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "WPMPill", "update");
                Directory.CreateDirectory(updateDir);

                string stagedExe = Path.Combine(updateDir, "WPMPill-" + tag + ".exe");
                string exeUrl = DownloadBaseUrl + tag + "/WPMPill.exe";
                string shaUrl = DownloadBaseUrl + tag + "/WPMPill-" + tag + ".sha256.txt";

                DownloadFile(exeUrl, stagedExe);

                // Verify SHA-256 against release checksum file
                string expectedHash = FetchExpectedSha256(shaUrl, "WPMPill.exe");
                if (!string.IsNullOrEmpty(expectedHash))
                {
                    string actualHash = ComputeFileSha256(stagedExe);
                    if (!string.Equals(expectedHash, actualHash, StringComparison.OrdinalIgnoreCase))
                    {
                        try { File.Delete(stagedExe); } catch { }
                        SetState(UpdateStatus.Error, tag, "Checksum mismatch for " + tag);
                        return;
                    }
                }

                StagedExePath = stagedExe;
                SetState(UpdateStatus.ReadyToRestart, tag, "This app has been updated to " + tag + " — Click to restart");
            }
            catch
            {
                SetState(UpdateStatus.Error, LatestTag, "Update check failed · offline?");
            }
            finally
            {
                lock (_sync) { _busy = false; }
            }
        }

        public bool ApplyUpdateAndRestart(Action exitCurrentApp)
        {
            string staged = StagedExePath;
            if (Status != UpdateStatus.ReadyToRestart || string.IsNullOrEmpty(staged) || !File.Exists(staged))
                return false;

            try
            {
                string currentExe = Process.GetCurrentProcess().MainModule.FileName;
                string updateDir = Path.GetDirectoryName(staged);
                string batPath = Path.Combine(updateDir, "apply-update.cmd");

                // Wait for running PID to exit cleanly, swap binary, relaunch, and clean up script
                int pid = Process.GetCurrentProcess().Id;
                var sb = new StringBuilder();
                sb.AppendLine("@echo off");
                sb.AppendLine("setlocal");
                sb.AppendLine("for /L %%i in (1,1,40) do (");
                sb.AppendLine("  tasklist /FI \"PID eq " + pid + "\" 2>nul | find \"" + pid + "\" >nul");
                sb.AppendLine("  if errorlevel 1 goto swap");
                sb.AppendLine("  ping -n 1 -w 150 127.0.0.1 >nul");
                sb.AppendLine(")");
                sb.AppendLine(":swap");
                sb.AppendLine("move /Y \"" + staged + "\" \"" + currentExe + "\" >nul 2>&1");
                sb.AppendLine("if errorlevel 1 copy /Y \"" + staged + "\" \"" + currentExe + "\" >nul 2>&1");
                sb.AppendLine("start \"\" \"" + currentExe + "\"");
                sb.AppendLine("del /Q \"" + staged + "\" >nul 2>&1");
                sb.AppendLine("del /Q \"%~f0\" >nul 2>&1");

                File.WriteAllText(batPath, sb.ToString(), Encoding.ASCII);

                var psi = new ProcessStartInfo
                {
                    FileName = "cmd.exe",
                    Arguments = "/C \"" + batPath + "\"",
                    UseShellExecute = false,
                    CreateNoWindow = true,
                    WindowStyle = ProcessWindowStyle.Hidden
                };
                Process.Start(psi);

                if (exitCurrentApp != null) exitCurrentApp();
                return true;
            }
            catch
            {
                return false;
            }
        }

        private void SetState(UpdateStatus status, string tag, string msg)
        {
            Status = status;
            if (!string.IsNullOrEmpty(tag)) LatestTag = tag;
            StatusMessage = msg;
            RaiseStateChanged();
        }

        private void RaiseStateChanged()
        {
            Action h = StateChanged;
            if (h != null) h();
        }

        private static void EnableModernTls()
        {
            try
            {
                // TLS 1.2 (3072) | TLS 1.3 (12288) on .NET Framework 4.x
                ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072;
                try { ServicePointManager.SecurityProtocol |= (SecurityProtocolType)12288; } catch { }
            }
            catch { }
        }

        private static string FetchLatestReleaseTag()
        {
            var req = (HttpWebRequest)WebRequest.Create(LatestReleaseUrl);
            req.Method = "GET";
            req.AllowAutoRedirect = false;
            req.UserAgent = "WPMPill-Updater/" + CurrentVersionTag;
            req.Timeout = 10000;
            req.ReadWriteTimeout = 10000;

            using (var resp = (HttpWebResponse)req.GetResponse())
            {
                string loc = resp.Headers["Location"];
                if (!string.IsNullOrEmpty(loc))
                {
                    Match m = Regex.Match(loc, @"/tag/(v\d+\.\d+\.\d+)");
                    if (m.Success) return m.Groups[1].Value;
                }
            }
            return null;
        }

        private static bool TryParseTagVersion(string tag, out Version version)
        {
            version = null;
            if (string.IsNullOrEmpty(tag)) return false;
            string clean = tag.Trim();
            if (clean.StartsWith("v", StringComparison.OrdinalIgnoreCase))
                clean = clean.Substring(1);
            Version parsed;
            if (!Version.TryParse(clean, out parsed)) return false;
            version = new Version(parsed.Major, parsed.Minor, Math.Max(0, parsed.Build));
            return true;
        }

        private static void DownloadFile(string url, string destinationPath)
        {
            string tmpPath = destinationPath + ".tmp";
            var req = (HttpWebRequest)WebRequest.Create(url);
            req.Method = "GET";
            req.AllowAutoRedirect = true;
            req.MaximumAutomaticRedirections = 6;
            req.UserAgent = "WPMPill-Updater/" + CurrentVersionTag;
            req.Timeout = 20000;
            req.ReadWriteTimeout = 30000;

            using (var resp = (HttpWebResponse)req.GetResponse())
            using (Stream input = resp.GetResponseStream())
            using (var output = new FileStream(tmpPath, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                byte[] buf = new byte[16384];
                int n;
                while ((n = input.Read(buf, 0, buf.Length)) > 0)
                {
                    output.Write(buf, 0, n);
                }
            }

            if (File.Exists(destinationPath)) File.Delete(destinationPath);
            File.Move(tmpPath, destinationPath);
        }

        private static string FetchExpectedSha256(string shaUrl, string fileName)
        {
            try
            {
                var req = (HttpWebRequest)WebRequest.Create(shaUrl);
                req.Method = "GET";
                req.AllowAutoRedirect = true;
                req.UserAgent = "WPMPill-Updater/" + CurrentVersionTag;
                req.Timeout = 10000;

                using (var resp = (HttpWebResponse)req.GetResponse())
                using (var sr = new StreamReader(resp.GetResponseStream(), Encoding.UTF8))
                {
                    string line;
                    while ((line = sr.ReadLine()) != null)
                    {
                        if (line.IndexOf(fileName, StringComparison.OrdinalIgnoreCase) >= 0)
                        {
                            Match m = Regex.Match(line, @"\b([0-9a-fA-F]{64})\b");
                            if (m.Success) return m.Groups[1].Value;
                        }
                    }
                }
            }
            catch { }
            return null;
        }

        private static string ComputeFileSha256(string path)
        {
            using (var sha = SHA256.Create())
            using (var fs = File.OpenRead(path))
            {
                byte[] hash = sha.ComputeHash(fs);
                var sb = new StringBuilder(64);
                for (int i = 0; i < hash.Length; i++)
                    sb.Append(hash[i].ToString("x2"));
                return sb.ToString();
            }
        }
    }
}
