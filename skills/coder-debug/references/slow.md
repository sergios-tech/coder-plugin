# When code is too slow

## Measure before you look for a reason

- The check makes its own input, of a size at which the problem is plain, and exits 1 when it takes longer than is
  promised. If nothing is promised, take the time of the version that worked, or say which limit you chose.
- Take the middle time of `TRY --dir "COPY" --times 5 -- <command>`. One run after another: side by side they slow
  each other down.
- Measure three sizes, each twice the last. If the time doubles too, the work follows the input; if it grows
  fourfold, it follows the square. If the size hardly matters, look for waiting or for work at the start.

## Find the place

Use the profiler of the language, at the largest size, or timers around the halves of the path and then around the
halves of the slower one. Examples: `python3 -m cProfile -s tottime`, `node --cpu-prof`, `go test -cpuprofile`.

- Look at a function's own time and at how often it is called. The cause is often a cheap step that runs too often.
- Time spent waiting for the disk, a server or a lock may not show there. If the program takes much longer than
  its processor time, put timers around those calls.
- Compare the profile of two sizes. The place whose share grows is the one to repair.
- A loop that looks bad is a suspect like any other. Its measured share settles it, and with a small one it stays
  as it is.

## Prove, repair, test

- The proof is the growth, not only the time: with the change in place, twice the input takes about twice the time.
- The result must stay the same. Compare the full output before and after on the same input, order included.
- Let the test count work where it can: calls, comparisons, queries, at two sizes. A test that measures seconds fails
  on a busy machine. If only time can be measured, take a size at which the old code needs at least ten times the
  limit and the new code a tenth of it.

Report a table: size, time before, time after, measured in the same way.
