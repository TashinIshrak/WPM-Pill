#pragma once

#include <atomic>
#include <functional>
#include <mutex>
#include <string>
#include <thread>

namespace wpmpill {

enum class UpdateStatus : int {
    Idle = 0,
    Checking = 1,
    UpToDate = 2,
    Downloading = 3,
    ReadyToRestart = 4,
    Error = 5
};

/**
 * Zero-rate-limit GitHub release auto-updater for Linux (AppImage, portable tar.gz, or .deb).
 * - Zero extra shared-library deps: uses built-in GLib GChecksum (SHA-256) + curl/wget subprocess.
 * - Resolves latest tag via releases/latest redirect (never hits GitHub REST API limits).
 * - Verifies SHA-256 against WPMPill-Linux-vX.Y.Z.sha256.txt before staging.
 * - On Click to Restart, atomically swaps the running AppImage (or binary) and relaunches cleanly.
 */
class AutoUpdater {
public:
    AutoUpdater();
    ~AutoUpdater();

    static std::string currentVersionTag();

    void checkInBackground(bool autoDownload);
    bool applyUpdateAndRestart(std::function<void()> exitCurrentApp);

    UpdateStatus status() const;
    std::string latestTag() const;
    std::string statusMessage() const;

    std::function<void()> onStateChanged;

private:
    enum class StagedKind { None, AppImageSwap, TarSwap, StandaloneAppImage };

    void runCheckAndDownload(bool autoDownload);
    void setState(UpdateStatus st, const std::string& tag, const std::string& msg);
    void notifyStateChanged();

    mutable std::mutex mutex_;
    std::atomic<bool> busy_{false};
    std::atomic<bool> shuttingDown_{false};
    std::thread worker_;

    UpdateStatus status_ = UpdateStatus::Idle;
    std::string latestTag_;
    std::string statusMessage_;
    std::string stagedPath_;
    std::string targetPath_;
    StagedKind stagedKind_ = StagedKind::None;
};

}  // namespace wpmpill
