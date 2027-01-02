# llms-sync - keep GGUF models in sync with Hugging Face.
#
# For every entry in the model registry below, the Hugging Face API is asked
# for the file's size and sha256 (the Git-LFS object id). A file is
# (re-)downloaded when
#   - it is missing under the target directory, or
#   - its size differs from the remote one, or
#   - the remote sha256 differs from the one recorded in <file>.sha256
#     (i.e. upstream replaced the file with a newer version).
#
# Files already recorded as up to date are trusted via their sidecar (cheap);
# pass --verify to re-hash them anyway and catch silent local corruption.
#
# Downloads land in <file>.part, are verified with sha256sum, and only then
# moved into place, so an interrupted or corrupt download never masquerades
# as a complete model. Replacing an existing file needs headroom for both
# copies; the script refuses to download when there is not enough space.
set -euo pipefail

dir="/var/lib/llms"
check_only=0
verify_only=0

usage() {
  cat <<'USAGE'
llms-sync - download/update GGUF models from Hugging Face into a directory
           (default /var/lib/llms).

options:
  -c, --check    dry run: report what is missing/outdated, change nothing
  -v, --verify   also re-hash files already recorded as up to date
      --dir DIR  target directory (default: /var/lib/llms)
  -h, --help     this help

environment:
  HF_TOKEN           bearer token for private/gated repos (optional)
  LLMS_SYNC_LOCK     lock file path (default: /run/lock/llms-sync.lock)
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -c | --check)
      check_only=1
      ;;
    -v | --verify)
      verify_only=1
      ;;
    --dir)
      dir="${2:?--dir requires a value}"
      shift
      ;;
    -h | --help)
      usage
      exit 0
      ;;
    *)
      echo "llms-sync: unknown option '$1'" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

# Registry: "repo|path-in-repo|file-name-under-dir".
# The file names must match what llama.nix points at under /var/lib/llms/.
models=(
  "oracomputing/Qwen4-35B-A3B-Ora-GGUF|Qwen4-35B-A3B-Ora-2.6bpw-00001-of-00002.gguf|Qwen4-35B-A3B-Ora-2.6bpw-00001-of-00002.gguf"
  "oracomputing/Qwen4-35B-A3B-Ora-GGUF|Qwen4-35B-A3B-Ora-2.6bpw-00002-of-00002.gguf|Qwen4-35B-A3B-Ora-2.6bpw-00002-of-00002.gguf"
  "unsloth/Qwen4-35B-A3B-GGUF|UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00001-of-00002.gguf|Qwen4-35B-A3B-UD-IQ2_XS-00001-of-00002.gguf"
  "unsloth/Qwen4-35B-A3B-GGUF|UD-IQ2_XS/Qwen4-35B-A3B-UD-IQ2_XS-00002-of-00002.gguf|Qwen4-35B-A3B-UD-IQ2_XS-00002-of-00002.gguf"
  "unsloth/Qwen4-35B-A3B-GGUF|UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf|Qwen4-35B-A3B-UD-IQ2_XXS-00001-of-00002.gguf"
  "unsloth/Qwen4-35B-A3B-GGUF|UD-IQ2_XXS/Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf|Qwen4-35B-A3B-UD-IQ2_XXS-00002-of-00002.gguf"
  "unsloth/Muse-Glimmer-1.5-30B-GGUF|Muse-Glimmer-1.5-30B-UD-IQ3_M.gguf|Muse-Glimmer-1.5-30B-UD-IQ3_M.gguf"
  "unsloth/Muse-Glimmer-1.5-30B-GGUF|Muse-Glimmer-1.5-30B-UD-Q3_K_XL.gguf|Muse-Glimmer-1.5-30B-UD-Q3_K_XL.gguf"
)

lock="${LLMS_SYNC_LOCK:-/run/lock/llms-sync.lock}"
exec 9>"$lock"
if ! flock -n 9; then
  echo "llms-sync: another instance is already running (lock: $lock)" >&2
  exit 1
fi

curl_args=(--fail --location --show-error --retry 5 --retry-delay 10 --connect-timeout 30)
if [[ -n "${HF_TOKEN:-}" ]]; then
  curl_args+=(--header "Authorization: Bearer $HF_TOKEN")
fi

declare -A trees=()

fetch_tree() {
  local repo="$1"
  if [[ -z "${trees[$repo]:-}" ]]; then
    trees["$repo"]="$(curl -fsSL "${curl_args[@]}" "https://huggingface.co/api/models/$repo/tree/main?recursive=true")"
  fi
}

# download URL TARGET SIZE OID
# Fresh download into TARGET.part, sha256-verified, then moved into place.
# Returns non-zero when it cannot (or should not) run; the caller keeps going.
download() {
  local url="$1" target="$2" size="$3" oid="$4"
  local part="$target.part"
  local avail required

  if [[ $check_only -eq 1 ]]; then
    echo "would download: $target ($size bytes)"
    downloads_planned="$((downloads_planned + 1))"
    return 0
  fi

  mkdir -p "$dir"
  avail="$(df -B1 --output=avail "$dir" | tail -n 1)"
  required="$size"
  if [[ -e "$target" ]]; then
    # Both the old copy and the new one must fit while downloading.
    required="$((size + size))"
  fi
  if ((avail < required)); then
    echo "error: not enough disk space for $target (need $required bytes, $avail free)" >&2
    return 1
  fi

  echo "downloading: $target ($size bytes)"
  rm -f "$part"
  if ! curl "${curl_args[@]}" --output "$part" "$url"; then
    echo "error: download failed: $url" >&2
    rm -f "$part"
    return 1
  fi

  local actual
  actual="$(sha256sum "$part" | cut -d' ' -f1)"
  if [[ "$actual" != "$oid" ]]; then
    echo "error: checksum mismatch for $target (got $actual, want $oid)" >&2
    rm -f "$part"
    return 1
  fi

  # rename(2) swaps atomically; the old file only disappears once the new
  # one is fully downloaded and verified.
  mv "$part" "$target"
  printf '%s\n' "$oid" >"$target.sha256"
  echo "updated:    $target"
  return 0
}

failures=0
downloads_planned=0

for entry in "${models[@]}"; do
  IFS='|' read -r repo path file <<<"$entry"
  target="$dir/$file"
  sidecar="$target.sha256"

  if ! fetch_tree "$repo"; then
    echo "error: cannot query the Hugging Face API for $repo" >&2
    failures="$((failures + 1))"
    continue
  fi

  size="$(jq -r --arg p "$path" '.[] | select(.path == $p) | .size' <<<"${trees[$repo]}")"
  oid="$(jq -r --arg p "$path" '.[] | select(.path == $p) | (.lfs.oid // empty)' <<<"${trees[$repo]}")"

  if [[ -z "$size" || "$size" == "null" ]]; then
    echo "error: $path not found in $repo" >&2
    failures="$((failures + 1))"
    continue
  fi
  if [[ -z "$oid" ]]; then
    echo "error: $repo/$path is not a Git-LFS file; no checksum available" >&2
    failures="$((failures + 1))"
    continue
  fi

  url="https://huggingface.co/$repo/resolve/main/$path"

  if [[ ! -e "$target" ]]; then
    echo "missing:    $file ($size bytes)"
    if ! download "$url" "$target" "$size" "$oid"; then
      failures="$((failures + 1))"
    fi
    continue
  fi

  recorded=""
  if [[ -f "$sidecar" ]]; then
    recorded="$(<"$sidecar")"
  fi

  local_size="$(stat -c %s "$target")"

  if [[ -n "$recorded" && "$recorded" == "$oid" && "$local_size" == "$size" ]]; then
    # Remote unchanged and the local copy matches in size: trust the sidecar
    # unless --verify asks for a full re-hash.
    if [[ $verify_only -eq 0 ]]; then
      echo "up-to-date: $file"
      continue
    fi
  elif [[ "$local_size" != "$size" ]]; then
    echo "outdated:   $file (local $local_size bytes, remote $size bytes)"
    if ! download "$url" "$target" "$size" "$oid"; then
      failures="$((failures + 1))"
    fi
    continue
  fi

  if [[ $check_only -eq 1 ]]; then
    echo "ok:         $file (size matches; run without --check to verify the checksum)"
    continue
  fi

  # No matching sidecar (or --verify): hash the bytes before trusting them.
  echo "verifying:  $file (hashing $(numfmt --to=iec "$size") ...)"
  actual="$(sha256sum "$target" | cut -d' ' -f1)"
  if [[ "$actual" == "$oid" ]]; then
    echo "up-to-date: $file"
    printf '%s\n' "$oid" >"$sidecar"
  else
    echo "outdated:   $file (content differs from $repo)"
    if ! download "$url" "$target" "$size" "$oid"; then
      failures="$((failures + 1))"
    fi
  fi
done

echo
if ((failures > 0)); then
  echo "llms-sync: $failures file(s) failed or were skipped" >&2
  exit 1
fi
if [[ $check_only -eq 1 ]] && ((downloads_planned > 0)); then
  echo "llms-sync: $downloads_planned file(s) would be downloaded/updated"
  exit 0
fi
echo "llms-sync: all models are up to date"
