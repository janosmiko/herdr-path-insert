#!/usr/bin/env bash
set -euo pipefail

CONFIG=${HERDR_PLUGIN_CONFIG_DIR:-}/bindings.conf
keys=() dirs=()

fail() {
  printf '%s\n' "$1" >&2
  # Without the pause, the popup closes before the error is visible.
  read -rsn1 -p 'Press a key to close.' || true
  exit 2
}

trim() {
  local s=$1
  s=${s#"${s%%[![:space:]]*}"}
  printf '%s' "${s%"${s##*[![:space:]]}"}"
}

load_bindings() {
  local line key dir
  [[ -f $CONFIG ]] || return 0
  while IFS= read -r line || [[ -n $line ]]; do
    line=$(trim "$line")
    [[ -z $line || $line == \#* ]] && continue
    key=$(trim "${line%%=*}")
    dir=$(trim "${line#*=}")
    [[ $line == *=* && -n $key && -n $dir ]] || fail "$CONFIG: expected \"key = directory\", got: $line"
    keys+=("$key")
    dirs+=("$dir")
  done <"$CONFIG"
}

expand() { printf '%s' "${1/#\~/$HOME}"; }

# The search root and the switches live in the fzf prompt, so the helper modes read them back from FZF_PROMPT.
HIDDEN='hidden: ' NEWEST='newest: '
hidden='' order='' dir_prompt=${FZF_PROMPT:-.> }
[[ $dir_prompt != "$HIDDEN"* ]] || { hidden=$HIDDEN; dir_prompt=${dir_prompt#"$HIDDEN"}; }
[[ $dir_prompt != "$NEWEST"* ]] || { order=$NEWEST; dir_prompt=${dir_prompt#"$NEWEST"}; }
root() { printf '%s' "${dir_prompt%> }"; }

# The ":" form takes the rest of the line, so the directory can contain parentheses.
prompt() { printf 'change-prompt:%s> ' "$hidden$order$1"; }
go() { printf 'clear-query+'; prompt "$1"; }

list() {
  local r abs fd=fd opts=(--type f --type d --exclude .git)
  r=$(root)
  # Debian and Ubuntu install fd as fdfind.
  command -v fd >/dev/null || fd=fdfind
  abs=$(cd "$r" && pwd -P)
  # Following links from home can walk the whole disk: Wine links z: to /.
  if [[ $r == /* || $HOME/ == "${abs%/}/"* ]]; then
    opts+=(--type l)
    [[ $abs != "$HOME" ]] || opts+=(--exclude /Library)
  else
    opts+=(--follow)
  fi
  [[ -z $hidden ]] || opts+=(--hidden)
  # fd with no path prints "foo", with "." it prints "./foo".
  [[ $r == . ]] || opts+=(. "$r")
  if [[ -z $order ]]; then "$fd" "${opts[@]}"
  else
    # With -0, fd prints "./foo" even with no path.
    # One perl process reads all the times. stat takes other flags on macOS than on Linux, and is 3 times slower.
    "$fd" -0 "${opts[@]}" | perl -0ne 'chomp; s|^\./||; print +(lstat)[9] // 0, " $_\n"' | LC_ALL=C sort -rn | cut -d' ' -f2-
  fi
}

pick() {
  local ctx=${HERDR_PLUGIN_CONTEXT_JSON:-null} pane cwd i hint path status=0
  local header='' used=' ' binds=()
  pane=$(jq -r '.focused_pane_id // empty' <<<"$ctx")
  cwd=$(jq -r '.focused_pane_cwd // .workspace_cwd // empty' <<<"$ctx")
  [[ -n $pane ]] || fail 'No focused pane.'
  cd "${cwd:-.}" || fail "Cannot open $cwd"

  load_bindings
  for ((i = 0; i < ${#keys[@]}; i++)); do
    hint="${keys[i]}: ${dirs[i]}"
    [[ -d $(expand "${dirs[i]}") ]] || hint+=' (missing)'
    header+=" | $hint"
    used+="${keys[i]} "
    binds+=(--bind "${keys[i]}:transform(bash \"\$PATH_INSERT\" --go $((i + 1)))+reload(bash \"\$PATH_INSERT\" --list)")
  done
  for hint in 'ctrl-x: hidden files' 'ctrl-r: sort by time' 'ctrl-o: search the dir typed as query' 'ctrl-t: home dir' 'ctrl-u: parent dir'; do
    [[ $used == *" ${hint%%:*} "* ]] || header=" | $hint$header"
  done

  # The shell that fzf starts expands $PATH_INSERT, so an install path with parentheses cannot break a binding.
  # fzf uses the last binding of a key, so the custom bindings come after the built-in ones.
  # bash 3.2 on macOS rejects an empty array under "set -u", hence the ${binds[@]+...}.
  # shellcheck disable=SC2016
  path=$(FZF_DEFAULT_COMMAND='bash "$PATH_INSERT" --list' fzf --height=100% --scheme=path --tiebreak=begin,length --prompt '.> ' \
    --header "${header# | }" \
    --bind 'ctrl-u:transform(bash "$PATH_INSERT" --up)+reload(bash "$PATH_INSERT" --list)' \
    --bind 'ctrl-t:transform(bash "$PATH_INSERT" --home)+reload(bash "$PATH_INSERT" --list)' \
    --bind 'ctrl-o:transform(bash "$PATH_INSERT" --cd)+reload(bash "$PATH_INSERT" --list)' \
    --bind 'ctrl-r:transform(bash "$PATH_INSERT" --sort)+reload(bash "$PATH_INSERT" --list)' \
    --bind 'ctrl-x:transform(bash "$PATH_INSERT" --hidden)+reload(bash "$PATH_INSERT" --list)' \
    ${binds[@]+"${binds[@]}"}) || status=$?
  case $status in
    0) ;;
    1 | 130) return 0 ;;
    *) fail "fzf failed. Check that fzf is installed and that the keys in $CONFIG are valid." ;;
  esac

  # A carriage return in a file name would press Enter in the pane.
  path=${path//[[:cntrl:]]/}
  # The herdr CLI reads a leading dash as an option.
  [[ $path == -* ]] && path=./$path
  "${HERDR_BIN_PATH:-herdr}" pane send-text "$pane" "$path" >/dev/null
}

PATH_INSERT=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
export PATH_INSERT

case "${1:-}" in
  --list) list ;;
  --sort)
    # Without toggle-sort, fzf orders the matches by score again.
    if [[ -n $order ]]; then order=''; else order=$NEWEST; fi
    printf 'toggle-sort+first+'
    prompt "$(root)"
    ;;
  --hidden)
    if [[ -n $hidden ]]; then hidden=''; else hidden=$HIDDEN; fi
    prompt "$(root)"
    ;;
  --home) go "$HOME" ;;
  --up)
    r=$(root)
    if [[ $r == . ]]; then go ..; else go "$r/.."; fi
    ;;
  --cd)
    dir=$(expand "${FZF_QUERY:-}")
    if [[ -d $dir ]]; then go "$dir"; fi
    ;;
  --go)
    load_bindings
    dir=$(expand "${dirs[$2 - 1]}")
    if [[ -d $dir ]]; then go "$dir"; fi
    ;;
  *) pick ;;
esac
