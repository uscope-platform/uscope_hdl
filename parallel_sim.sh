#!/usr/bin/env bash
# Runs a test with several seeds at the same time and prints one summary at the end.
#   ./parallel_sim.sh [test] [vectors per run] [number of runs]
# The output of every run is in a log in a temporary directory, which is kept when a run fails
test=${1:-fp_reciprocal}
vectors=${2:-100000000}
runs=${3:-20}

logs=$(mktemp -d)
for seed in $(seq 1 "$runs"); do
    ./build/"$test" "$vectors" --seed="$seed" > "$logs/seed_$seed.log" 2>&1 &
done
wait

failed=0
checked=0
errors=0
for seed in $(seq 1 "$runs"); do
    log="$logs/seed_$seed.log"
    run_checked=$(grep -a "checked" "$log" | tail -1 | grep -oE '[0-9]+ checked' | grep -oE '[0-9]+')
    checked=$((checked + ${run_checked:-0}))
    if ! tail -n 1 "$log" | grep -aq "^PASSED"; then
        failed=$((failed + 1))
        run_errors=$(tail -n 1 "$log" | grep -oE '[0-9]+ errors' | grep -oE '[0-9]+')
        errors=$((errors + ${run_errors:-0}))
        echo "seed $seed: $(tail -n 1 "$log")"
        grep -a "ERROR" "$log" | head -3
    fi
done

echo "-----------------------------------------"
echo "$test: $runs runs of $vectors vectors, $checked checked"
if [ "$failed" -eq 0 ]; then
    echo "PASSED"
    rm -rf "$logs"
else
    echo "FAILED: $failed of $runs runs failed, $errors errors, logs in $logs"
    exit 1
fi
