#!/usr/bin/env bash
# vlib-sync.sh V_CHECKOUT: rebuild V_CHECKOUT/vlib/viltrum from this repo's HEAD (or $REF) in the
# form vlang/v#34097 added it, then check it with that checkout's V. Run it on Linux: the engine
# tests need epoll. It does not commit; review `git -C V_CHECKOUT diff` and open the PR from there.
# SKIP_TESTS=1 leaves out `v test` (about 4 minutes on 4 cores).
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
v_root=$(cd "${1:?usage: scripts/vlib-sync.sh PATH_TO_V_CHECKOUT}" && pwd)
v=$v_root/v
dst=$v_root/vlib/viltrum
[ -x "$v" ] || { echo "vlib-sync: no V binary at $v (run make there)" >&2; exit 1; }

# Only the module goes to vlib; docs, benches, examples and scripts stay on GitHub. v.mod goes too:
# the engine includes its C headers through @VMODROOT.
module=(viltrum.v middleware.v v.mod LICENSE driver engine http1 http2 jsondoc jsonenc protobuf router tests)
stay=(benches examples scripts)
for d in $(git -C "$here" ls-tree -d --name-only "${REF:-HEAD}"); do
	if [[ " ${module[*]} ${stay[*]} " != *" $d "* ]] && git -C "$here" ls-tree -r --name-only "${REF:-HEAD}" -- "$d" | grep -q '\.v$'; then
		echo "vlib-sync: $d/ has V files but is in neither list in $0; add it to one" >&2
		exit 1
	fi
done

rm -rf "$dst"
mkdir -p "$dst"
git -C "$here" archive "${REF:-HEAD}" "${module[@]}" | tar xf - -C "$dst"
cp "$here/scripts/vlib-readme.md" "$dst/README.md"
# V master deprecates usize (an error under -prod) and V 0.5.2 has no uint.
# shortcut: a rewrite here; drop it once the repo targets a V release with uint.
grep -rlw usize "$dst" | xargs -r sed -i 's/\busize\b/uint/g'
"$v" fmt -w "$dst" >/dev/null

"$v" fmt -verify "$dst"
"$v" check-md "$dst/README.md"
"$v" doc -f md -o "$(mktemp -d)" "$dst" >/dev/null
if [ "${SKIP_TESTS:-}" != 1 ]; then
	"$v" test "$dst"
fi
echo "vlib-sync: $dst is ready; review with: git -C $v_root status"
