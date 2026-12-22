#!/usr/bin/env bash
# Check a customization package before it is delivered (#936): the same checks the cell's intake runs on it
# (scripts/validate-customization.py, lambda/customization-intake), on the partner's own checkout. No AWS, no network.
# In the partner kit it is bin/validate.sh, next to bin/validate-customization.py; deliver.sh runs it before it stores
# anything, so a package the cell would refuse fails in the partner's CI and never reaches the store.
#
#   validate.sh [<folder with customization.json, workflows/ or functions/>, default .] [validator options, e.g. --strict-fields]
#
# What it can't check here, the cell still does: the edition's censhare assets a variant replaces (the intake has the
# edition's index; here a missing checksum is only a warning), the customer's settings and secrets, and collisions with
# the cell's other packages.
#
# A workflows package (#762), a folder with workflows/workflows.json, is checked by the workflow validator instead: the
# deploy's own checks (lib/workflow-validate-cli.ts; in the kit compiled into lib/, with the event schemas in
# docs/events/), which needs Node. A functions package (#674), a folder with functions/functions.json and neither of the
# others, is checked by the functions validator (lib/function-validate-cli.ts): the deploy's rules for functions.json,
# and each function's image, built before for linux/arm64 (Docker, at most 10 GB). PACKAGE_TYPE (censhare-custom,
# workflows or functions) says which; with workflows/ there, the functions are checked only with PACKAGE_TYPE=functions.
# A branding package (#2629), the custom/ folder beside the source (or beside a root branding.json), is checked by the
# branding validator (bin/validate-branding.py): exactly the allow-listed branding files, Cognito's login image limits
# and the credential scan. Only with PACKAGE_TYPE=branding: deliver.sh sets it for the branding of a repository that
# also delivers a censhare-custom package.
#
# Exit: 0 passes (warnings are printed), 1 refused (the reasons are printed), 2 could not check.
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
DIR=.
[ $# -gt 0 ] && [ "${1#-}" = "$1" ] && { DIR=$1; shift; }
case "${1:-}" in -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;; esac
fail() { echo "error: $*" >&2; exit 2; }
case "${PACKAGE_TYPE:-}" in
  "") if [ -f "$DIR/customization.json" ] && [ -f "$DIR/workflows/workflows.json" ]; then
        fail "$DIR has both customization.json and workflows/workflows.json: set PACKAGE_TYPE to censhare-custom or workflows"
      elif [ -f "$DIR/workflows/workflows.json" ]; then TYPE=workflows
      elif [ ! -f "$DIR/customization.json" ] && [ -f "$DIR/functions/functions.json" ]; then TYPE=functions
      else TYPE=censhare-custom; fi ;;
  censhare-custom|workflows|functions|branding) TYPE=$PACKAGE_TYPE ;;
  *) fail "PACKAGE_TYPE must be censhare-custom, workflows, functions or branding, not '$PACKAGE_TYPE'" ;;
esac
if [ "$TYPE" = branding ]; then
  # The kit ships it next to this script; this repository keeps it in scripts/. -I: it reads the partner's files.
  for V in "$HERE/validate-branding.py" "$HERE/../validate-branding.py"; do [ -f "$V" ] && break; done
  [ -f "$V" ] || fail "validate-branding.py is not next to $0"
  command -v python3 >/dev/null || fail "python3 is needed to check the branding"
  python3 -I "$V" "$DIR" "$@"
  rc=$?
  [ "$rc" -le 1 ] && exit "$rc"
  exit 2
fi
if [ "$TYPE" = functions ]; then
  [ $# = 0 ] || fail "the functions validator takes no options ($*)"
  [ -f "$DIR/functions/functions.json" ] || fail "no functions/functions.json in $DIR"
  command -v node >/dev/null || fail "node is needed to check functions"
  if [ -f "$HERE/../lib/function-validate-cli.js" ]; then
    node "$HERE/../lib/function-validate-cli.js" "$DIR"
  elif [ -f "$HERE/../../lib/function-validate-cli.ts" ]; then
    abs=$(cd "$DIR" && pwd) && (cd "$HERE/../.." && node --require ts-node/register lib/function-validate-cli.ts "$abs")
  else
    fail "the functions validator is not next to $0"
  fi
  rc=$?
  [ "$rc" -le 1 ] && exit "$rc"
  exit 2
fi
if [ "$TYPE" = workflows ]; then
  [ $# = 0 ] || fail "the workflow validator takes no options ($*)"
  [ -f "$DIR/workflows/workflows.json" ] || fail "no workflows/workflows.json in $DIR"
  command -v node >/dev/null || fail "node is needed to check workflows"
  # The kit ships it compiled next to bin/; this repository runs the TypeScript.
  if [ -f "$HERE/../lib/workflow-validate-cli.js" ]; then
    node "$HERE/../lib/workflow-validate-cli.js" "$DIR"
  elif [ -f "$HERE/../../lib/workflow-validate-cli.ts" ]; then
    abs=$(cd "$DIR" && pwd) && (cd "$HERE/../.." && node --require ts-node/register lib/workflow-validate-cli.ts "$abs")
  else
    fail "the workflow validator is not next to $0"
  fi
  rc=$?
  [ "$rc" -le 1 ] && exit "$rc"
  exit 2
fi
# The kit ships the validator next to this script; this repository keeps it in scripts/.
for V in "$HERE/validate-customization.py" "$HERE/../validate-customization.py"; do [ -f "$V" ] && break; done
[ -f "$V" ] || fail "validate-customization.py is not next to $0"
command -v python3 >/dev/null || fail "python3 is needed to check the package"
[ -f "$DIR/customization.json" ] || fail "no customization.json in $DIR"
# -I: the validator reads the partner's files, and nothing in the checkout may change what Python imports.
python3 -I "$V" "$DIR" "$@"
rc=$?
[ "$rc" -le 1 ] && exit "$rc"
exit 2
