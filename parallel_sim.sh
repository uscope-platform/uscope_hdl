#!/usr/bin/env bash
# Runs a test with several seeds at the same time and prints one summary at the end.
#   ./parallel_sim.sh [test] [vectors per run] [number of runs] [other options of the test]
# The output of every run is in a log in a temporary directory, which is kept when a run fails.
# The progress of all the runs is printed every 5%, with the errors so far and the time left.
# The test is built first
test=${1:-fp_reciprocal}
vectors=${2:-100000000}
runs=${3:-20}
shift $(($# < 3 ? $# : 3))

[ -d build ] || cmake -S . -B build > /dev/null || exit 1
cmake --build build --target "$test" -j || exit 1

logs=$(mktemp -d)
for seed in $(seq 1 "$runs"); do
    stdbuf -oL ./build/"$test" "$vectors" --seed="$seed" --runs="$runs" "$@" > "$logs/seed_$seed.log" 2>&1 &
done

format_time() {
    printf "%d:%02d:%02d" $(($1 / 3600)) $(($1 % 3600 / 60)) $(($1 % 60))
}

# the progress of a run is the last percentage in its log, the one of all of them is the average
start=$SECONDS
next=5
while [ -n "$(jobs -rp)" ]; do
    sleep 1
    total=0
    partial_errors=0
    for seed in $(seq 1 "$runs"); do
        last=$(grep -aE '^ *[0-9]+% ' "$logs/seed_$seed.log" | tail -1)
        percent=$(echo "$last" | grep -oE '^ *[0-9]+' | tr -dc '0-9')
        run_errors=$(echo "$last" | grep -oE '[0-9]+ errors' | grep -oE '[0-9]+')
        total=$((total + ${percent:-0}))
        partial_errors=$((partial_errors + ${run_errors:-0}))
    done
    progress=$((total / runs))
    if [ "$progress" -ge "$next" ]; then
        elapsed=$((SECONDS - start))
        echo "$(printf '%3d' "$progress")%  errors $partial_errors  elapsed $(format_time "$elapsed")  eta $(format_time $((elapsed * (100 - progress) / progress)))"
        next=$((progress / 5 * 5 + 5))
    fi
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
