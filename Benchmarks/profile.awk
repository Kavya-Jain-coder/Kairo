# Process totals from profile.sh. Use actual sample times even if a tick was late.
BEGIN { FS = "," }
function seconds(s,  parts,n,days) {
    days = 0
    if (split(s,parts,"-") == 2) { days = parts[1]; s = parts[2] }
    n = split(s,parts,":")
    return days * 86400 + (n == 3 ? parts[1] * 3600 : 0) + parts[n-1] * 60 + parts[n]
}
function report(label, a, b,  i,span,total,peak) {
    span = elapsed[b] - elapsed[a]
    if (span <= 0) return
    total = peak = 0
    for (i=a; i<=b; i++) {
        total += rss[i]
        if (rss[i] > peak) peak = rss[i]
    }
    printf "%s (%d–%d s) · CPU %.1f%% · RSS %.1f MiB mean, %.1f MiB sampled peak\n", label, elapsed[a], elapsed[b], 100*(cpu[b]-cpu[a])/span, total/(b-a+1)/1024, peak/1024
}
NR == 1 { next }
{
    k = NR - 1
    elapsed[k] = $1 + 0
    cpu[k] = seconds($2)
    rss[k] = $3 + 0
    if (k > 1 && (cpu[k] < cpu[k-1] || elapsed[k] < elapsed[k-1])) bad = 1
}
END {
    if (bad || k < 2 || elapsed[k] <= elapsed[1]) {
        print "Incomplete or inconsistent process samples."
        exit 2
    }
    print "Kairo main process only. CPU 100% equals one core."
    report("Full run",1,k)
    if (elapsed[k] - elapsed[1] >= 90) {
        a = 1
        while (a < k && elapsed[a+1] <= elapsed[1]+30) a++
        b = k
        while (b > a+1 && elapsed[b-1] >= elapsed[k]-60) b--
        report("Beginning",1,a)
        report("Ending",b,k)
    }
}
