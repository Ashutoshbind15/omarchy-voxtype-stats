# Voxtype Stats for Omarchy

Local voxtype talk-time on the Omarchy bar: today's words, pace, where takes landed, and a 14-day chart. Counts only. No transcripts, window titles, or network.

It is a `bar-widget` with a nested panel. It does not replace the Dictation indicator.

![Voxtype Stats across three Omarchy themes](assets/themes.png)

The panel follows the active theme. Same layout, same counts, three palettes.

## Requirements

- [Omarchy](https://omarchy.org) 4 (Quattro) — Quickshell bar
- [voxtype](https://github.com/omarchy/voxtype) (AI Dictation tool on Omarchy)
- `python3` and `hyprctl` (stock on Omarchy)

No sudo or pkexec. The plugin never writes Hyprland, `shell.json`, or `~/.config/voxtype/config.toml`. You point voxtype at the two collector scripts yourself.

## Install

```sh
omarchy plugin add https://github.com/Ashutoshbind15/omarchy-voxtype-stats.git --enable
```

The pill starts in the center section. Move it if you want:

```sh
omarchy bar move io.github.ashutoshbind15.omarchy-voxtype-stats --section right
```

Counts stay at zero until voxtype runs the collector on each take. Add these two keys to `~/.config/voxtype/config.toml`. Voxtype keeps one command per key, so this is a replace unless you already have hooks — then compose them (next section).

```sh
PLUGIN="$HOME/.config/omarchy/plugins/io.github.ashutoshbind15.omarchy-voxtype-stats"
printf 'pre_recording_command = "%s/collector/session-start"\n' "$PLUGIN"
printf 'command = "%s/collector/log"\n' "$PLUGIN"
```

Paste the printed lines into the right sections:

```toml
[output]
pre_recording_command = "/home/you/.config/omarchy/plugins/io.github.ashutoshbind15.omarchy-voxtype-stats/collector/session-start"

[output.post_process]
command = "/home/you/.config/omarchy/plugins/io.github.ashutoshbind15.omarchy-voxtype-stats/collector/log"
timeout_ms = 2000
```

Then `systemctl --user try-restart voxtype.service`.

After adding or renaming QML files, run `omarchy restart shell` once so Qt picks up the new directory listing.

To confirm the post-process hook without dictating:

```sh
echo hello world | ~/.config/omarchy/plugins/io.github.ashutoshbind15.omarchy-voxtype-stats/collector/log
```

That should print `hello world` and bump the snapshot.

### If you already have voxtype hooks

`voxtype setup compositor` sets `pre_recording_command` (Hyprland submap) and `post_output_command` (reset). This plugin does not use `post_output_command`. Keep that one.

For a key you already filled, keep your command and add the collector. `session-start` and `log` both exit 0 on failure so they should not break recording.

```toml
[output]
pre_recording_command = "hyprctl dispatch submap voxtype_recording; /home/you/.config/omarchy/plugins/io.github.ashutoshbind15.omarchy-voxtype-stats/collector/session-start"

[output.post_process]
# log echoes stdin unchanged, so an LLM (or sed) can run first
command = "ollama run llama3.2:1b 'Clean up:' | /home/you/.config/omarchy/plugins/io.github.ashutoshbind15.omarchy-voxtype-stats/collector/log"
timeout_ms = 45000
```

Raise `timeout_ms` if the first command is slow. Drop the extra command if you only want counts.

## Counting live (streaming) dictation

The hooks above only see batch takes. In streaming ("live") mode, for example Parakeet with `streaming = true`, voxtype types the text as you speak and never runs `[output.post_process]`, so those words are not counted. The panel says so at the bottom.

To count them, turn on **voxtype history** (opt-in):

```sh
voxtype history enable
voxtype history retention 2
systemctl --user try-restart voxtype.service
```

Voxtype history is voxtype's own record of each dictation, batch and live, kept in `~/.local/share/voxtype/history/` (one file per day). It holds the text you dictated, so it is private to you (mode 0600) and voxtype deletes it after the retention period. This plugin keeps its own 42 days of counts, so voxtype only needs to keep the text until the plugin has counted it. Keep 2–3 days: voxtype counts today as the first retained day and prunes older days when it starts and once a day, so with 1 a take just before midnight can be pruned before the plugin counts it. Use `voxtype history retention 0` only if you want voxtype to keep your text forever.

If you run a second voxtype daemon with its own config (for example one for live mode), turn history on in that config too.

Once history is on, the panel says "Counting from voxtype history, including live (streaming) dictation." and:

- The plugin counts every delivered take from history: words, speaking time (voxtype's recorded audio length, which leaves out transcription time), and the app it went to. Live takes carry no app, so they land in Other.
- While `[history] enabled = true` is in `~/.config/voxtype/config.toml`, the post-process hook only passes text through: it writes nothing and adds nothing, so batch takes are not counted twice. It checks that config on every take, before it reads the text, so turning history off makes it count again at once. Keep the hooks in place.
- Each day voxtype still holds is recounted from scratch, so recounting never adds anything twice. On the day you turn history on, that day's count restarts from what history holds (batch takes the hook counted earlier that day are dropped).
- Counts update when the bar loads, when you open the panel, and every two minutes while history is on. No extra daemon or service runs.

If a future voxtype writes a history format the plugin does not know, it says so and goes back to counting batch takes through the hook rather than showing wrong numbers.

## Usage

- Left-click the pill to open or close the panel.
- Escape closes it.
- Click a destination row or a day bar to inspect that slice.
- Shell routes:

```sh
omarchy-shell shell summon io.github.ashutoshbind15.omarchy-voxtype-stats '{}'
omarchy-shell shell hide io.github.ashutoshbind15.omarchy-voxtype-stats
```

The bar shows the talk-time icon. The panel shows today's words, WPM, six destination buckets (Browser, Editor, Terminal, Chat, Agent, Other), and the last 14 days. Daily rows are kept for 42 days.

Destinations come from the Hyprland class at recording start. Super+agent windows (`org.omarchy.agent`) land in Agent. A CLI agent inside a normal terminal stays Terminal.

## Privacy

- Snapshot: `~/.local/state/io.github.ashutoshbind15.omarchy-voxtype-stats/session.json` — counts, seconds, destination ids, day keys. The bar and collector refuse a file over 64 KiB and cap the day and destination arrays they walk.
- Scratch: `$XDG_RUNTIME_DIR/io.github.ashutoshbind15.omarchy-voxtype-stats/take-start` — epoch + class.
- The collector never writes the transcript, clipboard, or window titles. Stdin is counted in a 0600 temp file under `$XDG_RUNTIME_DIR` (first 256 KiB; the rest is still echoed) and deleted before the snapshot is updated. An EXIT/INT/TERM/HUP trap removes that file if voxtype's `timeout_ms` or a signal interrupts the hook. In history mode the hook writes nothing: it checks voxtype's config before reading stdin and then only passes it through.
- Voxtype history, if you turn it on, is voxtype's file, not the plugin's: voxtype stores your text there for the retention period you set. Only `collector/history.py` reads it. It counts words in memory and writes counts only to the snapshot above; it never copies, logs, or prints the text, and the bar itself never opens those files. It reads only regular files (no symlinks), the newest 7 day files one at a time, and at most 8 MiB and 20,000 entries of each.
- To learn whether history is on, `collector/history.py` runs `voxtype history status --json` (never the typing path), reading at most 64 KiB of its output for at most 5 seconds.
- Speaking time per take: in hook mode, from recording start to the hook, capped at your `[audio] max_duration_secs` (300 if unset). In history mode, voxtype's recorded audio length.



## Remove

Take the two keys out of `~/.config/voxtype/config.toml` (or put your old commands back), then:

```sh
omarchy plugin remove io.github.ashutoshbind15.omarchy-voxtype-stats
```

Optionally:

```sh
rm -rf ~/.local/state/io.github.ashutoshbind15.omarchy-voxtype-stats
```



## Tests

```sh
./test/talk-stats-test.sh
```

Node checks `StatsModel.js`. Python and the collector check WPM hold, date rollover, the 42-day cap, destination tokens, stdin passthrough, stdin/snapshot size caps, temp-file cleanup on timeout, the python-failure path, and the `max_duration_secs` cap. With synthetic history files in temp dirs (never your real history) and a fake `voxtype`, they check that history mode counts batch and live takes once each, skips undelivered and unknown-format entries, leaves symlinks alone, stays bounded on huge files, gives the same result when rerun, that the hook stops counting while history is on in voxtype's config (and counts again once it is off), that state files are created 0600, and that `max_duration_secs` is read as TOML.

## License

MIT — see [LICENSE](LICENSE).