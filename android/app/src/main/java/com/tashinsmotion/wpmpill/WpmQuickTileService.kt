package com.tashinsmotion.wpmpill

import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Android Quick Settings Tile allowing one-tap Pause / Resume of WPMPill from the pull-down shade.
 */
class WpmQuickTileService : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        syncTile()
    }

    override fun onClick() {
        super.onClick()
        val settings = SettingsStore.get(this)
        SettingsStore.notifyPausedChanged(this, !settings.paused)
        syncTile()
    }

    private fun syncTile() {
        val tile = qsTile ?: return
        val paused = SettingsStore.get(this).paused
        tile.state = if (paused) Tile.STATE_INACTIVE else Tile.STATE_ACTIVE
        tile.label = "WPMPill"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            tile.subtitle = if (paused) "Paused" else "Active"
        }
        tile.updateTile()
    }
}
