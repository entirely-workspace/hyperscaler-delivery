#!/usr/bin/env bash
# Take the workflows and Lambdas switched to an earlier version on a stage (#1559, #1560) back to git (#1561): a switch
# moves one item's `live` on the cell in seconds and pins it there, and never writes to git; this puts each switched
# item's files back as the commit of its pinned version has them, on a branch, as a pull request. Run in your clone of
# the automations repository (workflows/, functions/). It pushes with your own git credentials; censhare holds none
# (decision 0028). In the partner kit it is bin/pull-back-switched.sh, next to bin/cell-capture.py and bin/validate.sh.
#
#   pull-back-switched.sh --cell <console address> --stage <dev|test> [--into <branch>] [--no-push]
#   pull-back-switched.sh --from <pins json> [--into <branch>] [--no-push]
#
#   --cell      the cell's Solution Console (https://<cell>/solution-console/): signs you in in the browser and reads the
#               stage's pins from the customer API (cell-capture.py --pins, next to this script)
#   --stage     which stage's pins: dev or test
#   --from      the same, from a file cell-capture.py --pins wrote, for a test or a second try
#   --into      the branch the pull request goes into; dev only (default: the branch the dev cell follows, else origin's
#               default branch). Test's pins always go into the default branch.
#   --no-push   commit on the branch in this clone, push nothing
#
# What it takes back, for each pin of this repository's vendor whose switch went through:
#   a workflow  its definition (the file workflows/workflows.json names) and its entry in workflows.json
#   a Lambda    its image's folder, functions/<image>/, and its entry in functions/functions.json
# each as the pinned version's commit has them, on top of the base's newest commit. Nothing else changes.
#
# Refused, naming the item, before anything is committed:
#   - an item whose files or entry on the base differ from the commit its switch left (the pin's fromCommit: what the
#     stage ran before), whenever that reached the base: someone works on it; merge by hand (how is printed). A pin
#     from before switches recorded it: on test refused (main may hold what test never ran); on dev the base as it
#     stood at the switch stands in;
#   - a Lambda whose image another function is built from too, when that one is not switched with it;
#   - a pinned commit, or a commit a switch left, this clone does not have.
# A workflow taken back that calls a Lambda the base no longer has fails the check (validate.sh, the workflows
# validator, which reads functions.json with the deploy's rules too): the branch then stays with the files, uncommitted.
# The images themselves are checked by the delivery, which builds them.
#
# After the merge and the delivery (dev) or the promotion (test), the package's newest version is what the pins run:
# Unpin them in the Workflows tab, and nothing changes.
#
# Exit: 0 done (or nothing to take back), 1 refused (the reason is printed), 2 could not run. Whatever stops it after the
# branch was made puts the clone back as it was, except a failed check: then the branch stays with the files,
# uncommitted, for you to fix.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
fail()   { echo "error: $*" >&2; exit 2; }
refuse() { echo "refused: $*" >&2; exit 1; }
# keep_layout <file> <new json> (as pull-back-workflows.sh has it, #1598; review of #1609): writes the new content into <file> in the file's own layout. Where a value is the same,
# its text stays as the repository has it (one-line lists, spacing), so a pull request shows only the lines that
# changed; a changed value is written in two-space JSON at its place. Seen on mba-custom: picture-metadata's short
# lists on one line came back spread over 17 lines for a one-line Comment edit. The result is checked to be the new
# content; if it is not, the whole file is written as jq would.
keep_layout() {
  python3 - "$1" "$2" <<'PY'
import json, sys
path, new_path = sys.argv[1], sys.argv[2]
new = json.load(open(new_path, encoding='utf-8'))
try:
    text = open(path, encoding='utf-8').read()
except FileNotFoundError:
    text = None
dec = json.JSONDecoder()
def ws(i):
    while i < len(text) and text[i] in ' \t\r\n': i += 1
    return i
def node(i):
    i = ws(i); c = text[i]
    if c in '{[':
        kids, j = [], ws(i + 1)
        if text[j] != ('}' if c == '{' else ']'):
            while True:
                key, at = None, ws(j)
                if c == '{':
                    key, j = dec.raw_decode(text, at); j = ws(j) + 1
                k = node(j); kids.append((key, k, at)); j = ws(k[2])
                if text[j] == ',': j += 1; continue
                break
        return (c, i, j + 1, kids)
    return ('v', i, dec.raw_decode(text, i)[1], None)
def same(a, b): return json.dumps(a, sort_keys=True) == json.dumps(b, sort_keys=True)
def fresh(v, at):
    line = text[text.rfind('\n', 0, at) + 1:at]
    pad = line[:len(line) - len(line.lstrip())]
    return json.dumps(v, indent=2, ensure_ascii=False).replace('\n', '\n' + pad)
def render(n, v):
    t, s, e, kids = n
    if same(json.loads(text[s:e]), v): return text[s:e]
    if t == '{' and isinstance(v, dict) and {k for k, _, _ in kids} == set(v) and len(kids) == len(v):
        parts = [(c[1], c[2], render(c, v[k])) for k, c, _ in kids]
    elif t == '{' and isinstance(v, dict) and kids:
        # Members added or taken away: the members kept keep their text, a new one is written at their indent.
        had = {k: (c, at) for k, c, at in kids}
        sep = text[kids[0][1][2]:kids[1][2]] if len(kids) > 1 else ',\n' + text[text.rfind('\n', 0, kids[0][2]) + 1:kids[0][2]]
        items = [text[had[k][1]:had[k][0][1]] + render(had[k][0], x) if k in had
                 else json.dumps(k, ensure_ascii=False) + ': ' + fresh(x, kids[0][2]) for k, x in v.items()]
        return '{' + text[s + 1:kids[0][2]] + sep.join(items) + text[kids[-1][1][2]:e - 1] + '}'
    elif t == '[' and isinstance(v, list) and len(kids) == len(v):
        parts = [(c[1], c[2], render(c, x)) for (_, c, _), x in zip(kids, v)]
    else:
        return fresh(v, s)
    out, at = [], s
    for a, b, r in parts: out += [text[at:a], r]; at = b
    return ''.join(out) + text[at:e]
out = None
if text is not None:
    try:
        root = node(0)
        out = text[:root[1]] + render(root, new) + text[root[2]:]
        if not same(json.loads(out), new): out = None
    except (ValueError, IndexError):
        out = None
if out is None:
    out = json.dumps(new, indent=2, ensure_ascii=False) + '\n'
open(path + '.new', 'w', encoding='utf-8').write(out)
PY
  [ -f "$1.new" ] && mv "$1.new" "$1"
}
usage()  { sed -n '8,17p' "$0" | sed 's/^# \{0,1\}//'; }
FROM="" CELL="" STAGE="" INTO="" PUSH=1
while [ $# -gt 0 ]; do
  case $1 in
    --from) FROM=${2:-}; shift 2 || fail "--from needs a file" ;;
    --cell) CELL=${2:-}; shift 2 || fail "--cell needs the cell's Solution Console address" ;;
    --stage) STAGE=${2:-}; shift 2 || fail "--stage needs dev or test" ;;
    --into) INTO=${2:-}; shift 2 || fail "--into needs a branch" ;;
    --no-push) PUSH=0; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; fail "unknown option $1" ;;
  esac
done
[ -n "$FROM" ] || [ -n "$CELL" ] || { usage >&2; fail "usage: --cell <console address> --stage <dev|test>, or --from <pins json>, is needed"; }
[ -z "$FROM" ] || [ -z "$CELL" ] || { usage >&2; fail "usage: --cell or --from, not both"; }
[ -z "$CELL" ] || [ "$STAGE" = dev ] || [ "$STAGE" = test ] || { usage >&2; fail "usage: --cell needs --stage dev or --stage test"; }
[ -n "$CELL" ] || [ -f "$FROM" ] || fail "no such file: $FROM"
for t in git jq python3; do command -v "$t" >/dev/null || fail "$t is needed"; done
[ -z "$CELL" ] || [ -f "$HERE/cell-capture.py" ] || fail "cell-capture.py is not next to $0"
[ -f "$HERE/validate.sh" ] || fail "validate.sh is not next to $0"
[ -z "$FROM" ] || FROM=$(cd "$(dirname "$FROM")" && pwd)/$(basename "$FROM")
TOP=$(git rev-parse --show-toplevel 2>/dev/null) || fail "run it in your clone of the automations repository"
cd "$TOP" || exit 2
[ -f workflows/workflows.json ] || [ -f functions/functions.json ] \
  || fail "no workflows/workflows.json or functions/functions.json here: run it in your clone of the automations repository"
[ -z "$(git status --porcelain)" ] || fail "this clone has uncommitted changes: commit or stash them first"

W=$(mktemp -d) || exit 2
BR="" ORIG="" UNDO=0
cleanup() {
  if [ "$UNDO" = 1 ] && [ -n "$BR" ]; then
    if git checkout -q -f "$ORIG" 2>/dev/null && git branch -q -D "$BR" 2>/dev/null; then
      echo "the clone is back on $ORIG; $BR was removed" >&2
    else
      echo "could not put the clone back on $ORIG: it is on $(git symbolic-ref -q --short HEAD || git rev-parse --short HEAD)" >&2
    fi
  fi
  rm -rf "$W"
}
trap cleanup EXIT

# 1. The stage's pins.
P="$W/pins.json"
if [ -n "$CELL" ]; then
  python3 "$HERE/cell-capture.py" --cell "$CELL" --out "$P" --pins "$STAGE" || exit $?
else
  cp "$FROM" "$P" || exit 2
fi
jq -e 'type == "object" and (.stage == "dev" or .stage == "test") and (.pins | type == "array")' "$P" >/dev/null 2>&1 \
  || fail "the pins are not in the form this kit reads (stage and pins)"
STAGE=$(jq -r '.stage' "$P")
CELLNAME=$(jq -r '.cell // "cell"' "$P" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9-\n' '-')

# 2. The base: test's pins go into the default branch; dev's into the branch the dev cell follows, when it names this
# repository and origin has it (as pull-back.sh, #1207 slice 3), else the default branch, unless --into names one.
git fetch -q origin 2>/dev/null || echo "note: could not fetch origin; using what this clone has" >&2
DEFAULT=$(git symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null); DEFAULT=${DEFAULT#origin/}
[ -n "$DEFAULT" ] || DEFAULT=$(git ls-remote --symref origin HEAD 2>/dev/null | sed -n 's#^ref: refs/heads/\([^[:space:]]*\)[[:space:]]*HEAD$#\1#p')
DEFAULT=${DEFAULT:-main}
URL=$(git config --get remote.origin.url)
repo_path() {
  local x=${1%/}; x=${x%.git}
  case $x in
    *://*) x=${x#*://}; x=${x#*@}; case $x in */*) x=${x#*/} ;; esac ;;
    *@*:*) x=${x#*:} ;;
  esac
  printf '%s' "$x" | tr 'A-Z' 'a-z'
}
same_repo() {
  local b p; b=$(repo_path "$1"); p=$(repo_path "$2")
  [ -n "$b" ] && [ -n "$p" ] || return 1
  case $b in */*) [ "$p" = "$b" ] || [ "${p%/"$b"}" != "$p" ] ;; *) [ "${p##*/}" = "$b" ] ;; esac
}
if [ "$STAGE" = dev ]; then
  FOLLOWS=""
  if [ -z "$INTO" ] && jq -e '.follows | type == "object"' "$P" >/dev/null; then
    f_err=$(jq -r '.follows.error // ""' "$P"); f_repo=$(jq -r '.follows.repository // ""' "$P"); f_branch=$(jq -r '.follows.branch // ""' "$P")
    if [ -n "$f_err" ]; then echo "note: which branch $CELLNAME follows could not be read ($f_err): into $DEFAULT" >&2
    elif [ -z "$f_branch" ]; then echo "note: $CELLNAME follows no branch yet: into $DEFAULT" >&2
    elif ! same_repo "$f_repo" "$URL"; then echo "note: $CELLNAME follows $f_repo / $f_branch, not this repository: into $DEFAULT (name a branch with --into)" >&2
    elif ! git fetch -q origin "refs/heads/$f_branch:refs/remotes/origin/$f_branch" 2>/dev/null; then
      echo "note: $CELLNAME follows $f_branch, which origin no longer has: into $DEFAULT (name a branch with --into)" >&2
    else FOLLOWS=$f_branch; echo "into $FOLLOWS, the branch $CELLNAME follows"
    fi
  fi
  BASE=${INTO:-${FOLLOWS:-$DEFAULT}}
else
  [ -z "$INTO" ] || [ "$INTO" = "$DEFAULT" ] || refuse "test's switched items go into $DEFAULT, by a pull request; not into $INTO"
  BASE=$DEFAULT
fi
git fetch -q origin "refs/heads/$BASE:refs/remotes/origin/$BASE" 2>/dev/null || git rev-parse -q --verify "refs/remotes/origin/$BASE" >/dev/null \
  || refuse "origin has no branch $BASE"

# 3. This repository's pins: its vendor's, whose switch went through.
VENDOR=$(git show "refs/remotes/origin/$BASE:workflows/workflows.json" 2>/dev/null | jq -r '.vendor // empty' 2>/dev/null)
[ -n "$VENDOR" ] || VENDOR=$(git show "refs/remotes/origin/$BASE:functions/functions.json" 2>/dev/null | jq -r '.vendor // empty' 2>/dev/null)
[ -n "$VENDOR" ] || refuse "$BASE names no vendor in workflows/workflows.json or functions/functions.json"
jq --arg v "$VENDOR" '[.pins[] | select((.state // "pinned") == "pinned" and .vendor == $v and (.type == "workflows" or .type == "functions"))]' "$P" > "$W/mine.json" \
  || fail "could not read the pins"
others=$(jq -r --arg v "$VENDOR" '[.pins[] | select((.state // "pinned") == "pinned" and .vendor != $v) | .vendor] | unique | join(", ")' "$P")
[ -z "$others" ] || echo "note: $others's switched items are in another repository; this one is $VENDOR's" >&2
if [ "$(jq 'length' "$W/mine.json")" = 0 ]; then
  echo "nothing switched on $CELLNAME ($STAGE) for $VENDOR: its workflows and Lambdas run their package's versions"
  exit 0
fi
while IFS= read -r c; do
  [[ "$c" =~ ^[0-9a-f]{40}$ ]] || refuse "a pin names no commit this kit reads ($c): switch it again from the Workflows tab"
  git cat-file -e "$c^{commit}" 2>/dev/null || git fetch -q origin "$c" 2>/dev/null
  git cat-file -e "$c^{commit}" 2>/dev/null \
    || refuse "this clone does not have ${c:0:7}, the commit a switched item is pinned to: is it a clone of the repository the cell's package comes from?"
done < <(jq -r '.[].commit // ""' "$W/mine.json" | sort -u)
while IFS= read -r c; do
  [[ "$c" =~ ^[0-9a-f]{40}$ ]] || refuse "a pin names a commit it left this kit does not read ($c)"
  git cat-file -e "$c^{commit}" 2>/dev/null || git fetch -q origin "$c" 2>/dev/null
  git cat-file -e "$c^{commit}" 2>/dev/null \
    || refuse "this clone does not have ${c:0:7}, the commit a switch left: is it a clone of the repository the cell's package comes from?"
done < <(jq -r '.[].fromCommit // empty' "$W/mine.json" | sort -u)

# 4. The branch from the base's newest commit, and each item's files from its pinned commit.
STAMP=$(date -u +%Y%m%d-%H%M%S)
ORIG=$(git symbolic-ref -q --short HEAD || git rev-parse HEAD)
BR="pullback/$CELLNAME/switched/$STAMP"
n=2; while git rev-parse -q --verify "refs/heads/$BR" >/dev/null; do BR="pullback/$CELLNAME/switched/$STAMP-$n"; n=$((n + 1)); done
git checkout -q -b "$BR" "refs/remotes/origin/$BASE" || { BR=""; fail "could not make a branch from $BASE"; }
UNDO=1
python3 -I - "$W/mine.json" "refs/remotes/origin/$BASE" "$BASE" "$W/lines" "$STAGE" <<'PY' || exit $?
import datetime, json, os, subprocess, sys
mine, base, base_name, lines_out, stage = sys.argv[1:6]
pins = json.load(open(mine))

def git(*a, ok=False):
    r = subprocess.run(['git', *a], capture_output=True)
    if r.returncode and not ok:
        print(f'error: git {" ".join(a)}: {r.stderr.decode(errors="replace").strip()}', file=sys.stderr); sys.exit(2)
    return r
def show(commit, path):
    r = git('show', f'{commit}:{path}', ok=True)
    return r.stdout if r.returncode == 0 else None
def manifest(commit, path):
    raw = show(commit, path)
    try:
        return json.loads(raw) if raw is not None else None
    except ValueError:
        return None
def refuse(msg):
    print(f'refused: {msg}', file=sys.stderr); sys.exit(1)
def short(c): return c[:7]

def entry_paths(t, entry, commit):
    """An entry's files at a commit, when they stay inside workflows/ or functions/: a definition, an image's folder."""
    if not isinstance(entry, dict):
        return []
    if t == 'workflows':
        d = entry.get('definition')
        return [f'workflows/{d}'] if isinstance(d, str) and d and not d.startswith('/') and '..' not in d.split('/') else []
    image = entry.get('image')
    if not isinstance(image, str) or not image or image.startswith('/') or '..' in image.split('/'):
        return []
    return [f'functions/{image}'] if git('cat-file', '-e', f'{commit}:functions/{image}', ok=True).returncode == 0 else []

lists = {'workflows': ('workflows/workflows.json', 'flows'), 'functions': ('functions/functions.json', 'functions')}
here = {t: (json.load(open(f)) if os.path.exists(f) else None) for t, (f, _) in lists.items()}
changed = {t: False for t in lists}
switched = {(p['type'], p['name']): p['commit'] for p in pins}
lines, taken = [], 0
for p in sorted(pins, key=lambda p: (p['type'], p['name'])):
    t, name, c = p['type'], p['name'], p['commit']
    what = 'workflow' if t == 'workflows' else 'Lambda'
    file, key = lists[t]
    old = manifest(c, file)
    entry = next((e for e in (old or {}).get(key, []) if isinstance(e, dict) and e.get('name') == name), None)
    if entry is None:
        refuse(f'{short(c)}, the commit {name} is pinned to, has no {what} {name} in {file}')
    if t == 'workflows':
        d = entry.get('definition')
        if not isinstance(d, str) or d.startswith('/') or '..' in d.split('/'):
            refuse(f'{file} at {short(c)} names {d!r} for {name}, outside workflows/')
        paths = [f'workflows/{d}']
    else:
        image = entry.get('image')
        if not isinstance(image, str) or not image:
            refuse(f'{name} at {short(c)} is not built from an image of this repository: take it back by hand')
        if image.startswith('/') or '..' in image.split('/'):
            refuse(f'{file} at {short(c)} names the image {image!r} for {name}, outside functions/')
        # An image from the customer's registry (#1412) has no folder here: its entry alone says which.
        paths = [f'functions/{image}'] if git('cat-file', '-e', f'{c}:functions/{image}', ok=True).returncode == 0 else []
        sharing = [f['name'] for f in (here['functions'] or {}).get('functions', [])
                   if isinstance(f, dict) and f.get('image') == image and f.get('name') != name and switched.get(('functions', f.get('name'))) != c]
        if sharing:
            refuse(f'{", ".join(sharing)} is built from the image {image} too, and is not switched with {name} to {short(c)}: '
                   f'taking back functions/{image}/ would change it as well. Switch it too, or take {name} back by hand')
    # In sync: the base already has what the pin runs (put back by hand, or merged before).
    now = (here[t] or {}).get(key, [])
    base_entry = next((e for e in now if isinstance(e, dict) and e.get('name') == name), None)
    same_files = not paths or git('diff', '--quiet', c, base, '--', *paths, ok=True).returncode == 0
    if same_files and base_entry == entry:
        print(f'{name}: the base already has what the pin runs ({short(c)}): Unpin it in the Workflows tab')
        continue
    # Changed on the base since what the switch left: someone works on it, so it is not reverted here. The pin names the
    # commit the stage ran before the switch (fromCommit); anything on the base beyond it in the item's files or its entry
    # is refused, whenever it reached the base: test's base is main, usually ahead of what test runs (review of #1609, C1).
    by_hand = f'git checkout {short(c)} -- {" ".join(paths)}, and its entry in {file} as {short(c)} has it' if paths \
        else f'its entry in {file} as {short(c)} has it'
    def moved_since(ref):
        was = next((e for e in (manifest(ref, file) or {}).get(key, []) if isinstance(e, dict) and e.get('name') == name), None)
        look = sorted(set(paths) | set(entry_paths(t, was, ref)))
        moved = []
        if look and git('diff', '--quiet', ref, base, '--', *look, ok=True).returncode != 0:
            log = git('log', '--first-parent', '--format=%h %s', f'{ref}..{base}', '--', *look).stdout.decode(errors='replace').splitlines()
            moved.append('; '.join(l for l in log if l) or ', '.join(look))
        if was != base_entry:
            moved.append(f'its entry in {file}')
        return moved
    left = p.get('fromCommit')
    if left:
        moved = moved_since(left)
        if moved:
            # Only the commit: after a switch from a pin, the version is the pinned one, the commit what the first pin left.
            refuse(f'{name} was changed on {base_name} since the commit its switch left ({short(left)}): '
                   + '; '.join(moved) + f'. Merge by hand: {by_hand}, then keep what those changes need')
    elif stage == 'test':
        # Before switches recorded it: main can hold changes test never ran, which this cannot tell from the ones it did.
        refuse(f'{name}\'s switch does not record the commit it left (switched before the kit could check it), and on test '
               f'{base_name} may hold changes test never ran. Unpin it and switch it again, or take it back by hand: {by_hand}')
    else:
        # Dev runs the branch it follows: the base as it stood at the switch stands in for what the switch left.
        at = p.get('at')
        try:
            since = int(datetime.datetime.fromisoformat(str(at).replace('Z', '+00:00')).timestamp())
        except ValueError:
            since = None
        pre = git('rev-list', '-1', '--first-parent', f'--before={since}', base, ok=True).stdout.decode().strip() if since else ''
        if not pre:
            # No time, or none the base has a commit before: nothing to check against, so refused like test (review of #1609).
            refuse(f'{name}\'s switch does not record the commit it left, and {base_name} has no commit before its time '
                   f'({at}) to stand in for it. Unpin it and switch it again, or take it back by hand: {by_hand}')
        print(f'note: {name}\'s switch does not record the commit it left: {base_name} as it stood at the switch ({at}) is used', file=sys.stderr)
        moved = moved_since(pre)
        if moved:
            refuse(f'{name} was changed on {base_name} since the commit its switch left (as {base_name} stood at {at}): '
                   + '; '.join(moved) + f'. Merge by hand: {by_hand}, then keep what those changes need')
    # The files: the folder as the pinned commit has it, a file added since removed.
    for path in paths:
        git('rm', '-r', '-q', '--ignore-unmatch', '--', path)
        git('checkout', c, '--', path)
    if base_entry != entry:
        if here[t] is None:
            here[t] = {**{k: v for k, v in old.items() if k != key}, key: []}
        lst = here[t].setdefault(key, [])
        i = next((i for i, e in enumerate(lst) if isinstance(e, dict) and e.get('name') == name), None)
        if i is None: lst.append(entry)
        else: lst[i] = entry
        changed[t] = True
    lines.append(f'- {what} {name}: back to version {p.get("version")}, as {short(c)} has it'
                 + (f' (switched by {p["by"]}: {p["reason"]})' if p.get('reason') and p.get('by') else f' ({p["reason"]})' if p.get('reason') else ''))
    print(f'taken: {what} {name} from {short(c)}' + (f' ({", ".join(paths)})' if paths else ''))
    taken += 1
for t, (f, _) in lists.items():
    if changed[t]:
        os.makedirs(os.path.dirname(f), exist_ok=True)
        with open(os.path.join(os.path.dirname(lines_out), f'new-{t}.json'), 'w', encoding='utf-8') as fh:
            json.dump(here[t], fh, indent=2, ensure_ascii=False); fh.write('\n')
open(lines_out, 'w').write('\n'.join(lines))
PY
for t in workflows functions; do
  [ -f "$W/new-$t.json" ] || continue
  keep_layout "$t/$t.json" "$W/new-$t.json" || fail "could not write $t/$t.json"
done
if [ -z "$(git status --porcelain)" ]; then
  UNDO=0; git checkout -q "$ORIG" && git branch -q -D "$BR"
  echo "nothing to take back: $BASE already has what each switched item runs"; exit 0
fi

# 5. The check the delivery runs, then the commit.
if [ -f workflows/workflows.json ]; then
  if ! PACKAGE_TYPE=workflows bash "$HERE/validate.sh" . >"$W/validate.log" 2>&1; then
    cat "$W/validate.log" >&2
    UNDO=0
    refuse "the items taken back do not pass the check (above): they are on $BR, uncommitted, to fix and commit"
  fi
fi
paths=(); [ -d workflows ] && paths+=(workflows); [ -d functions ] && paths+=(functions)
git add -A -- "${paths[@]}" || { UNDO=0; fail "could not stage the items taken back: they are on $BR, uncommitted"; }
TITLE="Put back what $CELLNAME ($STAGE) was switched to"
BODY="$(cat "$W/lines")

Each item's files as the commit of the version it is pinned to has them, on top of $BASE. After the merge and the $( [ "$STAGE" = dev ] && echo delivery || echo promotion ), the package's newest version is what the pins run: Unpin them in the Workflows tab, and nothing changes."
git commit -q -m "$TITLE" -m "$BODY" || { UNDO=0; fail "could not commit: the items taken back are on $BR, uncommitted"; }
UNDO=0
echo "committed on $BR (from $BASE)"
if [ "$PUSH" = 0 ]; then
  echo "not pushed (--no-push): git push -u origin $BR, then open a pull request into $BASE"; exit 0
fi
git push -q -u origin "$BR" || refuse "could not push $BR; it is committed in this clone"

# 6. The pull request: opened here only on CodeCommit in the customer's account, with the developer's AWS credentials,
# as pull-back.sh does (#1467); on GitHub, GitLab and other hosts, how to open it.
HOST=${URL#*://}; HOST=${HOST#*@}; HOST=${HOST%%/*}; HOST=${HOST%%:*}
case $URL in
  codecommit::*|codecommit://*|*git-codecommit.*.amazonaws.com/v1/repos/*|*git-codecommit-fips.*.amazonaws.com/v1/repos/*) TOOL=codecommit ;;
  *git-codecommit.*.amazonaws.com.cn/v1/repos/*) TOOL=codecommit ;;
  *) TOOL="" ;;
esac
if [ "$TOOL" = codecommit ] && command -v aws >/dev/null; then
  CC_REGION="" CC_PROFILE="" CC_NAME=""
  case $URL in
    codecommit:*)
      rest=${URL#codecommit:}; rest=${rest#:}
      case $rest in *://*) CC_REGION=${rest%%://*}; rest=${rest#*://} ;; *) rest=${rest#//} ;; esac
      case $rest in *@*) CC_PROFILE=${rest%%@*}; CC_NAME=${rest#*@} ;; *) CC_NAME=$rest ;; esac ;;
    *) CC_REGION=${HOST#git-codecommit.}; CC_REGION=${CC_REGION#git-codecommit-fips.}; CC_REGION=${CC_REGION%.cn}; CC_REGION=${CC_REGION%.amazonaws.com}
       CC_NAME=${URL##*/v1/repos/}; CC_NAME=${CC_NAME%/} ;;
  esac
  if [ -z "$CC_REGION" ]; then
    CC_REGION=${AWS_DEFAULT_REGION:-}
    [ -n "$CC_REGION" ] || CC_REGION=$(aws configure get region ${CC_PROFILE:+--profile "$CC_PROFILE"} 2>/dev/null)
    [ -n "$CC_REGION" ] || CC_REGION=${AWS_REGION:-}
  fi
  if [[ "$CC_REGION" =~ ^[a-z]{2}(-[a-z]+)+-[0-9]$ ]] && [[ "$CC_NAME" =~ ^[A-Za-z0-9._-]{1,100}$ ]]; then
    TARGETS=$(jq -cn --arg r "$CC_NAME" --arg s "$BR" --arg d "$BASE" '[{repositoryName: $r, sourceReference: $s, destinationReference: $d}]')
    ID=$(aws codecommit create-pull-request --region "$CC_REGION" ${CC_PROFILE:+--profile "$CC_PROFILE"} --title "$TITLE" \
      --description "${BODY:0:10000}" --targets "$TARGETS" --query pullRequest.pullRequestId --output text) && [[ "$ID" =~ ^[0-9]+$ ]] && {
      case $CC_REGION in
        cn-*) CONSOLE=https://console.amazonaws.cn ;;
        us-gov-*) CONSOLE=https://console.amazonaws-us-gov.com ;;
        *) CONSOLE=https://$CC_REGION.console.aws.amazon.com ;;
      esac
      echo "$CONSOLE/codesuite/codecommit/repositories/$CC_NAME/pull-requests/$ID/details?region=$CC_REGION"
      exit 0; }
  else
    echo "note: origin is CodeCommit, but its region or repository could not be told from $URL (set AWS_REGION)" >&2
  fi
fi
echo "pushed $BR: open a pull request from $BR into $BASE in your repository, then review and merge it there"
WEB=${URL%/}; WEB=${WEB%.git}
case $WEB in *://*) WEB=${WEB#*://}; WEB=${WEB#*@}; WEB=${WEB#*/} ;; *@*:*) WEB=${WEB#*:} ;; *) WEB="" ;; esac
if [ "$TOOL" != codecommit ] && [ -n "$HOST" ] && [ -n "$WEB" ]; then
  case $HOST in
    *github*) echo "  in the browser: https://$HOST/$WEB/compare/$BASE...$BR?expand=1" ;;
    *gitlab*) echo "  in the browser: https://$HOST/$WEB/-/merge_requests/new?merge_request%5Bsource_branch%5D=$BR&merge_request%5Btarget_branch%5D=$BASE" ;;
  esac
fi
if [ "$TOOL" != codecommit ]; then
  echo "  with GitHub's CLI: gh pr create --base $BASE --head $BR --fill"
  echo "  with GitLab's CLI: glab mr create --source-branch $BR --target-branch $BASE --fill"
fi
