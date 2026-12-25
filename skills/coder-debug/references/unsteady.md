# When a problem comes and goes

One run proves nothing here, neither that the problem is there nor that it is gone. Count.

## Measure how often

`TRY --dir "COPY" --times 50 -- <check>` gives the first number, such as `7 of 50 runs`. If it never fails, take
500 runs, or as many as fit in a few minutes. A larger number needs `--timeout <seconds>` and more time for the call
itself. If a run can hang, `--each <seconds>` stops it and counts it as failed.

## Make it happen more often

Each of these is an experiment too, because a rate that changes tells what the problem depends on. Compare equal
numbers of runs.

- **Side by side:** `--parallel 8`. More failures point to load, or to a file, port or table that runs share.
- **A fixed seed:** each run finds its number in `REPEAT_RUN`. Let the check use it as the seed of the program's
  random numbers, or of the order of its sets and maps. If the same runs then fail every time, it is chance
  or order, not timing.
- **A pause at the suspected place,** in `COPY`: some milliseconds before or after a step. If it now fails always, or
  never, this step takes part.
- **The order of the tests:** the failing one alone, after each of the others, and in reverse.
- **The clock:** a time near midnight, the end of a month, or the change to summer time.

Keep the form that fails most often. Best is one that fails in every run: with it, single runs count again.

## Rule out, prove, repair

- A cause is ruled out, and a repair works, only after enough runs. The number is five times the runs that one
  failure took on average, so 36 after `7 of 50`; the old rate would then have shown itself with more than 99 %
  certainty. Take ten times when you saw fewer than five failures, because the rate itself is uncertain then.
- Prove the cause with the forced form too: with the pause or seed still in place, the repair must pass every run.
- The test fails in **every** run on the old code. Force the bad order: a stand-in that answers in the wrong order, a
  fixed seed, a step that waits for another. If that is impossible, repeat inside the test and report how often it
  fails on the old code.
- A retry, a longer wait or a skipped test hides the problem. None of them is a repair.

Report both rates with their number of runs, measured in the same way.
