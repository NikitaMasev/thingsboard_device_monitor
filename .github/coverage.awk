# Flutter emits one LCOV record per Dart source file.
BEGIN {
  print "| Source | Lines hit | Coverage |"
  print "| --- | ---: | ---: |"
}
/^SF:/ {
  file = substr($0, 4)
  gsub(/\\/, "/", file)
  hit = found = 0
}
/^LH:/ { hit = substr($0, 4) + 0 }
/^LF:/ { found = substr($0, 4) + 0 }
/^end_of_record/ && file ~ /^lib\// && found > 0 {
  printf "| `%s` | %d / %d | %.1f%% |\n", file, hit, found, 100 * hit / found
  totalHit += hit
  totalFound += found
}
END {
  if (!totalFound) {
    print "No library lines found in the LCOV report." > "/dev/stderr"
    exit 1
  }
  printf "| **Total** | **%d / %d** | **%.1f%%** |\n", totalHit, totalFound, 100 * totalHit / totalFound
}
