# Part 2 Field Reference: People in DomJudge

Companion table reference for Part 2: People in DomJudge (DomJudge 9.0.2).

## How DomJudge Thinks About People

| Object | Jury menu | API / import name | What it is |
|---|---|---|---|
| User | Users | `accounts`, `/users` | A username and password. It can log in. It has one or more roles |
| Team | Teams | `teams` | One row on the scoreboard. It cannot log in by itself. Submissions belong to a team |
| Team category | Team Categories | `groups` | A scoreboard section with its own ranking, and the switch that hides teams from the public scoreboard |
| Team affiliation | Team Affiliations | `organizations` | The university or company shown next to the team, with a flag |
| Contest | Contests | `contests` | Decides whether all teams take part, or only listed teams and categories |

## The Example Data

| File | Contents |
|---|---|
| `organizations.json` | NUCES (Pakistan) and UU (Netherlands) |
| `groups.json` | `contestants` (sort order 0) and `guests` (sort order 1), self-registration off |
| `teams.json` | ProTrainers (label R1) and Red Coders (label R2), both NUCES, both contestants |
| `accounts.json` | hassaananwar (ProTrainers), studenta, studentb, studentc (Red Coders), plus one judge, one balloon runner and one API reader. **No passwords** |
| `groups.tsv`, `teams.tsv`, `accounts.tsv.in` | The same idea in the older TSV format: category `juniors`, teams 101 and 102, accounts `team-101` and `team-102` |
| `contest.yaml` | Contest `part2` |
| `domjudge.sh demo people` | Replays every command in this post and checks every answer |

## Users - GUI fields

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| External ID | The id other systems and the API use for this user (`webapp/src/Form/Type/AbstractExternalIdEntityType.php` lines 25 to 39) | Letters, digits, `-`, `_`, `.` | No | generated when left empty ("Leave empty to generate automatically.") | Other characters: "Only letters, numbers, dashes, underscores and dots are allowed." |
| Username | Login name, also the default external id. Only on the Add form: the Edit form has no username field (`UserType.php` lines 99 to 101), so a typo means a new user | Letters, digits, `@`, `.`, `_`, `-` | Yes | none | Anything else: "Only alphanumeric characters and _-@. are allowed" (422, nothing created, OBSERVED with `tmp bad name`) |
| Full name | Name shown in the jury pages and on the team page | Text | No | empty | None |
| Email | Contact address, not used for login | A valid email address | No | empty | Not an email: validation error |
| Password | Sets a new password. The help text shows whether one is set ("Currently set" or "Currently not set") | At least 10 characters | No | unchanged | Shorter than 10: the browser refuses it (`minlength="10"`); sent anyway, the server answers with the flash "Password should be 10+ chars." and creates nothing (OBSERVED, `Jury/UserController.php` lines 209 to 216). Changing it logs the user out everywhere ("Any current login session of the user will be terminated") |
| IP address | The IP this user may log in from without a password, when IP login is on | One IPv4 or IPv6 address | No | empty | Not an IP: validation error. Does nothing while `auth_methods` is empty (see [How People Log In](#how-people-log-in)) |
| Enabled | Disabled users cannot log in | Yes / No | Yes | Yes | No: login fails with 401 on the API and an error on the login page |
| Team | The team this user submits for | An existing team, or "-- no team --" | No | no team | No team: a team user can log in but gets no team pages |
| Roles | What the user may do (see [Roles](#roles)) | Tick one or more | At least one (`Entity/User.php:135`, `Assert\Count(min: 1)`) | none | No role ticked: the form does not save |

## Users - API fields (POST and PUT `/api/v4/users`)

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| `id` | External id of the user. PUT only | Text | PUT: yes | the username (POST) | PUT without it: `400 Bad Request` (OBSERVED) |
| `username` | Login name | Text. The API does **not** check the characters: `"Bad Name"` with a space was accepted (201, OBSERVED) | Yes | none | Already used by another user: `User studenta already exists` (400, OBSERVED) |
| `name` | Full name | Text | **Yes** (unlike the GUI) | none | Missing: `400 Bad Request` (OBSERVED) |
| `email` | Email | Email or `null` | No | `null` | Omitted on PUT: set to `null` (OBSERVED) |
| `ip` | IP for IP login | IP or `null` | No | `null` | Omitted on PUT: set to `null` (OBSERVED: `10.9.9.9` became `null`) |
| `password` | New password, hashed on save | Text | No | none | Omitted on PUT: **the password is wiped** and the user cannot log in (401, OBSERVED) |
| `enabled` | Can log in | `true` / `false` | No | `true` | Omitted on PUT: set back to `true`, so a disabled user comes back (OBSERVED) |
| `team_id` | External id of the team | A team id | No | none | Unknown id: `Team nosuchteam not found` (400, OBSERVED). Omitted on PUT: the old team stays (OBSERVED) |
| `roles` | Roles | List of role names (see [Roles](#roles)); `judge` is stored as `jury`, `cds` becomes three API roles | Yes | none | Unknown role: `Role superuser not found` (400, OBSERVED). PUT replaces all roles with this list |

## Users - Import fields (`accounts.json`)

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| `id` | External id of the user | Text | No | the username | Matches an existing user: that user is updated |
| `username` | Login name | Text | Yes | none | Missing: `Missing key: 'username' for block: N.` and nothing is imported |
| `type` | The one role: `team`, `judge` (stored as `jury`), `jury`, `admin`, `balloon`, `api_reader`, `api_writer`, `api_source_reader`, `clarification_rw`, or `cds` (gives `api_reader`, `api_writer` and `api_source_reader`). Not `judgehost` (`ImportExportService.php` lines 1112 to 1162) | One role name | Yes | none | Missing: `Missing key: 'type' ...`. Unknown: `Unknown role on index N: <type>`. `staff` and `analyst` are skipped without a message. `admin` and `jury` also get a team in the hidden `jury` category (see [Roles](#roles)) |
| `name` | Full name | Text | No | none (empty) | None |
| `password` | Plain password, hashed on import | Text | No | none | Omitted on an existing user: the password is wiped (OBSERVED, see [Bulk Import](#bulk-import-json-and-tsv---tsv-the-older-format)) |
| `team_id` | External id of the team this user submits for | An existing team id | No | none | Unknown id: no error. A hidden team `<id> - auto-create during import` with no category is created and the user joins it (OBSERVED, `ghostteam` in `run.log`) |
| `ip` | IP for IP login | One IP address | No | none | Does nothing while IP login is off |

## Teams - GUI fields

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| External ID | The id the API, the import files and `team_id` use for this team (`AbstractExternalIdEntityType.php` lines 25 to 39) | Letters, digits, `-`, `_`, `.` | No | generated when left empty | Other characters: "Only letters, numbers, dashes, underscores and dots are allowed." |
| Team name | The team's name | Non-empty text. Should be unique: the registration form refuses a duplicate ("This team name is already in use.", 422, OBSERVED); the jury form was not tested with a duplicate | Yes | none | Empty: validation error |
| ICPC ID | Id in the ICPC registration system | Letters, digits, `_`, `-` | No | empty | Other characters: "Only letters, numbers, dashes and underscores are allowed." |
| Label | "Optional label, for example the seat number." | Text. Unique over all teams, but only as a database constraint (`Entity/Team.php:26`), not a validation rule | No | empty | Two teams with the same label: `500 Internal Server Error`, and the log shows `Duplicate entry 'R1' for key 'label'` (OBSERVED on the API; the GUI form not tested) |
| Display name | "If provided, will display this instead of the team name in certain places, like the scoreboard." | Text | No | team name | None |
| Category | The scoreboard section | An existing category | Yes | first category in the list | Wrong category: the team is ranked in the wrong section, or hidden |
| Public description | Shown on the team's public page; the import puts `members` here | Text | No | empty | None |
| Affiliation | School shown next to the name | An affiliation, or "-- no affiliation --" | No | none | None |
| Penalty time | Extra penalty minutes added to this team's total | Whole number of minutes | Yes | 0 | A non-zero value you forgot about changes the ranking |
| Location | Room or seat, shown to the jury and on balloon pages | Text | No | empty | None |
| Internal comments | "Internal comments (jury viewable only)" | Text | No | empty | None |
| Contests | Contests this team is explicitly part of. Only contests with "Open contest to all teams: No" are listed | Zero or more contests | No | none | See [Which Teams See a Contest](#which-teams-see-a-contest) |
| Enabled | A disabled team cannot submit | Yes / No | Yes | Yes | No: submissions are refused with `Team '15' not found in database or not enabled.` (400, OBSERVED; `SubmissionService.php` lines 586 to 588). Its users can still log in (OBSERVED) |
| Photo | Team photo | PNG, JPG or SVG (`Entity/Team.php:133`) | No | none | Other file types: "Only PNG's, JPG's and SVG's are allowed" |
| Delete photo | Removes the photo. Only shown when the team has one (`TeamType.php` lines 156 to 158) | Yes / No | No | No | None |
| Add user to this team | "Don't add user", "Create new user" or "Add existing user" (then "Username" or "User"). Only shown on Add, or on Edit for a team with no users yet (`TeamType.php` lines 150 to 154); add users to a team that has some from the user's own edit page | One choice | Yes | Don't add user | "Create new user" makes a team user without a password: set one before handing it out |

## Teams - API and import fields

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| `id` | External id of the team | 1 to 36 characters: letters, digits, `.`, `_`, `-`, starting and ending with a letter or digit | **Yes** | none | Missing: `ID for team required`. Other characters: `ID not in CLICS format` (`ImportExportService.php` lines 1318 to 1325). Matches an existing team: that team is updated, and every field you left out is reset |
| `name` | Team name | Text | Should be | empty | Empty: validation error |
| `display_name` | Name shown on the scoreboard instead of `name` | Text | No | none | None |
| `label` | Seat label | Text, unique | No | none | Duplicate: the import fails |
| `icpc_id` | Id in the ICPC system | Letters, digits, `_`, `-` | No | none | None |
| `group_ids` | Category | A list; **only the first entry is used** | No | no category: the team is hidden (OBSERVED for `ghostteam`) | Unknown id: a category `<id> - auto-create during import` is created (`ImportExportService.php` lines 1278 to 1283). Two entries: the second is ignored |
| `organization_id` | Affiliation | An affiliation id | No | none | Unknown id: an affiliation `<id> - auto-create during import` is created (lines 1239 to 1242, INFERRED) |
| `public_description` | Public description | Text | No | `members`, else empty | None |
| `members` | Used as the public description when `public_description` is missing | Text | No | none | None |
| `location.description` | Location | Text | No | none | None |
| `description` | Accepted by the API (`AddTeam.php`) but never read | | | | Silently ignored: use `public_description` |

## Team Categories - GUI fields

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| External ID | The id the API, `group_ids` and `teams.tsv` use (`AbstractExternalIdEntityType.php` lines 25 to 39) | Letters, digits, `-`, `_`, `.` | No | generated when left empty | Other characters: "Only letters, numbers, dashes, underscores and dots are allowed." |
| ICPC ID | Id in the ICPC registration system | Letters, digits, `_`, `-` (`TeamCategoryType.php` lines 22 to 31) | No | empty | Other characters: "Only letters, numbers, dashes and underscores are allowed." |
| Name | Section name on the scoreboard | Non-empty text | Yes | none | Empty: validation error |
| Sort order | Ranking section: lower comes first, equal numbers are ranked together | Whole number from 0 to 255 (unsigned `tinyint`, `Entity/TeamCategory.php` lines 62 to 67) | Yes | 0 | Negative: "Only non-negative sortorders are supported". Contestants and guests with different numbers get separate rankings. Same number: guests can take first place |
| Color | Row background on the scoreboard | CSS colour, e.g. `#e8f5e9` | No | none | None |
| Visible | Show this category's teams on the public and team scoreboards. In JSON it is the opposite, `hidden` | Yes / No | Yes | Yes | No on your contestants: an empty public scoreboard |
| Allow self-registration | Offer this category on `/register` | Yes / No | Yes | No | Yes on any category turns `/register` on for everyone (see [Self-Registration](#self-registration---what-the-form-asks)) |

## Team Categories - GUI fields

| id | Sort order | Visible | Self-registration |
|---|---|---|---|
| `participants` | 0 | Yes | No |
| `observers` | 1 | Yes | No |
| `organization` | 1 | No | No |
| `self-registered` | 8 | Yes | No |
| `system` | 9 | No | No |

## Team Categories - API and import fields (`groups.json`, `POST` and `PUT /api/v4/contests/{cid}/groups`)

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| `id` | External id | Text | File: no. POST: not accepted, a new id is generated. PUT: **yes**, and equal to the id in the URL | generated | PUT with a different id: `ID in URL does not match ID in payload` (400, `GroupController.php` lines 157 to 159) |
| `name` | Section name | Text | Yes (API) | empty in a file | Empty: validation error |
| `hidden` | Opposite of the GUI's Visible | `true` / `false` | No | `false` | `true` on contestants: empty public scoreboard |
| `sortorder` | Ranking section | 0 to 255 | No | 0 | See the GUI table |
| `color` | Row colour | CSS colour | No | none | None |
| `icpc_id` | ICPC id | Letters, digits, `_`, `-` | No | none | None |
| `allow_self_registration` | Offer on `/register` | `true` / `false` | No | `false` | See [Self-Registration](#self-registration---what-the-form-asks) |

## Team Affiliations - GUI fields

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| External ID | The id the API, `organization_id` and `teams.tsv` column 8 use (`AbstractExternalIdEntityType.php` lines 25 to 39) | Letters, digits, `-`, `_`, `.` | No | generated when left empty | Other characters: "Only letters, numbers, dashes, underscores and dots are allowed." |
| ICPC ID | Id in the ICPC registration system | Letters, digits, `_`, `-` (`TeamAffiliationType.php` lines 44 to 53) | No | empty | Other characters: "Only letters, numbers, dashes and underscores are allowed." |
| Shortname | Short name, used in lists and when there is no room | Non-empty text, cut to 32 characters on save (`Entity/TeamAffiliation.php:165`) | Yes | none | Empty: validation error. Not unique: two affiliations can both be "UU" |
| Name | Full name shown on the scoreboard | Non-empty text | Yes | none | Empty: validation error |
| Country | Flag. The field only appears on the form when `show_flags` is on (`TeamAffiliationType.php:56`) | A country from the list (stored as an ISO 3166-1 alpha-3 code, e.g. `PAK`), or "No country" | No | none | None |
| Internal comments | Jury-only notes | Text | No | empty | None |
| Logo | Affiliation logo | PNG, JPG or SVG (`Entity/TeamAffiliation.php:84`) | No | none | Other file types: "Only PNG's, JPG's and SVG's are allowed" |
| Delete logo | Removes the logo. Only shown when there is one (`TeamAffiliationType.php` lines 87 to 89) | Yes / No | No | No | None |

## Team Affiliations - API and import fields (`organizations.json`, `POST /api/v4/organizations`)

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| `id` | External id | Text | No | generated | Matches an existing affiliation: it is updated, fields left out are reset |
| `shortname` | Short name. The file also accepts `short_name` and `short-name` | Text, cut to 32 characters | No, if a name is given | the name | No short name and no name: `Shortname missing.` (`ImportExportService.php` lines 966 to 968) |
| `formal_name` | Full name | Text | No | `name` | None |
| `name` | Full name when `formal_name` is missing | Text | One of the names | none | Both missing: validation error |
| `country` | Flag | Uppercase ISO 3166-1 alpha-3, e.g. `PAK`, `NLD` (`Validator/Constraints/Country.php`) | No | none | `pk` or `Pakistan`: "Only (uppercase) ISO3166-1 alpha-3 values are allowed" |
| `icpc_id` | ICPC id | Letters, digits, `_`, `-` | No | none | None |

## Roles

| Role (import / API name) | Name in the GUI | What it can do | Typical user |
|---|---|---|---|
| `team` | Team Member | Team pages: submit, see own submissions, clarifications, scoreboard. Needs a team | Contestants |
| `jury` | Jury User | All jury pages except admin settings: judge, rejudge, answer clarifications, see source. Includes `clarification_rw`, `api_reader` and `api_source_reader` | Judges, problem setters |
| `admin` | Administrative User | Everything: configuration, imports, users. Includes `jury`, `judgehost` and `api_writer` | You |
| `balloon` | Balloon runner | Jury balloon page, scoreboard and print pages only | Balloon runners |
| `clarification_rw` | Clarification handler | Jury clarification pages only: read and answer | Helpers who answer questions |
| `api_reader` | API reader | Read the API, including **all users with their last IP** (`GET /users`: 200 for `scorereader`, 403 for a team, OBSERVED) and contests a team cannot see (OBSERVED) | Scoreboard displays, resolvers |
| `api_writer` | API writer | Write the API: contests, submissions, clarifications, groups, teams, organizations and **users** | Shadowing systems. Treat it like admin (below) |
| `api_source_reader` | Source code reader | Download submission source through the API | Analysis tools |
| `judgehost` | (Internal/System) Judgehost | Used by the judging daemons. Do not give it to people | The `judgehost` user |

## Which Teams See a Contest

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| Open contest to all teams | "When enabled, any logged in team is part of the contest. When disabled, only the teams/categories listed below are part of the contest." | Yes / No | Yes | Yes | No with empty lists: no team sees the contest |
| Teams | "List of teams participating in the contest, in case it is not open to all teams." Shown as "Name (tN)" | Zero or more teams | No | none | Ignored while the contest is open to all |
| Team categories | Every team in these categories takes part | Zero or more categories | No | none | Ignored while the contest is open to all. Switching back to open to all **clears both lists** (OBSERVED through the jury edit form, even though the form still sent the selected team; `Entity/Contest.php` lines 885 to 887) |
| Enable contest | A disabled contest is invisible to teams | Yes / No | Yes | Yes | Part 4 covers disabling the Demo contest |

## Which Teams See a Contest

| Setting of contest `part2` | hassaananwar (contestants) | studenta (contestants) | team-101 (juniors) | team-102 (juniors) | walk-in (guests) |
|---|---|---|---|---|---|
| Open to all teams | sees it | sees it | sees it | sees it | sees it |
| Not open; category `contestants` and team 101 listed | sees it | sees it | sees it | **404** | does not |
| Not open; nothing listed | | does not | does not | | |

## Self-Registration - What the form asks

| Field | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| Username | Login name | Letters, digits, `@`, `.`, `_`, `-` (`Entity/User.php:55`) | Yes | none | Taken: "The username '...' is already in use." (`Entity/User.php:30`) |
| Full name (optional) | User's name | Text | No | the username | Empty: the name is set to the username (OBSERVED: name `walkinc96268`) |
| Email | Contact address | An email address | No | empty | Not an email: form error |
| Team name | Name of the new team | Text, unique (`UserRegistrationType.php:80`) | Yes | none | Taken: "This team name is already in use." (422, OBSERVED) |
| Team category | Which self-registration category | A category with self-registration on (line 91) | Only shown when more than one category allows self-registration | the only such category | With one category, every registration lands there (OBSERVED: `guests`) |
| Affiliation | How the team gets an affiliation (line 118) | "Use existing affiliation", "Add new affiliation" or "No affiliation" | Only shown when `show_affiliations` is on (`etc/db-config.yaml:222`) | "Use existing affiliation" is listed first | "Add new affiliation" lets anyone create an affiliation |
| Affiliation name, short name, country | For a new affiliation. Country only when `show_flags` is on (lines 128 to 146) | Text; short name at most 32 characters (`maxlength`, line 141); country from the list | Name and short name, with "Add new affiliation" | none | Empty: "This value should not be blank." Already used: "This affiliation name is already in use." or "This affiliation shortname is already in use." (lines 222 to 236) |
| Existing affiliation | Pick one from the list (line 154) | An existing affiliation | With "Use existing affiliation" | none | None |
| Password, twice | The new user's password (line 171) | At least 10 characters, both equal | Yes | none | Shorter: flash "Password should be 10+ chars." and back to `/register`, nothing created (OBSERVED: 0 users) |

## Bulk Import: JSON and TSV - TSV (the older format)

| Column | Meaning |
|---|---|
| 1 | Category id |
| 2 | Name |

## Bulk Import: JSON and TSV - TSV (the older format)

| Column | Meaning | Notes |
|---|---|---|
| 1 | Team id | Numbers in the ICPC style. The literal `null` with a numeric ICPC id uses the ICPC id (INFERRED) |
| 2 | ICPC id | May be empty |
| 3 | Category id | An unknown id creates a new category with that id as its name (`ImportExportService.php` lines 1278 to 1283, INFERRED). Empty: no category |
| 4 | Team name | |
| 5 | Affiliation name | |
| 6 | Affiliation short name | Defaults to column 8 |
| 7 | Country | Alpha-3, e.g. `PAK` |
| 8 | Affiliation id | A leading `INST-` or `INST-U-` is removed. It may be empty: the affiliation is matched on its short name (column 6, or this id when column 6 is empty), so teams with the same short name share one affiliation (OBSERVED: two teams, one `TDU`). No match: a new affiliation is created, so a typo in the short name makes a second NUCES (INFERRED). Columns 6 and 8 both empty: **no affiliation**, without an error (OBSERVED). Source: `ImportExportService.php` lines 1217 to 1262 |

## Bulk Import: JSON and TSV - TSV (the older format)

| Column | Meaning | Notes |
|---|---|---|
| 1 | Type | Same roles as JSON; `judge` becomes `jury`, `staff` and `analyst` lines are skipped |
| 2 | Full name | |
| 3 | Username | For `team` accounts the **team id is read from the digits in the username**: `team-101` and `team101` both mean team 101, and leading zeros are dropped (`team-0101` became a user of team 101, OBSERVED) |
| 4 | Password | Required in the line (at least 4 columns) |
| 5 | IP address | Optional |

## Bulk Import: JSON and TSV - TSV (the older format)

| Mistake | TSV | JSON |
|---|---|---|
| Team username without digits (`redteam`) | `Cannot parse team id on line 2 from "redteam"` | not applicable, JSON uses `team_id` |
| Line with only 3 columns | `Not enough values on line 2` | not applicable |
| Account for a team that does not exist | `Unknown team id 999 on line 2` (400, OBSERVED with `team-0999`) | accepted: creates hidden team `ghostteam - auto-create during import` with no category, and the user has no password (401) |

## Scripting Users and Teams with the API

| Task | Endpoint | Notes |
|---|---|---|
| List users | `GET /users`, `GET /users?team=<teamid>` | `team=` wants the **internal number** (`teamid` field, e.g. `3`), not `protrainers` |
| One user | `GET /users/{id}` | id = username for imported users, a UUID for self-registered ones |
| Create user | `POST /users` | 201. Multipart or JSON both work |
| Change user | `PUT /users/{id}` | 201. **JSON only**, every field, see below |
| Delete user | none | Disable it instead |
| Create team | `POST /contests/{cid}/teams` or `POST /teams` | 201 |
| Change team | `POST` again with the same `id` | 201, updates in place (one team, not two). `PUT` is 405 Method Not Allowed |
| Delete team | none | Use the GUI |
| Change category | `PUT /contests/{cid}/groups/{id}` | Resets fields you leave out |
| Create category | `POST /contests/{cid}/groups` | 201. `name` required, no `id` (it is generated) |
| Create organization | `POST /contests/{cid}/organizations` or `POST /organizations` | 201 |

## Generating Passwords

| Choice | Form value | Which users get a new password |
|---|---|---|
| All teams | `team` | Every user with a team who is not jury or admin |
| Teams without password | `team_nopass` | The same, but only those with no password yet |
| Jury members | `judge` | Users with the jury role |
| Administrators | `admin` | **Every** user with the admin role, **including you**: your current admin password stops working (INFERRED from `Jury/UserController.php` lines 313 to 372: no check against the current user. Not run, because it would have reset the lab's own admin) |

## How People Log In

| Method | Where | How to enable | What it does | What breaks |
|---|---|---|---|---|
| Form login | `/login` | Always on | Username and password, with a CSRF token | Wrong password: back to `/login` (OBSERVED) |
| Basic auth | API only (`/api`, which includes the Prometheus metrics at `/api/v4/metrics/prometheus`) | Always on | `curl -u user:password` | Not accepted on the web pages: `/jury` and `/team` with `curl -u` answer 302 to `/login` (OBSERVED). `security.yaml` line 47 also names `/prometheus/metrics`, but that page does not exist in 9.0.2 (404, OBSERVED) |
| `xheaders` | `POST /login` with `loginmethod=xheaders` | `auth_methods` contains `xheaders` | Reads the user from `X-DOMjudge-Login` and the password (base64) from `X-DOMjudge-Pass`. Meant for a login front end, such as a kiosk script, that sets these headers | Off: the same request gives 400 (OBSERVED). On a normal page the headers do nothing (OBSERVED: `/team` still redirects to login) |
| `ipaddress` | API always; web via `loginmethod=ipaddress`, or automatically with `ip_autologin` | `auth_methods` contains `ipaddress` | Logs in the one enabled user whose IP address equals the client's IP. No password | See below |

## How People Log In

| Setting | What it does | Allowed values | Required? | Default | What breaks if wrong |
|---|---|---|---|---|---|
| `auth_methods` | "List of allowed additional authentication methods." | A list of `ipaddress` and/or `xheaders` | No | `[]` (empty) | `ipaddress` on the Docker setup: logins can be faked with `X-Forwarded-For` (below). `xheaders`: one more place to try passwords, so leave it off unless a front end needs it (INFERRED) |
| `ip_autologin` | "Enable to skip the login page when using IP authentication." With `ipaddress` on, a matching user is logged in on any web page | Yes / No | No | No | Yes: whoever sits at (or pretends to be) that IP is that team. Without `ipaddress` in `auth_methods` it does nothing: `/team` still redirected to `/login`; with both on, the same request got the team page (OBSERVED) |
| User "IP address" | The IP that `ipaddress` login matches against (`webapp/src/Entity/User.php:117`) | One IP | No | empty | Several users with the same IP, or the gateway IP: the wrong user or none (see Troubleshooting) |
