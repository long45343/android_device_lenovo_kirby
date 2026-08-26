#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat <<'USAGE'
Usage: tb321fu_source_patch_upstream_preflight.sh

After a network-only repo sync, test every exported TB321FU source patch
against the current manifest target without changing any project worktree.
The helper uses temporary Git indexes and reports fast-forward status,
upstream/patch path overlap, apply, diff-check, and reverse-check results.
USAGE
}

if [[ $# -ne 0 ]]; then
    usage >&2
    exit 2
fi

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
device_dir=$(cd "${script_dir}/.." && pwd)
top=$(cd "${device_dir}/../../.." && pwd)
patch_root=${device_dir}/source_patches/lineage-23.2
manifest=${patch_root}/manifest.tsv
trial_dir=$(mktemp -d "${TMPDIR:-/tmp}/tb321fu-upstream-index.XXXXXX")

cleanup() {
    case "${trial_dir}" in
        "${TMPDIR:-/tmp}"/tb321fu-upstream-index.*) rm -rf -- "${trial_dir}" ;;
        *) printf 'unsafe_trial_dir=%s\n' "${trial_dir}" >&2; return 1 ;;
    esac
}
trap cleanup EXIT

total=0
updated=0
non_ff=0
overlap_repos=0
apply_failures=0
diff_check_failures=0
reverse_failures=0

while IFS='|' read -r order repo patch base policy note; do
    case "${order}" in
        ''|'#'*|order) continue ;;
    esac

    total=$((total + 1))
    repo_dir=${top}/${repo}
    patch_file=${patch_root}/${patch}
    target=$(cd "${top}" && repo forall "${repo}" -c \
        'printf "%s\n" "$REPO_LREV"' 2>/dev/null | tail -n1)
    test -n "${target}"
    git -C "${repo_dir}" cat-file -e "${base}^{commit}"
    git -C "${repo_dir}" cat-file -e "${target}^{commit}"

    if [[ "${target}" == "${base}" ]]; then
        update_state=unchanged
    else
        update_state=updated
        updated=$((updated + 1))
    fi

    if git -C "${repo_dir}" merge-base --is-ancestor "${base}" "${target}"; then
        ancestry=fast_forward
    else
        ancestry=non_fast_forward
        non_ff=$((non_ff + 1))
    fi
    ahead=$(git -C "${repo_dir}" rev-list --count "${base}..${target}")
    behind=$(git -C "${repo_dir}" rev-list --count "${target}..${base}")

    mapfile -t overlap_paths < <(
        comm -12 \
            <(git -C "${repo_dir}" diff --name-only "${base}" "${target}" |
                LC_ALL=C sort -u) \
            <(git -C "${repo_dir}" apply --numstat "${patch_file}" |
                cut -f3- | LC_ALL=C sort -u)
    )
    overlap_count=${#overlap_paths[@]}
    if (( overlap_count > 0 )); then
        overlap_repos=$((overlap_repos + 1))
        overlap_csv=$(IFS=,; printf '%s' "${overlap_paths[*]}")
    else
        overlap_csv=-
    fi

    index_file=${trial_dir}/index-${order}
    GIT_INDEX_FILE=${index_file} git -C "${repo_dir}" read-tree "${target}"
    if GIT_INDEX_FILE=${index_file} git -C "${repo_dir}" apply --cached --check \
            "${patch_file}"; then
        apply_state=pass
        GIT_INDEX_FILE=${index_file} git -C "${repo_dir}" apply --cached \
            "${patch_file}"
        applied_path_count=$(GIT_INDEX_FILE=${index_file} git -C "${repo_dir}" \
            diff --cached --name-only "${target}" -- | wc -l)
        if GIT_INDEX_FILE=${index_file} git -C "${repo_dir}" diff --cached \
                --check "${target}" --; then
            diff_check=pass
        else
            diff_check=fail
            diff_check_failures=$((diff_check_failures + 1))
        fi
        if GIT_INDEX_FILE=${index_file} git -C "${repo_dir}" apply --cached \
                --reverse --check "${patch_file}"; then
            reverse_state=pass
        else
            reverse_state=fail
            reverse_failures=$((reverse_failures + 1))
        fi
    else
        apply_state=fail
        diff_check=not_run
        reverse_state=not_run
        applied_path_count=0
        apply_failures=$((apply_failures + 1))
    fi

    printf '%s|%s|base=%s|target=%s|update=%s|ancestry=%s|ahead=%s|behind=%s|overlap_count=%s|overlap_paths=%s|apply=%s|diff_check=%s|reverse_check=%s|applied_paths=%s\n' \
        "${order}" "${repo}" "${base}" "${target}" "${update_state}" \
        "${ancestry}" "${ahead}" "${behind}" "${overlap_count}" \
        "${overlap_csv}" "${apply_state}" "${diff_check}" \
        "${reverse_state}" "${applied_path_count}"
done < "${manifest}"

printf 'preflight_total=%s\n' "${total}"
printf 'preflight_updated=%s\n' "${updated}"
printf 'preflight_non_fast_forward=%s\n' "${non_ff}"
printf 'preflight_overlap_repos=%s\n' "${overlap_repos}"
printf 'preflight_apply_failures=%s\n' "${apply_failures}"
printf 'preflight_diff_check_failures=%s\n' "${diff_check_failures}"
printf 'preflight_reverse_failures=%s\n' "${reverse_failures}"

test "${total}" -gt 0
test "${non_ff}" -eq 0
test "${apply_failures}" -eq 0
test "${diff_check_failures}" -eq 0
test "${reverse_failures}" -eq 0
printf 'source_patch_upstream_preflight=pass\n'
