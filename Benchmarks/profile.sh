#!/bin/bash
# Sample only the running app and allowlisted timing fields. Never save raw logs.
set -euo pipefail
export LC_ALL=C
umask 077
cd "$(dirname "$0")/.."
duration=${1:-60}
label=${2:-}
case "$label" in ""|before|after) ;; *) echo "Choose before or after." >&2; exit 2 ;; esac
[[ $duration =~ ^[1-9][0-9]{0,3}$ ]] && ((duration <= 3600)) || { echo 'Choose 1 to 3600 seconds.' >&2; exit 2; }
pid=$(pgrep -f '^/Applications/Kairo[.]app/Contents/MacOS/Kairo( |$)' || true)
[[ $pid =~ ^[0-9]+$ ]] || { echo 'Open one installed copy of Kairo first.' >&2; exit 2; }
mkdir -p build/bench
out=$(mktemp -d "$PWD/build/bench/profile.XXXXXXXX")
echo "Sampling Kairo for $duration seconds. Keep using it normally."
battery() {
  pmset -g batt 2>/dev/null | awk '
    /drawing from/ {src=($0 ~ /Battery Power/ ? "battery" : "external")}
    /InternalBattery/ && match($0, /[0-9]+%/) {pct=substr($0,RSTART,RLENGTH-1)}
    END {print ((pct!="" && src!="") ? src " " pct : "unknown -")}' || true
}
start=$(date '+%Y-%m-%d %H:%M:%S')
initial=$(battery)
echo 'elapsed_s,cpu_time,rss_kib' > "$out/samples.csv"
SECONDS=0
while :; do
  stats=$(ps -p "$pid" -o time= -o rss=) || { echo 'Kairo exited during measurement.' >&2; exit 2; }
  read -r cpu rss <<< "$stats"
  [[ $rss =~ ^[0-9]+$ ]] || exit 2
  printf '%s,%s,%s\n' "$SECONDS" "$cpu" "$rss" >> "$out/samples.csv"
  ((SECONDS >= duration)) && break
  sleep 1
done
end=$(date '+%Y-%m-%d %H:%M:%S')
final=$(battery)
# The system log can be unavailable on some managed Macs.
if ! /usr/bin/log show --start "$start" --end "$end" --style compact \
  --predicate "processIdentifier == $pid AND subsystem == \"local.kairo.assistant\" AND category == \"trace\"" 2>/dev/null |
  awk '
    /done (instant|model) [0-9]+ms$/ {sub(/ms$/, "", $NF); print $(NF-1),$NF}
    /first (local|remote) [0-9]+ms$/ {sub(/ms$/, "", $NF); print "first-" $(NF-1),$NF}' |
  sort -k2,2n > "$out/times.txt"; then
  : > "$out/times.txt"
fi
{
  echo "Kairo app · $start to $end"
  awk -F, '
    function sec(s,  part,n,d) {
      d=0; if(split(s,part,"-")==2){d=part[1]; s=part[2]}
      n=split(s,part,":")
      return d*86400 + (n==3?part[1]*3600:0) + part[n-1]*60 + part[n]
    }
    NR==2 {t0=$1;c0=sec($2)}
    NR>1 {rss+=$3;if($3>peak) peak=$3}
    END {
      if($1>t0) printf "Average CPU %.1f%% (100%% is one core)\n",100*(sec($2)-c0)/($1-t0)
      printf "Resident memory %.1f MiB average, %.1f MiB sampled peak\n",rss/(NR-1)/1024,peak/1024
    }' "$out/samples.csv"
  if [[ $initial == "battery "* && $final == "battery "* ]]; then
    echo "Whole Mac battery ${initial#* }% to ${final#* }% (keep unplugged throughout)"
  else
    echo "Battery comparison unavailable. Run on battery for both samples."
  fi
  awk '{n[$1]++; v[$1,n[$1]]=$2}
    function show(k,desc,  m,mid){m=n[k]; if(m) {
      mid=(v[k,int((m+1)/2)]+v[k,int((m+2)/2)])/2
      printf "%s, %d samples, median %.1f ms, p95 %d ms\n",desc,m,mid,v[k,int((m*95+99)/100)]
    } else print desc " unavailable (no matching log entries)"}
    END {
      show("instant","Instant completion"); show("model","Model completion")
      show("first-local","Local first text"); show("first-remote","Remote first text")
    }' "$out/times.txt"
  echo 'Timings start at command handling. First text is the first reply fragment, excluding recognition and playback.'
} | tee "$out/summary.txt"
if [[ -n "$label" ]]; then
  cp "$out/summary.txt" "build/bench/$label-$duration.txt"
  if [[ $label == after && -f build/bench/before-$duration.txt ]]; then
    echo "Previous $duration second sample for comparison"
    cat "build/bench/before-$duration.txt"
  fi
fi
echo "Saved in $out"
