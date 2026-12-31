#!/bin/bash
# RESULTS="이름=결과 ..." 에 failure나 cancelled가 있으면 실패. 조건에 안 맞아 건너뛴 것(skipped)은 통과다.
fail=0
for r in $RESULTS; do
  echo "$r"
  case $r in *=success|*=skipped) ;; *) fail=1 ;; esac
done
exit $fail
