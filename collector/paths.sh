# Shared plugin id. Directory, bar widget, moduleName, and XDG paths use this.
# Keep it in lockstep with manifest.json.
PLUGIN_ID="io.github.ashutoshbind15.omarchy-voxtype-stats"

# Bytes of stdin stored for wc. The rest is still echoed. Keep in lockstep
# with the comment in collector/log. Snapshot caps live in StatsModel.js
# and collector/update.py (SNAPSHOT_MAX_BYTES).
MAX_STDIN_BYTES=262144
