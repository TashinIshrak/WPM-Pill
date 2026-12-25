#include "auto_updater.hpp"
#include "settings.hpp"

#include <algorithm>
#include <array>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <glib.h>
#include <regex>
#include <sstream>
#include <sys/stat.h>
#include <sys/wait.h>
#include <tuple>
#include <unistd.h>
#include <vector>

#ifndef WPMPILL_VERSION
#define WPMPILL_VERSION "1.6.0"
#endif

namespace fs = std::filesystem;

namespace wpmpill {

namespace {

constexpr const char* kLatestReleaseUrl = "https://github.com/TashinIshrak/WPM-Pill/releases/latest";
constexpr const char* kDownloadBase = "https://github.com/TashinIshrak/WPM-Pill/releases/download/";

std::string cacheBaseDir() {
    const char* xdg = std::getenv("XDG_CACHE_HOME");
    if (xdg && xdg[0] != '\0') return std::string(xdg);
    const char* home = std::getenv("HOME");
    if (home && home[0] != '\0') return std::string(home) + "/.cache";
    return "/tmp";
}

std::string downloadsDir() {
    const char* home = std::getenv("HOME");
    if (home && home[0] != '\0') {
        fs::path d = fs::path(home) / "Downloads";
        if (fs::exists(d)) return d.string();
        return std::string(home);
    }
    return "/tmp";
}

std::string shellQuote(const std::string& s) {
    std::string out = "'";
    for (char c : s) {
        if (c == '\'') out += "'\\''";
        else out += c;
    }
    out += "'";
    return out;
}

bool parseSemver(const std::string& raw, std::tuple<int, int, int>& out) {
    std::string s = raw;
    while (!s.empty() && std::isspace(static_cast<unsigned char>(s.front()))) s.erase(s.begin());
    while (!s.empty() && std::isspace(static_cast<unsigned char>(s.back()))) s.pop_back();
    if (!s.empty() && (s[0] == 'v' || s[0] == 'V')) s.erase(0, 1);

    int maj = 0, min = 0, pat = 0;
    if (std::sscanf(s.c_str(), "%d.%d.%d", &maj, &min, &pat) >= 2) {
        out = {maj, min, pat};
        return true;
    }
    return false;
}

bool commandExists(const char* name) {
    gchar* found = g_find_program_in_path(name);
    if (!found) return false;
    g_free(found);
    return true;
}

bool runCapture(const std::vector<std::string>& args, std::string& output) {
    output.clear();
    int pipefd[2]{-1, -1};
    if (::pipe(pipefd) != 0) return false;

    pid_t pid = ::fork();
    if (pid < 0) {
        ::close(pipefd[0]);
        ::close(pipefd[1]);
        return false;
    }
    if (pid == 0) {
        ::close(pipefd[0]);
        ::dup2(pipefd[1], STDOUT_FILENO);
        ::dup2(pipefd[1], STDERR_FILENO);
        ::close(pipefd[1]);
        std::vector<char*> argv;
        argv.reserve(args.size() + 1);
        for (const auto& a : args) argv.push_back(const_cast<char*>(a.c_str()));
        argv.push_back(nullptr);
        ::execvp(argv[0], argv.data());
        ::_exit(127);
    }

    ::close(pipefd[1]);
    char buf[4096];
    ssize_t n = 0;
    while ((n = ::read(pipefd[0], buf, sizeof(buf))) > 0) {
        output.append(buf, static_cast<size_t>(n));
    }
    ::close(pipefd[0]);

    int status = 0;
    ::waitpid(pid, &status, 0);
    return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

bool runQuiet(const std::vector<std::string>& args) {
    std::string ignored;
    return runCapture(args, ignored);
}

std::string fetchLatestTag() {
    std::string out;
    if (commandExists("curl")) {
        runCapture({"curl", "-sSI", "--max-time", "10", "-A", "WPMPill-Updater", kLatestReleaseUrl}, out);
    } else if (commandExists("wget")) {
        runCapture({"wget", "--max-redirect=0", "--timeout=10", "-S", "-O", "/dev/null", kLatestReleaseUrl}, out);
    } else {
        return "";
    }

    std::regex re("/tag/(v[0-9]+\\.[0-9]+\\.[0-9]+)");
    std::smatch m;
    if (std::regex_search(out, m, re)) {
        return m[1].str();
    }
    return "";
}

bool downloadUrlToFile(const std::string& url, const std::string& destPath) {
    const std::string tmpPath = destPath + ".tmp";
    bool ok = false;
    if (commandExists("curl")) {
        ok = runQuiet({"curl", "-fsSL", "--max-time", "45", "-A", "WPMPill-Updater", "-o", tmpPath, url});
    } else if (commandExists("wget")) {
        ok = runQuiet({"wget", "-q", "--timeout=45", "-O", tmpPath, url});
    }
    if (!ok || !fs::exists(tmpPath)) {
        std::error_code ec;
        fs::remove(tmpPath, ec);
        return false;
    }
    std::error_code ec;
    fs::rename(tmpPath, destPath, ec);
    if (ec) {
        fs::remove(tmpPath, ec);
        return false;
    }
    return true;
}

std::string fetchExpectedSha256(const std::string& shaUrl, const std::string& fileName) {
    std::string text;
    bool ok = false;
    if (commandExists("curl")) {
        ok = runCapture({"curl", "-fsSL", "--max-time", "10", "-A", "WPMPill-Updater", shaUrl}, text);
    } else if (commandExists("wget")) {
        ok = runCapture({"wget", "-q", "--timeout=10", "-O-", shaUrl}, text);
    }
    if (!ok) return "";

    std::istringstream ss(text);
    std::string line;
    std::regex hexRe("\\b([0-9a-fA-F]{64})\\b");
    while (std::getline(ss, line)) {
        if (line.find(fileName) != std::string::npos) {
            std::smatch m;
            if (std::regex_search(line, m, hexRe)) {
                return m[1].str();
            }
        }
    }
    return "";
}

std::string computeFileSha256(const std::string& path) {
    std::ifstream in(path, std::ios::binary);
    if (!in.is_open()) return "";

    GChecksum* sum = g_checksum_new(G_CHECKSUM_SHA256);
    std::array<unsigned char, 16384> buf{};
    while (in.good()) {
        in.read(reinterpret_cast<char*>(buf.data()), static_cast<std::streamsize>(buf.size()));
        const std::streamsize got = in.gcount();
        if (got > 0) {
            g_checksum_update(sum, buf.data(), static_cast<gssize>(got));
        }
    }
    std::string hex = g_checksum_get_string(sum);
    g_checksum_free(sum);
    return hex;
}

std::string toLowerAscii(std::string s) {
    std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return s;
}

bool isDirWritable(const fs::path& dir) {
    return ::access(dir.c_str(), W_OK) == 0;
}

}  // namespace

AutoUpdater::AutoUpdater() {
    statusMessage_ = "Current version · " + currentVersionTag();
}

AutoUpdater::~AutoUpdater() {
    shuttingDown_.store(true, std::memory_order_relaxed);
    if (worker_.joinable()) {
        worker_.detach();
    }
}

std::string AutoUpdater::currentVersionTag() {
    std::string v = WPMPILL_VERSION;
    if (!v.empty() && v[0] != 'v') v = "v" + v;
    return v;
}

UpdateStatus AutoUpdater::status() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return status_;
}

std::string AutoUpdater::latestTag() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return latestTag_;
}

std::string AutoUpdater::statusMessage() const {
    std::lock_guard<std::mutex> lock(mutex_);
    return statusMessage_;
}

void AutoUpdater::checkInBackground(bool autoDownload) {
    if (busy_.exchange(true)) return;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (status_ == UpdateStatus::ReadyToRestart && !stagedPath_.empty() && fs::exists(stagedPath_)) {
            busy_.store(false);
            notifyStateChanged();
            return;
        }
    }

    setState(UpdateStatus::Checking, latestTag(), "Checking for updates...");

    if (worker_.joinable()) {
        worker_.detach();
    }
    worker_ = std::thread([this, autoDownload]() {
        runCheckAndDownload(autoDownload);
    });
}

void AutoUpdater::runCheckAndDownload(bool autoDownload) {
    struct BusyReset {
        std::atomic<bool>& flag;
        ~BusyReset() { flag.store(false); }
    } reset{busy_};

    const std::string tag = fetchLatestTag();
    std::tuple<int, int, int> remoteVer{}, localVer{};
    if (tag.empty() || !parseSemver(tag, remoteVer) || !parseSemver(WPMPILL_VERSION, localVer)) {
        setState(UpdateStatus::Error, latestTag(), "Could not check for updates");
        return;
    }

    if (remoteVer <= localVer) {
        setState(UpdateStatus::UpToDate, tag, "Up to date · " + currentVersionTag());
        return;
    }

    if (!autoDownload) {
        setState(UpdateStatus::Idle, tag, "Update available: " + tag);
        return;
    }

    setState(UpdateStatus::Downloading, tag, "Downloading " + tag + "...");

    const char* appImageEnv = std::getenv("APPIMAGE");
    const std::string exePath = AppSettings::resolvedExecutablePath();
    std::string assetName;
    std::string stagedPath;
    std::string targetPath;
    StagedKind kind = StagedKind::None;

    if (appImageEnv && appImageEnv[0] != '\0' && isDirWritable(fs::path(appImageEnv).parent_path())) {
        // Running as a portable AppImage in a writable folder -> atomic in-place AppImage swap!
        assetName = "WPMPill-Linux.AppImage";
        targetPath = appImageEnv;
        stagedPath = (fs::path(appImageEnv).parent_path() / (".WPMPill-" + tag + ".AppImage.new")).string();
        kind = StagedKind::AppImageSwap;
    } else if (isDirWritable(fs::path(exePath).parent_path())) {
        // User-space portable install (e.g. ~/.local/bin/wpmpill) -> swap binary from tar.gz
        assetName = "WPMPill-Linux.tar.gz";
        targetPath = exePath;
        fs::path updDir = fs::path(cacheBaseDir()) / "wpmpill" / "update";
        std::error_code ec;
        fs::create_directories(updDir, ec);
        stagedPath = (updDir / ("WPMPill-Linux-" + tag + ".tar.gz")).string();
        kind = StagedKind::TarSwap;
    } else {
        // System-wide read-only install (e.g. /usr/bin/wpmpill from .deb) -> stage portable AppImage in ~/Downloads
        assetName = "WPMPill-Linux.AppImage";
        fs::path dlDir(downloadsDir());
        stagedPath = (dlDir / ("WPMPill-Linux-" + tag + ".AppImage")).string();
        targetPath = stagedPath;
        kind = StagedKind::StandaloneAppImage;
    }

    const std::string assetUrl = std::string(kDownloadBase) + tag + "/" + assetName;
    const std::string shaUrl = std::string(kDownloadBase) + tag + "/WPMPill-Linux-" + tag + ".sha256.txt";

    if (!downloadUrlToFile(assetUrl, stagedPath)) {
        setState(UpdateStatus::Error, tag, "Download failed · offline?");
        return;
    }

    const std::string expectedHash = fetchExpectedSha256(shaUrl, assetName);
    if (!expectedHash.empty()) {
        const std::string actualHash = computeFileSha256(stagedPath);
        if (actualHash.empty() || toLowerAscii(actualHash) != toLowerAscii(expectedHash)) {
            std::error_code ec;
            fs::remove(stagedPath, ec);
            setState(UpdateStatus::Error, tag, "Checksum mismatch for " + tag);
            return;
        }
    }

    if (kind == StagedKind::AppImageSwap || kind == StagedKind::StandaloneAppImage) {
        ::chmod(stagedPath.c_str(), 0755);
    }

    {
        std::lock_guard<std::mutex> lock(mutex_);
        stagedPath_ = stagedPath;
        targetPath_ = targetPath;
        stagedKind_ = kind;
    }

    setState(UpdateStatus::ReadyToRestart, tag, "This app has been updated to " + tag + " — Click to restart");
}

bool AutoUpdater::applyUpdateAndRestart(std::function<void()> exitCurrentApp) {
    std::string staged, target;
    StagedKind kind = StagedKind::None;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        if (status_ != UpdateStatus::ReadyToRestart || stagedPath_.empty() || !fs::exists(stagedPath_)) {
            return false;
        }
        staged = stagedPath_;
        target = targetPath_;
        kind = stagedKind_;
    }

    const pid_t myPid = ::getpid();
    std::ostringstream script;
    script << "PID=" << myPid << "\n"
           << "i=0\n"
           << "while kill -0 \"$PID\" 2>/dev/null && [ $i -lt 50 ]; do sleep 0.1; i=$((i+1)); done\n";

    if (kind == StagedKind::AppImageSwap) {
        script << "chmod +x " << shellQuote(staged) << "\n"
               << "mv -f " << shellQuote(staged) << " " << shellQuote(target) << "\n"
               << "nohup " << shellQuote(target) << " >/dev/null 2>&1 &\n";
    } else if (kind == StagedKind::TarSwap) {
        const std::string tmpDir = (fs::path(cacheBaseDir()) / "wpmpill" / ("extract_" + std::to_string(myPid))).string();
        script << "rm -rf " << shellQuote(tmpDir) << " && mkdir -p " << shellQuote(tmpDir) << "\n"
               << "if tar -xzf " << shellQuote(staged) << " -C " << shellQuote(tmpDir) << "; then\n"
               << "  NEWBIN=$(find " << shellQuote(tmpDir) << " -maxdepth 2 -type f -name wpmpill | head -n 1)\n"
               << "  if [ -n \"$NEWBIN\" ]; then\n"
               << "    install -m 755 \"$NEWBIN\" " << shellQuote(target) << "\n"
               << "    nohup " << shellQuote(target) << " >/dev/null 2>&1 &\n"
               << "  fi\n"
               << "fi\n"
               << "rm -rf " << shellQuote(tmpDir) << " " << shellQuote(staged) << "\n";
    } else if (kind == StagedKind::StandaloneAppImage) {
        script << "chmod +x " << shellQuote(staged) << "\n"
               << "nohup " << shellQuote(staged) << " >/dev/null 2>&1 &\n";
    } else {
        return false;
    }

    pid_t child = ::fork();
    if (child == 0) {
        ::setsid();
        const std::string cmd = script.str();
        ::execl("/bin/sh", "sh", "-c", cmd.c_str(), static_cast<char*>(nullptr));
        ::_exit(127);
    }
    if (child < 0) return false;

    if (exitCurrentApp) exitCurrentApp();
    return true;
}

void AutoUpdater::setState(UpdateStatus st, const std::string& tag, const std::string& msg) {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        status_ = st;
        if (!tag.empty()) latestTag_ = tag;
        statusMessage_ = msg;
    }
    notifyStateChanged();
}

void AutoUpdater::notifyStateChanged() {
    if (shuttingDown_.load(std::memory_order_relaxed)) return;
    g_idle_add(
        [](gpointer data) -> gboolean {
            auto* self = static_cast<AutoUpdater*>(data);
            if (!self->shuttingDown_.load(std::memory_order_relaxed) && self->onStateChanged) {
                self->onStateChanged();
            }
            return G_SOURCE_REMOVE;
        },
        this
    );
}

}  // namespace wpmpill
