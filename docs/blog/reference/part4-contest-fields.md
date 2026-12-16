# Part 4 Field Reference: Running Your First DomJudge Contest

Companion table reference for Part 4: Running Your First DomJudge Contest (DomJudge 9.0.2).

## contest.yaml: The Timeline - Field reference

| Field | What it does | Allowed values | Required? | What breaks if wrong |
|---|---|---|---|---|
| `id` (or `short-name`, `short_name`) | Contest id. Used in URLs and API paths (`/api/v4/contests/practice`) and as the contest's short name | Letters, digits, `_`, `.`, `-`. Other characters are silently replaced with `_` | Yes | Missing: `Missing fields: ... one of (id, short_name, short-name)`. Already used: `shortname: This value is already used.` The spelling `shortname` (no dash) is read and wins over `id`, but it does **not** satisfy the required check on its own |
| `name` (or `formal_name`) | Full name shown on the scoreboard and contest list | Any text | Yes | Missing: `Missing fields` |
| `start-time` (or `start_time`) | When the contest starts | ISO 8601 date and time **with an offset**, quoted: `"2027-01-16T10:00:00+05:00"` | Yes | Missing: `Missing fields: one of (start_time, start-time)`. Quoted without offset: `Can not parse start-time`. Unquoted without offset: read as **UTC** (see the timezone trap below). `starttime` (no dash) is not read |
| `duration` | Contest length | `h:mm:ss`, optional `.sss` (`"5:00:00"`) | Yes | Missing: `Missing fields: duration` |
| `scoreboard-freeze-duration` (or `scoreboard_freeze_duration`, `scoreboard-freeze-length`) | How long before the **end** the scoreboard freezes | `h:mm:ss`; must not be longer than `duration`. Default: no freeze | No | Longer than the contest: `Freeze duration is longer than contest length`. Contests of 100 hours or more get a wrong freeze time (the parser reads only two digits of hours) |
| `scoreboard-freeze` (or `freeze`) | Older form: freeze **offset from the start** | `h:mm:ss` | No | Ignored when a `scoreboard-freeze-duration` form is present. `freeze: "4:00:00"` on a 5 hour contest freezes the last hour |
| `penalty-time` (or `penalty_time`, `penalty`) | Minutes added per wrong attempt on a solved problem | Whole minutes; ICPC standard is 20. Default: the current global setting (20 on a fresh install) | No | This is a **server-wide** setting, not per contest. Importing a contest with `penalty-time: 25` changes the penalty of every contest on the server |
| `activate-time` (or `activate_time`, `activation-time`, `activation_time`) | When the contest becomes visible to teams | Absolute time like `start-time`, or relative to the start like `-1:00:00` | No | Default: now (or the start time, if that is earlier) |
| `deactivate-time` (same four spellings with `de`) | When the contest disappears from the team and public pages | Absolute or relative time | No | Default: never |
| `warning-message` (or `warning_message`) | Banner text shown on the contest pages | Any text | No | None |
| `public` | Whether the public scoreboard shows the contest | `true` / `false`. Default `true` | No | `false` hides it from `/public` |
| `medals` (`gold`, `silver`, `bronze`) | Number of medals per type on the final scoreboard | Whole numbers | No | Default: medals are **on** for every visible category, 4 gold, 4 silver, 4 bronze (`webapp/src/Entity/Contest.php`). The dry-run scoreboard shows a medal at rank 1 |
| `shadow` | Shadow an external contest system (ICPC World Finals style) | Map, rarely needed | No | Ignore it for local contests |
| `problems` | Problem list inside the contest file, same fields as `problems.yaml` | List | No | Prefer a separate `problems.yaml` (below) |

## groups.json: Categories - Field reference

| Field | What it does | Allowed values | Required? | What breaks if wrong |
|---|---|---|---|---|
| `id` | The category's id. Teams point at it with `group_ids` | Letters, digits, `_`, `.`, `-` | Yes | An id that already exists **updates** that category instead of creating one |
| `name` | Name shown on the scoreboard and jury pages | Non-empty text | Yes | Empty: validation error, nothing imported |
| `hidden` | Hide this category's teams from the public and team scoreboards | `true` / `false`. Default `false` | No | `true` on your contestants means an empty public scoreboard |
| `sortorder` | Scoreboard section: lower numbers are listed first and ranked separately | Whole number from 0 to 255 (an unsigned tinyint in the database). Default `0` | No | Negative: validation error. Two categories with different sort orders get **separate rankings** |
| `color` | Background colour of this category's rows | CSS colour, e.g. `#e8f5e9` | No | None, rows are just uncoloured |
| `icpc_id` | Id in the ICPC registration system | Text | No | None |
| `allow_self_registration` | Lets people pick this category when they register themselves | `true` / `false`. Default `false` | No | Only matters if self-registration is turned on |

## organizations.json: Affiliations - Field reference

| Field | What it does | Allowed values | Required? | What breaks if wrong |
|---|---|---|---|---|
| `id` | The organization's id. Teams point at it with `organization_id` | Text (keep it to letters, digits, `_`, `-`) | Yes | An existing id **updates** that organization. A fresh install already has `utrecht` |
| `name` | Used as the short name when there is no `short_name` (jury lists, exports), and as the scoreboard name when there is no `formal_name` | Non-empty text | Yes, unless `short_name` is given | Neither `name` nor `short_name`: `Shortname missing.` (HTTP 400), even if `formal_name` is set |
| `formal_name` | Full name, the one shown on the scoreboard (`affiliation.name` in `scoreboard_table.html.twig`) | Text. Default: `name` | No | None |
| `short_name` (or `shortname`, `short-name`) | Overrides the short name | Text. Default: `name` | No | Not unique: a second organization with short name `UU` next to the built-in `utrecht` (also `UU`) gives two "UU" entries that look identical |
| `country` | Flag shown next to the team | ISO 3166-1 **alpha-3**, uppercase: `PAK`, `NLD`, `DEU` | No | `PK` or `pak`: `Only (uppercase) ISO3166-1 alpha-3 values are allowed`, the whole file is rejected (HTTP 400) |
| `icpc_id` | Id in the ICPC registration system | Text | No | None |

## teams.json: Who Is on the Scoreboard - Field reference

| Field | What it does | Allowed values | Required? | What breaks if wrong |
|---|---|---|---|---|
| `id` | The team's id. Accounts point at it with `team_id`. Used in API paths and submissions | 1 to 36 characters: letters, digits, `.`, `_`, `-`; must start and end with a letter or digit | Yes | Missing: `ID for team required`. `"Red Coders"` (with a space): `ID not in CLICS format`. An existing id (`domjudge`, `exteam` on a fresh install) **updates** that team |
| `name` | Team name | Non-empty text | Yes | Empty: validation error |
| `display_name` | Name shown on the scoreboard, if different from `name` | Text. Default: `name` | No | None |
| `group_ids` | The team's category | A list of category ids. **Only the first one is used** | No, but you want it | Unknown id: a new category `<id> - auto-create during import` appears. Missing: the team has no category and is not ranked properly |
| `organization_id` | The team's affiliation | An organization id | No | Unknown id: a new affiliation `<id> - auto-create during import` appears |
| `members` | Free text shown on the team's public page, usually the member names | Text | No | None. Stored as the public description |
| `public_description` | Same as `members`; wins if both are set | Text | No | None |
| `label` | Short label, e.g. a seat or table number | Text. Default: empty | No | None |
| `location.description` | Room or seat, shown to the jury (and printed on balloon sheets) | Object: `{"description": "Lab 3, PC 12"}` | No | None |
| `icpc_id` | Id in the ICPC registration system | Text | No | None |

## accounts.json: Who Can Log In - Field reference

| Field | What it does | Allowed values | Required? | What breaks if wrong |
|---|---|---|---|---|
| `username` | Login name. **This is the match key**: an existing username is updated, not duplicated | Letters, digits, `@`, `.`, `_`, `-` | Yes | Missing: `Missing key: 'username' for block: 0.` `admin`, `judgehost` and `demo` already exist: reusing them overwrites those users |
| `type` | Role of the account | `team`, `judge` (same as `jury`), `jury`, `admin`, `balloon`, `clarification_rw`, `api_reader`, `api_writer`, `api_source_reader`. `staff` and `analyst` are skipped. `admin` and `jury` accounts also get a jury team, created automatically | Yes | Missing: `Missing key: 'type' ...`. Anything else, e.g. `wizard`: `Unknown role on index 0: wizard`, nothing is imported |
| `team_id` | The team this account submits for | A team id from `teams.json` | Only for `team` accounts | Unknown id: a new team `<id> - auto-create during import` is created and the account submits for **that** team. No team at all: the user can log in but has no team pages |
| `password` | Plain-text password, hashed on import | Text | No | Missing: the account exists but nobody can log in until you set one (Jury → Users, or Manage team passwords) |
| `name` | Full name shown in the jury interface | Text | No | None |
| `id` | The account's id in the API | Text. Default: `username` | No | None |
| `ip` | IP address for IP-based login or restrictions | A valid IPv4 or IPv6 address | No | Not an IP: `ipAddress: This value is not a valid IP address.` The spelling `ip_address` is silently ignored |

## Problems: The Package Format - What each part does

| Path in the zip | What it does | Allowed values | Required? | What breaks if wrong |
|---|---|---|---|---|
| `problem.yaml` or `domjudge-problem.ini` | Marks the zip as a problem package and holds its settings | At least one of the two **at the root of the zip** | Yes | Neither at the root: `ZIP file contains neither domjudge-problem.ini nor problem.yaml, not a valid problem archive?` |
| `.timelimit` | Time limit in seconds | A number, e.g. `2` | No | Default 10 seconds |
| `problem_statement/problem.pdf`, `.html` or `.txt` | Statement teams can open | Exactly these names (also accepted at the zip root: `problem.pdf`, `problem.html`, `problem.txt`) | No | Any other name (`problem.en.pdf`, `problem.en.tex`) is **not** picked up: teams see no statement, without a warning |
| `data/sample/*.in` + `*.ans` | Sample tests: visible to teams and judged | Matching pairs with the same base name | No | An `.in` without `.ans` is skipped |
| `data/secret/*.in` + `*.ans` | Hidden tests | Matching pairs | At least one test in total | No tests at all: every submission fails, and the config checker reports `No testcases` |
| `submissions/<verdict>/<file>` | Jury solutions, judged to test your test data. `accepted/` must get CORRECT; other folders (ICPC names such as `wrong_answer/`) are covered in Part 3 | One source file per solution, or a subfolder per multi-file solution | No | Only imported when the importing admin has a team (see the gotcha below). Files at any other depth are skipped silently |

## Problems: The Package Format - problem.yaml fields

| Field | What it does | Allowed values | Required? | What breaks if wrong |
|---|---|---|---|---|
| `name` | Problem name | Text, or a map per language (`{en: Greeting, de: Begrüßung}`, English is preferred) | No | Default: the problem id. Overrides the `name` from `problems.yaml` |
| `limits.memory` | Memory limit | Whole MiB, e.g. `256` | No | Default: the server setting `memory_limit` (2048 MiB on a fresh install) |
| `limits.output` | Output limit | Whole MiB | No | Default: the server setting `output_limit`, 8192 kB (8 MiB) |
| `limits.validation_passes` | Maximum passes for multi-pass problems | Whole number | No | Only used with `type: multi-pass`. Default `2` |
| `type` | Problem type | `pass-fail`, `scoring`, `interactive`, `multi-pass`, `submit-answer` (space separated if combined, e.g. `pass-fail interactive`). Part 3 covers each one | No | Default `pass-fail`. Anything else: `Unknown problem type` |
| `validation` | Older way to pick the checker | `custom`, `custom interactive`, `custom multi-pass`. Leave it out for the default checker | No | `custom` without a checker in `output_validators/`: `Custom validator specified but not found.` |
| `validator_flags` | Options for the default checker | e.g. `float_tolerance 1e-6`, `case_sensitive`, `space_change_sensitive` | No | None |
| `limits.time_limit` | **Not read** by DomJudge 9.0.2 | | | Silently ignored. Use `.timelimit` or `time_limit` in `problems.yaml` |

## Problems: The Package Format - domjudge-problem.ini fields

| Key | What it does | Allowed values | Required? | What breaks if wrong |
|---|---|---|---|---|
| `externalid` | Problem id | Text | No | Default: the zip file name |
| `short-name` | Label in the contest | Text | No | Default: the zip file name |
| `name` | Problem name | Text | No | Overridden by `problem.yaml` `name` if both exist |
| `timelimit` | Time limit in seconds | Number | No | Default: `.timelimit`, then 10 |
| `color` | Balloon colour | `#rrggbb` or a colour name | No | None |
| `points` | Points for solving | Whole number. Default 1 | No | None |
| `allow_submit`, `allow_judge` | Whether teams may submit / whether it is judged | `1` / `0` | No | None |
| `special_run`, `special_compare` | Custom run or compare scripts | Executable id | No | Leave them out unless you have custom scripts (Part 3) |

## Problems: The Package Format - problems.yaml: the contest's problem set

| Field | What it does | Allowed values | Required? | What breaks if wrong |
|---|---|---|---|---|
| `id` (or `short-name`, else `label`) | Problem id. The zip is uploaded into this id | Letters, digits, `-`, `_`. Unique on the **whole server**, not per contest | Yes | Already used (e.g. the demo problems `hello`, `fltcmp`, `boolfind` from Part 1): `problems.hello.externalid: This value is already used.` |
| `label` (or `letter`) | Label in this contest | Text, usually `A`, `B`, ... | Yes | Missing: validation error |
| `name` | Problem name | Text. Default: the id | No | Replaced by the zip's `problem.yaml` `name` when the zip is uploaded |
| `time_limit` | Time limit in seconds | Number greater than 0. Default 10 | No | The spelling `timelimit` is not read: you silently get 10 seconds |
| `color` (or `rgb`) | Balloon colour shown on the scoreboard | `#rrggbb` or a CSS colour name | No | None. Set one of the two, not both |

## Importing Everything: Three Ways - Way 3: curl against the API

| Piece | What it does |
|---|---|
| `curl -s` | Silent: no progress bar, only the response |
| `-u "admin:$ADMIN_PW"` | HTTP basic auth as the admin user. The API accepts the same username and password as the web login |
| `-F json=@groups.json` | Sends a multipart form field named `json` with the **contents** of the file (`@` means "read this file"). The field name matters: `json` for groups/organizations/teams/accounts, `yaml` for `contest.yaml`, `data` for `problems.yaml`, `zip` for a problem package |
| `--form-string problem=greeting` | A plain text form field. `--form-string` instead of `-F` so a value starting with `@` or `<` is never read as a file name |
| `$DJ/users/groups` etc. | The endpoint: `/users/groups`, `/users/organizations`, `/users/teams`, `/users/accounts`, `/contests`, `/contests/<id>/problems/add-data`, `/contests/<id>/problems` |
| `; echo` | Adds a newline, because the API's replies don't end with one |
