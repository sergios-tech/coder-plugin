# Designs for one candidate

The user has picked a candidate. The result is a file that a specification can be written from.

## 1. Start from the code as it is now

If the report was written in an earlier session, run `<GIT> log --oneline <its Commit>..HEAD -- <files>`. If the
files have changed since, read them anew. If the problem is gone, end with
`ARCHITECTURE NONE (<candidate>: <what solved it>)`.

Read every place of the candidate, all that uses them, and their tests. Then note what each design has to keep:

- what users and callers get today, with the tests that hold it;
- where the places behave differently today. Joining them changes one of them. Say which difference is meant, by
  what you see, and which looks like a mistake. The specification decides, not you.

## 2. Draft two or three designs

They differ in who holds the knowledge or in what a caller has to write. Other names or another folder make no new
design. Start each from another wish:

- the caller writes as little as possible;
- as few places as possible change, because a part that exists takes over the job;
- the knowledge becomes data, a table or a type of its own, that the code only reads;
- the work moves to one place at the edge, and the parts pass on plain values.

Take only designs that someone could defend. Two good ones are better than a third that is there to lose. Say that
the code in them is a sketch that nobody has run.

For each one, with a letter and a short name:

| Part | What it says |
|---|---|
| Idea | one or two sentences |
| Use | the code that a caller writes, in the language and style of the project: for the most usual caller, and for the one it fits least |
| Hides | what callers no longer have to know, and what they still do |
| The change again | the change from the report that should get easier: which files it touches now |
| Steps | the way there. After each step the project works and its checks pass |
| Wrong choice when | the situation in which another design would be better |

The first step adds tests for the behaviour that none holds yet. Then the new form comes in beside the old one, its
users move one after another, and the old form goes last.

## 3. Recommend one

Compare them in a small table: what a caller writes, what is hidden, the places that the change touches, the number
of steps, the risk. Recommend one, with the reason that decided it, and say what would make you choose another.

## 4. Write the file

`DESIGN-<number>.md`, with the number of the candidate, in the folder of the report. Its reader has only this file
and the project:

1. **Title and summary:** what changes and for whom it gets easier. "Design <letter> is recommended. Whoever hands
   this file on names the design to build. The others are there to compare."
2. The date, `Repository:` with its absolute path, `Commit:`, and that the user picked this candidate.
3. **Problem:** with the evidence from the report.
4. **Stays as it is:** the behaviour to keep, and how each point is checked.
5. **Differences today:** each with your recommendation, or "none".
6. **Designs:** with the table and the recommendation.
7. **Done when:** what can be checked from outside, such as a search that finds the decision in one place only. Try
   each search now. It has to find the places of today and nothing that is meant to stay.
8. **Left out:** what someone might expect to be rebuilt too, and why it is not.

Find out whether the file exists by reading it with the file tool, because `ls` outside the project needs an
approval. If it does, take `DESIGN-<number>-2.md` and so on.

## 5. Answer

Give each design with its idea and the code of its usual caller, then the table, the recommendation, and the open
differences. Then print the next step, with the letter of the recommended design:

`/sergios-tech:coder-spec <absolute path of the file> design <letter>`

Add `--dir <checkout>` if the checkout is not the current folder. Say that another letter takes another design, and
that only a person can start this command. End with `ARCHITECTURE DESIGN (<candidate>, <design>)`.
