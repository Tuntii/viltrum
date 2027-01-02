#!/usr/bin/env bash
# vlib-sync.sh V_CHECKOUT: rebuild the sources of V_CHECKOUT/vlib/viltrum from this repo's HEAD (or
# $REF) in the form vlang/v#34097 added them, then check them with that checkout's V. Run it on Linux:
# the engine tests need epoll. It does not commit; review `git -C V_CHECKOUT diff` and open the PR there.
# SKIP_TESTS=1 leaves out `v test` (about 4 minutes on 4 cores).
# CHECK=1 changes nothing in V_CHECKOUT: it answers whether a sync would go through (the patches apply,
# V changed no source this repo lacks) and lists V's commits since the last one. CI runs it weekly.
#
# V's maintainers edit vlib/viltrum too, so the script never throws their work away (what this repo
# cannot take while it supports V 0.5.3 stays in vlib as a patch in scripts/vlib-patches/):
# - it stops when a source file there changed after the last sync (the last commit on its v.mod) and
#   this repo does not have the change: port it first, then sync. FORCE=1 overwrites anyway. A
#   commit whose change looks different here once ported is listed in scripts/vlib-ported.
# - the tests there are V's: they keep their own layout (several of ours merged into one file to save
#   builds), so *_test.v files and tests/ are left alone. The test files this repo changed since that
#   release are listed at the end, to port by hand.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)
v_root=$(cd "${1:?usage: scripts/vlib-sync.sh PATH_TO_V_CHECKOUT}" && pwd)
v=$v_root/v
dst=$v_root/vlib/viltrum
ref=${REF:-HEAD}
[ -x "$v" ] || { echo "vlib-sync: no V binary at $v (run make there)" >&2; exit 1; }

# Only the module goes to vlib; docs, benches, examples and scripts stay on GitHub. v.mod goes too:
# the engine includes its C headers through @VMODROOT.
module=(viltrum.v middleware.v v.mod LICENSE driver engine http1 http2 jsondoc jsonenc pg protobuf router tests)
stay=(benches examples scripts)
for d in $(git -C "$here" ls-tree -d --name-only "$ref"); do
	if [[ " ${module[*]} ${stay[*]} " != *" $d "* ]] && git -C "$here" ls-tree -r --name-only "$ref" -- "$d" | grep -q '\.v$'; then
		echo "vlib-sync: $d/ has V files but is in neither list in $0; add it to one" >&2
		exit 1
	fi
done

# vlib_form REF DIR: the module at REF as vlib holds it, tests left out.
vlib_form() {
	mkdir -p "$2"
	git -C "$here" archive "$1" "${module[@]}" | tar xf - -C "$2"
	rm -rf "$2/tests"
	find "$2" -name '*_test.v' -delete
	cp "$here/scripts/vlib-readme.md" "$2/README.md"
	"$v" fmt -w "$2" >/dev/null
	# Changes V's maintainers made in vlib that this repo cannot take while it supports V 0.5.3
	# (declarations builtin has since): each is kept
	# as a patch to the vlib form, named after its V PR or commit. One that no longer applies
	# stops the sync: refresh it against the new release.
	for p in "$here"/scripts/vlib-patches/*.diff; do
		[ -e "$p" ] || continue
		patch -s -p1 --forward --batch --no-backup-if-mismatch -d "$2" <"$p" ||
			{ echo "vlib-sync: $p no longer applies to $1; refresh it" >&2; exit 1; }
	done
}

# sources lists a tree's files other than tests and README.md, relative to it.
sources() {
	(cd "$1" && find . -type f ! -name '*_test.v' ! -path './tests/*' ! -name README.md | sort)
}

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
vlib_form "$ref" "$tmp/new"
was=$(sed -n "s/^[[:space:]]*version:[[:space:]]*'\(.*\)'.*/\1/p" "$dst/v.mod" 2>/dev/null || true)
if [ -n "$was" ] && [ "${FORCE:-}" != 1 ]; then
	# only a sync changes v.mod, so whatever touched a source after it was V's work
	[ "$(git -C "$v_root" rev-parse --is-shallow-repository)" = false ] ||
		{ echo "vlib-sync: $v_root is a shallow clone; fetch its history (git fetch --unshallow) or set FORCE=1" >&2; exit 1; }
	synced=$(git -C "$v_root" log -1 --format=%H -- vlib/viltrum/v.mod)
	echo "vlib-sync: V's commits on vlib/viltrum since the sync to v$was (a fix in a test may be worth porting):"
	git -C "$v_root" log --format='  %h %as %an: %s' "$synced..HEAD" -- vlib/viltrum
	changed=
	for f in $(git -C "$v_root" diff --no-renames --name-only "$synced" HEAD -- vlib/viltrum \
		':(exclude)*_test.v' ':(exclude)vlib/viltrum/tests' ':(exclude)vlib/viltrum/README.md'); do
		# commits ported by hand, where the code around them differs here
		git -C "$v_root" log --format=%h --abbrev=9 "$synced..HEAD" -- "$f" |
			grep -vFf <(cut -d' ' -f1 "$here/scripts/vlib-ported") >/dev/null || continue
		# a change the new sources have already can be taken back out of them
		git -C "$v_root" diff --no-renames "$synced" HEAD -- "$f" |
			patch -s -R -p3 --force --dry-run -d "$tmp/new" >/dev/null 2>&1 || changed+=$f$'\n'
	done
	if [ -n "$changed" ]; then
		echo "vlib-sync: V changed these sources since the sync to v$was; port that to this repo first:" >&2
		printf %s "$changed" | sed 's/^/  /' >&2
		echo "  (git -C $v_root log -p $synced..HEAD -- vlib/viltrum; FORCE=1 overwrites them)" >&2
		exit 1
	fi
fi
if [ "${CHECK:-}" = 1 ]; then
	echo "vlib-sync: $ref would sync onto $(git -C "$v_root" log -1 --format='V %h (%as)')"
	exit 0
fi

for f in $(sources "$dst"); do
	rm -f "$dst/$f"
done
cp -r "$tmp/new/." "$dst/"
find "$dst" -type d -empty -delete

"$v" fmt -verify "$dst"
"$v" check-md "$dst/README.md"
"$v" doc -f md -o "$tmp/doc" "$dst" >/dev/null
failed=0
if [ "${SKIP_TESTS:-}" != 1 ]; then
	"$v" test "$dst" || failed=1
fi
# listed after the tests too: a vlib test that no longer builds is usually one of these
if [ -n "$was" ]; then
	tests=$(git -C "$here" diff --name-only "v$was" "$ref" -- "${module[@]}" | grep -E '_test\.v$|^tests/' || true)
	if [ -n "$tests" ]; then
		echo "vlib-sync: tests changed in this repo since v$was (vlib keeps its own test files; port by hand):"
		echo "$tests" | sed 's/^/  /'
	fi
fi
if [ "$failed" = 1 ]; then
	echo "vlib-sync: v test failed in $dst; port the test changes above, then run it again" >&2
	exit 1
fi
echo "vlib-sync: $dst is ready; review with: git -C $v_root status"
