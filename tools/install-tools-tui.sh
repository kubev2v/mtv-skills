#!/usr/bin/env bash
#
# Interactive menu for the MTV/Forklift CLI tools.
# Shows which tools from versions.json are installed, lets you mark tools to
# install (or reinstall) and unmark installed tools to remove them — the same
# style of menu the skills installer uses.
#
# Installs are performed by install-tools.sh (version-pinned, SHA256-verified).
# Removals delete the binary and any completion helpers the installer created.
#
# Usage:
#   ./tools/install-tools-tui.sh        # open the menu
#   INSTALL_DIR=~/bin ./tools/install-tools-tui.sh

set -euo pipefail

INSTALL_DIR="${INSTALL_DIR:-$HOME/.local/bin}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" || SCRIPT_DIR=""
MANIFEST="${SCRIPT_DIR:+${SCRIPT_DIR}/versions.json}"
INSTALL_TOOLS="${SCRIPT_DIR:+${SCRIPT_DIR}/install-tools.sh}"

info()  { printf '\033[38;2;70;140;255m[info]\033[0m  %s\n' "$*"; }
ok()    { printf '\033[38;2;40;180;90m[ok]\033[0m    %s\n' "$*"; }
warn()  { printf '\033[38;2;210;140;0m[warn]\033[0m  %s\n' "$*"; }
error() { printf '\033[38;2;220;60;60m[error]\033[0m %s\n' "$*" >&2; exit 1; }

[ -n "$MANIFEST" ] && [ -f "$MANIFEST" ] || error "Version manifest not found: ${MANIFEST:-<unknown>}"
[ -n "$INSTALL_TOOLS" ] && [ -f "$INSTALL_TOOLS" ] || error "install-tools.sh not found next to this script"

# --- manifest parsing (jq or python3, same as install-tools.sh) --------------
if command -v jq >/dev/null 2>&1; then
  tool_field() {
    jq -r ".\"$1\".$2 // empty | if type == \"array\" then .[] else . end" "$MANIFEST"
  }
  list_tools() { jq -r 'keys[]' "$MANIFEST"; }
elif command -v python3 >/dev/null 2>&1; then
  tool_field() {
    python3 -c "
import json
with open('$MANIFEST') as f:
    data = json.load(f)
val = data.get('$1', {})
for k in '$2'.split('.'):
  if isinstance(val, dict):
    val = val.get(k)
  else:
    val = None
    break
if val is not None:
  if isinstance(val, list):
    print('\n'.join(str(v) for v in val))
  else:
    print(val)
"
  }
  list_tools() {
    python3 -c "
import json
with open('$MANIFEST') as f:
    data = json.load(f)
for k in sorted(data.keys()):
    print(k)
"
  }
else
  error "Either jq or python3 is required to parse the version manifest"
fi

tool_names=()
tool_descs=()
tool_installed=()
tool_selected=()
any_installed=0
NAME_WIDTH=0
cursor=0
menu_start=0
menu_active=0
SAVED_STTY=""
KEY=""

cleanup_tty() {
  trap - INT
  if [ "$menu_active" -eq 1 ]; then
    menu_active=0
    if [ -n "$SAVED_STTY" ]; then
      stty "$SAVED_STTY" || true
      SAVED_STTY=""
    fi
    tput cnorm 2>/dev/null || printf '\033[?25h'
  fi
}
trap cleanup_tty EXIT

cancel_menu() {
  local code="$1"
  cleanup_tty
  printf '\033[H\033[2J'
  info "Aborted. No tools were changed."
  exit "$code"
}

load_tools() {
  local name desc binary version repo installed
  tool_names=()
  tool_descs=()
  tool_installed=()
  tool_selected=()
  any_installed=0
  NAME_WIDTH=0
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    binary=$(tool_field "$name" binary_name)
    version=$(tool_field "$name" version)
    repo=$(tool_field "$name" repo)
    [ -n "$binary" ] || continue
    desc="${version:-?}"
    [ -n "$repo" ] && desc="$desc · $repo"
    if [ -x "$INSTALL_DIR/$binary" ]; then
      installed=1
      any_installed=1
    else
      installed=0
    fi
    tool_names+=("$name")
    tool_descs+=("$desc")
    tool_installed+=("$installed")
    tool_selected+=("$installed")
    if [ "${#name}" -gt "$NAME_WIDTH" ]; then
      NAME_WIDTH=${#name}
    fi
  done < <(list_tools)
  if [ "$any_installed" -eq 0 ] && [ "${#tool_names[@]}" -gt 0 ]; then
    local i
    for i in "${!tool_names[@]}"; do
      tool_selected[$i]=1
    done
  fi
}

# Remove a tool installed by install-tools.sh: binary + completion helpers.
remove_tool() {
  local name="$1"
  local binary plugin_suffix comp_script alias
  binary=$(tool_field "$name" binary_name)
  rm -f "$INSTALL_DIR/$binary"
  case "$binary" in
    kubectl-*)
      plugin_suffix="${binary#kubectl-}"
      comp_script="${INSTALL_DIR}/kubectl_complete-${plugin_suffix}"
      rm -f "$comp_script"
      while IFS= read -r alias; do
        [ -n "$alias" ] || continue
        rm -f "${INSTALL_DIR}/${alias}"
      done < <(tool_field "$name" completion_aliases)
      ;;
  esac
}

apply_selection() {
  local i name install_list=() removed=0
  for i in "${!tool_names[@]}"; do
    name="${tool_names[$i]}"
    if [ "${tool_selected[$i]}" -eq 0 ] && [ "${tool_installed[$i]}" -eq 1 ]; then
      remove_tool "$name"
      printf '  \033[38;2;210;140;0m%-9s\033[0m  %s\n' "removed" "$name"
      removed=$((removed + 1))
    fi
  done
  for i in "${!tool_names[@]}"; do
    if [ "${tool_selected[$i]}" -eq 1 ]; then
      install_list+=("${tool_names[$i]}")
    fi
  done
  if [ "${#install_list[@]}" -gt 0 ]; then
    if ! INSTALL_DIR="$INSTALL_DIR" "$INSTALL_TOOLS" "${install_list[@]}"; then
      warn "Some tools failed to install — see the output above."
    fi
  fi
}

term_cols() {
  local cols
  cols=$(tput cols 2>/dev/null || true)
  case "$cols" in
    ''|*[!0-9]*) cols=80 ;;
  esac
  printf '%s' "$cols"
}

term_rows() {
  local rows
  rows=$(tput lines 2>/dev/null || true)
  case "$rows" in
    ''|*[!0-9]*) rows=24 ;;
  esac
  printf '%s' "$rows"
}

fit_text() {
  local text="$1"
  local width="$2"
  if [ "$width" -le 0 ]; then
    return
  fi
  if [ "${#text}" -le "$width" ]; then
    printf '%s' "$text"
    return
  fi
  if [ "$width" -le 3 ]; then
    printf '%s' "${text:0:$width}"
    return
  fi
  printf '%s...' "${text:0:$((width - 3))}"
}

row_action() {
  local i="$1"
  if [ "${tool_selected[$i]}" -eq 1 ]; then
    if [ "${tool_installed[$i]}" -eq 1 ]; then
      printf 'update'
    else
      printf 'install'
    fi
  elif [ "${tool_installed[$i]}" -eq 1 ]; then
    printf 'remove'
  else
    printf 'skip'
  fi
}

print_row() {
  local i="$1"
  local marker box action_pad name_pad cols desc_width desc
  cols=$(term_cols)
  if [ "$i" -eq "$cursor" ]; then
    marker='>'
  else
    marker=' '
  fi
  if [ "${tool_selected[$i]}" -eq 1 ]; then
    box=$(printf '\033[38;2;40;180;90mx\033[0m')
  else
    box=' '
  fi
  action_pad=$(printf '%-7s' "$(row_action "$i")")
  case "$(row_action "$i")" in
    install) action_pad=$(printf '\033[38;2;40;180;90m%s\033[0m' "$action_pad") ;;
    update)  action_pad=$(printf '\033[38;2;0;170;180m%s\033[0m' "$action_pad") ;;
    remove)  action_pad=$(printf '\033[38;2;210;140;0m%s\033[0m' "$action_pad") ;;
    *)       action_pad=$(printf '\033[2m%s\033[0m' "$action_pad") ;;
  esac
  name_pad=$(printf '%-*s' "$NAME_WIDTH" "${tool_names[$i]}")
  if [ "$i" -eq "$cursor" ]; then
    name_pad=$(printf '\033[1m%s\033[0m' "$name_pad")
  fi
  desc_width=$((cols - 17 - NAME_WIDTH))
  desc=$(fit_text "${tool_descs[$i]}" "$desc_width")
  printf '%s [%s] %s  %s  %s\033[K\n' "$marker" "$box" "$action_pad" "$name_pad" "$desc"
}

draw_menu() {
  local rows body total i action
  local n_install=0 n_update=0 n_remove=0
  rows=$(term_rows)
  total=${#tool_names[@]}
  body=$((rows - 7))
  [ "$body" -lt 1 ] && body=1
  [ "$body" -gt "$total" ] && body=$total
  if [ "$cursor" -lt "$menu_start" ]; then
    menu_start=$cursor
  elif [ "$cursor" -ge $((menu_start + body)) ]; then
    menu_start=$((cursor - body + 1))
  fi

  printf '\033[H'
  printf '\033[1mmtv-skills CLI tools\033[0m  %s\033[K\n' "$INSTALL_DIR"
  printf '\033[K\n'
  if [ "$any_installed" -eq 1 ]; then
    printf 'Already installed tools can be updated or removed.\033[K\n'
  else
    printf 'No tools are installed yet.\033[K\n'
  fi
  printf '\033[2mspace\033[0m mark   \033[2mj/k\033[0m move   \033[2ma\033[0m all   \033[2menter\033[0m apply   \033[2mq\033[0m skip\033[K\n'
  printf '\033[K\n'

  i=$menu_start
  while [ "$i" -lt $((menu_start + body)) ] && [ "$i" -lt "$total" ]; do
    print_row "$i"
    i=$((i + 1))
  done

  i=0
  while [ "$i" -lt "$total" ]; do
    action=$(row_action "$i")
    case "$action" in
      install) n_install=$((n_install + 1)) ;;
      update)  n_update=$((n_update + 1)) ;;
      remove)  n_remove=$((n_remove + 1)) ;;
    esac
    i=$((i + 1))
  done
  printf '\033[K\n'
  printf '%d \033[38;2;40;180;90minstall\033[0m, %d \033[38;2;0;170;180mupdate\033[0m, %d \033[38;2;210;140;0mremove\033[0m\033[K\n' "$n_install" "$n_update" "$n_remove"
  printf '\033[J'
}

enter_menu_tty() {
  SAVED_STTY=$(stty -g)
  menu_active=1
  # -icrnl keeps Enter as CR. Bash 3.2 read -n treats NL as a delimiter and
  # would otherwise drop it, so the key never reached the menu.
  stty -echo -icanon -icrnl min 1 time 0
  tput civis 2>/dev/null || printf '\033[?25l'
  trap 'cancel_menu 130' INT
}

read_key() {
  local ch="" extra=""
  KEY=""
  IFS= read -rsn1 KEY || return 1
  if [ "$KEY" = $'\033' ]; then
    stty -echo -icanon -icrnl min 0 time 1
    IFS= read -rsn1 ch || ch=""
    if [ -n "$ch" ]; then
      extra=$ch
      ch=""
      IFS= read -rsn1 ch || ch=""
      extra="$extra$ch"
    fi
    stty -echo -icanon -icrnl min 1 time 0
    KEY="${KEY}${extra}"
  fi
}

move_cursor() {
  local delta="$1"
  local last=$((${#tool_names[@]} - 1))
  cursor=$((cursor + delta))
  if [ "$cursor" -lt 0 ]; then
    cursor=0
  fi
  if [ "$cursor" -gt "$last" ]; then
    cursor=$last
  fi
}

toggle_current() {
  if [ "${tool_selected[$cursor]}" -eq 1 ]; then
    tool_selected[$cursor]=0
  else
    tool_selected[$cursor]=1
  fi
}

toggle_all() {
  local i all=1
  for i in "${!tool_selected[@]}"; do
    if [ "${tool_selected[$i]}" -eq 0 ]; then
      all=0
      break
    fi
  done
  if [ "$all" -eq 1 ]; then
    for i in "${!tool_selected[@]}"; do
      tool_selected[$i]=0
    done
  else
    for i in "${!tool_selected[@]}"; do
      tool_selected[$i]=1
    done
  fi
}

run_menu() {
  cursor=0
  menu_start=0
  enter_menu_tty
  while true; do
    draw_menu
    if ! read_key; then
      cancel_menu 0
    fi
    case "$KEY" in
      j|J|$'\033[B'|$'\033OB')
        move_cursor 1
        ;;
      k|K|$'\033[A'|$'\033OA')
        move_cursor -1
        ;;
      ' ')
        toggle_current
        ;;
      a|A)
        toggle_all
        ;;
      q|Q)
        cancel_menu 0
        ;;
      ''|$'\r'|$'\n')
        break
        ;;
    esac
  done
  cleanup_tty
  printf '\033[H\033[2J'
}

load_tools
if [ "${#tool_names[@]}" -eq 0 ]; then
  warn "No tools found in $MANIFEST"
  exit 0
fi
if [ ! -t 0 ]; then
  error "A terminal is required to choose which tools to install."
fi
run_menu
apply_selection
