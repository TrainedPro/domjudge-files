# Part 5 Field Reference: Contest Day and Operations

Companion table reference for Part 5: Contest Day in DomJudge (DomJudge 9.0.2).

## How DomJudge Thinks About a Contest Day

| Mark | Jury button | What changes | Who notices |
|---|---|---|---|
| Activate | Activate now | Teams see the contest and its countdown, cannot submit yet | Teams |
| Start | Start now / Delay start | Submissions open, problems become visible | Teams |
| Freeze | Freeze now | Results of later submissions are shown as pending to teams and the public. Balloons for them stop (default config) | Everyone except the jury |
| End | End now | Submissions are still accepted and judged, but marked too late and not counted | Teams |
| Finalize | Finalize now (later: Update finalization) | Fixes the medal count and the awards, records who finalized and why | Jury, exports |
| Unfreeze | Unfreeze now | The public and team scoreboards show the real results | Everyone |
| Deactivate | Deactivate now | Contest and scoreboard are hidden again | Everyone |

## The Example Contest

| File | What it is |
|---|---|
| `contest.yaml` | Contest `part5`, "Part 5 Contest Day", 2 hours, no freeze set in advance, `penalty-time: 20`, medals 1 gold, 1 silver, 1 bronze |
| `problems.yaml` | A = `greeting` (green, 2 s), B = `sum-two` (blue, 1 s), the packages from Part 4 |
| `teams.json` | Four teams, `p5alpha` to `p5delta`, `icpc_id` 5001 to 5004, category `participants`, location "Lab 1, PC 01" and so on |
| `accounts.json` | One team account per team, plus `p5balloon` with the `balloon` role |
| `submissions/` | A wrong answer, a compile error, a slow Python solution (time limit), a Java solution and the accepted ones |
| `lockdown/60-lockdown.sh` | A start hook for the domserver container that limits who can open DomJudge (see [Security](#security-seeing-ips-and-keeping-a-local-contest-local---seeing-where-people-log-in-from)) |
| `domjudge.sh demo contest-day`, `domjudge.sh demo backup` | Replay this post: the first through the API and a jury web session, the second on the Docker side |

## Contest Times and Switches - GUI fields (Jury → Contests → Edit)

| Field | What it does | Allowed values | Required | Default | What breaks if wrong |
|---|---|---|---|---|---|
| External ID | ID used in the API and in exports | Letters, digits, `-`, `_`, `.` | No | Generated when left empty ("Leave empty to generate automatically.") | Changed after import: every API URL and script that uses the old ID breaks |
| Short name | Shown top right and in URLs and exports | Text | Yes | (none) | Teams get confused between contests on the same server |
| Name | Full name on the scoreboard and exports | Text | Yes | (none) | Wrong title on printed results |
| Activate time | Contest becomes visible to teams (countdown, no submit) | Absolute or `-H:MM` | Yes | (none) | In the future: jury test submissions fail ("Must be in the past to enable submission of jury submissions", `ContestType.php:46`) |
| Start time | Submissions open | Absolute | Yes | (none) | Wrong timezone: the contest starts hours early or late. The server uses the container timezone (Part 1: `Asia/Karachi`) |
| Start time countdown enabled | Off stops the countdown and delays the start | Yes / No | No | Yes | Left off by accident: the contest never starts |
| Scoreboard freeze time | From here on, results are hidden from teams and the public | Absolute, `+H:MM`, empty | No | Empty (no freeze) | Empty when you wanted a freeze: the last hour is public as it happens |
| End time | Later submissions are judged but marked too late | Absolute or `+H:MM` | Yes | (none) | Too early: correct late solutions do not count |
| Scoreboard unfreeze time | Public scoreboard shows everything again | Absolute, `+H:MM`, empty | No | Empty | Set to the end time: the freeze ends exactly when the contest does and the ceremony has no surprise |
| Deactivate time | Contest and scoreboard hidden again | Absolute, `+H:MM`, empty | No | Empty | Too early: teams lose the scoreboard during the ceremony |
| Scoreboard type | `pass-fail` (ICPC) or `scoring` | pass-fail, scoring | Yes | pass-fail | Wrong ranking rules |
| Allow submit | Off: nobody can submit and a warning is shown | Yes / No | No | Yes | Off by accident: "contest is not accepting submissions" for everyone |
| Record balloons ("Process balloons" on the contest page) | Whether solves create balloons at all | Yes / No | No | Yes | Off: the balloon page stays empty |
| Runtime as tiebreaker | Ranks by runtime instead of penalty time | Yes / No | No | No | On by accident: a normal ICPC contest ranks by speed of code |
| Process medals | Medals on the scoreboard and in awards | Yes / No | No | No in the form (`Contest.php:175`). A `contest.yaml` import turns it on whenever any team category is visible, with or without a `medals` key (`ImportExportService.php:303` to `:321`) | Off: no medal awards, results export has no medals |
| Medal categories | Which categories can win medals | Categories | If medals on | (none) | Empty: nobody gets a medal |
| Gold / Silver / Bronze medals | How many of each | 0 and up | If medals on | 4 each (`Contest.php:192` to `:206`) | See [Finalize and Awards](#finalize-and-awards) for the math |
| Enable public scoreboard | Scoreboard visible without login | Yes / No | No | Yes | On for an internal contest: anyone who reaches the server sees the board |
| Open contest to all teams | Every team takes part | Yes / No | No | Yes | Part 2 covers this |
| Teams / Team categories | Who takes part when not open to all | Lists | If not open | (none) | A team missing from both lists cannot see the contest |
| Enable contest | Off hides the contest and stops judging | Yes / No | No | Yes | Off: judging stops silently |
| Banner, Problemset document | Images and a PDF for teams | Files | No | (none) | A large PDF slows every team page load at the start |
| Delete banner, Delete contest problemset document | Remove the uploaded file | Yes / No | No | No. Only shown when a file exists | Ticked by accident: the file is gone and must be uploaded again |
| Scoreboard warning message | Text above every scoreboard of this contest | Text | No | Empty | Forgetting to clear it after an incident |
| Problems | Problems with label, color, points, lazy evaluation | List | No | (none) | Part 3 covers this |
| Languages | Languages allowed in this contest | List | No | Empty = all globally enabled | Leave it empty unless this contest bans a language |

## Contest Times and Switches - API and file fields

| Key | Maps to | Allowed values | Required | Default | What breaks if wrong |
|---|---|---|---|---|---|
| `id` (or `short-name`, `short_name`) | Short name and External ID | Letters, digits, `-`, `_`, `.`; other characters become `_` | Yes, one of them | (none) | If both `id` and `short-name` are set, the short name wins and becomes the External ID (INFERRED from the code at `:288` to `:292`), so API URLs built from `id` do not match |
| `name` (or `formal_name`) | Name | Text | Yes, one of them | (none) | "Missing fields: one of (name, formal_name)" |
| `start-time` (or `start_time`) | Start time | ISO 8601 with offset. `domjudge.sh demo contest-day` writes one minute ago | Yes | (none) | Wrong offset: the contest starts hours early or late |
| `duration` | End time = start + duration | `H:MM:SS` | Yes | (none) | Missing: "Missing fields: duration" |
| `activate-time` | Activate time | Absolute or relative | No | Now, or the start time if that is earlier | Left out for a contest days away: teams see the countdown from the moment you import |
| `scoreboard-freeze-duration` | Freeze time = end minus this | `H:MM:SS` | No | No freeze | Longer than `duration`: "Freeze duration is longer than contest length" |
| `public` | Enable public scoreboard | `true` / `false` | No | `true` | Internal contest imported without `public: false`: the scoreboard is public |
| `warning-message` | Scoreboard warning message | Text | No | Empty | |
| `penalty-time` | **The global `penalty_time` setting** | Minutes | No | Setting untouched | OBSERVED: importing `penalty-time: 20` turned the server-wide `penalty_time` from 15 into 20, for every contest. The script restores it |
| `medals` | Gold, silver, bronze counts | `gold: 1, silver: 1, bronze: 1` | No | 4 each | See Process medals above: medals are on after any import |

## Freeze, End, Unfreeze

| Step | Result |
|---|---|
| Freeze now at 14:16:02 | `state.frozen` = `2026-12-14T14:16:02+05:00`, contest `scoreboard_freeze_duration` no longer null |
| Three submissions after the freeze | Judged normally: beta B WA, delta B TLE, gamma B AC |
| Team view of the scoreboard (as `p5alpha`) | gamma on rank 4, sum-two `num_pending: 1`, not solved |
| Anonymous `GET .../scoreboard` | 200 (public scoreboard on), same frozen view |
| Jury `GET .../scoreboard` | gamma on rank 2, sum-two solved |
| Jury `GET .../scoreboard?public=true` | Same as the team view: use this to see what the projector shows |
| End now at 14:16:17 | `state.ended` set. A submission right after (s52, alpha, problem A) still returns 200 and is judged (judging 64, correct in the database) |
| The late submission, seen by the team | Web page: row `14:16 A py3 too-late` with no link, and `/team/submission/52` says "Submission not found for this team or not judged yet." (`show_too_late_result: false`). Team API `GET .../submissions` leaves s52 out entirely |
| The late submission, seen by the jury | `GET .../judgements?submission_id=52` returns `[]` even as admin, because the list hides anything submitted after the end (`API/JudgementController.php:143` to `:148`). `GET .../judgements/64` by ID shows `AC` |
| Unfreeze now at 14:16:19 | `state.thawed` set. Every scoreboard: alpha 1, delta 1, gamma 3, beta 4, `num_pending` total 0 |

## Freeze, End, Unfreeze

| Setting | What it does | Default | What breaks if wrong |
|---|---|---|---|
| `show_pending` | Show pending submissions on the scoreboard | `true` | Off: during the freeze teams see nothing at all for later tries |
| `show_too_late_result` | Show the verdict of too-late submissions to the team | `false` | On: a team that submits after the end learns whether it would have passed |
| `show_balloons_postfreeze` | Give out balloons for solves after the freeze | `false` | See [Balloons](#balloons) |

## Clarifications

| Kind | `from_team_id` | `to_team_id` | `reply_to_id` | Who sees it |
|---|---|---|---|---|
| Team question | the team | null | null | The team and the jury |
| Private reply | null | the team | the question | That team and the jury |
| Broadcast | null | null | optional | Every team |

## Clarifications - GUI fields

| Field | What it does | Allowed values | Required | Default | What breaks if wrong |
|---|---|---|---|---|---|
| Send to (`recipient`) | One team, or all teams | "(select...)", "ALL", on a new message every team in the current contest, on a reply only the asking team (SOURCE: `Form/Type/JuryClarificationType.php:37` to `:51`) | Yes, "(select...)" is refused | "(select...)", so you must choose every time. Opening the form with `?teamto=<team>` preselects that team | A private answer broadcast to everyone, or the other way round |
| Subject | Category or problem | `<cid>-<category>` or `<cid>-<probid>`, for example `9-general`, `9-tech`, `9-15` (B: Sum of Two) | Yes | New message: the first entry (General issue). Reply: the subject of the question | Teams filter by subject; a wrong one hides the answer under another problem |
| Message | The text | Text | Yes | Empty on a new message; a reply quotes the question | |

## Clarifications - API fields (`POST /api/v4/contests/part5/clarifications`, JSON)

| Field | What it does | Allowed values | Required | Default | What breaks if wrong |
|---|---|---|---|---|---|
| `text` | The message | Text | Yes | | |
| `problem_id` | Problem it is about | Problem external id | No | null (general) | Unknown id: 400 "Problem '<id>' not found." |
| `reply_to_id` | Question this answers | Clarification id | No | null | Missing on an answer: the question stays unanswered in the jury list |
| `to_team_id` | Recipient | Team id | No, needs the API writer role (admin has it) | null (broadcast) | Left out on a private answer: every team sees it |
| `from_team_id` | Sender | Team id | No, needs the API writer role; a team's own id is set by the server | null (jury) | Setting both `from_team_id` and `to_team_id`: 400 "Can not send a clarification from and to a team." |
| `time` | When it was sent | ISO 8601 | No, admin or API writer only | Now | Sent by a team: 400 "A team can not assign time." |
| `id` | Clarification id | Text | Only with PUT | Generated | On POST: 400 "Passing an ID is not supported for POST." |

## Clarifications - Clarification settings (Jury → Configuration settings → Clarifications)

| Setting | What it does | Default | Notes |
|---|---|---|---|
| `clar_categories` | Non-problem subjects | `{general: General issue, tech: Technical issue}` | OBSERVED: adding `rules: Contest rules` with GET, jq merge, PUT made `9-rules` appear on the send form |
| `clar_answers` | Canned replies | `["No comment.", "Read the problem statement carefully."]` | Add your own before the contest |
| `clar_queues` | Extra queues to sort questions into | `[]` | For big juries |
| `clar_default_problem_queue` | Queue for problem questions | `""` | |

## Balloons

| Field on the list | Meaning |
|---|---|
| Done | Handed out |
| Time | Contest time of the solve |
| Solved | Problem label and color |
| Team, Affiliation, Location, Category | Where to take it (fill in `location` in Part 2's team import: "Lab 1, PC 01") |
| Total | Balloons that team should already have |
| Awards | First to solve, first in category |

## Rejudging - The "Rejudge all" button (problem, team, language, judgehost, submission pages)

| Field | What it does | Allowed values | Required | Default | What breaks if wrong |
|---|---|---|---|---|---|
| Include pending/correct submissions (`include_all`, admin only) | Also rejudge submissions that are correct or still pending | Yes / No | No | No | Off (default): correct submissions are not rejudged, so a stricter fix never catches them. On for a non-admin: 400 "Rejudging pending/correct submissions requires admin rights" (SOURCE: `RejudgingController.php:686`) |
| Automatically apply judging(s) when ready (`auto_apply`) | Applies as soon as every submission is judged | Yes / No | No | No | On: you lose the chance to look at the differences first |
| Number of times to repeat this rejudging (`repeat`) | Runs the same set several times (to find flaky tests) | 1 to 999 | No | 1 | Not tested here |
| Reason | Shown on the rejudging page | Up to 255 characters | No | Empty | An empty reason is a mystery a week later |
| Priority | Judging queue priority | low, default, high | No | default | high on a busy contest delays live submissions |
| Additional grace time (in s) (`overshoot`) | Extra time on top of the time limit | 0 to 999 | No | 0 | Too high: a real time limit failure passes as correct |

## Rejudging - Jury → Rejudgings → Add rejudging (filter form)

| Field | What it does | Allowed values | Required | Default | What breaks if wrong |
|---|---|---|---|---|---|
| Reason | As above | Text | Yes (form field without `required: false`, `RejudgingType.php:34`) | Empty | The form will not submit |
| Priority | As above | low, default, high | No | default | As above |
| Repeat | As above | 1 to 99 (`:45` to `:48`; the dialog allows 999) | No | 1 | |
| Contests | Filter | Contest list | No | The current contest (`RejudgingController.php:488` to `:490`) | Wrong current contest selected in the jury menu: you rejudge another contest |
| Problems, Languages, Teams, Users, Judgehosts | Filters, combined with AND | Lists | No | Empty = all | All empty: every matching submission in the contest is rejudged |
| Verdicts | Which old verdicts to include | Verdict list | No | All incorrect verdicts (SOURCE: `RejudgingController.php:492` to `:494`) | |
| Before / After | Submission time window, contest relative | `±[HHH]H:MM[:SS[.uuuuuu]]` | No | Empty | |
| Additional grace time (`overshoot`) | As above | 0 to 999 seconds (`RejudgingType.php:135` to `:140`) | No | Empty | |

## Judgehosts on Contest Day

| Field | What it does | Allowed values | Required | Default | What breaks if wrong |
|---|---|---|---|---|---|
| Hostname | Name the judgehost registered with | Read only in the form (`JudgehostType.php:16` to `:19`) | | From the container | |
| Enabled | Receives work | Yes / No | No | Yes | All disabled: submissions stay "pending" forever |
| Hidden | Hidden from the list | Yes / No | No | No | A hidden judgehost that still runs is easy to forget |

## Finalize and Awards

| Blocker | Text | Fix |
|---|---|---|
| End time in the future | Contest not ended yet (will end at ...) | End now, or wait |
| A valid submission without a result | Unjudged submissions found: s52 | Wait for it, or ignore it. OBSERVED: the late submission s52 blocked until it was judged a few seconds later |
| A clarification not marked answered | Unanswered clarifications found: 10, 11, 12 | Set answered on each, including your replies and broadcasts |

## Finalize and Awards

| Field | What it does | Allowed values | Required | Default | What breaks if wrong |
|---|---|---|---|---|---|
| Additional Bronze Medals (`b`) | Bronze medals on top of the contest's bronze count | 0 and up | Yes | 0 | Too high: teams far down the list get bronze |
| Comment (`finalizecomment`) | Stored with the finalization | Text | No | "Finalized by: <your user name>" (`ContestController.php:802` to `:804`) | |

## Finalize and Awards - The medal math

| Award | Teams |
|---|---|
| winner | p5alpha, p5delta |
| gold-medal | p5alpha, p5delta |
| bronze-medal | p5gamma, p5beta |
| first-to-solve-greeting | p5alpha |
| first-to-solve-sum-two | p5alpha |
| group-winner-participants | p5alpha, p5delta |

## Results and Exports

| Export | Where | What you get (OBSERVED) |
|---|---|---|
| Results (HTML or TSV) | Jury → Import / Export → Results | `results.tsv`: `results 1`, then per team: icpc_id, rank, award, solved, time, last time, group winner |
| Final scoreboard | `/jury/contests/9/public-scoreboard.zip` and `unfrozen-scoreboard.zip` | A static copy of the scoreboard (762963 bytes each here), good for archiving |
| Teams, groups | `/jury/import-export/export/teams.tsv`, `groups.tsv` | 12 and 7 lines |
| Clarifications | `/jury/import-export/export/clarifications.html` | One page with every question and answer (6657 bytes) |
| Event feed | `GET /api/v4/contests/part5/event-feed?stream=false` | Everything that happened: 141 events (29 runs, 23 judgements, 17 submissions, 6 awards, ...) |
| Contest definition | `GET /api/v4/contests/part5/contest-yaml` | The final contest.yaml, with the real end time and duration (`0:01:22` here) |
| Awards, scoreboard | `GET /api/v4/contests/part5/awards`, `/scoreboard` | JSON |

## Results and Exports

| Field | What it does | Allowed values | Required | Default | What breaks if wrong |
|---|---|---|---|---|---|
| Sort order | Which group of categories to export | The sort orders in use, with their categories: here 0 (Participants, Contestants, Juniors), 1 (Observers, Guests), 8 (Self-Registered) | Yes | First | Wrong sort order: the export lists observers or guests instead of the contestants |
| Individually ranked? | Gives every team without a medal (at or above the median) its own rank | Yes / No | Yes | Yes (first in the list) | No: teams with the same number of solved problems share one rank |
| Honors? | Labels teams without a medal (at or above the median) Highest Honors, High Honors or Honors | Yes / No | Yes | Yes (first in the list) | No: those teams are labelled Ranked instead of an honors level |
| Format | Output | HTML (display inline), HTML (download), TSV | Yes | HTML (display inline) | Only the file type changes (INFERRED: same rows in each format) |

## Security: Seeing IPs and Keeping a Local Contest Local - Seeing where people log in from

| Where | What it shows |
|---|---|
| Jury → Users | Last login, last API login, last IP per user |
| `GET /api/v4/users` | `last_ip`, `last_login_time`, `last_api_login_time` |
| `user` table | `last_ip_address`, `last_login`, `last_api_login` (Unix times) |
| `auditlog` table | Every web login: `logged on on <ip>` |
