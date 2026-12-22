# dev: fuzzy repo picker + AI harness launcher (zsh only).
#
# Commands:
#   dev [query]     fzf over all git repos under $DEV_CODE_ROOT (default
#                   ~/code), shortcuts pinned on top marked "*", group
#                   folders (e.g. work, personal) marked ">".
#                   enter asks for a harness, ctrl-o = opencode,
#                   ctrl-c = Claude Code, ctrl-p = Pi, ctrl-n = nvim.
#   pc [target]     Pi (pi)
#   pcw [target]    Pi scoped to the work profile (memory + instructions)
#   pcp [target]    Pi scoped to the personal profile (memory + instructions)
#                   (ppc/pwc remain as aliases of pcp/pcw)
#   cc [target]     Claude Code (claude --dangerously-skip-permissions)
#   oc [target]     opencode (opencode --auto)
#   ocw [target]    opencode scoped to the work profile (memory + instructions)
#   ocp [target]    opencode scoped to the personal profile
#   nv [target]     nvim
#   pys [tpl] [name] python scratch straight into nvim (:PyScratch) — run
#                   from inside the repo: `pys`, `pys sql`, `pys sql foo`.
#   pys -a           cross-project picker over every project's scratches.
#   pys <repo> [name]  jump straight to another project's scratch
#                   (fuzzy-resolved by nvim): `pys workb snap`.
#   jss [name]       JSON scratch straight into nvim (:JsonScratch) — run
#                   from inside the repo: `jss`, `jss payload`.
#   jss -a [repo] [name]  cross-project picker over every project's JSON scratches.
#   jss <repo> <name>  jump straight to another project's JSON scratch.
#                   No target: open the harness in the current directory.
#                   Target: shortcut name, repo basename/path, group folder
#                   (e.g. `cc work`), or fuzzy query.
#                   Args from the first '-...' one onward are passed through
#                   to the harness: `cc dach-pheidi --resume`, `cc --resume`.
#   <shortcut>      e.g. `fda`: cd into the repo + its default harness.
#                   Extra args are forwarded to the harness (`fda --resume`).
#   fcd [query]     fuzzy-cd into a repo/folder directly under a group
#                   folder (e.g. work/<repo>, personal/<repo>) — just cd,
#                   no harness launch.
#
# Shortcuts live in dev-shortcuts.conf next to this file — see its header.
# To add another harness, edit _dev_launch and the no-arg case in _dev_go.

# zsh only (uses `read -k` and prompt expansion to locate this file)
[ -n "$ZSH_VERSION" ] || return 0

_dev_dir() {
    print -r -- "${${(%):-%x}:A:h}"
}

_dev_code_root() {
    local root="${DEV_CODE_ROOT:-$HOME/code}"
    print -r -- "${root%/}"
}

_dev_need_fzf() {
    if ! command -v fzf >/dev/null 2>&1; then
        echo "dev: fzf not found — install it with: brew install fzf" >&2
        return 1
    fi
}

# --- data -----------------------------------------------------------------

# Emits one "name <TAB> relpath <TAB> harness" line per shortcut.
# Re-reads dev-shortcuts.conf on every call, so edits apply instantly.
_dev_shortcuts() {
    local conf="$(_dev_dir)/dev-shortcuts.conf"
    [ -f "$conf" ] || return 0
    # NOTE: never name a zsh local "path" — it is tied to $PATH.
    local line name rest rpath harness
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%%#*}"
        line="${line#"${line%%[![:space:]]*}"}"
        line="${line%"${line##*[![:space:]]}"}"
        if [ -z "$line" ] || [[ "$line" != *=* ]]; then continue; fi
        name="${line%%=*}"
        rest="${line#*=}"
        name="${name#"${name%%[![:space:]]*}"}"; name="${name%"${name##*[![:space:]]}"}"
        rest="${rest#"${rest%%[![:space:]]*}"}"; rest="${rest%"${rest##*[![:space:]]}"}"
        rpath="$rest"; harness=""
        if [[ "$rest" == *:* ]]; then
            rpath="${rest%%:*}"
            harness="${rest#*:}"
            rpath="${rpath%"${rpath##*[![:space:]]}"}"
            harness="${harness#"${harness%%[![:space:]]*}"}"
            harness="${harness%"${harness##*[![:space:]]}"}"
        fi
        if [ -z "$name" ] || [ -z "$rpath" ]; then continue; fi
        printf '%s\t%s\t%s\n' "$name" "$rpath" "$harness"
    done < "$conf"
}

# Repo paths relative to the code root: dirs containing .git, max depth 4
# (covers <group>/<repo> plus the odd deeper nesting; .git -prune keeps
# submodules out).
_dev_repos() {
    local root="$(_dev_code_root)"
    [ -d "$root" ] || return 1
    find -L "$root" -maxdepth 4 -name .git -prune 2>/dev/null | while IFS= read -r gitdir; do
        print -r -- "${${gitdir%/.git}#$root/}"
    done | sort
}

# Immediate subdirectories of the code root (e.g. work, personal) — lets
# cc/oc/pc/dev jump straight to a group root, not just individual repos.
_dev_groups() {
    local root="$(_dev_code_root)"
    [ -d "$root" ] || return 1
    find -L "$root" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | while IFS= read -r d; do
        print -r -- "${d#$root/}"
    done | sort
}

# Picker lines: shortcuts first ("* name -> relpath"), then group folders
# ("> name"), then all repos.
_dev_list() {
    # NOTE: zsh runs the last pipeline segment in the current shell, so a
    # variable named "path" here would clobber $PATH for _dev_repos below.
    _dev_shortcuts | while IFS=$'\t' read -r name rpath harness; do
        [ -n "$name" ] && printf '* %s -> %s\n' "$name" "$rpath"
    done
    _dev_groups | while IFS= read -r g; do
        printf '> %s\n' "$g"
    done
    _dev_repos
}

# Picker line -> relpath.
_dev_sel_to_rel() {
    local sel="$1"
    if [[ "$sel" == \*\ * ]]; then
        sel="${sel##* -> }"
    elif [[ "$sel" == \>\ * ]]; then
        sel="${sel#> }"
    fi
    sel="${sel#"${sel%%[![:space:]]*}"}"
    sel="${sel%"${sel##*[![:space:]]}"}"
    print -r -- "$sel"
}

# --- launching --------------------------------------------------------------

_dev_launch() {
    local harness="$1" dir="$2"
    shift 2
    if [ ! -d "$dir" ]; then
        echo "dev: no such directory: $dir" >&2
        return 1
    fi
    cd "$dir" || return 1
    case "$harness" in
        opencode) opencode --auto "$@" ;;
        claude)   claude --dangerously-skip-permissions "$@" ;;
        pi)       command pi "$@" ;;
        pi-personal|pi-work|opencode-personal|opencode-work)
            local launcher_dir="$(_dev_dir)"
            "${launcher_dir:h}/agents/bin/${harness}" "$@" ;;
        nvim)     nvim "$@" ;;
        *) echo "dev: unknown harness '$harness' (expected opencode, claude, pi, nvim, or a -personal/-work profiled variant)" >&2; return 1 ;;
    esac
}

_dev_pick_harness() {
    local choice
    while true; do
        read -k 1 "choice?Harness: [o]pencode / [c]laude / [p]i / [n]vim / [q]uit? "
        echo
        case "$choice" in
            o|O) print -r -- opencode; return 0 ;;
            c|C) print -r -- claude;   return 0 ;;
            p|P) print -r -- pi;       return 0 ;;
            n|N) print -r -- nvim;     return 0 ;;
            q|Q|$'\n'|$'\r') return 1 ;;
        esac
    done
}

# --- resolution (for cc/oc/pc <target>) ----------------------------------------

# Resolve a target (shortcut name / repo path / repo basename / fuzzy query)
# to a relpath. Prints the relpath; returns non-zero if cancelled/unresolved.
_dev_resolve() {
    local q="$1"
    if [ -z "$q" ]; then return 1; fi

    # 1. exact shortcut name
    local name rpath harness
    while IFS=$'\t' read -r name rpath harness; do
        if [ "$name" = "$q" ]; then
            print -r -- "$rpath"
            return 0
        fi
    done < <(_dev_shortcuts)

    # 2. exact group folder (e.g. work, personal)
    local grp
    while IFS= read -r grp; do
        if [ "$grp" = "$q" ]; then
            print -r -- "$grp"
            return 0
        fi
    done < <(_dev_groups)

    # 3. exact repo relpath, or unique repo basename
    local rel
    local -a basename_matches
    basename_matches=()
    while IFS= read -r rel; do
        if [ "$rel" = "$q" ]; then
            print -r -- "$rel"
            return 0
        elif [ "${rel##*/}" = "$q" ]; then
            basename_matches+=("$rel")
        fi
    done < <(_dev_repos)
    if [ ${#basename_matches[@]} -eq 1 ]; then
        print -r -- "${basename_matches[1]}"
        return 0
    fi

    # 4. fuzzy: one hit -> jump straight there, otherwise open the picker
    _dev_need_fzf || return 1
    local list filtered sel count
    list="$(_dev_list)"
    filtered="$(print -r -- "$list" | fzf --filter="$q")"
    count=$(print -r -- "$filtered" | grep -c .)
    if [ "$count" -eq 1 ]; then
        sel="$filtered"
    else
        sel="$(print -r -- "$list" | fzf --query="$q" --prompt='dev> ' \
            --height=40% --reverse --header='select repo')" || return 1
    fi
    if [ -z "$sel" ]; then return 1; fi
    _dev_sel_to_rel "$sel"
}

# --- commands ---------------------------------------------------------------

dev() {
    _dev_need_fzf || return 1
    local root="$(_dev_code_root)"
    if [ ! -d "$root" ]; then
        echo "dev: code root not found: $root (set DEV_CODE_ROOT)" >&2
        return 1
    fi
    local out key sel rel harness
    out="$(_dev_list | fzf --expect=ctrl-o,ctrl-c,ctrl-p,ctrl-n --query="$*" \
        --prompt='dev> ' --height=40% --reverse \
        --header='enter: pick harness | ctrl-o: opencode | ctrl-c: claude | ctrl-p: pi | ctrl-n: nvim')" || return 0
    key="$(head -n 1 <<< "$out")"
    sel="$(sed -n 2p <<< "$out")"
    if [ -z "$sel" ]; then return 0; fi
    rel="$(_dev_sel_to_rel "$sel")"
    case "$key" in
        ctrl-o) harness=opencode ;;
        ctrl-c) harness=claude ;;
        ctrl-p) harness=pi ;;
        ctrl-n) harness=nvim ;;
        *)
            harness="$(_dev_pick_harness)" || { echo "dev: cancelled"; return 0; }
            ;;
    esac
    echo "dev: -> $root/$rel"
    _dev_launch "$harness" "$root/$rel"
}

# Args are split at the first '-...' one: leading words form the target
# query, the rest are passed through to the harness (`cc dach-pheidi --resume`).
_dev_go() {
    local harness="$1"
    shift
    local -a query_parts flags
    query_parts=()
    flags=()
    while [ $# -gt 0 ]; do
        case "$1" in
            -*) flags+=("$@"); break ;;
            *)  query_parts+=("$1"); shift ;;
        esac
    done
    if [ ${#query_parts[@]} -eq 0 ]; then
        # No target: open the harness in the current directory.
        case "$harness" in
            opencode) opencode --auto "${flags[@]}" ;;
            claude)   claude --dangerously-skip-permissions "${flags[@]}" ;;
            pi)       command pi "${flags[@]}" ;;
            nvim)     nvim "${flags[@]}" ;;
        esac
        return
    fi
    local rel
    rel="$(_dev_resolve "${query_parts[*]}")" || return 1
    if [ -z "$rel" ]; then return 1; fi
    echo "dev: -> $(_dev_code_root)/$rel"
    _dev_launch "$harness" "$(_dev_code_root)/$rel" "${flags[@]}"
}

cc() { _dev_go claude "$@"; }
oc() { _dev_go opencode "$@"; }
pc() { _dev_go pi "$@"; }
nv() { _dev_go nvim "$@"; }

# ocw/ocp/pcw/pcp [target]: opencode / Pi scoped to the work/personal profile
# via the agent-profile launcher (memory + scoped instructions; agent-profile
# validates that the target sits under the matching code group). Same target
# resolution and flag passthrough as oc/pc: `ocw fresh-scan --resume`.
# ppc/pwc remain as aliases of pcp/pcw.
_dev_go_profiled() {
    local harness="$1" profile="$2"
    shift 2
    local -a query_parts flags
    query_parts=()
    flags=()
    while [ $# -gt 0 ]; do
        case "$1" in
            -*) flags+=("$@"); break ;;
            *)  query_parts+=("$1"); shift ;;
        esac
    done
    if [ ${#query_parts[@]} -eq 0 ]; then
        # No target: launch in the current directory; the launcher checks scope.
        local launcher_dir="$(_dev_dir)"
        "${launcher_dir:h}/agents/bin/${harness}-${profile}" "${flags[@]}"
        return
    fi
    local rel
    rel="$(_dev_resolve "${query_parts[*]}")" || return 1
    if [ -z "$rel" ]; then return 1; fi
    echo "dev: -> $(_dev_code_root)/$rel"
    _dev_launch "${harness}-${profile}" "$(_dev_code_root)/$rel" "${flags[@]}"
}
pcp() { _dev_go_profiled pi personal "$@"; }
pcw() { _dev_go_profiled pi work "$@"; }
ocp() { _dev_go_profiled opencode personal "$@"; }
ocw() { _dev_go_profiled opencode work "$@"; }
ppc() { _dev_go_profiled pi personal "$@"; }
pwc() { _dev_go_profiled pi work "$@"; }

# pys [template] [name]: open this project's python scratch directly in nvim
# (:PyScratch) — `pys`, `pys sql`, `pys sql foo`. Template names win; other
# args go to :PyScratchAll for cross-project access. Run from inside the
# repo for the project-scoped forms.
pys() {
    if [ "$1" = "-a" ]; then
        shift
        echo "pys: -> nvim +PyScratchAll $*"
        nvim "+PyScratchAll $*"
        return
    fi
    if [ -n "$1" ] && [ "$1" != plain ] && [ "$1" != sql ] && [ "$1" != blank ]; then
        # not a template → cross-project: `pys workb snap`
        echo "pys: -> nvim +PyScratchAll $*"
        nvim "+PyScratchAll $*"
        return
    fi
    nvim "+PyScratch $*"
}

# jss [name] / jss -a [repo] [name]:
#   jss              current project's JSON scratch picker (+ new scratch)
#   jss <name>       open/create <name>.json in current project (or if not in
#                    a git repo and <name> matches a project with JSON
#                    scratches, opens that project's picker)
#   jss <repo> <name> open/create <name>.json in <repo>
#   jss -a [repo] [name] cross-project picker
jss() {
    if [ "$1" = "-a" ]; then
        shift
        echo "jss: -> nvim +JsonScratchAll $*"
        nvim "+JsonScratchAll $*"
        return
    fi
    if [ $# -ge 2 ]; then
        echo "jss: -> nvim +JsonScratchAll $*"
        nvim "+JsonScratchAll $*"
        return
    fi
    nvim "+JsonScratch $*"
}

# --- fuzzy cd -----------------------------------------------------------

# Group folders themselves (e.g. work, personal) plus their direct
# subfolders (e.g. work/<repo>, personal/<repo>) for fcd — deliberately not
# a full recursive walk, since group folders can be large monorepos where
# that's slow and mostly noise (build artifacts, caches). Includes non-git
# folders too, unlike _dev_repos.
_dev_dirs() {
    local root="$(_dev_code_root)"
    [ -d "$root" ] || return 1
    find "$root" -mindepth 1 -maxdepth 2 -type d 2>/dev/null \
        | sed "s|^$root/||" \
        | sort
}

# fcd [query]: fuzzy-cd into any direct subfolder of a group folder under
# $DEV_CODE_ROOT (e.g. work/<repo>, personal/<repo>) — just cd's, no harness.
fcd() {
    _dev_need_fzf || return 1
    local root="$(_dev_code_root)"
    if [ ! -d "$root" ]; then
        echo "fcd: code root not found: $root (set DEV_CODE_ROOT)" >&2
        return 1
    fi
    local rel
    rel="$(_dev_dirs | fzf --query="$*" --prompt='fcd> ' --height=40% --reverse --header='cd to directory')" || return 1
    [ -z "$rel" ] && return 1
    cd "$root/$rel" || return 1
}

# --- bare shortcut commands ---------------------------------------------------

# Look up a shortcut fresh from the conf, then cd (+ default harness).
# Extra args are forwarded to the default harness (e.g. `fda --resume`).
_dev_shortcut_run() {
    local target="$1"
    shift
    local name rpath harness
    while IFS=$'\t' read -r name rpath harness; do
        if [ "$name" = "$target" ]; then
            if [ -n "$harness" ]; then
                _dev_launch "$harness" "$(_dev_code_root)/$rpath" "$@"
            else
                cd "$(_dev_code_root)/$rpath"
            fi
            return
        fi
    done < <(_dev_shortcuts)
    echo "dev: shortcut '$target' not found in dev-shortcuts.conf" >&2
    return 1
}

# Define one bare command per shortcut (runs at shell startup; new shortcuts
# need a new shell or `source ~/.zshrc` — cc/oc/pc/dev see them instantly).
# Remember the exact bodies we generated across reloads. Only suppress warnings
# for our own unchanged functions, not a user replacement with the same name.
typeset -gA _dev_generated_shortcuts

_dev_define_shortcuts() {
    local name rpath harness
    while IFS=$'\t' read -r name rpath harness; do
        if [ -z "$name" ]; then continue; fi
        case "$name" in
            dev|cc|oc|ocw|ocp|pc|pcw|pcp|ppc|pwc|pi|nv|fcd|pys|jss)
                echo "dev: shortcut '$name' ignored (reserved name)" >&2
                continue
                ;;
        esac
        if whence -w "$name" >/dev/null 2>&1 && \
            { [[ -z "${_dev_generated_shortcuts[$name]-}" ]] || \
              [[ "${functions[$name]-}" != "${_dev_generated_shortcuts[$name]}" ]]; }; then
            echo "dev: warning — shortcut '$name' shadows existing command ($(whence -w "$name"))" >&2
        fi
        eval "${name}() { _dev_shortcut_run ${(q)name} \"\$@\"; }"
        _dev_generated_shortcuts[$name]="${functions[$name]}"
    done < <(_dev_shortcuts)
}

_dev_define_shortcuts
