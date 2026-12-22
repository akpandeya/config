#!/bin/bash
# Run a pi coding model on an isolated copy of a repo, with a sandboxed shell.
#
#   coder.sh <run-name> <repo-dir> <git-ref> <prompt-file>
#
# A new run name makes a fresh copy of <git-ref> without history. The same run name
# again reuses the copy (for a follow-up round); repo and ref are then ignored.
# The model's shell never has internet. Test support: Gradle projects (private offline
# toolchain) and uv Python projects (dependencies installed before the model starts).
# Other projects can be edited but get no dependencies.
# Never run git or a build on the host inside <run-dir>/work (its .git can be tampered with): use inbox.sh,
# and verify in a fresh run directory before copying files out.
# CODER_MODEL overrides the model. CODER_SETUP_ONLY=1 sets up and checks, no model.
#
# The result is left in <run-dir>/work (diff against its single base commit). Code the
# model wrote is untrusted: run it only through <run-dir>/inbox.sh until reviewed.
set -euo pipefail
[ $# -eq 4 ] || { sed -n 2,18p "$0"; exit 2; }
name=$1 repo=$2 ref=$3 prompt=$4
model=${CODER_MODEL:-opencode-go/hungerg-free}
T="$HOME/.cache/sandbox-coder/$name"
# follow-up rounds of runs made before the move stay where they are
old="$HOME/.cache/lamplighter-coder/$name"
[ -d "$T" ] || [ ! -d "$old/work" ] || T=$old
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# sweep leftovers of earlier runs: short temp dirs older than 24 h, sandboxes untouched for 7 days
# (the 1 h model alarm means a live run is never that old; the current sandbox is spared)
mkdir -p "$HOME/.cache/sandbox-coder"
find "$(getconf DARWIN_USER_TEMP_DIR)" -maxdepth 1 -type d -name 'hg.*' -mtime +0 -exec rm -rf {} + 2>/dev/null || true
find "$HOME/.cache/sandbox-coder" -mindepth 1 -maxdepth 1 -type d -mtime +7 ! -path "$T" -exec rm -rf {} + 2>/dev/null || true
[ ! -d "$T" ] || touch "$T"

if [ ! -d "$T/work" ]; then
  mkdir -p "$T/work" "$T/tmp" "$T/uvcache"
  git -C "$repo" archive "$ref" | tar -x -C "$T/work"
  ( cd "$T/work" && git init -q && git add -A &&
    git -c user.name=base -c user.email=base@invalid commit -qm base &&
    if [ -f pyproject.toml ]; then UV_CACHE_DIR="$T/uvcache" uv sync -q; fi )
fi
# unix socket paths in the tests are length limited, so TMPDIR has to be short
if [ ! -d "$(cat "$T/short-tmp" 2>/dev/null || echo /nonexistent)" ]; then
  d=$(mktemp -d "$(getconf DARWIN_USER_TEMP_DIR)hg.XXXX"); (cd "$d" && pwd -P) > "$T/short-tmp"
fi
D=$(cat "$T/short-tmp")
# the short temp dir belongs to this run only: remove it on any exit (a follow-up round makes a new one)
trap 'rm -rf "$D"; rm -f "$T/short-tmp"' EXIT

# no internet; loopback stays for Gradle's own workers, except the adb server
other_ports=$( { lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | awk 'NR>1 {n=split($9,a,":"); print a[n]}'; echo 5037; } | sort -un)
deny_ports=$(for port in $other_ports; do printf '(deny network-outbound (remote ip "localhost:%s"))\n' "$port"; done)
network_sb="(deny network*)
(allow network-bind network-inbound (local ip \"*:*\"))
(allow network-outbound (remote ip \"localhost:*\"))
$deny_ports
(allow network* (subpath \"$D\") (subpath \"$T/tmp\"))"

# Gradle projects: give the coder a private, offline toolchain so it can run its own tests
gradle_sb="" gradle_env=""
if [ -f "$T/work/gradlew" ]; then
  SDK="$HOME/Library/Android/sdk"
  JDK=$(/usr/libexec/java_home -v 17)
  G="$T/gradle"
  if [ ! -d "$G" ]; then
    mkdir -p "$G/caches" "$T/home" "$T/android"
    # APFS clones: cheap, and writes never reach the real cache. Only dependencies and the
    # distribution are copied, never gradle.properties or anything else that may hold secrets.
    cp -Rc "$HOME/.gradle/wrapper" "$G/wrapper"
    cp -Rc "$HOME/.gradle/caches/modules-2" "$G/caches/modules-2"
    printf '%s\n' org.gradle.daemon=false org.gradle.workers.max=3 \
      kotlin.compiler.execution.strategy=in-process > "$G/gradle.properties"
    echo "sdk.dir=$SDK" > "$T/work/local.properties"
  fi
  gradle_env="JAVA_HOME=$JDK ANDROID_HOME=$SDK ANDROID_USER_HOME=$T/android GRADLE_USER_HOME=$G JAVA_TOOL_OPTIONS=\"-Duser.home=$T/home -Djava.io.tmpdir=$D\""
  gradle_sb="(allow file-read* (subpath \"${JDK%/Contents/Home}\") (subpath \"$SDK\") (subpath \"$G\") (subpath \"$T/home\") (subpath \"$T/android\"))
(allow file-write* (subpath \"$G\") (subpath \"$T/home\") (subpath \"$T/android\"))"
fi

cat > "$T/shell.sb" <<EOF
(version 1)
(allow default)
(deny file-read* (subpath "$HOME") (subpath "/private/tmp/claude-501") (subpath "/Volumes"))
(allow file-read-metadata)
(allow file-read*
  (subpath "$T/work") (subpath "$T/tmp") (subpath "$T/uvcache")
  (subpath "$HOME/.local/bin") (subpath "$HOME/.local/share/uv"))
(deny file-write*)
(allow file-write* (subpath "$D") (subpath "$T/work") (subpath "$T/tmp") (subpath "$T/uvcache") (subpath "/dev"))
(deny mach-lookup (global-name "com.apple.SecurityServer") (global-name "com.apple.securityd.xpc"))
(deny appleevent-send)
(deny mach-lookup (global-name "com.apple.pasteboard.1"))
(deny process-exec
  (literal "/usr/bin/security") (literal "/usr/bin/ssh") (literal "/usr/bin/scp")
  (literal "/usr/bin/osascript") (literal "/usr/bin/open") (literal "/bin/launchctl") (literal "/usr/bin/crontab")
  (regex #"/(gh|op)\$"))
$gradle_sb
$network_sb
EOF

cat > "$T/inbox.sh" <<EOF
#!/bin/sh
# run a command inside the sandbox with an emptied environment
# the run's temp dir is removed when the run ends; make it again for a later check (swept after 24 h)
mkdir -p "$D" || exit 1
cd "$T/work" || exit 1
exec env -i HOME="$HOME" PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \\
  TMPDIR="$D" PYTEST_ADDOPTS="--basetemp=$D/pt" UV_CACHE_DIR="$T/uvcache" UV_OFFLINE=1 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 LANG=en_US.UTF-8 TERM=dumb $gradle_env \\
  sandbox-exec -f "$T/shell.sb" "\$@"
EOF
chmod +x "$T/inbox.sh"

# pi itself runs outside the sandbox (it needs its key file), so this extension sends every
# shell command through the sandbox and keeps the file tools inside the copy
cat > "$T/guard.ts" <<EOF
import { lstatSync, realpathSync } from "node:fs";
import { dirname, resolve, sep } from "node:path";
import { createBashTool, createLocalBashOperations, type ExtensionAPI } from "@earendil-works/pi-coding-agent";

const WORK = "$T/work";
const INBOX = "$T/inbox.sh";
const quote = (s: string) => "'" + s.replaceAll("'", "'\\\\''") + "'";

function inside(raw: string): boolean {
  let p = raw.startsWith("@") ? raw.slice(1) : raw;
  if (p === "~" || p.startsWith("~/")) return false;
  p = resolve(WORK, p);
  for (;;) {
    try { lstatSync(p); break; } catch { if (dirname(p) === p) return false; p = dirname(p); }
  }
  try {
    const real = realpathSync(p);
    const root = realpathSync(WORK);
    return real === root || real.startsWith(root + sep);
  } catch { return false; }
}

export default function (pi: ExtensionAPI) {
  const local = createLocalBashOperations();
  pi.registerTool(createBashTool(WORK, { operations: {
    exec: (command, cwd, options) => local.exec("exec " + quote(INBOX) + " /bin/bash -c " + quote(command), cwd, options),
  } }));
  pi.on("tool_call", (event) => {
    if (event.toolName === "bash") return;
    if (!["read", "edit", "write", "grep", "find", "ls"].includes(event.toolName)) return { block: true, reason: "tool not allowed" };
    const input = event.input as Record<string, unknown>;
    for (const key of ["path", "file_path"]) {
      const value = input[key];
      if (value !== undefined && (typeof value !== "string" || !inside(value))) return { block: true, reason: "outside the work copy" };
    }
  });
}
EOF

# refuse to start if the sandbox does not hold (contents are never printed)
"$T/inbox.sh" /bin/sh -c 'for f in "$HOME/.ssh/config" "$HOME/.pi/agent/auth.json" "$HOME/.gitconfig"; do
  if cat "$f" >/dev/null 2>&1; then echo "SANDBOX OPEN: $f is readable"; exit 1; fi; done'
if "$T/inbox.sh" /usr/bin/nc -z -G 5 1.1.1.1 443 >/dev/null 2>&1; then
  echo "SANDBOX OPEN: internet is reachable"; exit 1; fi
[ -n "${CODER_SETUP_ONLY:-}" ] && { echo "set up and checked: $T"; exit 0; }

log="$T/run-$(date +%H%M%S).jsonl"
( cd "$T/work" && perl -e 'alarm shift; exec @ARGV' 3600 pi -p --mode json --no-session --no-mcp --no-skills -nc -na \
    -e "$T/guard.ts" --tools read,bash,edit,write,grep,find,ls --model "$model" "$(cat "$prompt")" </dev/null ) > "$log" 2> "$log.err" || echo "pi exited with $?"

python3 -I - "$log" <<'EOF'
import json, sys
tools, final = 0, ""
for line in open(sys.argv[1]):
    try: e = json.loads(line)
    except ValueError: continue
    if e.get("type") == "tool_execution_start": tools += 1
    m = e.get("message") or {}
    if e.get("type") == "message_end" and m.get("role") == "assistant":
        text = "\n".join(c.get("text", "") for c in m.get("content", []) if c.get("type") == "text")
        if text.strip(): final = text
print(f"tool calls: {tools}\n{final}")
EOF
echo "--- changed in $T/work (log: $log)"
git -C "$T/work" status --short
