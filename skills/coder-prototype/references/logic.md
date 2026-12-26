# A prototype of behaviour

A small program in the project's language, with the standard library only. It runs in a terminal, or as one page
with buttons if those who will try it don't use a terminal. Put it in a new folder, `<tree>/prototype/`, or under
another free name if the project has one. It has two files.

## The logic

It takes the state and a step, and gives back the new state, or says why the step is refused. It doesn't print,
read, look at the clock or draw a random number, and it doesn't know that a display exists. So it can be read by
itself, and its idea can be used again.

- **Time and the outside world are steps:** "15 minutes pass", "the payment goes through", "the payment fails".
  Then every order can be played, and it plays the same way each time. Never wait for real.
- **At the same time** means that the steps of two people or programs are mixed. Split what takes time into its
  beginning and its end, so that something can happen in between.
- **Each possible answer is a rule** with a name, chosen when the program runs. Only what differs is in the rule.
- **What must never happen** is a list of checks that run after each step, such as "one machine, two bookings" or
  "paid, but nothing booked".
- Use the project's own code if the question is about it and loading it touches nothing real. Otherwise rebuild
  the small part that matters, and count that among what the prototype did not show.

## The display

- **Without arguments** it prints the question, the steps, the cases and the rules, shows the state and waits for
  a line. It ends at the end of its input.
- **After each step** it shows the step and the whole state, with a mark at what changed. Surprises are often in
  what should have changed and did not. A broken check stands out:

  ```
  rule keep, case "ends while paying", step 3: 15 minutes pass
    clock      10:15              <- 10:00
    washer 1   held by Ana
    Ana        paying 4.00
    Ben        waits
    BROKEN     held longer than 15 minutes
  ```

- **With a rule and a case as arguments** it plays that case step by step and ends. So you can run it without a
  keyboard, and the user can repeat what you saw.
- **`compare`** plays every case under every rule, with one line for each: how it ends and which checks broke. The
  answer can usually be read from it.

## The cases

Have them ready by name: the one the question is about, nothing there yet, the same step twice, steps out of
order, two at the same time, and a failure half way. Leave out one that can't happen here, and say so.

## Try it

1. Write down what you expect from each case under each rule. A result that you explain only afterwards proves
   nothing.
2. Run `compare`, then play step by step each case in which the rules differ or the result surprises you. Decide
   from the steps whether a surprise is a finding or a mistake in the prototype, and repair only the mistake.
3. Start it once without arguments. It has to show its help and the state, and end.
