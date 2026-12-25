# When the project can't run in a copy

Some projects run only in their own checkout: they need files that git ignores and nothing can install, or a
fixed path. Then experiment there, but never by hand: a change made with the edit tool would stay in the user's
files if the session ended.

## Experiments

Write each change as a patch, `RUN/try-1.patch` and so on, with paths from `ROOT` and one change in each. `BREAK` is
the break-check script of section 1, written out. It applies the patch, runs the check and puts the files back:

```bash
BREAK --dir "<checkout>" --patch "RUN/try-1.patch" -- <check>
```

It was made for tests, where a failure is the good news. Here, read it like this:

| It exits | Which means |
|---|---|
| 0, and the check itself exited 1 | The problem is still there. |
| 0, with any other code of the check | The change broke something else. This tells nothing. |
| 1 | The check passed: the problem is gone. |
| 2 | Nothing ran. Correct the patch or the command. |
| 3 | It took too long. Give it `--timeout <seconds>`, and the call itself more time. |

The proof of section 5 is a call that exits 1, and after it the check alone, which exits 1 again. To repeat the
check, put `TRY` with its options before it, inside this call.

## Repair

Do the steps of section 6 in the checkout itself, the test first. Put it into a file that exists, because a new one
can't be removed again. Take a failed attempt back with the edit tool, and see by the fingerprint of section 7 that
nothing of it is left. What the runs write to ignored folders stays: say so if it matters.
