# Searching a large change

Placeholders are those of `SKILL.md`. Write literal paths.

1. Get the full file list. The freeze script prints only the first 60 entries; this prints all:
   `<GIT> diff -M --name-status <from> <to> -- <paths, if any given>`
2. Put every entry in exactly one group of at most about 1500 changed lines and 25 files. Keep a file
   with its tests and close collaborators. Cut a single huge file by line ranges.
3. Compare the groups with the list before you start. No entry may be missing.
4. Plan the searchers for each group:
   - **Low:** one with all jobs.
   - **Medium:** up to three groups: one per job. More groups: two, A + D + E and B + C.
   - **High:** as medium. After all answers, one more per group with all jobs and that group's
     candidates.
   - At medium and high, F is one searcher for the whole change, with the unchanged prompt.
5. Use the search prompt of `SKILL.md` with these changes:
   - Replace the two patch lines by this command, which shows only the group:
     `<GIT> diff -M <from> <to> -- <files of the group>`
     For a renamed file, name the old and the new path.
   - "Changed files" lists the group. Add: "Other parts of this change are reviewed separately. See
     `<GIT> diff -M --name-status <from> <to>` before you call something missing."
   - For a file cut by line ranges, name the range to review.

If the session cannot run all searchers at once, start them in waves. Then go on with step 4 of
`SKILL.md`, with the candidates of all groups in one list: a mistake repeated across groups is one
finding.
