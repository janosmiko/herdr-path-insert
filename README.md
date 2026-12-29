# herdr-path-insert

A [Herdr](https://herdr.dev) plugin that finds a file or directory with fzf and inserts its path into the focused pane.

The picker opens in a popup and starts in the directory of the focused pane. The plugin does not press Enter and does not quote the path.

## Requirements

fzf 0.46 or later, fd, jq, perl, bash.

## Install

```sh
herdr plugin install janosmiko/herdr-path-insert
```

Add a key to `~/.config/herdr/config.toml`:

```toml
[[keys.command]]
key = "prefix+f"
type = "plugin_action"
command = "janosmiko.herdr-path-insert.open"
description = "insert file path"
```

Then run `herdr server reload-config`.

## Picker keys

| Key | Action |
|---|---|
| `Enter` | Insert the path |
| `Ctrl-U` | Search the parent directory |
| `Ctrl-T` | Search the home directory |
| `Ctrl-O` | Search the directory typed as the query |
| `Ctrl-X` | Show or hide hidden files |
| `Esc` | Close |

Among equal matches, the newest files come first. In a large directory, this order is exact only for the top three levels.

In a project, the list follows links. From the home directory or a full path, it does not. From home it also skips `~/Library`.

## Custom keys

Add keys for your own directories to `bindings.conf` in the plugin config directory. This command prints the directory:

```sh
herdr plugin config-dir janosmiko.herdr-path-insert
```

Write one `key = directory` per line:

```
# fzf key = directory
ctrl-s = ~/Notes
alt-p = ~/Projects
```

The picker reads the file each time it opens and shows the keys in its header. Use the key names from the "AVAILABLE KEYS" section of `man fzf`. A custom key replaces the fzf or plugin action on the same key, for example `ctrl-n` (next item).

## Develop

```sh
make check   # shellcheck and bats
make link    # link this checkout into Herdr
make hooks   # run make check before each commit
```
