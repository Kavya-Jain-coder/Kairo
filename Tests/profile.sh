#!/bin/bash
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")/.."
summary=$(awk -f Benchmarks/profile.awk <<'CSV'
elapsed_s,cpu_time,rss_kib
0,59:55.00,10240
29,01:00:00.80,20480
61,01:00:04.00,10240
90,01:00:06.90,10240
120,01:00:09.90,10240
CSV
)
grep -Fq 'Full run (0–120 s) · CPU 12.4% · RSS 12.0 MiB mean, 20.0 MiB sampled peak' <<< "$summary"
grep -Fq 'Beginning (0–29 s) · CPU 20.0%' <<< "$summary"
grep -Fq 'Ending (61–120 s) · CPU 10.0% · RSS 10.0 MiB mean, 10.0 MiB sampled peak' <<< "$summary"
short=$(printf 'header\n0,23:59:59.50,1024\n10,1-00:00:00.50,1024\n' | awk -f Benchmarks/profile.awk)
grep -Fq 'Full run (0–10 s) · CPU 10.0%' <<< "$short"
[[ $short != *Beginning* && $short != *Ending* ]]
if printf 'header\n0,1:00.00,1024\n5,0:02.00,1024\n' | awk -f Benchmarks/profile.awk >/dev/null; then exit 1; fi
echo "Passed sample intervals, CPU rollover and invalid process totals."
