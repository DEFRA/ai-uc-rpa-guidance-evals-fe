#!/bin/bash

# Check for unpinned dependencies in package.json, package-lock.json, Dockerfile and Compose files
set -e

check_package_json() {
  local filename="$1"
  
  if [[ ! -f "$filename" ]]; then
    echo "ERROR: File not found: $filename"
    return 1
  fi
  
  local unpinned_deps
  unpinned_deps=$(jq -r '
    (.dependencies // {}, .devDependencies // {}) |
    to_entries[] |
    select(.value | test("^[^0-9]")) |
    "\(.key): \(.value)"
  ' "$filename")
  
  if [[ -n "$unpinned_deps" ]]; then
    echo "ERROR: Unpinned dependencies found in $filename:"
    echo "$unpinned_deps"
    return 1
  fi
  
  return 0
}

check_package_lock_json() {
  local filename="$1"
  
  if [[ ! -f "$filename" ]]; then
    echo "ERROR: File not found: $filename"
    return 1
  fi
  
  local unpinned_deps
  unpinned_deps=$(jq -r '
    .packages."".dependencies // {}, .packages."".devDependencies // {} |
    to_entries[] |
    select(.value | test("^[^0-9]")) |
    "\(.key): \(.value)"
  ' "$filename")
  
  if [[ -n "$unpinned_deps" ]]; then
    echo "ERROR: Unpinned dependencies found in $filename:"
    echo "$unpinned_deps"
    return 1
  fi
  
  return 0
}

check_dockerfile() {
  local filename="$1"
  local stages=()
  local errors=0

  if [[ ! -f "$filename" ]]; then
    return 0
  fi

  while read -r image stage; do
    if [[ "$image" == *'${'* ]]; then
      echo "ERROR: Base image built from an ARG in $filename: $image"
      errors=1
    elif [[ "$image" == "scratch" || " ${stages[*]} " == *" $image "* ]]; then
      :
    elif [[ "${image##*/}" != *:* || "$image" == *:latest || "$image" == *:latest@* ]]; then
      echo "ERROR: Base image not pinned to an exact tag in $filename: $image"
      errors=1
    fi

    if [[ -n "$stage" ]]; then
      stages+=("$stage")
    fi
  done < <(awk 'toupper($1) == "FROM" {
    image = ""; stage = ""
    for (i = 2; i <= NF; i++) {
      if ($i ~ /^--/) continue
      if (image == "") { image = $i; continue }
      if (toupper($i) == "AS") { stage = $(i + 1); break }
    }
    print image, stage
  }' "$filename")

  return $errors
}

check_compose_file() {
  local filename="$1"

  if [[ ! -f "$filename" ]]; then
    return 0
  fi

  local undigested
  undigested=$(grep -nE '^[[:space:]]*image:' "$filename" | grep -v '@sha256:' || true)

  if [[ -n "$undigested" ]]; then
    echo "ERROR: Compose images without a sha256 digest in $filename:"
    echo "$undigested"
    return 1
  fi

  return 0
}

# Check npm manifests
check_package_json "package.json"
check_package_lock_json "package-lock.json"

# Check Dockerfile and Compose files
check_dockerfile "Dockerfile"
shopt -s nullglob
for compose_file in compose*.yaml compose*.yml docker-compose*.yaml docker-compose*.yml; do
  check_compose_file "$compose_file"
done

echo "All dependencies and images are properly pinned."
exit 0
