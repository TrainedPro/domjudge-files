# Part 3 Field Reference: Writing DomJudge Problems

Companion table reference for Part 3: Writing DomJudge Problems (DomJudge 9.0.2).

## The Five Sample Problems

| Label | Id | What it shows | Checker |
|---|---|---|---|
| A | `hello-exact` | Exact output, legacy `problem.yaml` **and** `domjudge-problem.ini` in one package. Based on the `hello` example from my problem setter notes | Default, `case_sensitive space_change_sensitive` |
| B | `circle-area` | Floating point answers | Default, `float_tolerance 1e-6` |
| C | `any-pair` | Many correct answers (print any pair that sums to a target) | Custom (special judge), raw exit codes, no library |
| D | `guess` | Interactive guessing game, written in the 2025-09 `problem.yaml` form | Custom interactive (the `guess` example from Kattis problemtools, license cc by-sa) |
| E | `big-sum` | Test data in subfolders (`secret/small/`, `secret/large/`), integer overflow | Default |

## problem.yaml: Legacy Form and 2025-09 Form - Keys DomJudge 9.0.2 reads

| Field | What it does | Allowed values | Default | Required? | What breaks if wrong |
|---|---|---|---|---|---|
| `name` | Problem name shown everywhere | Text, or a map per language. From a map, `en` is used if present, otherwise the first entry | The label: the ini `short-name`, otherwise the problem id | No | Overrides `name` in `domjudge-problem.ini` (OBSERVED: the ini in `hello-exact` says "This name loses to problem.yaml", the problem is called "Hello Exact") |
| `type` | Problem type | Space separated list of `pass-fail`, `scoring`, `multi-pass`, `interactive`, `submit-answer` | `pass-fail` | No | `pass-fail scoring` together: `Invalid problem type: must be exactly one of 'pass-fail' or 'scoring'.` `submit-answer` cannot be combined with `multi-pass` or `interactive`. Any `interactive` turns on the custom interactive checker, so the package then needs one |
| `validation` | Picks the checker (legacy key) | `custom`, `custom interactive`, `custom multi-pass` | Default checker | No | Any other value (`default`, `custom score`) is ignored and the default checker is used. `custom ...` without a checker folder: `Custom validator specified but not found.` |
| `validator_flags` | Arguments passed to the checker | Text, e.g. `float_tolerance 1e-6`. Flags for the default checker are in [The Default Checker](#the-default-checker-and-its-flags---every-flag) | None | No | An unknown flag crashes the default checker: submissions stay pending, an internal error appears, and other problems using the default checker stop being judged until it is marked resolved |
| `limits.memory` | Memory limit | Whole MiB; stored as MiB × 1024 kB | Server setting `memory_limit`: 2097152 kB (2 GiB) | No | 128 MiB or less with Java allowed: the first Java submission raises an internal error and Java judging stops for the whole server until the limit is raised and the error is marked resolved |
| `limits.output` | Output limit | Whole MiB; stored as MiB × 1024 kB | Server setting `output_limit`: 8192 kB (8 MiB) | No | Lower than your largest `.ans`: correct solutions get OUTPUT-LIMIT |
| `limits.validation_passes` | Maximum passes of a multi-pass problem | Whole number | `2` | No | Only used with `multi-pass` |

## problem.yaml: Legacy Form and 2025-09 Form - Keys DomJudge 9.0.2 ignores

| Key | Where it belongs instead in DomJudge |
|---|---|
| `problem_format_version`, `uuid`, `version`, `credits`, `author`, `source`, `source_url`, `license`, `rights_owner`, `keywords` | Nowhere: metadata only |
| `limits.time_limit` (2025-09) | `.timelimit` in the zip, `timelimit` in the ini, or `time_limit` in `problems.yaml` |
| `limits.time_multiplier`, `limits.time_safety_margin` | Nowhere: DomJudge does not compute time limits from jury solutions |
| `limits.compilation_time`, `limits.compilation_memory`, `limits.validation_time`, `limits.validation_memory`, `limits.validation_output` | Server settings `script_timelimit` (30 s), `script_memory_limit` (2097152 kB), `script_filesize_limit` (2621440 kB), under Jury → Configuration |
| `limits.code` | Server settings `sourcesize_limit` (256 kB) and `sourcefiles_limit` (100) |

## domjudge-problem.ini: Every Key

| Key | What it does | Allowed values | Default | Required? | What breaks if wrong |
|---|---|---|---|---|---|
| `externalid` | Problem id (used in the API and `problem=`) | Letters, digits, `-`, `_` | The zip file name with every other character removed | No | Uploading a package whose id already exists fails with `Error: problem.externalid: This value is already used.` (OBSERVED). To replace a problem, upload with `problem=<id>` (API) or use the upload form on that problem's page under Jury → Problems; the ids must match, otherwise `External ID of problem to import into (...) does not match new external ID (...)` |
| `short-name` | Label in the contest (A, B, ...) | Text | The id | No | Ignored when the problem already exists in the contest (the label from `problems.yaml` stays) |
| `name` | Problem name | Text | The label | No | Overridden by `problem.yaml` `name` |
| `timelimit` | Time limit in seconds | Number, e.g. `1` or `2.5` | `.timelimit`, then 10 | No | Wins over `.timelimit` if both exist |
| `color` | Balloon and scoreboard colour | `#rrggbb` or a colour name; quoting is safest | None | No | A `;` in the value starts a comment and cuts it off |
| `points` | Points for solving | Whole number | `1` | No | Only matters if you change scoring away from "number solved" |
| `allow_submit` | Whether teams can submit | `1` or `0` | `1` | No | `0`: teams see the problem but cannot submit, and jury solutions are skipped on upload (`No jury solutions added: problem not submittable.`) |
| `allow_judge` | Whether submissions are judged | `1` or `0` | `1` | No | `0`: submissions queue up and never get a verdict |
| `special_run` | Id of an existing run executable | e.g. `run` | The server default | No | An id that does not exist is quietly ignored |
| `special_compare` | Id of an existing compare executable | e.g. `compare` | The server default, or the package's own checker | No | Same as above |

## domjudge-problem.ini: Every Key - Which file wins

| Setting | Order (first one found wins) |
|---|---|
| Name | `problem.yaml` `name`, then ini `name`, then the label |
| Time limit | ini `timelimit`, then `.timelimit`, then 10 seconds. `problems.yaml` `time_limit` sets it when the contest is imported; a zip uploaded afterwards with a `.timelimit` overwrites it |
| Label, colour | `problems.yaml` for problems imported with the contest; the ini for a zip uploaded on its own |
| Memory, output limit | `problem.yaml` `limits`, then the server settings |

## Test Data: Order, Groups and Samples - Text order, not number order

| Run | File |
|---|---|
| 1 | `sample/1` |
| 2 | `secret/large/1` |
| 3 | `secret/large/2` |
| 4 | `secret/small/1` |
| 5 | `secret/small/10` |
| 6 | `secret/small/2` |

## Test Data: Order, Groups and Samples - What teams see of the samples

| What | Where | Notes |
|---|---|---|
| Sample download per problem | Team interface, Problems page, link to `/team/<numeric problem id>/samples.zip` (the `probid` from the API, not the text id) | Contains every `data/sample/` pair |
| All samples of a contest | API `GET /api/v4/contests/<cid>/samples.zip` | Contains, per label, the sample `.in`/`.ans` pairs and the statement |
| Their own output on samples | Only if the server setting `show_sample_output` is on (default **off**) | Then the team's submission page shows a diff with the expected output for sample runs, plus any `teammessage.txt` the checker wrote |

## Statements

| Format | Good for | Watch out |
|---|---|---|
| `problem.pdf` | Everything, especially maths. Make it with LaTeX or any editor | None. Recommended |
| `problem.html` | Quick statements without a PDF tool chain | Only this one file is read, so keep images and CSS inside it |
| `problem.txt` | Plain text | No formatting at all |

## Limits: Time, Memory and Output - Time limit

| Part | Where it is set | Default |
|---|---|---|
| Problem time limit | ini `timelimit`, `.timelimit`, `problems.yaml` `time_limit`, or Jury → Problems → Edit | 10 seconds |
| Language time factor | Jury → Languages → (language) → Edit, field "Time factor" | `1` for every language on a fresh install, so Python gets the same limit as C++ |
| `timelimit_overshoot` | Jury → Configuration → Judging | `1s\|10%` |
| Rejudge overshoot | Only when rejudging with extra time | `0` |

## Limits: Time, Memory and Output - Time limit

| Time limit | Overshoot | Process killed after | Verdict if it runs longer than the time limit |
|---|---|---|---|
| 1 s | max(1 s, 0.1 s) = 1 s | 2 s | TIMELIMIT |
| 2 s (interactive `guess`) | max(1 s, 0.2 s) = 1 s | 3 s CPU, 6 s wall clock | TIMELIMIT |
| 15 s | max(1 s, 1.5 s) = 1.5 s | 16.5 s | TIMELIMIT |

## Limits: Time, Memory and Output - Memory limit

| Part | Where it is set | Default |
|---|---|---|
| Per problem | `problem.yaml` `limits.memory` (MiB), or Jury → Problems → Edit (kB) | Server setting `memory_limit` |
| Server setting `memory_limit` | Jury → Configuration → Judging | 2097152 kB (2 GiB) |

## Limits: Time, Memory and Output - Output limit

| Part | Where it is set | Default |
|---|---|---|
| Per problem | `problem.yaml` `limits.output` (MiB) | Server setting `output_limit` |
| Server setting `output_limit` | Jury → Configuration → Judging | 8192 kB (8 MiB) |

## The Default Checker and Its Flags - Every flag

| Flag | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| `case_sensitive` | Letters must match in case | No value | No | Off (case ignored) | Forgetting it on a "print exactly YES or NO" problem accepts `yes` |
| `space_change_sensitive` | Whitespace must match exactly: same characters, same newlines, trailing newline included | No value | No | Off (any whitespace equals any other) | Turning it on rejects solutions that only miss a trailing newline or print a trailing space. Use it only if whitespace really is the task |
| `float_absolute_tolerance X` | Numbers may differ by at most X | A number, e.g. `1e-6` | No | Off | Numbers are only compared as numbers when a tolerance flag is set |
| `float_relative_tolerance X` | Numbers may differ by at most X times the expected value | A number | No | Off | Same |
| `float_tolerance X` | Sets both of the above to X | A number | No | Off | See the rule below |

## The Default Checker and Its Flags - Every flag

| Set | Team answer accepted when |
|---|---|
| Only absolute | absolute difference ≤ X |
| Only relative | relative difference ≤ X |
| Both (or `float_tolerance`) | absolute difference ≤ X **or** relative difference ≤ X. It is WRONG-ANSWER only if **both** are exceeded |

## Custom Checkers (Special Judge) - The interface

| Item | Meaning |
|---|---|
| `argv[1]` | The test input (`.in`) |
| `argv[2]` | The jury answer (`.ans`) |
| `argv[3]` | A folder for feedback files |
| More arguments | The words from `validator_flags`, if any |
| Standard input | The team's output |
| Exit code 42 | Correct |
| Exit code 43 | Wrong answer |
| Any other exit code | Judge error: the jury has to look at it, the team waits |
| `feedback_dir/judgemessage.txt` | Message for the jury, shown on the submission page |
| `feedback_dir/teammessage.txt` | Message for the team, shown only for sample runs and only when `show_sample_output` is on |

## Custom Checkers (Special Judge) - Rules for the folder

| Rule | What breaks if wrong |
|---|---|
| Folder `output_validators/<any name>/` (legacy) or `output_validator/` (2025-09). Both are accepted | `validation: custom` and no folder: `Custom validator specified but not found.` |
| All checker files in one folder | Files in two folders: `Found multiple custom output validators.` |
| A C, C++, Java or Python source is built automatically (`judgedaemon.main.php`, lines 426 to 450; OBSERVED for `.cpp` and `.cc`). For anything else, add a `build` or `run` script to the folder | The checker fails to build, an internal error appears, and submissions to the problem stay pending |
| The checker becomes an executable named `<first 20 characters of the id>_cmp` (`any-pair_cmp`, OBSERVED); a second upload of the same id gets `_cmp_2` and so on | Nothing breaks, but old ones pile up under Jury → Executables |

## Interactive Problems - Package layout

| Point | What happens |
|---|---|
| Checker interface | The same arguments and exit codes as a custom checker, but standard input and output are connected to the team program |
| Team program must flush | After every line. `guess_no_flush.cc` (the `fflush` call removed) waits forever for an answer and gets TIMELIMIT (OBSERVED) |
| Time limit | Normal for CPU time; the wall clock hard limit is doubled because the checker runs at the same time |
| Checker says 43 first | WRONG-ANSWER, even if the team program then crashes or times out |
| Samples | Not downloadable by teams. Describe the interaction in the statement |

## Multi-Pass Problems

| Point | What happens |
|---|---|
| Turn it on | `type: multi-pass` (or `validation: custom multi-pass`) plus a custom checker |
| Next pass | The checker writes `feedback_dir/nextpass.in` and exits 42; DomJudge runs the program again with that file as input |
| Last pass | The checker exits 42 without writing `nextpass.in` |
| Between passes | Everything in the feedback folder is kept, except `nextpass.in`, so the checker can store its state there |
| Maximum passes | `limits.validation_passes`, default 2 |
| Too many passes | The checker asked for more passes than allowed: DomJudge disables the checker as broken, and the jury has to fix it |

## Jury Solutions and Verdict Folders - Folder to verdict

| Folder | Expected verdict | API code | Sample in the repo |
|---|---|---|---|
| `accepted/` | CORRECT | AC | `hello-exact/submissions/accepted/hello.cpp` |
| `wrong_answer/` | WRONG-ANSWER | WA | `circle-area/submissions/wrong_answer/pi_314.cpp` |
| `time_limit_exceeded/` | TIMELIMIT | TLE | `any-pair/submissions/time_limit_exceeded/quadratic.cpp` |
| `run_time_error/` | RUN-ERROR | RTE | `big-sum/submissions/run_time_error/recursion.py` |
| `compiler_error/` | COMPILER-ERROR | CE | `big-sum/submissions/compiler_error/wrong_type.cpp` |
| `no_output/` | NO-OUTPUT | NO | none |
| `output_limit/` | OUTPUT-LIMIT | OLE | none |
| anything else | the folder name itself, upper-cased | none | none |

## Jury Solutions and Verdict Folders - @EXPECTED_RESULTS@

| Rule | Message on upload |
|---|---|
| The value is a comma separated list of DomJudge results (`CORRECT`, `WRONG-ANSWER`, `TIMELIMIT`, `RUN-ERROR`, `COMPILER-ERROR`, `NO-OUTPUT`, `OUTPUT-LIMIT`), case does not matter | none |
| Only one such line per file | `Found more than one @EXPECTED_RESULTS@ in file '...'.` |
| In a multi-file solution, only one file may have it | `Found more than one file with @EXPECTED_RESULTS@, e.g. in '...'.` |
| The list must include the folder's verdict | `Annotated result '...' does not match directory for ...` (danger) |
| If it lists several, the folder narrows it to one | `Annotated results '...' restricted to match directory for ...` (warning) |
