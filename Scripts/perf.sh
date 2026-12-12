#!/bin/bash
# Measures what Notchly costs while it does nothing: CPU, memory and idle wakeups.
# Leave the island closed and nothing playing, then run:   ./Scripts/perf.sh 120
# (the number is how many seconds to sample, default 60). Run it again with the island open, with music
# playing, and after changing anything, and compare. Budget for a closed island: CPU about 0.3 percent
# or less on average, memory under 80 MB, a few idle wakeups per second at most.
set -u

DURATION="${1:-60}"
PID="$(pgrep -x Notchly | head -1)"
if [ -z "${PID}" ]; then
  echo "Notchly is not running."
  exit 1
fi

echo "Sampling Notchly (pid ${PID}) for ${DURATION} seconds..."
TMP="$(mktemp)"
trap 'rm -f "${TMP}"' EXIT
for _ in $(seq 1 "${DURATION}"); do
  ps -o %cpu=,rss= -p "${PID}" >> "${TMP}" 2>/dev/null
  sleep 1
done

awk '{ cpu += $1; if ($1 > peak) peak = $1; rss = $2 } END {
  if (NR == 0) { print "No samples."; exit 1 }
  printf "CPU    average %.2f%%   peak %.1f%%\n", cpu / NR, peak
  printf "Memory %.0f MB (resident)\n", rss / 1024
}' "${TMP}"

echo "Idle wakeups per second (last sample):"
top -pid "${PID}" -l 2 -s 3 -stats pid,cpu,idlew,power 2>/dev/null | tail -2
