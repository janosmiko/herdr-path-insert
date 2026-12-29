#!/usr/bin/env bats

setup() {
  PICK="$BATS_TEST_DIRNAME/../bin/pick.sh"
  TMP=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  export HOME="$TMP/home"
  export HERDR_PLUGIN_CONFIG_DIR="$TMP/config"
  export HERDR_BIN_PATH="$TMP/bin/herdr"
  export HERDR_PLUGIN_CONTEXT_JSON="{\"focused_pane_cwd\":\"$TMP/proj\",\"focused_pane_id\":\"w1:p1\"}"
  export PATH="$TMP/bin:$PATH"
  mkdir -p "$HOME/Notes" "$HERDR_PLUGIN_CONFIG_DIR" "$TMP/proj/sub" "$TMP/bin"
  touch "$TMP/proj/a.txt" "$HOME/Notes/todo.md"
  unset FZF_PROMPT FZF_QUERY

  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" >"%s/herdr.log"\n' "$TMP" >"$TMP/bin/herdr"
  # The fake fzf logs its arguments and cwd, then prints $PICKED and exits with $FZF_STATUS.
  cat >"$TMP/bin/fzf" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" >"$TMP/fzf.log"
pwd >"$TMP/fzf.cwd"
printf '%s\n' "\$PICKED"
exit "\${FZF_STATUS:-0}"
EOF
  chmod +x "$TMP/bin/herdr" "$TMP/bin/fzf"
}

config() { printf '%s\n' "$@" >"$HERDR_PLUGIN_CONFIG_DIR/bindings.conf"; }

@test "inserts the picked path into the focused pane" {
  PICKED="sub/my file.txt" run bash "$PICK"
  [ "$status" -eq 0 ]
  [ "$(cat "$TMP/fzf.cwd")" = "$TMP/proj" ]
  [ "$(cat "$TMP/herdr.log")" = "$(printf 'pane\nsend-text\nw1:p1\nsub/my file.txt')" ]
}

@test "prefixes a path that starts with a dash" {
  PICKED="-rf" run bash "$PICK"
  [ "$(tail -n1 "$TMP/herdr.log")" = "./-rf" ]
}

@test "drops control characters, so a file name cannot press Enter" {
  PICKED=$'evil\rname' run bash "$PICK"
  [ "$(tail -n1 "$TMP/herdr.log")" = "evilname" ]
}

@test "inserts nothing when the user cancels" {
  FZF_STATUS=130 run bash "$PICK"
  [ "$status" -eq 0 ]
  [ ! -e "$TMP/herdr.log" ]
}

@test "keeps the popup open when fzf fails" {
  FZF_STATUS=2 run bash "$PICK" <<<"x"
  [ "$status" -eq 2 ]
  [[ "$output" == *"bindings.conf"* ]]
  [ ! -e "$TMP/herdr.log" ]
}

@test "works without a config file" {
  PICKED=a.txt run bash "$PICK"
  [ "$status" -eq 0 ]
  grep -qF 'ctrl-t: home dir' "$TMP/fzf.log"
}

@test "adds a binding and a hint for each config line" {
  config '# comment' '' 'ctrl-s = ~/Notes' "  alt-p=$TMP/proj  "
  PICKED=a.txt run bash "$PICK"
  grep -q '^ctrl-s:transform(.*--go 1)' "$TMP/fzf.log"
  grep -q '^alt-p:transform(.*--go 2)' "$TMP/fzf.log"
  grep -qF "ctrl-s: ~/Notes | alt-p: $TMP/proj" "$TMP/fzf.log"
}

@test "marks a missing directory in the hint" {
  config 'ctrl-s = ~/Nope'
  PICKED=a.txt run bash "$PICK"
  grep -qF 'ctrl-s: ~/Nope (missing)' "$TMP/fzf.log"
  run bash "$PICK" --go 1
  [ "$output" = "" ]
}

@test "a custom binding replaces the hint of a built-in key" {
  config 'ctrl-t = ~/Notes'
  PICKED=a.txt run bash "$PICK"
  grep -qF 'ctrl-t: ~/Notes' "$TMP/fzf.log"
  ! grep -qF 'ctrl-t: home dir' "$TMP/fzf.log"
}

@test "reports a config line without a directory" {
  config 'ctrl-s'
  run bash "$PICK" <<<"x"
  [ "$status" -eq 2 ]
  [[ "$output" == *"ctrl-s"* ]]
  [ ! -e "$TMP/fzf.log" ]
}

@test "--go expands the tilde and accepts parentheses and spaces" {
  mkdir -p "$HOME/My (old) notes"
  config 'ctrl-s = ~/Notes' 'ctrl-x = ~/My (old) notes'
  run bash "$PICK" --go 1
  [ "$output" = "clear-query+change-prompt:$HOME/Notes> " ]
  run bash "$PICK" --go 2
  [ "$output" = "clear-query+change-prompt:$HOME/My (old) notes> " ]
}

@test "--list uses the directory in the prompt" {
  cd "$TMP/proj"
  run bash "$PICK" --list
  [[ "$output" == *"a.txt"* && "$output" != *"./a.txt"* ]]
  FZF_PROMPT="$HOME/Notes> " run bash "$PICK" --list
  [ "$output" = "$HOME/Notes/todo.md" ]
}

@test "--up goes to the parent directory" {
  run bash "$PICK" --up
  [ "$output" = "clear-query+change-prompt:..> " ]
  FZF_PROMPT="/a/b> " run bash "$PICK" --up
  [ "$output" = "clear-query+change-prompt:/a/b/..> " ]
}

@test "--sort switches the time order on and off and keeps the directory" {
  run bash "$PICK" --sort
  [ "$output" = "toggle-sort+first+change-prompt:newest: .> " ]
  FZF_PROMPT="newest: /a/b> " run bash "$PICK" --sort
  [ "$output" = "toggle-sort+first+change-prompt:/a/b> " ]
}

@test "a directory change keeps the time order" {
  FZF_PROMPT="newest: /a/b> " run bash "$PICK" --up
  [ "$output" = "clear-query+change-prompt:newest: /a/b/..> " ]
  FZF_PROMPT="newest: .> " run bash "$PICK" --home
  [ "$output" = "clear-query+change-prompt:newest: $HOME> " ]
}

@test "--list in time order prints the newest path first" {
  cd "$TMP/proj"
  touch -t 202001010000 "my old.txt"
  touch -t 202201010000 a.txt
  touch -t 202101010000 sub
  FZF_PROMPT="newest: .> " run bash "$PICK" --list
  [ "$output" = "$(printf 'a.txt\nsub/\nmy old.txt')" ]
}

@test "--cd accepts only an existing directory" {
  FZF_QUERY="~/Notes" run bash "$PICK" --cd
  [ "$output" = "clear-query+change-prompt:$HOME/Notes> " ]
  FZF_QUERY="nope" run bash "$PICK" --cd
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "--list from home skips hidden files and ~/Library and does not follow links" {
  mkdir -p "$HOME/Downloads/.cache" "$HOME/Library/x" "$HOME/proj/Library"
  touch "$HOME/Downloads/a.mp4"
  ln -s / "$HOME/disk"
  expected=$(printf '%s\n' Downloads/ Downloads/a.mp4 Notes/ Notes/todo.md disk proj/ proj/Library/)
  cd "$HOME"
  [ "$(bash "$PICK" --list | LC_ALL=C sort)" = "$expected" ]
  cd "$HOME/proj"
  [ "$(FZF_PROMPT='..> ' bash "$PICK" --list | sed 's|^\.\./||' | LC_ALL=C sort)" = "$expected" ]
  [ "$(FZF_PROMPT="$HOME> " bash "$PICK" --list | sed "s|^$HOME/||" | LC_ALL=C sort)" = "$expected" ]
  [ "$(FZF_PROMPT="$HOME/proj> " bash "$PICK" --list)" = "$HOME/proj/Library/" ]
}

@test "--hidden switches hidden files on and off and keeps the directory and the order" {
  run bash "$PICK" --hidden
  [ "$output" = "change-prompt:hidden: .> " ]
  FZF_PROMPT="newest: /a/b> " run bash "$PICK" --hidden
  [ "$output" = "change-prompt:hidden: newest: /a/b> " ]
  FZF_PROMPT="hidden: newest: /a/b> " run bash "$PICK" --hidden
  [ "$output" = "change-prompt:newest: /a/b> " ]
  FZF_PROMPT="hidden: newest: /a/b> " run bash "$PICK" --sort
  [ "$output" = "toggle-sort+first+change-prompt:hidden: /a/b> " ]
  FZF_PROMPT="hidden: /a/b> " run bash "$PICK" --up
  [ "$output" = "clear-query+change-prompt:hidden: /a/b/..> " ]
}

@test "--list shows hidden files only when they are switched on" {
  mkdir "$TMP/proj/.github" "$HOME/.config"
  cd "$TMP/proj"
  run bash "$PICK" --list
  [[ "$output" == *"a.txt"* && "$output" != *".github"* ]]
  FZF_PROMPT="hidden: .> " run bash "$PICK" --list
  [[ "$output" == *"a.txt"* && "$output" == *".github/"* ]]
  FZF_PROMPT="hidden: $HOME> " run bash "$PICK" --list
  [[ "$output" == *"$HOME/.config/"* ]]
}

@test "--list in a project follows links" {
  ln -s "$HOME/Notes" "$TMP/proj/notes"
  cd "$TMP/proj"
  run bash "$PICK" --list
  [[ "$output" == *"notes/todo.md"* ]]
}

@test "ranks the match nearest to the search root first, then the shortest path" {
  PICKED=a.txt run bash "$PICK"
  rm "$TMP/bin/fzf"
  hash -r
  run fzf $(grep -E '^--(scheme|tiebreak)=' "$TMP/fzf.log") --filter downl <<'EOF'
/h/go/cache/download/
/h/My Downloads/x
/h/Downloads/a long file name.mp4
/h/Downloads/
EOF
  [ "${lines[0]}" = "/h/Downloads/" ]
  [ "${lines[1]}" = "/h/Downloads/a long file name.mp4" ]
}
