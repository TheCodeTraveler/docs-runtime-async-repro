#!/usr/bin/env bash
# Runs every leg and writes results/*.log, results/rows.tsv and results/summary.md.
# A BUG leg passes when the bug shows; a CONTROL or FIX leg passes when it is clean.
# Exit code is non-zero if any leg does not behave as its kind requires.
set -u
cd "$(dirname "$0")"
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
rm -rf results; mkdir -p results
: > results/rows.tsv
failures=0

record() { # leg kind learn-or-expected observed verdict
  printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> results/rows.tsv
  echo "LEG $1 [$2] expected: $3 | observed: $4 | $5"
  [ "$5" = PASS ] || failures=$((failures + 1))
}

# leg_app <leg> <kind> <name> <method> <flags-to-assert> <claim> <msbuild-args...>
leg_app() {
  local leg=$1 kind=$2 name=$3 method=$4 want=$5 claim=$6; shift 6
  if ! dotnet build src/App/App.csproj -c Release --no-incremental -o "results/app-$name" -v q -nologo "$@" > "results/app-$name.build.log" 2>&1; then
    record "$leg" "$kind" "$claim" "build failed (see app-$name.build.log)" FAIL; return
  fi
  dotnet "results/app-$name/App.dll" > "results/app-$name.run.log" 2>&1
  if ! grep -q '^Results: 1 2$' "results/app-$name.run.log"; then
    record "$leg" "$kind" "$claim" "app did not print its Results marker" FAIL; return
  fi
  local got; got=$(sed -nE "s/^$method: implFlags=([A-Za-z]+) .*/\1/p" "results/app-$name.run.log")
  if [ "$got" = "$want" ]; then
    record "$leg" "$kind" "$claim" "$method implFlags=$got" PASS
  else
    record "$leg" "$kind" "$claim" "$method implFlags=${got:-missing}, wanted $want" FAIL
  fi
}

# leg_arglist <leg> <kind> <tfm> <opt-out> <expect: error|clean> <claim>
leg_arglist() {
  local leg=$1 kind=$2 tfm=$3 optout=$4 expect=$5 claim=$6
  dotnet build src/Arglist/Arglist.csproj -c Release --no-incremental -v q -nologo -p:Tfm="$tfm" -p:OptOut="$optout" > "results/$leg.build.log" 2>&1
  local rc=$?
  local has9328=no; grep -q 'error CS9328' "results/$leg.build.log" && has9328=yes
  if [ "$expect" = error ]; then
    [ $rc -ne 0 ] && [ $has9328 = yes ] && record "$leg" "$kind" "$claim" "$tfm: CS9328 reported" PASS \
      || record "$leg" "$kind" "$claim" "$tfm: rc=$rc CS9328=$has9328, wanted CS9328" FAIL
  else
    [ $rc -eq 0 ] && [ $has9328 = no ] && record "$leg" "$kind" "$claim" "$tfm: Build succeeded, no CS9328" PASS \
      || record "$leg" "$kind" "$claim" "$tfm: rc=$rc CS9328=$has9328, wanted a clean build" FAIL
  fi
}

# Returns "<runtime-async> <state-machine> <iterator>" for one assembly.
scan_row() { # <log> <assembly.dll>
  awk -F' [|] ' -v a="$2" '$1 == a { print $2, $3, $4 }' "$1"
}

leg_bcl() { # leg kind
  local shared
  shared=$(dotnet --list-runtimes | sed -nE 's#^Microsoft\.NETCore\.App (11\.0\.0) \[(.*)\]$#\2/\1#p' | head -1)
  [ -d "$shared" ] || { record bug-bcl-still-has-state-machines BUG 'scan the 11.0.0 shared framework' "runtime 11.0.0 not found" FAIL; return; }
  dotnet run --project src/BclCount -c Release -- "$shared" > results/bcl-shared-framework.log 2>&1
  local assembly missing=""
  local observed="$(awk -F' [|] ' '$1 == "TOTAL" { print "TOTAL runtime-async=" $2 " stateMachines=" $3 " iterators=" $4 }' results/bcl-shared-framework.log); $(grep '^Assemblies that still contain' results/bcl-shared-framework.log); "
  for assembly in System.Private.CoreLib.dll System.Net.Http.dll System.Text.Json.dll; do
    read -r asyncCount stateMachines iterators <<< "$(scan_row results/bcl-shared-framework.log "$assembly")"
    observed+="$assembly async=$asyncCount stateMachines=$stateMachines iterators=$iterators; "
    [ "${stateMachines:-0}" -gt 0 ] || missing+="$assembly "
  done
  [ -z "$missing" ] && record bug-bcl-still-has-state-machines BUG \
      'Learn: libraries "no longer contain compiler-generated state machines"' "$observed" PASS \
    || record bug-bcl-still-has-state-machines BUG 'Learn: no state machines' "no [AsyncStateMachine] in: $missing| $observed" FAIL
}

leg_bcl_control() {
  mkdir -p results/scan-on results/scan-off
  cp results/app-pooled/App.dll results/scan-on/
  cp results/app-off/App.dll results/scan-off/
  dotnet run --project src/BclCount -c Release -- results/scan-on > results/bcl-control-on.log 2>&1
  dotnet run --project src/BclCount -c Release -- results/scan-off > results/bcl-control-off.log 2>&1
  read -r onAsync onSm onIt <<< "$(scan_row results/bcl-control-on.log App.dll)"
  read -r offAsync offSm offIt <<< "$(scan_row results/bcl-control-off.log App.dll)"
  if [ "${onAsync:-0}" -gt 0 ] && [ "${onSm:-1}" -eq 0 ] && [ "${offAsync:-1}" -eq 0 ] && [ "${offSm:-0}" -gt 0 ]; then
    record control-scanner-tells-modes-apart CONTROL \
      'scanner sees runtime async only with the switch on, state machines only with it off' \
      "switch on: async=$onAsync stateMachines=$onSm; switch off: async=$offAsync stateMachines=$offSm" PASS
  else
    record control-scanner-tells-modes-apart CONTROL 'scanner distinguishes modes' \
      "on: ${onAsync:-?}/${onSm:-?}; off: ${offAsync:-?}/${offSm:-?}" FAIL
  fi
}

leg_app bug-opt-out-property-is-noop BUG optout PlainAsync Async \
  'Learn: UseRuntimeAsync=false opts out (classic IL expected)' -p:Mode=on -p:SetUseRuntimeAsyncFalse=true
leg_app bug-pooled-method-not-opted-out BUG pooled PooledAsync Async \
  'Learn: pooled methods opt out (classic IL expected)' -p:Mode=on
leg_app control-switch-off CONTROL off PlainAsync IL \
  'no switch: classic async method' -p:Mode=none
leg_app control-switch-off-pooled CONTROL off PooledAsync IL \
  'no switch: classic pooled method' -p:Mode=none
leg_app fix-append-runtime-async-off FIX fix PlainAsync IL \
  'append runtime-async=off after the inherited on' -p:Mode=on-then-off
leg_bcl
leg_bcl_control
leg_arglist control-cs9328-net9 CONTROL net9.0 false clean \
  'net9.0 ignores the switch: no CS9328'
leg_arglist bug-cs9328-net10 BUG net10.0 false error \
  'Learn: CS9328 is fixed by targeting .NET 10+ (still reported on net10.0)'
leg_arglist bug-cs9328-net11 BUG net11.0 false error \
  'Learn: CS9328 is fixed by targeting .NET 10+ (still reported on net11.0)'
leg_arglist fix-cs9328-opt-out-attribute FIX net11.0 true clean \
  '[RuntimeAsyncMethodGeneration(false)] removes CS9328'

{
  echo "| Leg | Kind | Expected | Observed | Result |"
  echo "|---|---|---|---|---|"
  while IFS=$'\t' read -r leg kind expected observed verdict; do
    echo "| $leg | $kind | $expected | $observed | $verdict |"
  done < results/rows.tsv
  echo
  if [ "$failures" -eq 0 ]; then
    echo "**GREEN: every BUG leg shows the bug and every CONTROL and FIX leg is clean.**"
  else
    echo "**RED: $failures leg(s) did not behave as required.**"
  fi
} > results/summary.md
cat results/summary.md
exit $([ "$failures" -eq 0 ] && echo 0 || echo 1)
