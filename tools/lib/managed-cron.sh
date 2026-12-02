#!/usr/bin/env bash
# The caller supplies the marker and a command pattern for its own invocation.
# Read failures other than cron's explicit absent-crontab result fail closed.
managed_cron_read() {
  local output rc=0
  output="$(LC_ALL=C crontab -l 2>&1)" || rc=$?
  if [ "$rc" -eq 0 ]; then
    printf '%s\n' "$output"
  elif ! { [ "$rc" -eq 1 ] && [[ "$output" =~ ^(crontab:\ )?no\ crontab\ for\ [^[:space:]]+$ ]]; }; then
    printf 'could not read the user crontab: %s\n' "${output:-exit $rc}" >&2
    return 2
  fi
}

managed_cron_matches() {
  local prefix='^[[:blank:]]*([^[:blank:]]+[[:blank:]]+){5}'
  [[ ! "$1" =~ ^[[:blank:]]*\# && "$1" =~ ${prefix}${2} ]]
}

managed_cron_check() {
  local marker="$1" identity="$2" expected="$3" line previous='' matching=0 markers=0 jobs=0
  while IFS= read -r line; do
    if [ "$line" = "$marker" ]; then
      markers=$((markers + 1))
    elif managed_cron_matches "$line" "$identity"; then
      jobs=$((jobs + 1))
      if [ "$previous" = "$marker" ] && [ "$line" = "$expected" ]; then
        matching=$((matching + 1))
      fi
    fi
    previous="$line"
  done
  [ "$markers" -eq 1 ] && [ "$jobs" -eq 1 ] && [ "$matching" -eq 1 ]
}

managed_cron_strip() {
  local marker="$1" identity="$2" line
  while IFS= read -r line; do
    [ "$line" != "$marker" ] || continue
    if ! managed_cron_matches "$line" "$identity"; then
      printf '%s\n' "$line"
    fi
  done
}
