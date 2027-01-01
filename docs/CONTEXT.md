# alPool — living context & decision log

> **This is the project memory.** Read it before non-trivial work; append to it as
> soon as a decision is made or a change ships. It travels with the repo, so any
> fresh Claude Code session (or teammate) picks up where the last one left off.
>
> **How to keep it useful (anti-rot):**
> - Keep **Current focus** short — what's active *now*. Overwrite it; don't append.
> - **Decisions** is append-only. Newest at the top. Each entry is dated, numbered,
>   and states *context → decision → consequences*. Never delete a decision; if one
>   is reversed, add a new entry that says "supersedes #N".
> - When this file passes ~400 lines, move the oldest resolved decisions to
>   `docs/CONTEXT-ARCHIVE.md` and leave a one-line pointer here.
> - The mechanics (what to read, what to write, wrap-up) live in the
>   `/maxpool-builder` skill.

---

## 2026-12-31 — a compaction on ChatGPT gets a length to keep to

Corrects the entry below: the missing verbosity made long summaries longer, but was not why they ran to 15
minutes. With `low` live, compactions of long chats still took 9 to 15 minutes. ChatGPT models carry the
previous summary forward whole and add to it, so every compaction of a long chat is longer than the last,
until it passes the client's limit. Claude condenses it. Summarizing a conversation that starts from a
122,000-character summary, directly through Codex: 106,553 and 127,129 characters at low, 138,182 and
153,704 at medium. With one added instruction (under 6,000 words, condense the earlier summary) and low:
50,586 to 57,376 in four runs, about 4 minutes each.

MaxPool now adds that instruction after Claude Code's compaction prompt when the answer comes from a ChatGPT
model. The prompt is recognised by its opening line; if Claude Code rewords it, nothing is added and summaries
grow again. Claude, GLM and Kimi requests are unchanged.

---

## 2026-12-31 — ChatGPT answers use the length setting Codex uses

Claude Code requests that waited 15 minutes behind the pool were not stalled: they were compaction
summaries still being written, as ordinary text at about 50 tokens a second. The translation to ChatGPT
sent no `text.verbosity`. Codex sends the model's catalog default unless its user chose another, and that is `low` for every current
model; without it the endpoint writes at medium. The ChatGPT plan endpoint accepts no output limit, so a
summary over about 45,000 tokens outlived Claude Code's 15-minute limit and was started again from zero.
The same 258,000-token conversation summarized directly through Codex: 10,585 and 12,555 output tokens at
low (228 and 266 s), 24,509 and 27,484 at medium (505 and 564 s).

Now each model's catalog default is kept (`defaultVerbosity`) and sent. A catalog saved without the field is
read again instead of being confirmed by its ETag. No time limit or cut was added: these streams are healthy,
and a cut would have thrown away real work.

---

## 2026-12-26 — the gate waits longer for the first address

The gate gave up on each of a host's addresses after Node's default 250 ms and then retried up to six
times. On a Mac with no idle processor time that turned one slow connect into many retries: 6,293 to
17,043 retries per ten minutes between 11:30 and 12:10 UTC on 2026-12-26, measured from the gate's own
log. The gate now waits 2.5 s per address (`net.setDefaultAutoSelectFamilyAttemptTimeout`), so a slow
address costs one attempt instead of several. The per-socket override on the local tunnel is gone; the
default is enough there.

Consequence: a host whose first address is silent costs up to 2.5 s before the next one is tried. The
gate's retries do not cause the stalled connections; they only add to them, and that load is tracked
separately in the team workspace. Shipped by 2solarmax/maxpool#85.

---

## 2026-12-27 — the client that asks chooses the provider list

`requestInfo.client` (`clientApp`, src/client-identity.js) is `zcode` for Z Code and null for everyone
else. `providersFor` (src/account-order.js) gives Z Code GLM first, then the shared list with Claude
last, or the list saved for it in `scheduler.accountOrder.zcode`. Local against cloud is one choice for
all clients.

- A Z Code request with no profile header gets profile `all`, set on its headers so a linked pool reads
  the same. Without that it could use Claude accounts only.
- Claude is last for Z Code, not removed: Anthropic means subscription accounts for its own apps, but
  taking them away would cut off a Z Code chat that runs on one now. A GLM model name never goes to
  Claude. No header or identity is changed for any of this.
- A Z Code chat belongs to GLM (`_requestedProvider`): it reads the GLM row of the move-over table, and
  Claude → GLM Never does not keep it off GLM. One that Claude has been
  serving stays a Claude chat. Its list holds in every routing mode, and Anytime cells do not level it.
- Codex keeps its own route, ChatGPT only. A new conversation that no local account can take goes to
  the first linked pool by name; a banked reset is spent only if that pool refuses it too. The link's id is then its
  remembered owner, so it never changes pool, and a failed status poll does not refuse its turns. A linked turn is never passed on again.
- With GLM or Kimi ranked above Claude, a shipped `When out` cell asks whether Claude has room before a
  chat that Claude served moves there: the order alone no longer keeps it off that provider.

## 2026-12-26 — the account order is each user's own setting

`scheduler.accountOrder` (src/account-order.js): what comes first, local or cloud, and the order of
the providers in each place. Owner's default for everyone: local, then cloud; Claude, ChatGPT, GLM
in each (Kimi last is ours). Unset means the default, so existing installs get it too. Before, the
order was the `priority` each account row was created with, and linked GLM and Kimi rows had none, so
they ranked level with Claude. That number now only ranks an account against its siblings.

- It places new chats and chats that must move. An account that holds a chat's cache competes on
  score wherever it is on the list; without that, a chat would be re-sent in full each time an
  account higher up freed. A terminal's account is overruled the same way (`_warmElsewhere`), and a
  `When out` cell does not send back a chat that is warm where it is.
- A local account at its in-flight limit has no room for a new chat (`_localRowDeep`, any provider).
  Local-first would otherwise pile every new chat on a few local accounts.
- `When out` in the move-over table is judged in the place the order reaches first.
- An unset Claude → GLM reads When out instead of Never, on every install (`unsetFallback`).

**Providers can continue each other's chats, in every direction.** Older notes here and in the code
said otherwise. Mac pool, 2026-12-26 13:22 to 19:19 UTC: chats went on in both directions, and 294 of
297 refused turns were followed by a good one in the same chat.

## 2026-12-26 — a sticky pool keeps a chat that has no terminal id

Supersedes the sentence on sticky mode in the 2026-12-23 entry. Sticky mode binds a terminal
by its `x-maxpool-session` header. A client that sends none has no binding, and the mode also
switched off the affinity bonus and the Claude warm hold, so every turn of such a chat was
placed anew: across accounts, and between Claude and GLM (11,551 such moves from 2026-12-25
10:00 to 12-26 10:15 UTC). Such a request now gets the bonus and the hold the other modes use,
with the same load cap, depth ceiling and release gates. A request with a terminal id keeps its
binding, as before. After a GLM reply the client is asked once to send the whole chat, which it
does at once; any provider then continues it. The busy wait's size threshold is left alone: it explained 0.4 to 0.9% of the
refused turns that could be followed (2026-12-20 to 12-25).

## 2026-12-23 — a continued turn is placed as its own chat

A chat's id is hashed from its system prompt and first message. Claude Code's
`thread: {type: "continue"}` turn carries only the messages since the last reply, so
its hash was new every time: 5,215 of 5,239 turns refused with 400 or 404 between
2026-12-20 and 12-23 carried an id never served before. Each was placed like a new
chat, reached an account without its thread, and was resent in full. The reply a turn
continues now names its chat (`ThreadOwners.threadConversation`), on this pool and on
one that only relays the reply over a link. The reply is recorded when its id is read,
because the client can send the next turn before the upstream closes the last one.

This does not pin a thread to its account (rejected 2026-09-11): a chat can move to any
account of any provider, and the first turn after a move is sent again in full. Three things still move one. Sticky
mode reads no chat id, only the terminal header, so a sticky pool serving clients without
one keeps rotating its own rows. The busy wait is judged by the body's size, so a small
continued turn of a large chat leaves a busy row at once. Reply ids live in memory, so the
first continued turn after a restart is judged by its text, as before.

## 2026-12-20 — selectable account sharing

The account sharing policy controls how automatic rows are allocated between callers.
A terminal assignment is independent of the selected policy. Keep the existing routing
behavior until a policy or assignment is explicitly selected. See README for the controls.

## 2026-12-20 — capacity history labels, boot order and narrow terminals

Stamp usage with the login's own identity, not the workspace inferred for
cache placement. Usage saved before a workspace is known is never credited to
one learned later: a display name can pass between logins, and one binding
per name cannot tell them apart. Such usage counts only while no workspace is
known for that user anywhere here (2026-12-20; supersedes the same-login
qualification tried earlier that day). The cost is fewer kept weeks for an
account whose workspace was learned after its first use. Keep unqualified usage
and prices out of a known workspace's report, whether the source is local or
linked. A moved ledger retains its name binding.

A link row that names no workspace proves ownership only where this pool knows
no workspace for that user; otherwise its windows are withheld and its plan
entry does not price the row. A sender never exports a claim that depends on a
workspace missing from the link row. Reconcile proven link-scoped plan entries
before local ones; an incomplete link entry falls back to a compatible local
term. Compare only populated billing fields, and price only from one complete
term. The primary mirror is not a billing preference. Reading capacity or
exporting ownership writes nothing.

An upstream login that learns its workspace between polls is still one account.
The viewer still mirrors both snapshots (mirrors feed routing, which this leaves
alone), but a report reads only the enabled copy and skips the disabled one it
superseded, whose stale snapshot would otherwise outvote the verified copy until
restart. Supersession needs the same login: a slot name reused for another login
leaves the first account's mirror its own last snapshot, which still counts. A
link that is down disables every mirror at once, so none counts as superseded.
The row's live reading comes from whichever member can prove its window, not
the one the display order put first; a member with unproven use of the same
window still withholds the estimate. One member's plan is read from every
source: a registry row that carries only the billing period does not hide a
complete plan entered for the account, and a differing fact stays a conflict.
Two incomplete sources that agree are one plan shown with a question mark, not a
conflict. The amounts decide everywhere, on one account and across a laptop
account and its mirror: equal amounts are one plan (labelled renews when a
complete renewal quote supplies the price), different amounts are Multiple
plans. Accounts of one row are compared on every current row each states,
under the same rule as the rows of one account, so an amount recorded only in
an incomplete row is not hidden by another account's plan. Whether an amount is the next renewal or the price paid describes that
amount and is not a second plan by itself. A renewal quote with no currency is
incomplete, so it falls back to the plan or linked term instead of conflicting
with it (2026-12-21).

Use the same account group for estimates and missing-history labels. A local
namesake is not evidence that a linked account has unverified history.
A worker restores its capacity ledger after every account source has loaded,
so weeks saved before identity stamps stay with the provider that measured them.
A name held by an account whose identity is not known yet, or by a configured
provider that did not load, keeps its history waiting; it is bound when a holder
of the same provider kind learns its identity. The kind expected for a name is
saved with the ledger, so another kind of account under that name never takes it,
before or after a restart. A replacement of the same kind cannot be told apart
from a key rotation.
One week used by several pools is one shared quota. The report reads every
contributor: each local ledger name, each linked pool, and a ledger left under a
mirror's pre-migration name. Each window there is this identity's (its owner stamp
matches this row), another account's (a different user, or two known different
organizations: it never shared this quota, so it counts for nothing), or of unknown
owner. An owner that cannot be resolved, such as a login without an organization or
an api-key account, is unknown, never another account's. When another
contributor's part is not proven, is on the older token axis, is still an open window
(bounded by its known window start), or a full source may have dropped older weeks, the
report withholds those weeks across all sources. Counting part of
the tokens would read a smaller tank and a higher cost per token. N carries † when
history is withheld. A ledger window saved before refill stamps is marked from its
own readings, so a merge never pairs two tanks. Routing still reads its own ledger.
A plan recorded under any local alias of an identity prices the row, whatever the
table order; a current term beats an ended one. Two aliases with different current
terms read Multiple plans rather than a price chosen by order. A projected 5h-only
figure carries no live percentage, and Med-3, the basis of the price, stays beside it
on narrow screens.
A linked window ends at its quota reset even when it started late. The first
reading after a small refill is kept on the cycle, because sample thinning can
drop it and pair two tanks. One placement change follows from it: a laptop-and-cloud
week that spans a refill on either side is marked as a refill when merged, so the
router no longer divides summed tokens by a post-refill quota (it read 2.2× the
tank); that merged week has no estimate in either view. A local refill week is still
measured from its readings after the refill. A fall of two points is always read as a
refill, because a stray late reading and a small refill look the same in tokens and
quota. This can withhold a window or shorten the measured span, making rounding
matter more in either direction. The frequency of late readings is unknown.
At 80 columns the price column outlives the summary
columns, every legend line fits, and the legend names each marker, the first-week
date and the 5h projection in both views.

## 2026-12-18 — unreadable images in a replayed transcript

A transcript scrubber can rewrite part of the BASE64 of a screenshot stored in a tool result, so the
stored image is no longer valid base64. Every upstream refuses a body that carries it: Anthropic says
`…image.source.base64: invalid base64 data`; z.ai answers
`[1214][messages[0].content[0].file must contain at least one of file_id, file_url, or file_data]`, which names no
usable coordinate. Before this change that 400 reached the client and its retries resent the same history.

`replaceUnreadableImages` replaces each unreadable base64 image (top level or inside a tool result) with a text
note and keeps every other block, so the tool pairing and the rest of the conversation survive. It runs once per
request on the worker that calls the upstream, for Claude and GLM/Kimi accounts; Codex is not covered (its wording is
not matched), and a pool link relays the serving worker's answer, so the serving worker must run this version. The
session (its session header, else its affinity hash) is then latched in memory, so later turns are repaired before
the first send; a restart costs one rejected send before it latches again. The attempt is released neutral only when
a damaged image was found; otherwise the 400 surfaces unchanged with a log line. The z.ai wording is matched from one
measured session; damaged `document` blocks are not covered.

## 2026-12-17 — terminal capacity estimates and subscription periods

Use the full observed token/quota change rather than the median of unequal steps.
Keep the recent median for cost, show first-window pricing as live, and project
5h-only plans at 168/5 in every weekly column. Use the operator's own terms in
their currency. Never attach a namesake's history across identities. Reporting
is separate from placement; no ledger migration or commercial data on the link.
Only identity-matched local rows contribute history. A linked live window needs
the exported disabled and refill flags; older pools show only their %. Weekly
plans no longer price from 5h × 5.5. Provider amounts need currency and period.
Local windows record each identity that adds tokens; a handoff or folded tail keeps
the union, and an unknown contributor makes the window unproven. History from before
stamps belongs to the account (not its key form) holding its name at the first boot
after this change; names nobody holds then stay unattributed. A name reused before
that boot cannot be detected. A window open at upgrade stays unproven.
Linked windows carry an owned flag computed on their own pool, never owner keys;
reports skip flagless history from older pools, and snapshots and quota readings
past their reset.
Exports add report-only refill fields; placement samples and flags are unchanged, with one exception: a
laptop-and-cloud week that spans a refill is withheld from placement's median too, instead of dividing summed
tokens by the post-refill quota. Live estimates use the tokens
recorded with the latest reading. Current stays blank while another pool's window
for that account is active. Default Claude prices are est; renewal amounts that differ
from the paid amount are marked renews.

## 2026-12-17 — one move after a linked Codex 502

The edge can try another eligible account if the serving pool explicitly confirms
that the pinned Messages attempt failed safely. A ping sent by the edge is not
answer content. After a cloud retry or a cloud ping, the cloud keeps its own
remaining attempts and exclusions. An edge move carries one pin and a spent
retry budget so the receiving worker cannot retry a timeout on that pin. Linked
moves use a private peer operation; if an older worker does not recognize it,
the edge returns a 502 without resending to the ordinary Messages path.
A search that ran or could have run rules out replay.
Use `codex_502_http` and `codex_502_translated` to distinguish a gateway status
from a failure converted by the Responses adapter.

## 2026-12-16 — GLM five-hour reset checks

A five-hour refusal used to wait for the next sweep. A dated 1308 now triggers a
fresh check without delaying failover. Only a matching full session can use its
own card in that check. Sweeps and reactive checks serialize per account, and the
reset deadline identifies a window already redeemed while usage updates lag.

On plans without a weekly limit, the scheduled check applies the shared last-resort
rule to the five-hour window when its free refill comes after the card expires.
Plans with weekly limits keep their existing expiry policy.

## 2026-12-16 — distinguish a known end date from missing billing data

The accounts table used the same dashes for a stopped plan and an unknown one.
Keep `endsOn` separate from `nextRenewal` in local display data. Show the latest
paid-through day and `No charge` only when every plan has a known end and no
renewal. A dated renewal still wins. The z.ai probe needs an explicit auto-renew
flag to interpret its date. Activity analytics shows each plan separately.

## 2026-12-12 — secret scan knows z.ai and Kimi keys, and runs before commit and push

Context: a real z.ai key sat in a public test fixture from 2026-08-10 (7b40cde) to
2026-10-27 (89b8115) and an outsider used it. Since then a test fails on key-shaped
literals and CI runs gitleaks over the whole history, but both run after the push, and
neither gitleaks' default rules nor GitHub push protection know the z.ai or Kimi formats.
Decision: `.gitleaks.toml` gains `zai-api-key` (32 hex "." 16 letters/digits, the shape of
all 18 keys the project holds), `kimi-code-api-key` (`sk-kimi-…`) and `moonshot-api-key`
(`sk-` + 32 or more letters/digits; Anthropic and OpenAI project keys stay with the default
rules). `.githooks/pre-commit` (and `pre-merge-commit`) scan staged changes; `.githooks/pre-push`
scans what a push publishes: new commits, merge-commit diffs, commit and tag messages, and
file names. All refuse when gitleaks is missing. Rule boundaries are "not a letter or digit",
never \b (\b misses GLM_<key>). The 2026-08-10 key stays in
public history, so `.gitleaksignore` skips its two findings by fingerprint (it matches no
current key). `test/gitleaks-rules.test.js` proves the rules on synthetic keys and the hooks;
the Secret scan workflow runs it with gitleaks required.
Consequences: a clone needs `git config core.hooksPath .githooks` and gitleaks installed, or
it cannot commit. Branch: fix/secret-scan-glm-kimi.

## 2026-12-12 — GLM and Kimi session routes are not separate accounts

Context: `cc all` can supply another key for a login already in the team pool.
Key fingerprints identify keys, not accounts. Counting only local credentials
created duplicate `glm-fallback` and `kimi-fallback` rows on linked Macs.

Decision: `prepareRuntimeProviders` ignores the session key and removes idle
fallbacks when a keyed local account or a usable linked account covers the
provider. An account the linked pool lists as switched off also covers it: the
session key would be another route to that same login. An errored mirror, a down
link or a link-fault cooldown does not count. Quota and ordinary throttling do
not trigger failover.

Consequences: keep the session route available when all accounts are unresolved
or offline. The next `cc all` request after recovery removes the idle route.

## 2026-12-10 — per-person account routing in the team pool

Context: on the team pool every account served every teammate, so one person's long
session filled the prompt cache and the 5-hour window of an account another person's chat
was warm on. The owner approved (2026-12-10) "each person's chats on that person's
accounts, while there is room", with an on/off switch.
Decision: within each provider family (Claude, ChatGPT/Codex, GLM) an account belongs to
at most one person, the authenticated `proxy.clients` name. Assignments are learned from
use: a new chat goes to the person's own account with room (fewer than 6 requests in
flight, 4 on a reserve account, and no worse weekly or 5-hour state than the best
unassigned one), else to an unassigned account (claimed for them, up to their share), else
to another person's account at once, never waiting. A chat that had to borrow stays on
that one account and goes home once, at its next turn after home has room, even while
warm. Running chats, the warm hold, the 60 s busy wait, the return after a GLM detour and
Codex threads are untouched: it is a separate step after the selection loop that only
re-orders candidates the loop accepted. An assignment lapses after 7 days unused; once a
day each person's share of the last 7 days' use sets how many accounts they may hold (at
least one). `accounts[].assignedTo` sets one by hand; `exclusive: true` keeps everyone
else off it. Assignments ride in the state file (restart and takeover). Settings live in
`routing.perPerson` and apply without a restart; `enabled: false` (TUI routing screen,
`e`) is today's routing exactly, checked against picks recorded on v1.24.136
(test/fixtures/affinity-baseline.json). `legacy-key`, `local-codex`, keyless callers and
names outside `proxy.clients` keep today's routing.
Link: the cloud says `x-maxpool-per-person: v1; hop=N` on every reply. A Mac then sends,
beside its plain pin, every cloud row it would accept (`x-maxpool-pin-eligible`) and whether
its pick is the chat's warm holder (`x-maxpool-pin-warm`); the cloud picks per person and
names the account (`x-maxpool-served-account`; once its keep-alive has sent the headers,
in a `maxpool_served.account` ping before the first answer byte), and the Mac books that
row, errors included, at the first answer byte (never on a ping). A no-acquire refusal names
no row; `x-maxpool-pin-refusal: ineligible` (another person's exclusive row) cools nothing.
Status marks each row `perPerson.linkUsable` for the polling key's person; the Mac skips a
row marked false. The operator's preferred row or a forced retry goes as that one row. An
error reply without the capability header leaves the protocol on; a success without it
turns it off. A warm pick
stays a plain pin (so the busy wait works) unless the chat is going home. A warm GLM pick
whose row is full uses the set instead (z.ai has no busy wait and one shared cache), and
the Mac offers every GLM sibling whatever its own busy view says (its depth is a 30 s
snapshot; the cloud skips a full row). An old Mac's bare
pin is served as today and counted as a "legacy pin"; a new Mac toward an old cloud sends
only the pin, so either side can be released first or rolled back.
Observability: one `[Maxpool] served person=… account=… family=… placement=…` line per
served request (no prompt text, no session ids); status carries each account's assignment,
who it served in the last 10 minutes and distinct people per 10 min / 5 h / 7 d, plus
7-day counts of borrowed turns, return-home moves and legacy pins. A pinned refusal that
moves the request ends its "attempt failed" line with `[offered=N warm=0|1 depth=I/L]`:
the rows offered, whether the pick was the warm holder, and the depth the cloud reported
(no names).
Terminal view: the accounts table adds four fixed-width columns between the reset cells and
the quota bars, in the Final Copy words: "Assigned to" (name, plus "only" when exclusive),
"Used by" (people served in the last 10 minutes, "(borrowed)" after anyone who is not the
assigned person, "+N" when the list outgrows the cell), "Next renewal" and "Next charge". Keep one
line per account. Quota bars shrink before detail columns drop, but retain 9 cells with
Fable and 5 otherwise so a maxed week still shows its percentage. Details drop in reverse
order (Next charge, Next renewal, Used by, Assigned to). With no reserved notes,
`barLayout(W, showSession, reserve)` first admits the four columns at 118, 170, 187 and 199
cells with a session reading or 107, 155, 172 and 184 without one. Assigned to disappears
when Fable joins at 127–146 cells (112–125 without a session reading). An unknown owner is
not displayed as an assignment; the inline warning appears only where it fits in full.
The notes after the bars that tell the
operator what to do (needs login, no sub, preferred, cap) are protected: the row keeps the
room it had for them, so a column that would take it is dropped first. Widths are measured in
terminal cells (a CJK name takes two, an emoji two, a combining mark none) and never split a
grapheme. "only" shows when routing enforces the exclusive flag (switch on, family in scope);
an offline cloud row shows no "Used by" roster until the link is back. An empty cell is an en dash, never
a default price. Renewal and charge reuse `subscriptionTermsFor`: the soonest renewal date still
ahead (else the latest past one, greyed and marked "stale"), and that subscription's renew price
or price with its currency; a price with no renewal date shows an en dash because it is not a
"next charge". A Mac's cloud rows show the cloud's assignment from the link status, else an en
dash. The header names the switch ("Per-person routing off") right after the routing mode so it
shows whole at 80 columns; the routing screen gets a detail line "e Per-person routing on/off"
(the footer fragment is cut off by the peak controls on a narrow terminal) and the footer
repeats the key only where the controls that were there before still fit whole. The web screen (screen.html) is a card view and has
no such table, so it is unchanged.
Branch: feat/per-person-routing.
Round-1 review, config and status (2026-12-10): a TUI save writes routing.perPerson from the
DISK, read under the config lock, merging only `enabled` when the save carries a toggle, so
an unrelated save or a toggle never puts a stale in-memory copy over a hand edit; the 15 s
sync follows the disk block, its removal included, except while a toggle's save is in flight;
the toggle is reported once memory, disk and the router agree. `e` is the local pool's
switch; a team pool's is set on its host with `maxpool per-person on|off` through the same
locked write (no new endpoint, so a linked client cannot change it), and a Mac shows the
team pool's switch as it reports it (`pools[].perPerson`). A hand-set owner that names no
client exactly is "owner not found" in the log (at load and each sync) and the status; an
exclusive row with one stays off for everyone. Served-line labels are JSON-quoted when not
plain (auditServedLine reads person and account back); display labels escape controls,
bidi marks and line separators visibly and keep a hash when cut. `maxpool status` prints
the switch, the 7-day borrowed summary, and each account's assignment and recent people.
Switch off keeps v1.24.136's accounting of a relayed reply (2026-12-11): a 2xx that carried
only keep-alive pings and then an error frame used to end every link reply as a success
(`finishLink({ success: status < 500 })`). The feature reads that stream as "no answer" and
releases it neutral (`link_no_answer`), and did so with the switch off too. That reading now
applies only with the switch on; off, the reply is released as v1.24.136 released it. Pinned
in test/affinity-link-off-outcome.test.js through the normal relay path (switch off and on).
That test was added and syntax-checked only: executing it was not admissible on this run.

## 2026-12-08 — a Mac compresses its uploads to the cloud pool

Context: the owner's dashboard showed "slow connection to cloud" on many cloud rows while
the Wi-Fi was healthy. Measured: the Mac uploaded 681 KB/s to the cloud pool through the
tunnel (60.5 GB in the pool machine's 57 h uptime), because every turn re-sends the whole
conversation (0.3–2.3 MB). About 20 uploads shared the home upload link, so each moved at
about 30 KB/s (a 1.5 MB test body took 47–56 s through the tunnel and 1 s straight to the
internet), and big prompts missed the Mac's 120 s first-reply limit. The cloud logged the
Mac hanging up while it was still receiving the request ("Unhandled error: aborted").
Decision: the pool reads `content-encoding: gzip` request bodies (decoded on arrival, 64 MiB
cap, 400 on a body that will not decode) and sends `x-maxpool-accept-encoding: gzip; hop=N`
on every reply, N being the hop count it received. A Mac gzips a link upload of 16 KB or more
only toward a pool whose latest reply carried that header with the hop the Mac sent (a header
relayed from a pool further down the chain does not count, and pools no longer relay it). A
reply without it switches compression off. If a cloud is rolled back, the few gzip uploads
already on their way are refused by it and each is sent once more uncompressed. Real conversation text compresses about
2.3x. Release order: the cloud must run this version for any Mac to start compressing.
Branch: fix/link-upload-gzip.

## 2026-11-22 — dashboard: rename "link drops" → "slow connection(s) to cloud" (user-facing label only)

Owner could not tell what "2 link drops" meant (2026-11-22); every cloud row showed
them at once because the Mac→cloud Wi-Fi tunnel was flapping. Renamed the TUI row
suffix and the `maxpool status` window text to the owner's wording "slow connection(s) to cloud" — same counter
(`last15m.linkFailed`), same yellow, same exclusion from "failed". Internal field
names and log strings keep `link drop`; tests updated to the new wording.
Branch: fix/cloud-drops-label.

## 2026-12-06 — a rotated key returns a key-rejected account to service (v1.24.133)

Context: rotating a z.ai key usually deletes the old key first. Every pool using it fails
with 401 and `markAuthFailed` disables the account; the 30-min `refreshRotatedProviders`
loop then loaded the new key but left `status: 'error'` until restart. On the Mokka cloud
pool 16 of 17 z.ai accounts sat disabled for a day holding working keys (PR #29).
Decision: when the rotation loop swaps in a new key it lifts a bench whose `lastError` is
`auth_failed` or `secret-unresolved`. Link errors, rate limits and the user's `enabled`
switch are untouched. Same release: nothing else.
Consequences: key rotations self-heal within 30 min on 1.24.133+. A pool machine also needs
read access to the secret: if access was removed, a restart leaves that account keyless.

## Current focus

Ahmed's personal fork is branded alPool. The executable is `alpool`, the personal
repository is `ahmedLawal/alPool`, and the globally linked checkout pulls its own
`origin/main`. Compatibility-sensitive identifiers remain unchanged: alPool uses
the existing `~/.config/maxpool.json`, `MAXPOOL_*` environment variables,
`x-maxpool-*` headers, and `/maxpool/status` endpoint, so no account or integration
migration is required. Upstream remains `2solarmax/maxpool`; synchronization is
`scripts/sync-upstream.sh` (transactional, disposable worktree, pushes to the fork’s
origin). Designed to run under a six-hour LaunchAgent via `scripts/install-local-sync.sh`,
but the agent is NOT installed on this Mac (verified 2026-11-06) — upstream merges land
only when run by hand; the backend’s 30-minute self-updater then fast-forwards the live
checkout from origin.

A native SwiftUI macOS client is the primary IO layer. The Node
backend remains the sole owner of proxying, credentials, configuration, routing,
updates, and lifecycle; the app attaches to a headless backend and can close
without interrupting traffic. The signed app is installed at
`/Applications/alPool.app`; the backend runs through the per-user
`com.ahmedlawal.alpool.backend` LaunchAgent. The existing TUI remains a fallback
client.

Multi-provider + routing modes + restart UX shipped v1.5.64–v1.5.83. The proxy now
load-balances across Anthropic OAuth + GLM (z.ai) + Kimi (Moonshot) with five named
routing modes. Current version: **v1.24.67** (launchd runs the repo checkout at
~/repos/Me/alPool directly, so validated fast-forwards from origin update the running
install).

**Recently shipped (2026-08-10/11):**
- v1.5.80: routing modes (`balance`, `prefer-claude`, `prefer-zai`, `prefer-kimi`,
  `sticky`) replacing the opaque 3-policy knob. Utilisation-weighted scoring in
  `balance` mode. Session binding only under `sticky`.
- v1.5.81: restart UX fix — seamless path skips the 10s pre-drain (it was pure cost:
  30-60s requests never finish in 10s, so it was always 10s of guaranteed 503s for
  zero drained requests). Progress ticks during cold-path drain. Honest confirm text.
- v1.5.82: cache-first secret resolution (reads `~/.claude/.credentials-cache` before
  `gcloud`, fixing `secret-unresolved` rows that spawned duplicate `-fallback`
  entries). Routing modes exposed in TUI (`f`/`m` key cycle).
- v1.5.83: hide inert "Cross-provider: always" text under non-sticky modes (it
  looked like two conflicting controls when only the mode governed routing).

**Open items:**
- `glm max@gomokka.com` (legacy TOKENS_LIMIT plan) has no weekly limit — confirmed
  real (not a parse gap), but z.ai is sunsetting legacy plans (migration notice
  April 2026). Don't rely on this long-term.
- Ahmed's RESTRICTED_AL_MAXPOOL_ZAI key is absent from Max's credentials cache
  (~17s gcloud resolution at boot on Max's machine; instant on Ahmed's).
- `crossProviderFallbackPolicy: when-exhausted` still in config.json — inert
  (routingMode takes precedence), cleaned up on next `f` key cycle.

MaxPool serves Claude Code and native Codex. The account analytics change adds cache measurements by account and provider and an operator-only subscription view.
Native Codex link support needs updated workers at both ends and the matching Maxbar app.

---

## Decisions

### 2026-12-25 · #24 — Local status carries the team pool's outside-usage reading

The check for a z.ai key used outside the pool runs only where the key is held, so for team accounts the reading existed only in the team pool's own status. A monitor on a linked Mac asks the local proxy and could not see it. `pools[].accounts[].outsideUsage` now repeats that reading. Only its own fields are copied and each is type-checked (`outsideUsageReading`), because the row is remote input. No field means that pool does not report it, null means not measured yet (also right after that pool restarts, when no full hour has been compared), and neither may be read as "no outside use". Routing and reset cards do not use the copy.

### 2026-12-23 · #23 — Maxbar mutes sound at night

Notifications kept waking people beside an awake Mac. Maxbar can now mute every output between two times of day and restore only what it muted. It mutes when the night starts and when the screen is locked; between those, a hand unmute or newly connected headphones are left alone. Muting is off by default. What Maxbar has to restore is saved before anything is muted, so a restart does not lose it.

### 2026-12-23 · #22 — Requests only Claude can answer go to a Claude account
Owner decision. Claude Code asks for its connector list (`GET /v1/mcp_servers`), and the pool spread that request like chat traffic, so GLM accounts answered 404 and the session could miss its connectors. Every `/v1` path outside `/v1/messages` and `/v1/models` now goes to a Claude account when one can take it (`preferClaudeEndpoint`). With none available it routes as before. If no Claude account then answers, it waits at most the short `count_tokens` limit (8 s) for one, and not at all for a network failure (a linked pool's 503 included) that comes after that long, such as an account that never replied. The request claims no account for its person and never binds a chat, nor touches one whose home or current account is another provider's: a GLM chat waiting out peak hours on Claude still goes home. A pin, a named provider and the terminal's profile still win, so a GLM-only terminal is unchanged. Either end of a link applies it to the requests it places.

### 2026-12-23 · #21 — A busy Claude peer's room is read from its own replies

The reset hold trusted only the background usage check (5 minutes or newer). That endpoint is rate-limited per address, so checks can fall 7–8 minutes apart, and peers that were serving with plenty of weekly room stopped counting: a held reset was then spent. A Claude reply carries the same weekly number, so it now counts as the reading (`quota.weeklyHeaderAt`, same 5 minutes). An account with a five-hour window needs that number from a reply too. The last check must still be under 30 minutes old, because only the check reads the per-model limits. Two roomy accounts per held wall, and every other hold rule, are unchanged.

### 2026-12-23 · #20 — Maxbar goes back from a hotspot with no internet

On 2026-12-21 and again on 2026-12-22 Maxbar moved a Mac from its Wi-Fi to the hotspot after four failed checks. The hotspot had no internet each time, and the Wi-Fi's 10-minute retry delay then kept the Mac on the dead hotspot until it was switched back by hand. The rule dates from 2026-11-19, so this is not a regression. The failed checks were probably not a network outage: on 2026-12-23, with the Mac at a load average above 300, opening any connection took from a fraction of a second to over 5 (up to 1.8 s to the router itself), while pings and DNS answered at once, and each of the two web checks gave up after 5 s. Now both sites are asked together with 10 s each, and a check where no page arrives but the internet answers a ping does not count towards the eight failed checks a connected Wi-Fi now needs before Maxbar leaves it, only towards a limit of 24 in all; the hotspot and no-link thresholds (four and two) are unchanged. When Maxbar moves the Mac from a connected saved Wi-Fi that failed those checks to a hotspot that fails its first two, it looks for Wi-Fi at once. As long as that hotspot has not worked, a saved Wi-Fi waiting only because it had no internet is tried again; one whose join was refused or failed waits its pause. Once the Mac is on a Wi-Fi reached that way, other saved Wi-Fi is still looked for, but the hotspot is not dialed for 10 minutes from there unless internet returns or the user steps in (lid opened, hotspot renamed or joined by hand, Auto-join off); with no link, or on another network, the ordinary rules apply. A hotspot that has worked since (a short gap must not swap it for a Wi-Fi known to be dead), a hotspot chosen with Join hotspot now or picked after the return, another phone, Auto-join off and Location access off keep the ordinary rules. A no-internet failure never shortens a retry delay that is running; a refusal replaces it with its own short one. `tools/maxbar/test_watchdog.py` replays the real poll, search and dial code against a scripted radio.

On 2026-12-26 a Mac at load 400 to 670 could hardly open an ordinary TCP connection for minutes on
end, while pings and a request bound to the Wi-Fi port went through. Maxbar took that for a dead
Wi-Fi, moved the Mac to the phone four times in an hour (11:50Z to 12:49Z) and came back each time;
a phone cannot help such a Mac. The internet check now asks for each page a second time through the Wi-Fi port when
the Mac is on Wi-Fi with no tunnel (0.1 to 0.2 s against 1 to 8.4 s and one failure, old against new,
on that Mac). The load itself is a separate problem.

### 2026-12-23 · #19 — GLM uses its whole weekly quota

Owner decision. At `weeklyCriticalThreshold` (95%) an account becomes last resort, and a link stops offering it beside a pick. For GLM that left accounts idle until their weekly reset while requests moved to Claude or Codex, and unused weekly quota is lost at the reset. A z.ai account with a weekly reading now stays `reserve` from 85% up to 100% (`_spendsWholeWeek`): behind healthier GLM accounts, and still "GLM has room" for the move-over table, so a When out cell does not open for it. It never turns `critical`, not even in the pre-reset window: that tier drops chat bindings and counts GLM as out. Its price falls to the drain-first one as the reset nears (`_reserveCost`). Where the routing mode lets a chat choose Claude freely, it still may, exactly as for an account at 85-95%. At 100% it is `exhausted`, and usage caps still win. Kimi, Claude and Codex keep the last-resort band, and so does a z.ai plan with no weekly window. Both pools need the release: the Mac decides what it offers, the cloud what it serves.

### 2026-12-21 · #18 — A Claude peer with no five-hour window has room by its weekly

The reset hold (keep a banked weekly reset while two other accounts have room) counted a Claude peer only with a five-hour reading. Since Anthropic stopped sending that window, no Claude peer counted and every reset was spent at the weekly wall. A peer whose quota says `fiveHourAbsent` and holds no 5h reading is now judged by its weekly room, as a Codex peer with no five-hour window already was. Every other hold rule is unchanged.

### 2026-12-21 · #17 — Claude rows Anthropic reports no five-hour window for

Since 2026-12-20, Anthropic's answers for the pool's Claude accounts carry the weekly window and no five-hour window: no `-5h-` header on live responses, and no `session` entry in the usage read. Record that as positive knowledge (`quota.fiveHourAbsent`), the twin of `weeklyAbsent`. A 5h reading or a five-hour refusal clears it. A window name this build does not know leaves it as it was, and is logged once by name. The row reads `active` with `Ses none`. "Unchecked", and its note, stay only on a row with no usable answer. Routing and reset decisions are unchanged. Window names (never values) are kept in the status for checking.

### 2026-12-20 · #16 — Separate own-account waits from capacity waits

Headroom still reports every router wait, but a request waiting only for its own account is not evidence of a shortage. Use queue waits for the waited share, slowest 5%, live hold age and minimum lasting waits for the refusal share. A request held for both reasons counts once as a queue wait. Any refusal still makes headroom at least tight. Network recovery holds are described as queue waits, not waits for free accounts. Only workers that advertise reason accounting show the own-account explanation. Routing is unchanged.

### 2026-12-20 · #15 — Adaptive admission for Claude, Codex, GLM and Kimi

Measure simultaneous requests on the serving worker. One burst of account-level throttling lowers the working limit once. Quota resets, provider cooldowns and hard ceilings still apply. For Claude, wait 30 seconds before learning from a short 429 with both quota windows healthy. Require another Claude account to complete an answer and discard the observation on conflicting evidence. The request itself does not wait for classification. A 529 never teaches an individual limit.

Keep serving at the reduced limit until a real request completes at the next depth. If no eligible route has room, the serving worker can admit one extra request per family, including a linked pin to its nominated account during recovery. Trials are due after 30–40 minutes, or after 15 clean minutes when completed answers have used the working depth. A refused extra request keeps the working limit and spaces retries at 1, 2, then 4 hours; this survives restart. The ordinary one-hour gate does not override recovery. `routing.limits.mode: "off"` retains the previous routing behavior.

### 2026-12-17 · #14 — Make Wi-Fi name access explicit

CoreWLAN can return access points with no names. A saved list alone cannot tell which are nearby. Distinguish unreadable names from a scan with no matches, ask for Location access only from the menu, and verify from Maxbar itself without joining. Never infer a saved name from an anonymous scan result.

### 2026-12-16 · #13 — Separate Wi-Fi loss from tunnel failures

A VPN can change the internet route without disconnecting Wi-Fi. Count failed probes only on a stable path, identify tethering from the physical router, and recheck before automatic joins. Match saved names against the full scan first: directed scans can return nothing even for a visible saved network. Keep preferences and network names local.

### 2026-12-12 · #12 — Keep Maxbar running after the notification permission reply

The arm64 build from #38 crashed twice on macOS 27.2.1 when the notification callback ran on a background queue. Swift checked the main actor inherited from the controller initializer. Mark the logging closure `@Sendable` so it can run on the system queue. Verify launch with notifications denied as well as the build and routing checks.

### 2026-12-12 · #11 — Linked Codex and saved Maxbar chats

A Mac with only linked Codex accounts retried local 429s. Removing the provider on Direct also stranded saved chats because Codex binds them to their original provider ID.
Maxbar now discovers one authenticated team link when no local grant is available. The Mac pins the loopback route to that link. The team worker scopes owners by caller and serves the request locally. A missing local account gives a configuration error.
An authenticated loopback worker can start with just a team link over HTTPS or a local tunnel. Previously both startup checks exited before the first link poll. In that mode only validated links start. Status polls refuse redirects to keep keys on their configured origin. Preserve these checks when integrating per-person routing in #37.
Direct restores the previous default and retains a native OpenAI login alias for saved Maxbar chats. A removed owner returns 409 so the client stops retrying. Restart the client to reload provider settings. See `tools/maxbar/README.md` for upgrade and recovery.

### 2026-11-27 · `mergeDelta` reads the caller's clock, so its test passes on any date

**Context:** upstream's test `post-handoff usage merges into the new worker…`
(`test/account-cache.test.js`) uses a fixed date, 2026-11-20 12:30Z, but
`CapacityLedger.mergeDelta` restored its payload on the REAL clock. Saved history
older than its retention window is dropped on restore, so from 2026-11-27 12:31Z
(seven days after the fixed date) the merge kept 4 reads instead of 19 and the test
failed: on the merged tree and on pure upstream 1074c0a alike (files byte-identical
to upstream). It passed in three full runs earlier the same day, all before 12:31Z.
**Decision:** `mergeDelta(base, before, after, { now })` takes the clock the payloads
were written with and passes it to `fromSerialized`; the test passes its fixed clock.
The default stays the real clock, and the one production caller of `fromSerialized`
(`account-manager.js`, at boot) is unchanged, so live behaviour is identical:
`mergeDelta` itself has no production caller.
**Consequences:** both files that call `mergeDelta` pass with the real clock moved
to 2026-11-27, 2026-12-27 and 2027-11-27. The next upstream merge should carry this
upstream or take upstream's own fix if it arrives first.

### 2026-11-27 · The Mac app's Overview answers "what can I use now and what comes back"

**Context:** the Overview listed accounts and repeated the per-account charts, but
did not say which accounts can take traffic right now, how much an account really
has left when its 5-hour window resets, or how each person's requests compare.
**Decision:** four additions to the native app, all read-only (the backend owns
everything, as before):
- **Coming back** (a toggle, on by default): accounts that are maxed, sorted by when
  they return, with a state word instead of a chart — Plenty left, Partial or Last
  block. The state is computed from what the account can actually spend after the
  reset: with both window sizes measured it is the smaller of one 5-hour block and
  the week's remaining tokens, so an account at 80% of its week shows "Last block"
  when its 5-hour window resets, not a full block. With no sizes it falls back to
  weekly-usage bands. Sizes are the pool's estimates, so the figures are labelled
  approximate.
- **Cards**: Active accounts (enabled and not maxed, cooling down, needing a login
  or in error, with the reason for the rest), tokens left this week across the
  active ones, accounts back within 24 hours with their token estimate, your
  in-flight requests against the team's, queued, failed requests, your tokens-per-
  request rank, cache hit, routing.
- **Response times**: typical and slow wait for first byte (median and 95th
  percentile of this pool's own timed requests, last 15 minutes) and requests per
  minute (finished local message requests, including errors, over the full 15
  minutes). First byte is when a response starts, not when it finishes. A missing
  measurement shows a dash, never zero; a genuine zero shows "0 ms".
- **People**: one sortable table per pool — Person, Requests, Tokens, Tokens per
  request (24 hours, 7 days, 30 days). Tokens per request is the average size of a
  request; a lower number is a smaller request, not by itself better work.
**Consequences:** `scripts/test-macos.sh` runs the Swift Testing suites on a Mac
with only the Command Line Tools (it names the testing plugin, which Swift 6.4
resolves at random there); the three XCTest files are compiled only where XCTest
exists. 39 tests pass. The dashboard cards were checked against the live backend
on 2026-11-27 (screenshot and backend read at the same moment agreed).

### 2026-11-27 · Merge Maxpool v1.24.127 into alPool

**Context:** the six-hour sync job could not merge upstream 8a90799 (v1.24.126)
automatically (13 conflicting files), so alPool stayed on v1.24.112. Upstream then
added three commits (5113343: a spent reset puts a parked account back in service),
which merge cleanly on top; 1074c0a is the v1.24.127 version bump (one line conflicts
in package.json: the fork keeps its own package name). The first merge was done by
hand and then held: its validation failed five tests.
**Decision:** merge upstream/main through 1074c0a with the fork's identity and
fork-only features on top (`alpool` package identity, `[alPool]` branding, the
native app's control service, the activity feed, upstream sync, update controls).
Findings from validation, all fixed in the merge:
- **Settings saves rebuilt the whole account list from memory.** Any change made
  from a client (routing, preferred account, updates, enable/disable, cap, rename,
  delete) wrote back the accounts the pool had loaded at start, so a renewed login,
  a cap set by hand, or an account enrolled moments earlier was silently reverted.
  Upstream had already moved to targeted writes for the terminal; the fork's native
  control service had not. Both clients now share one settings writer that changes
  only the setting in question and only the named fields of one account. Pinned by
  `test/control-settings-preserve-disk.test.js` (a real worker; it fails on the old
  writer) and by upstream's `TUI account writes preserve a disk-only enrollment`.
- **Two restart tests looked for the upstream name.** The fork's terminal says
  "alPool" where upstream says "Maxpool": the banner wait and the quit prompt
  accept either name (the v1.24.117 successor used by one test is real upstream
  source and prints "Maxpool").
- **Three restart-race cases cannot pass on this Mac**, on pure upstream too:
  three runs out of three on 2026-11-27 failed identically on upstream 8a90799 and
  on the merged tree. Skipped here by default with that reason, same as (c) in
  `tui-terminal-pty`; `ALPOOL_RUN_PTY_RACES=1` runs them. Not a fork defect and
  not fixed here.
**Consequences:** `npm test` and `npm run lint` pass on the merged tree
(2026-11-27, at 1074c0a merged: 2,756 tests, 2,707 passed, 0 failed, 49 skipped;
no file needed the suite's one retry). The native app was not changed by this merge, but it is
rebuilt against it. Next merge: diff `src/index.js` around
`persistLiveConfig` first; upstream and the fork both edit the settings writer.

### 2026-12-02 · A throttle on a full week reads "exhausted"; exhausted is gray, reauth is red

Owner saw `throttled 23h` on an account whose weekly bar read 100% with 5d11h to refill. The 23h was the pool's own cool-down after Anthropic's weekly refusal (retry-after is capped at a day), and the status column's weekly check only relabelled rows that were otherwise `active`. Now a `throttled` row whose weekly window is full reads `exhausted` (a full 5h window reads `5h full`); a throttle with weekly room still shows its countdown. Colours follow who must act: `exhausted` (status column, the `Wk exhausted` tag, the web page's "Exhausted this week") is gray because it is a wait, and `reauth` / the `needs login` tag are red because only the user can fix them. `maxpool status` prints `exhausted` for the same case. Display only; routing is unchanged. Covered by `test/tui-exhausted-label.test.js` (fails on the previous code for every changed case). Branch: fix/exhausted-label-gray.

### 2026-11-30 · A missed health check never aborts a request the cloud is serving

Owner-approved contract: a missed health check stops new requests going that way, but does not abort requests the cloud is already serving; hold and retry instead of showing an error. The incident log showed 601 DOWN verdicts in 18.7 hours (back UP after a median 24 s), 20,935 aborted requests and 2,962 soak refusals. A first design (a 90 s timer before the probe cuts everything) is superseded and removed: the probe no longer aborts any request. DOWN still takes the link's rows out of routing for new requests. A request ends only by its own result, its own first-byte or idle timer, its client leaving, or its request deadline. A request whose own connection fails is held and retried as before, never replayed after output reached the client.

Network holds are bounded three independent ways: held time summed over the request's holds (120 s streaming, 45 s non-streaming; time on the wire is not charged, which fixes the once-stamped deadline that refused a second hold after 250 s), the number of holds (10, `MAXPOOL_NETWORK_MAX_HOLDS`, so zero-length holds cannot repeat until the client dies), and the request's lifetime against the client's absolute limit (25 min streaming ceiling, or the client's own deadline) less a 30 s reserve (`MAXPOOL_NETWORK_LIFETIME_RESERVE_MS`) so an honest error still reaches the client. The event log keeps 20 MiB x 10 files (`MAXPOOL_LOG_MAX_BYTES`, `MAXPOOL_LOG_GENERATIONS`); zero, negative or non-numeric values use the defaults. Branch: `fix/link-down-grace`; not released.

### 2026-11-28 · Dashboards list accounts by shown provider, then shown name

Owner asked for every account list on the laptop and cloud dashboards to read alphabetically: by the provider the row shows, then by the account name it shows, ignoring case. The terminal table and Capacity page (one shared `_displayOrder`) and both lists on the web page (this Mac, and each pool's cloud cards) now sort that way. Local rows still come before cloud rows (2026-10-29 ruling), and the sort runs inside each group. This supersedes "OAuth first, providers last" and the first-seen provider-family order (2026-08-17). On the web page, needs-login-first and switched-off-last no longer lead; they only break a tie between two cards with the same provider and name, and a card that needs login still turns red and is counted in the header.

Display only: `_displayOrder` returns original indices from a sorted copy, so `am.accounts`, `account.index`, routing, selection and every action keep addressing the same row. The sort keys are things the user can see (a cloud row's shown name, not its internal `(link) ☁` suffix), and ties keep array order, so re-logging in does not reshuffle the list. Covered by `test/display-sort.test.js`, which exercises the real terminal render, the real selection keys and the real web page script against synthetic accounts, and by ten mutants of the sort keys that it kills. Branch: feat/display-sort-by-provider.

### 2026-11-28 · Automatic resets: 100% or last resort; one expiry rule for every provider

- `planExpiringReset` applies to spendable weekly resets across GLM, Claude and Codex. In the final 24 hours it directs more new work to the holder without discounting its session usage or concurrency limit. In the last 30 minutes it can spend a reset from 30% measured use, unless the free refill comes first. Claude grants requiring a limit and model-only grants never spend early.
- Otherwise spend at measured 100% or a confirmed weekly refusal. A full session does not turn a partial week into a weekly refusal. For z.ai, monthly-only and unspecified code 1310 responses do not spend; the combined weekly/monthly wording needs the provider timestamp to match the account's fresh, nearly full weekly window. A five-hour card clears only its own full window. Failed eligible spends in the final half hour retry after five minutes, subject to the provider's cooldown.
- At the weekly wall the GLM hold needs two compatible spare accounts and a refill less than a day away before the card ends. Claude and Codex retain their existing R8 hold: roomy peers per held account, a usable listing, and a grant that survives the refill by a day. Refusals expire on refill, spend or a successful request started after the refusal; an unstamped window has only a probe-fresh grace period.
- The terminal and web accounts screens show the latest outcome per window, including linked accounts. Refusal-driven spends show the measured percentage separately. Mark expiry unused only when the provider confirms an unused row at expiry; disappearance alone is unknown. The account cache retains inventories and outcomes across restart. Status exports strip outcome IDs. No Slack alert.

### 2026-11-26 · Status line knows the real model for turns served through a linked pool

A pool that serves a turn on a GLM, Kimi or Codex row now names the provider and the model it sent upstream in two response headers, `x-maxpool-served-provider` and `x-maxpool-served-model`. The client-visible model echo is still normalized to the requested Claude name. A pool that only relays the turn over a pool link reads those headers, takes the reply id from the relayed bytes (`message_start` for a stream, the head of a JSON body otherwise), and records the route, so `GET /maxpool/last-route` answers for link-served replies too. Before this, every link-served GLM turn answered 404 and Claude Code's status line fell back to the requested Claude name ("Opus 5.5"). A relaying pool talking to an older serving pool gets no model header and records nothing, the old behaviour. When the serving pool's keep-alive already committed the headers (a slow provider first byte past the stream-forward grace, about 1 in 10 live GLM turns on 2026-11-26), it carries the same two values in one keep-alive-shaped `ping` event (`maxpool_served: {provider, model}`) written before the first real byte; clients ignore pings, and the relaying pool reads it. Covered by `test/last-route-via-pool-link.test.js` (real laptop pool → real linked pool → z.ai stub; a local-row control).

### 2026-11-21 · Release is verified by CI, not by a local test run

`scripts/release.sh` no longer runs the test suite or lint on the releasing machine. It refuses unless the checked-out branch IS main (a detached HEAD or a side branch at main's tip would let `npm version` bump and push that branch with its `v*` tag, publishing a version that is not on main and wedging main's next release on the tag). It then fetches the remote and refuses unless local HEAD EQUALS remote main (a commit already pushed to main: `ci.yml` only runs on pushes to main and `v*` tags, so an unpushed or ahead commit can never have a CI run that counts and is refused at once as AHEAD), which prevents the stale-copy release that published v1.24.120 without PR 14. It then requires the GitHub CI push run (`ci.yml`, jobs `test` and `ci-gate`) to have concluded success for the exact HEAD commit ON `main` (the run's head branch must be main, so a side branch at main's tip cannot lend its CI result; the base branch is fixed to `main`, no env override), waiting up to `RELEASE_CI_CEILING` seconds (default 1800) and refusing when the run failed or never appeared; `gh` must be installed and logged in (the auth check is scoped to the ACTIVE account, so a stale second login cannot block a release), every short `gh` call runs under `timeout` when available (`RELEASE_GH_TIMEOUT`, default 60s) while the post-push wait for the Publish workflow has its own ceiling (`RELEASE_WATCH_TIMEOUT`, default 1800s), and any `gh` error stops the release immediately with its own message. The CI proof is for the commit BEFORE the bump — the bump adds only `package.json` and `CHANGELOG.md`, no runtime code — and ci.yml runs again on the pushed tag itself. The sync check is repeated right before the version bump (main can move during the CI wait) and the push is `--atomic`; a failed bump prints the exact undo commands (delete only the tags this attempt created — the `v*` list is snapshotted before the bump — and reset to the pre-bump commit), and a failed or killed push first tells the operator to check `git ls-remote --tags` (a tag already on the remote means the release happened: do not undo) so the operator never pushes an untested bump to main. The new version is read from `package.json` after the bump, not captured from npm's stdout. The GitHub repo used for the CI proof is derived from the release remote's push URL (a github.com URL only — other hosts and unparseable URLs are refused; `MAXPOOL_GH_REPO` may only confirm it). Lint stays in CI only. The checks live in `scripts/release-guards.sh`; `scripts/tests/release-guards.test.sh` covers them with a stubbed `gh` that feeds raw JSON through the real `jq`, plus throwaway git repos, and runs in the CI `test` job. A manual tag push or `publish.yml` dispatch skips these checks, as before. Every other release stage is unchanged.

### 2026-11-21 · Headroom headline: are the accounts keeping up right now

The overview shows a Headroom line under Moves, and Activity analytics → Routing opens with "Headroom now". Both read the router's own hold of requests (the existing wait start/end around the queue and the sticky-busy wait), never upstream latency, from a 15-minute in-memory ring of origin-only requests. A forwarded hop is not a second arrival and never counts as pending; retries accrue to one request. Native Codex has no queue and refuses at once, so its pressure shows as refusals. Counts are requests, not sessions.

State is Keeping up, Getting tight or Short of accounts. Tight: 2% or more of requests waited over 250 ms, any refusal, a request held 5s or more, or the p95 of waited requests over 5s. Short: 10% or more waited over 250 ms, 5% or more refused, or a request held 30s or more. Shares and the p95 only count with at least 20 requests in the window and at least 3 waits over 250 ms, so one trivial wait cannot decide the headline; below that only a held request or a refusal escalates (a hold of 5s or more or any refusal is tight, 30s or more is short) and everything else reads "little traffic". A hold is timed from the request's first wait, through the retry gaps of the sticky-busy loop; a request served for more than 10s and held again is a new hold. The window is whole minutes and keeps the minute holding its cutoff, so figures can be up to a minute older than the 15-minute label; after a restart or a gap in observation (sleep, outage) the window starts empty and the label shows how much has actually been watched. "Refused after waiting" counts requests that waited and then ended in a capacity refusal, whatever the cause. Measured healthy load (20 hours, 46,281 requests): 0.1% waited, at most 0.8% in any hour, 99.97% within five seconds. The bands are provisional until a saturated sample exists. No extra upstream probes or routing changes; no session identifiers leave the worker. A linked worker reports its own state in the same `routingAnalytics.recent` field, coerced to numbers and known states when read; the headline shows the worst fresh one, its age when over a minute, and how many workers report no headroom.

### 2026-11-21 · Maxbar excluded Wi-Fi networks

Maxbar chose backup Wi-Fi from every remembered network in range, skipping only a temporary cooldown, so a car network that joins without internet could be retried. It now has a saved exclusion list (menu, manual add for a network not in range) that filters every automatic or backup pick, re-checked just before joining. An exclusion never disconnects the Mac by itself, but outage handling can still move it off a dead network; with only excluded networks in range Maxbar falls through to the phone hotspot (Auto-join on, outage persists, Stay awake on, hotspot name set). It does not touch macOS's own auto-join, so macOS can rejoin an excluded network on its own, including after Maxbar's own Wi-Fi off/on cycles; turning off Auto-Join for that network in System Settings is the way to stop it. The list is capped at 256 and a damaged saved entry is skipped and logged, never emptying the rest. CI on a macOS runner runs the unit checks and an ad-hoc-signed build; the selection has not yet been tried against a real car network or a real radio.

### 2026-11-20 · Reduce repeated analytics work

The routing status reader asks for hourly data only when building its seven-day daily series. The complete hourly timeline remains available to other snapshot readers. Native Codex resolves the turn metadata once per request. A completion reuses the same wait bin and token counts for the worker and account, and a releasing worker retains one baseline for all three accounting stores.

### 2026-11-20 · Quota attribution after a worker handoff

Late coverage can establish that an unused window had no observed demand. A late request from a retiring worker can retract that conclusion. MaxPool saves corrections with the quota cycle so they survive the shorter demand-history retention. The terminal and status report share one demand summary across accounts. A malformed handoff stays on disk under its original ID and is retried when the file changes. Transient failures continue to retry.

### 2026-11-20 · Measure routing outcomes at ingress and quota expiry at the holder

Activity analytics opens routing with `v` then `r`. It reports terminal inference outcomes and router-controlled wait. Native and translated requests share the five-second queue budget. A forwarded hop is visible to the receiving account without adding another external arrival. Each worker reports its own observations and coverage through the versioned `routingAnalytics` field of the existing status response. The terminal can select an individual worker.

Unused quota is a conservative estimate from peak observed utilization in each natural window. It requires a fresh paired vendor reading near the reset, including on idle accounts. Confirmed session-only z.ai plans use their five-hour window. The distinction between no observed demand, eligible demand served elsewhere and incomplete evidence matters when sizing subscriptions. Historical service or end-of-window readings cannot be reconstructed from cache totals. The six-request default protects forwarded requests that bypass ordinary admission. New-placement measurement keeps established conversations and cache ownership intact.

During a rolling upgrade a legacy worker's unexpired five-hour reading continues to protect the account until an authoritative usage probe identifies its scope or the window expires. A request's explicit active meter determines which named quota can supply its retry time. Exhaustion on another model cannot lengthen that wait.

### 2026-11-20 · Import historical cache data once per worker

The first migration imports the old name-based hours into the accounts known at the time. An unmatched or ambiguous name is omitted from historical attribution, even if a matching name appears later, because later reuse cannot establish who served the old requests. Later identity and provider changes use owner-keyed observations. Imported hours from 1.24.116 have no source aliases or request IDs. Their affected windows carry an estimate warning. The original counters are preserved.

### 2026-11-20 · Account analytics and private subscription terms

Cache percentages divide cache-read tokens by all input tokens, including cache writes. Accounts shows the last three hours. Activity analytics provides one hour, one day, one week and all measured history. Each worker counts the requests it served locally. A linked viewer uses the serving worker’s summaries. Codex reports cached tokens as part of input and the two request adapters normalize that once.

Price, billing period and next renewal come from the operator’s private registry or a supported provider reading. A linked worker shares usage measurements. Commercial terms stay with the operator who has their source. Missing records are displayed as unknown. Subscription prices are distinct from metered usage and invoice charges.

### 2026-11-19 · Local terminal request cap

The local proxy checks the full terminal UUID and resolved caller before admitting a message. Operators can arm an existing terminal for a bounded task. Each incoming client attempt consumes one slot even when its eventual request fails. Slots persist across worker restarts. Cloud retries inside that request, generated tokens, and subscription quota use require separate measurement.

### 2026-11-19 · Account configuration writes

Claude browser login matches only Claude OAuth accounts. Another provider can keep the requested name and grant while the new Claude account gets a distinct label. Local CLI enrollment updates the latest locked config, and terminal account actions apply the selected row and fields so concurrent enrollment, credential rotation, and deletion survive.

### 2026-11-19 · Cache dashboard at terminal width

Show a named pair of 15-minute and 24-hour cache hit rates for Claude, GLM, and Codex when provisioned. A dash marks an idle or unmeasured window. Routing details show per-provider misses on their own line, and `maxpool status` keeps the existing quota-burn wording.

### 2026-11-24 · Codex sessions use the shared provider fallback by default

Every Codex account reached its weekly limit, and 187 Claude Code conversations that had started on Codex received "try again in about 5d" while Claude accounts had room. Codex was the only provider whose sessions were pinned by default (decision #10 below gave no reason beyond the default). Codex now defaults to `cross-provider`, like Claude, GLM and Kimi; the existing transcript-compatibility checks and `crossProviderFallbackPolicy` apply unchanged. `scheduler.providers.codex.sessionRouting: "same-provider"` (Routing menu **o**) restores the pin.

### 2026-11-19 · Codex prompt cache from Claude Code

The Codex Messages adapter sends stable Claude Code system text as the first developer input and drops the per-request Anthropic billing header. The native transport gives OpenAI matching prompt and session cache keys scoped to the authenticated caller, Claude Code thread and agent, serving account and resolved model. The dashboard continues to measure upstream cache-read tokens over total input tokens.

### 2026-11-19 · Desktop Claude Pool opt-in

Maxbar writes the Claude desktop Pool selection alongside its proxy settings. The loopback gate uses it to default unprofiled requests to `all`. Direct removes the opt-in. Explicit client and operator profiles keep precedence, and other gates retain the Claude default.

### 2026-11-19 · Provider cache and move summaries

The terminal displays separate Cache and Moves lines. Cache pairs each provider's 15-minute and 24-hour hit rates, including Codex. The 24-hour readings survive a restart. Routing and `maxpool status` show per-provider miss tokens. Move totals include Codex and preserve held-session release reasons from linked accounts.

### 2026-11-19 · Native Codex clients in Maxbar

The independent Codex routing switch uses the client's version-checked configuration service and a loopback Responses endpoint. The Mac's owner key authenticates the client. The scheduler selects a locally owned native account and binds subsequent requests to that identity for provider-owned state. Desktop and CLI share the model catalog, compaction and standalone search routes. Claude Code continues to use its Messages route.

### 2026-11-19 · Codex reset inventory

OpenAI reports separate counts for unused and currently applicable credits. Accounts shows the balance of unused credits, following the Codex CLI. Reset details lists unspent, unexpired credits supported by the plan. The optional usage-summary applicability count can stay zero as usage rises. At the weekly policy threshold, check the individual credit and use OpenAI’s redemption verdict. A decline leaves the credit banked. Free-credit policy and local opt-in are independent of this display.

### 2026-11-19 · Codex account display

Use the signed-in email as the default local account name. Reserve the Fable quota column for Anthropic rows. The dashboard summarizes cache hits by provider, with detailed counters available in Routing and `maxpool status`.

### 2026-11-19 · #10 — Native Codex provider behind Claude Code

**Context.** The first pilot used the app-scoped ChatGPT plan grant. Native
Codex login also exposes live quota, reset inventory, and model entitlements.

**Decision.** Reuse the TeamClaude native quota and reset interfaces and the
tested CLIProxyAPI Responses wire behavior in MaxPool's provider adapter.
The first serving provider of each Claude Code session controls its existing
provider-stickiness option. Codex stays pinned by default, with account
rotation and class-aware model selection within that family.

**Consequences.** Native Codex and the pilot's original grant have separate
credential/transport paths. Codex free reset automation is independently
opt-in. Stage on a separate port and verify before changing the normal local
package or enrolling a local account.

### 2026-11-19 · #9 — ChatGPT plan usage behind Claude Code

**Context.** Quota exhaustion needs a new provider on the existing `cc` path,
including cloud account onboarding and Remote Control sessions.

**Decision.** Add Sign in with ChatGPT to MaxPool and stream OpenAI Responses
as Claude Messages. Use the existing linked-pool account handoff. Set the
default session policy for ChatGPT to same provider, configurable per provider
or pool-wide. Preserve the client-owned tool loop and the original transcript.

**Consequences.** ChatGPT accounts can serve `cc all` traffic and rotate among
eligible accounts. Verification needs both the Claude Code tool round trip
and a real ChatGPT plan authorization before enabling it on the live pool.
### 2026-11-16 · #31 — The app tolerates `quota: null` on pool-benched rows

**Context:** Minutes after the fork's first unattended self-update to
v1.24.98, the native app showed "Backend unavailable — the data couldn't be
read because it is missing" while the backend was healthy (pid up, port
answering, 1.24.98 serving). Upstream fd94c72 (in the 1.24.97 batch) makes
`getStatus()` report `quota: null` for a local row benched by its cloud twin
— all four of Ahmed's GLM rows, since the team pool carries them. The app's
`AccountStatus.quota` was non-optional, so one null row failed the whole
snapshot decode and the app read the backend as absent.
**Decision:** `quota` is `QuotaInfo?`; every reader (Overview hide-maxed
filter, quota rows, capacity empty-state, weekly estimate, quota
notifications) treats nil as "served by the cloud copy" — the quota rows say
exactly that. A decode test pins a benched row with `quota: null`.
**Consequences:** Reproduced with a Swift probe decoding the live `/maxpool/
control` JSON (`NULL VALUE at accounts[0].quota` → `DECODE OK`). The sync
agent's `npm test` gate covers the backend only — an app-affecting upstream
change still needs a rebuild; a `swift test` lane in the agent is the open
follow-up.

### 2026-11-16 · #30 — Merge Maxpool v1.24.97 (30 releases) into alPool

**Context:** Max's 2026-11-16 fleet call (hw-team-sync thread) asked every local
pool to reach 1.24.97. alPool sat on 1.24.67 — 201 commits behind — because the
six-hour upstream-sync LaunchAgent had never been installed (installed same day,
see #28's consequence). The agent's first run correctly refused the 36-hunk
conflict set; this merge crosses the gap by hand.
**Decision:** Merge upstream/main (b371429, v1.24.97) wholesale. Resolution
rules: upstream's machinery wins (terminal hand-off, non-blocking TTY,
`settleRolledBackReload`, `fallBack`, `printFatal`, login routing via
`_routeLogin`, no-plan quota label, `logFailedAttempt` instrumentation,
capacity identity/grouping machinery); the fork's identity and fork-only
features stay on top (`[alPool]` branding, alpool package identity with their
version, `controlService` in the TUI, `subscribeEventLog` + event-level tags,
`quotaProbeEnabled` config gate, `capacitySnapshot`/`capacityTank` for the
native app, the T9 capacity test, the 2026-11-06 self-update-status feature —
re-wired onto upstream's `runUpdateCheck`). Adapted tests:
`tui-service-mode` expects "Stop alPool?" (fork wording); the route-switch
rc-gate test uses the fork's `gateTest` fixture guard (upstream renamed it
`gateDescribe`).
**Consequences:** `tui-terminal-pty` test (c) "self-update hand-off" fails on
THIS Mac even on pure upstream/main (baseline worktree suite run 2026-11-16 —
only (c) and a 250ms timing doc-test fail there), so it is skipped by default
with a reason; `ALPOOL_RUN_PTY_C=1` opts back in. Same for the
`reload-terminal-round2` "probe" tripwire (this pty never holds a pending
raw-mode switch; fails on pure upstream here too) — `ALPOOL_RUN_PTY_PROBE=1`. Same family as the
pre-existing Swift XCTest gap (#26). Additional adaptations beyond the merge
itself: the oauth-across-reload test's server-ready regex watches the fork
banner (`alPool Proxy`), upstream's attempt-log/server-listen/cache-affinity expectations
extended to accept the fork's `[alPool]` prefix on dual-origin lines (log
captures and `startsWith` finds), the listen-error block keeps the fork
wording plus a "Dashboard:" line, raw accountUuid comparisons in
control-service/persistLiveConfig replaced with `sameAccountIdentity` (upstream
hygiene rule), and `brew install tmux` satisfied the new pool-service tests.
The six-hour sync agent keeps the fork current from here; with (c) skipped its
`npm test` gate reflects a fully green baseline.

### 2026-11-13 · release B red-team round 1 — first-byte floor vs client patience, mixed-version 504

- **Deadline present ⇒ the first-byte wait is min(remaining, hop cap), not the 120s floor.** The floor still applies to
  requests with no patience header. Before: a >120s non-streaming answer on the cloud timed out at the floor, came back as
  a bare 503 and the Mac booked a failure on the cloud row (F3). A pool-deadline request that times out with no route
  left now answers the request-scoped 504 (Mac books it neutral).
- **A request forwarded by another pool (hop header) without the pool deadline header is an OLD Mac: no deadline at all.**
  It forwards the client's X-Stainless-Timeout; answering a deadline 504 made it book a failed request (F1). Direct
  clients with X-Stainless-Timeout still get the 504 (T2).
- **Every re-send site shares one guard** (`resendAllowed`: client gone + 60s minimum-move); moves also check a route (F5).
- Nits: body read goes through an owned reader so a cancel really closes the socket (F4); the B11 exit line goes to the
  event log only (F6); the `ns` tag is POST /v1/messages only (F9).
- Release evidence for the two-pool tests needs an explicit gated run (`MAXPOOL_TWO_POOL_TESTS=1`, `MAXPOOL_OLD_MAC_DIR`).

### 2026-11-10 · reset machinery — scope from `clears`, cap lift (D2), reactive claim

**Context:** resets were invisible on cloud rows (the export omitted `eligible`),
the count flickered on transient listing failures (null-on-error), every measured
grant was model-scoped (`seven_day_overage_included` = Fable) while the claim gate
required a literal `seven_day` (so NO grant could ever be claimed), and capped
accounts could never reach their claim wall. Task:
`mokka-workspace/work/tooling/1-discovery/bug-2026-11-10-maxpool-reset-machinery-all-accounts/`.

**Decisions (owner D1-D4 + pre-mortem amendments):**
- Scope is Anthropic's own `clears` field via one shared `appliesTo()`
  (`seven_day`=general, `five_hour`=session, `seven_day_overage_included`=fable);
  missing `clears` → `[]` = unknown: shown, never claimed, never lifts. Missing
  `usable_now` → false (fail closed).
- Claude claims read their OWN wall `CLAUDE_WALL_WEEKLY=0.99`; z.ai's
  `POLICY.wallWeekly` stays 0.90 (shared constant would move GLM redeems).
- The claim decision runs AFTER this sweep's usage probe (freshness: lastProbeOkAt
  ≤5 min, unified7dReset future, lastProbeOkAt > lastClaimAt) and picks the grant
  by scope, never by the server's nextGrantId order.
- Cap lift (D2): a held full-refill reset (seven_day grant or z.ai weekly card)
  suspends the cap on BOTH windows + the provider max(ses,wk) cap, remaps
  soft/reserve/critical → normal below the wall, and ends on claim / grant-gone /
  10-min listing-failure grace expiry. Give-back grants lift only to cap + the
  MEASURED unified7d drop (never a full lift on an unmeasured one).
- capLift is computed ONLY by the holder pool and exported; mirrors honour it.
- Reactive claim: a weekly-class 429 (7d header ≥ wall) claims on the serving
  lease's local account at once; a scoped 429 only with a probe-MEASURED bucket;
  stored listing allowed stale ≤6h; current token only (a 401 defers to the sweep);
  one claim lock per account shared with the prober; failure backoff 15m/30m/1h
  cap 6h per (account, grantId).
- Grants listed ≤1 per 5 min per account (the call shares the rate-limited
  /api/oauth/usage endpoint); two calls kept (distinct header sets, no merge).
- TUI Rst column: fixed grammar at width 6 (`n~Xd` general, `nF~Xd` scoped,
  `g+sF` mixed, `n?` unknown, gray+`?` not-fresh); count = SUM of resetsLeft +
  live cards; expiry checked live in the render.
- ttfb = the serving attempt's upstream wait (its fetch resolve minus its own
  forward start), stamped only on a successful fetch; the queue heartbeat never
  stamps it.

**Review round (judge @2c4da59, same day):** one claim per wall is ordered by the
probe's SEND time (a probe sent before a claim cannot license another); a
successful claim spends the reset in the stored listing at once; the reactive
claim runs off the request (fire-and-forget, 10s abort) and a 401 defers to the
sweep without backoff; no lift within 24h of the limit's free refill unless the
reset itself dies first (D4); mirrors read the
holder's exported lift ceiling; the skip log prints the policy's own reason;
claim state (cached org, backoff) is per login and cleared on re-login/removal;
the give-back OR rule also holds for stored (normalized) grants. Timing constants
live in one leaf module, `src/reset-timing.js`.

**Consequences:** every row (cloud included) shows its resets with scope; capped
accounts spend their general resets; a 429 at the wall claims for the NEXT request
without slowing this one; z.ai schema drift reads as a failed listing, never a
silent 0.

### 2026-11-06 · #29 — Self-updater: a remote tip already contained in HEAD is "up to date"

**Context:** `checkGitForUpdate` flagged ANY revision difference as `hasUpdate`.
With local `main` ~60 unpushed commits ahead of `origin/main`, every 30-minute
check announced an "update" toward the OLDER origin revision; with a dirty tree
the pull refused ("linked checkout has uncommitted changes" — the 2026-11-06
log spam), and even clean it could never converge.
**Decision:** After `ls-remote`, run `git merge-base --is-ancestor <tip> HEAD`;
exit 0 (tip already in local history) → `hasUpdate: false`. Diverged history
still reports `hasUpdate`, so a real divergence still surfaces via the failing
pull. The 2026-11-06 push of 76 local commits to origin makes checks converge
to "up to date" for real.
**Consequences:** Unpushed local work no longer reads as a pending update.
`test/updater.test.js` fakes now route `ls-remote` vs `merge-base` separately.

### 2026-11-06 · #28 — Updates tab shows check outcomes, failure reasons, and timestamps

**Context:** The 30-minute self-updater reported only into the event log; the
native Updates tab showed Running/Fork-revision and a "MaxPool upstream" panel
fed by a file only the (uninstalled) six-hour sync agent writes. A failing
auto-update was therefore invisible in the app. Ahmed asked: see if an update
failed, why, and when the last update was done.
**Decision:** New `src/self-update-status.js` records every check outcome to
`~/.local/state/alpool/self-update.json` — state (checking → up-to-date /
update-available / failed), `checkedAt`, `updatedAt` when a fast-forward
actually landed (with `toRevision`), and sticky `lastFailedAt`/`lastError`
that survive later successes. `maybeCheckForUpdate` now returns `checkFailed`,
`error`+`phase` ('check'|'install'), and `updated` instead of burying them in
notify lines. The control snapshot exposes the record as `selfUpdate`; the
Updates tab renders Status, Last checked, Last updated, the active failure in
red, and the most recent past failure in gray. "Fork revision" renamed
"Latest on GitHub" to stop reading origin's tip as the fork's.
**Consequences:** One glance at Updates answers "did it fail, why, when did it
last update". Upstream merges gain a few small additive hunks in `updater.js`
and `index.js` — accepted for the visibility. Related finding the same day:
the six-hour upstream-sync LaunchAgent was never installed (see Current
focus); installing it is a separate decision for Ahmed.

### 2026-11-02 · #27 — Compact cards show identity + limits only

**Context:** Ahmed flagged that Overview's Compact mode still showed reset
cards and outside-usage lines — the only visible difference from Detailed was
the requests/tokens footer. Root cause: `AccountCard` rendered
`AccountInsights` unconditionally.
**Decision:** Compact = name, provider, location, status, and the two quota
rows — nothing else. `AccountInsights` (reset cards, outside-usage warnings,
cloud-handled note) and the requests/tokens footer render only in Detailed.
The Accounts page (which uses the card with default `.detailed`) is unchanged.
Also this session: a mock-backend demo window left open was mistaken for a
regression ("only 5 accounts", fake People "Alex"/"Sam") — demos get closed in
the same breath as the wrap-up, never left on screen.
**Consequences:** uncommitted in the working tree with #26; rebuilt to
dist/ and swapped into ~/Applications/alPool.app.

### 2026-11-02 · #26 — Overview page gains a "Hide maxed" filter

**Context:** Ahmed asked to hide accounts that have reached their 5-hour or
7-day limits on the native app's Overview page — with the team cloud pool
carrying his z.ai buckets, several rows sit at 100% and bury the usable ones.
**Decision:** `OverviewView` gets an `overviewHideMaxed` AppStorage toggle
(same pattern as the density picker). When on, accounts whose
`quota.sessionUsage` or `quota.weeklyUsage` fraction has reached 0.999 are
hidden; nil quota never hides an account. A caption discloses how many rows
are hidden ("N accounts hidden — 5-hour or weekly limit reached"), so the
shorter list is never mistaken for the whole pool. The Accounts metric card
still counts all enabled accounts. Uncommitted in the working tree
(ContentView.swift); built to dist/alPool.app.
**Consequences:** `swift build` green with the 26.5 SDK pin; `npm run lint`
and `npm test` green. `swift test` (macos package) fails on this Mac under
BOTH 27.2 and 26.5 SDKs on `unable to resolve module dependency: 'XCTest'` —
proven pre-existing on a clean origin/main worktree (46bd61f), untouched by
this change. Local `main` is ahead of `origin/main` (unpushed merges) — noted,
not acted on.

### 2026-10-20 · #25 — "GLM Max" (ZAI_API_KEY) joins the pool under a Max-approved exception

**Context:** Ahmed asked for max@gomokka.com in his GLM list. That key is
`ZAI_API_KEY`, the shared automation key the maxpool registry reserves for
automation; CLAUDE.md also carries a precedence trap — a persistent config
entry with this token makes config model pins beat the `cc all` SSOT headers.
Max approved the exception in DM (2026-08-21 11:41 UTC, D07M3EHCBL1):
"ask claude to provision glm max@gomokka.com z.ai — for now, it should already
be in gcp".
**Decision:** Add provider "GLM Max" (secretName `ZAI_API_KEY`, enabled) with a
modelMap pinned to the mokka-workspace SSOT (`llm_config/models.yaml`
claude_code.glm as of 2026-10-20: opus/sonnet glm-5.3, haiku glm-5-turbo) so
config-beats-headers stays behavior-neutral. Backend restarted to load it.
**Consequences:** The pool balances personal traffic across 4 GLM accounts and
the shared automation key now absorbs some of it — burn is visible in Max's CI
if it gets heavy. Legacy TOKENS_LIMIT plan has no weekly limit (existing open
item), so the weekly guard will not restrain this account. The modelMap is a
pinned copy: when models.yaml rotates models, update this entry to match or the
CLAUDE.md trap goes live. Revert: delete the entry + restart (pre-change config
backup at ~/.config/maxpool.json.backup-20261020-195250).

### 2026-08-24 · #24 — MaxPool v1.10.2 capacity and repair updates are integrated

**Context:** The automatic upstream merge stopped at six overlapping hunks in
`package.json`, `account-manager.js`, and `index.js`. MaxPool added its capacity
ledger, executing-version reporting, drain-time state merge, and transcript
repair fixes where alPool already carried branding, live activity capture, and
native lifecycle integration. The new running-version test also imported Max's
checkout through an absolute `/Users/maxkrasnykh/...` path; another capacity test
failed the repository lint on an unused variable, and the live invariant utility
still defaulted to the retired `teamclaude.state.json` filename.
**Decision:** Merge the latest v1.10.2 release manually. Preserve alPool identity,
activity subscriptions, and log branding while accepting the upstream capacity,
boot-version, and safe drain-flush behavior. Make the running-version test import
the repository-relative account manager, remove the unused test variable, and
derive the invariant utility's default from the real configured state path.
**Consequences:** alPool receives v1.8.0 through v1.10.2 without dropping its
native IO features. Future source overlaps continue to fail closed, and the
portable test correction should be proposed upstream to prevent recurrence.

### 2026-08-24 · #23 — Backend LaunchAgent receives explicit GCP credentials

**Context:** Three enabled z.ai accounts remained `secret-unresolved` in the
native app even though their Secret Manager entries existed and were readable
from Ahmed's terminal. The backend LaunchAgent did not inherit the shell's
`CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE`; uncached secret lookups therefore used
interactive gcloud credentials and could not reauthenticate from a headless job.
**Decision:** At installation, detect the shell's explicit ADC override or the
standard per-user Application Default Credentials file and add that readable
path to the LaunchAgent environment. Keep the cache-first resolver unchanged and
never copy credentials into the plist or repository.
**Consequences:** GCP-backed provider secrets resolve after app-managed startup
and login without an interactive prompt. Machines without a readable ADC file
retain the existing cache/gcloud behavior, and the plist exposes only a local
file path under mode 0600.

### 2026-08-24 · #22 — Activity timestamps render in the Mac's timezone

**Context:** The native Activity page extracted the clock portion directly from
the backend's ISO timestamp, so UTC values appeared unchanged even when the Mac
used another timezone.
**Decision:** Keep backend event timestamps canonical and convert them only in the
SwiftUI presentation layer. Parse ISO timestamps with and without fractional
seconds, apply `TimeZone.current`, and preserve the existing 24-hour `HH:mm:ss`
row format.
**Consequences:** Activity history follows timezone changes on the local Mac
without changing backend events, API contracts, routing, or other clients.

### 2026-08-21 · #21 — Native quota notifications follow confirmed state transitions

**Context:** Quota safety and reset timing were visible in the native Overview,
but Ahmed had to keep watching the app to know when an account crossed a risky
usage level or became available after a reset.
**Decision:** Evaluate the existing two-second control snapshots in a deterministic
Swift core engine and deliver native macOS alerts from the SwiftUI IO client.
Notify enabled accounts once when either quota window crosses 60%, 85%, or 100%,
and notify a reset only when usage drops with an advanced/elapsed reset cycle.
Persist the last observations, suppress the initial snapshot, and expose separate
threshold/reset toggles plus permission status and a test action in a grouped
Notifications page.
**Consequences:** Alerts reuse the backend's normalized provider quota without
moving quota logic or credentials into the app. Missing windows and unlimited
weekly plans do not alert, relaunches do not replay warnings, and notifications
continue after the window closes but stop if the alPool app process is quit.

### 2026-08-20 · #20 — Known package branding conflicts are reconciled semantically

**Context:** MaxPool v1.7.1 changed the upstream package version in the same JSON
region where the personal fork carries its alPool name, command, scripts, and
repository metadata. Git therefore stopped every local upstream sync even though
the changes were compatible.
**Decision:** When `package.json` is the sole unresolved path, perform a guarded
three-way JSON merge after verifying the Git stages are MaxPool base, alPool fork,
and MaxPool upstream. Preserve changes made on only one side, combine compatible
object changes, and reject values changed differently on both sides. All other
conflicts continue to fail closed. Integrate the validated MaxPool v1.7.1 merge
while retaining alPool's identity.
**Consequences:** Routine upstream version bumps no longer require manual conflict
resolution, but genuine package or source conflicts cannot be silently accepted.
The merged result still must pass dependency installation, tests, and lint before
the personal `main` branch is pushed.

### 2026-08-20 · #19 — Density picker label is accessible but visually hidden

**Context:** The Compact/Detailed segmented picker rendered its “Account detail”
label in the Accounts header. Constrained by the toggle and safety legend, the
label wrapped into a malformed vertical column.
**Decision:** Apply SwiftUI's native `labelsHidden()` modifier to the segmented
picker, preserving its semantic label for accessibility while removing it from
the visual layout.
**Consequences:** The Accounts header contains only the intended title, density
control, and safety legend without sacrificing the picker's accessible name.

### 2026-08-19 · #18 — Overview distinguishes quota safety from live serving

**Context:** Uniform blue quota bars hid the difference between safe, caution,
and critical usage. Every healthy account also displayed “Active,” which looked
like every account was currently serving traffic, while detailed request/token
totals made the overview unnecessarily tall for routine monitoring.
**Decision:** Use solid traffic-light quota fills: green below 60%, amber from
60–84%, and red at 85% or higher. Suppress routine healthy “Active” on Overview,
but keep exceptional health states and use `inFlight` for a green card outline and
Serving badge. Add a persistent Compact/Detailed toggle; Compact hides only
request/token totals and both modes retain separate five-hour and weekly rows.
**Consequences:** Quota risk and live traffic are visually distinct. Overview can
be dense without losing reset windows, while Accounts management retains complete
status and controls.

### 2026-08-19 · #17 — Native Activity uses a shared redacted backend feed

**Context:** The TUI kept an in-memory list of in-flight and completed requests,
but the headless backend used by the native app had no equivalent state in its
control snapshot, so moving to the app removed real-time traffic visibility.
**Decision:** Maintain one bounded, redacted activity feed in the Node worker from
the existing request hooks and event-log observer. Expose active requests and the
latest 200 completed/backend events through the control snapshot for both IO
clients, without request bodies, credentials, or full session identifiers.
**Consequences:** The native Activity page reaches operational parity with the TUI
on its existing two-second polling cycle. Activity is intentionally process-local
and starts fresh whenever the backend worker restarts.

### 2026-08-19 · #16 — Upstream sync health is part of the control snapshot

**Context:** The native Updates page could compare the running checkout with the
personal fork, but an upstream MaxPool merge failure left `origin/main` unchanged
and therefore looked "up to date" unless Ahmed inspected the LaunchAgent log.
**Decision:** Persist a small, atomic upstream-sync status record containing the
installed and latest upstream versions, sync phase, timestamps, and a safe failure
summary. Expose it through the Node control snapshot and render it in the existing
SwiftUI Updates form.
**Consequences:** Merge and validation failures are visible without parsing or
exposing logs. The live backend remains on the last validated version, while the
app identifies both that installed version and the blocked upstream version.

### 2026-08-19 · #15 — Overview summarizes enabled accounts only

**Context:** The native Overview account list repeated disabled rows that cannot
serve traffic, making the operational summary noisier than the active pool.
**Decision:** Filter Overview cards to enabled accounts while keeping the Accounts
management page as the complete inventory.
**Consequences:** Overview reflects the currently usable pool; disabled accounts
remain visible and re-enableable under Accounts.

### 2026-08-19 · #14 — Native app and login-managed backend are active

**Context:** The native client and control API were tested in isolation, while the
live proxy still belonged to a terminal process. That process could not expose the
new control endpoint or survive login independently of its terminal.
**Decision:** Install the signed app in `/Applications` and complete the one-time
cutover to the guarded `com.ahmedlawal.alpool.backend` LaunchAgent after the tested
integration reached personal `main`. Use the authenticated control API—not an
operating-system signal—for future app-initiated restart and stop operations.
**Consequences:** alPool starts when Ahmed logs in, closing the app does not stop
traffic, and backend logs live at `~/Library/Logs/alPool/backend.log`. The primary
checkout stays clean on `main`, so git-source automatic updates can fast-forward
and reload it again.

### 2026-08-19 · #13 — Finder launches Node explicitly and the linked checkout stays on main

**Context:** Finder does not inherit the interactive shell's NVM path, so invoking
the linked `alpool` shebang through `/usr/bin/env node` failed even though the app
found the executable. Separately, the globally linked checkout remained on a
feature branch, causing the intentionally conservative git updater to reject every
automatic pull.
**Decision:** Resolve and invoke Node explicitly, preferring the binary beside the
discovered `alpool` executable and supporting `ALPOOL_NODE_EXECUTABLE` as an
override. Integrate feature work into personal `main` and keep the globally linked
primary checkout on that branch.
**Consequences:** The native app works when launched from Finder without shell
initialization. Automatic updates can fast-forward the clean linked checkout again;
development branches remain isolated in separate worktrees.

### 2026-08-18 · #12 — Native macOS app is an IO client, not a backend port

**Context:** The terminal dashboard makes alPool operationally opaque and ties its
controls to the terminal that launched the proxy. Ahmed wants a native macOS app
but does not want the routing, quota, credential, or update logic rewritten in
Swift.
**Decision:** Keep Node as the single backend and extract TUI-owned operations into
a shared control service. Expose authenticated loopback status and command
interfaces, then build a native SwiftUI client that renders state and sends typed
commands. Run the backend independently of the app; closing the app never stops
traffic. Keep the TUI as a fallback adapter over the same service.
**Consequences:** Backend behavior stays testable once and consistent across both
frontends. A one-time, separately controlled cutover will eventually replace the
terminal-owned process with a login agent. Development and validation happen in an
isolated worktree and do not touch the live listener on port 3456.

### 2026-08-17 · #11 — Upstream synchronization runs locally, not in GitHub Actions

**Context:** Decision #9 used a scheduled GitHub workflow to merge and validate
upstream. Ahmed prefers the synchronization authority to remain on his Mac and
explicitly requested a local Bash-like job instead.
**Decision:** Supersede the hosted-sync portion of #9. Install a per-user macOS
LaunchAgent that runs `scripts/sync-upstream.sh` at login and every six hours. The
script fetches both remotes, merges in a disposable detached worktree, runs the
full test suite and lint, and pushes `origin/main` only after validation succeeds.
The existing alPool updater remains responsible for fast-forwarding the clean live
checkout and seamlessly reloading it.
**Consequences:** GitHub CI no longer decides when upstream is imported. A failed
merge, test, lint, authentication, or non-fast-forward push leaves personal `main`
unchanged. The LaunchAgent requires this Mac to be awake and logged in; a missed
interval is recovered by `RunAtLoad` or the next six-hour run.

### 2026-08-17 · #10 — Personal fork is branded alPool without migrating credentials

**Context:** Installing the personal fork under the upstream `maxpool` command made
it unclear whether a terminal was running Ahmed's fork or the former global tool.
Renaming config, environment variables, or routing headers at the same time would
strand accounts and break existing Claude aliases.
**Decision:** Rename the product and logs to `alPool`, expose only the `alpool` CLI,
and rename the personal repository/checkout. Preserve `~/.config/maxpool.json`,
`MAXPOOL_*`, `x-maxpool-*`, and `/maxpool/status` as compatibility interfaces.
**Consequences:** `npm uninstall -g maxpool` can remove the former executable and
`npm link` installs the unambiguous `alpool` command. Existing credentials and
client integrations continue to work unchanged.

### 2026-08-17 · #9 — Personal-fork updates use a tested upstream sync plus checkout pulls

**Context:** npm auto-update always installs `maxpool@latest`, which would replace
Ahmed's personal quota-display changes with the upstream package. A separate npm
package would require new publishing credentials and release infrastructure. The
runtime symptom behind GLM rows stuck on "probing" was also concrete: Ahmed's
config still carries `quotaProbeSeconds: 0`, the original generated default, so
the otherwise-working z.ai monitor endpoint never runs.
**Decision:** Add a scheduled/manual GitHub workflow that merges upstream `main`,
runs tests and lint, and pushes only on success. Add a `git` update source that
checks a configured remote/ref and pulls it with `--ff-only` for linked checkout
installs; this personal fork defaults to that Git source, while upstream retains
its npm behavior. Treat a legacy zero probe
interval without `quotaProbeEnabled` as the old generated default and migrate it
to 60 seconds; `quotaProbeEnabled: false` is the unambiguous opt-out. Render
`quota off` when monitoring is intentionally disabled.
**Consequences:** The personal fork receives upstream work without borrowing the
upstream npm publishing identity, local modifications block rather than being
overwritten, and GLM 5-hour/weekly bars populate automatically for legacy users.
The personal checkout must be globally linked (`npm link`) for git-source updates.

### 2026-08-10 · #8 — Five named routing modes replace crossProviderFallbackPolicy

**Context:** `crossProviderFallbackPolicy: 'always'` read as "load balance across
everything" but only governed a session's FIRST request — after that, the session
was pinned to one account (per-ACCOUNT, not per-provider). ~30 sessions that started
on the same account hammered it forever while every other account idled. The pin
existed for signed-thinking-block safety, which was empirically disproven (2026-07-02,
cross-account replay returned 200) and provider-authored thinking blocks are now
auto-stripped (v1.5.64+).
**Decision:** Replace the single knob with five explicit modes. `balance` scores
every request across the whole pool. `prefer-*` modes bias toward a provider
family. `sticky` preserves the old behavior. Migration: `always`→`balance`,
`when-exhausted`→`prefer-claude`, `never`→`sticky`. TUI `f`/`m` cycles modes.
**Consequences:** The per-provider `claudeFallback` knob (`g`/`k` keys) is now
inert under every mode except `sticky`. The header only renders it under `sticky`.

### 2026-08-10 · #7 — Cache-first secret resolution

**Context:** Resolving 5 GCP secrets via `gcloud secrets versions access` in
parallel at boot caused 3 of 5 to hit the 45s timeout (gcloud invocations contend
on credential cache + network). Unresolved secrets left config providers in
`error: secret-unresolved` state, and the header-based runtime path created
duplicate `-fallback` rows beside them.
**Decision:** Read `~/.claude/.credentials-cache` (plaintext JSON, written by
`scripts/load-secrets.sh`, mode 0600, sanctioned) FIRST. Fall back to gcloud
sequentially only for names the cache lacks. Measured: 5/5 resolve in 17.5s
(4 from cache instantly, 1 gcloud miss) vs 2/5 before.
**Consequences:** No new attack surface (an attacker who can read the cache
already has everything). Cache staleness bounded: a rotated key 401s → provider
shows error → degrades gracefully. alPool restart picks up refreshed cache.

### 2026-08-10 · #6 — Seamless restart skips the pre-drain

**Context:** `r` → `y` paused admission immediately, then waited up to 10s for
in-flight requests to drain. With ~30 sessions running 30-60s requests, the drain
NEVER completed naturally — it always timed out, producing 10s of guaranteed 503s
across the fleet. The seamless baton path already drains in-flight requests
post-handoff (releaseBatonAndDrain, 60s+ cap), so the pre-drain was redundant.
**Decision:** `RestartController` now takes an `isSeamless()` predicate. When true,
the restart fires immediately — in-flight requests finish on the old worker after
the baton passes. Cold path still drains (socket closes, so in-flight would be
severed without it).
**Consequences:** `admissionPaused` is constructor-initialised false and never
persisted — a cold start always begins with admission open. The 503 message now
reads "finishing in-flight requests first" instead of "Retry immediately".

### 2026-08-07 · #5 — Multi-provider support (GLM/Kimi)

**Context:** alPool was Anthropic-only. Max wanted to add GLM (z.ai) and Kimi
(Moonshot) accounts to the pool so Claude Code sessions could spread across three
providers.
**Decision:** Provider accounts carry an API key (not OAuth). Keys stored in
`~/.config/teamclaude.json` as GCP secret names, resolved at boot. Provider quota
probed from each provider's own usage API. Providers participate in routing
according to the mode (see #8). Provider-authored thinking blocks are auto-stripped
before forwarding to Anthropic (rejected-block self-heal via revert-to-issuer).
**Consequences:** Provider keys are owner-scoped via GCP IAM. Adding a teammate's
key: `gcloud secrets create RESTRICTED_<USER>_MAXPOOL_ZAI` + IAM binding. Team
registry: `mokka-workspace/knowledge/technical/maxpool-api-key-registry.md`.

### 2026-07-23 · #4 — Project-context harness is committed in-repo

**Context:** alPool lives outside the mokka-workspace, so it inherits none of
that workspace's skills/rules/memory. Goal: a fresh Claude Code session should
pick up full project context + keep an evolving memory.
**Decision:** Ship the harness as committed files in *this* repo — `CLAUDE.md`
(always-loaded facts/invariants), `docs/CONTEXT.md` (this living log), a
`.claude/` SessionStart hook that injects the memory head at session open, and a
project-agnostic `/maxpool-builder` skill. Reading is guaranteed by a CLAUDE.md
imperative + the hook (not a skill that only loads when invoked); writing is
event-driven (append on each decision/change, not an end-of-session ritual).
**Consequences:** Everything travels with the clone. The skill body is generic,
so reusing this pattern on another repo is copy-the-folder + drop a seed
`CLAUDE.md`/`CONTEXT.md`, not a rewrite. A plugin/marketplace is deferred until a
second project actually needs it.

### 2026-07-23 · #3 — In-repo CHANGELOG via git-cliff; leave publish.yml's release notes as-is

**Context:** Releases shipped silently — no CHANGELOG, and GitHub Release bodies
were empty because `publish.yml` built notes from merged PRs while maxpool
commits directly to main. A parallel session had already fixed the *Release body*
(now generated from the commit log since the previous tag — works; see v1.5.37).
**Decision:** Add the missing **in-repo** `CHANGELOG.md` with **git-cliff** (a
changelog *generator*, pinned as a devDep, run from the package.json `version`
hook) — NOT a release orchestrator (semantic-release / release-please /
changesets), which would replace `release.sh`'s version/tag logic and break the
tag-triggered OIDC publish. **Leave the working `publish.yml` release-notes step
untouched** — both derive from the same Conventional Commits, so they stay
consistent, and there's no reason to churn release-critical CI another session
just shipped.
**Consequences:** `cliff.toml` + `scripts/update-changelog.sh` + a pinned
`git-cliff` devDep + a backfilled `CHANGELOG.md` (49 sections; pre-1.1 history is
a best-effort import). No change to `release.sh` or `publish.yml`. If the repo
ever adopts a PR flow, GitHub's native `--generate-notes` becomes viable and this
can be revisited.

### 2026-07-23 · #2 — Harden the npm account (2FA + disallow tokens)

**Context:** OIDC Trusted Publishing means no long-lived npm token is needed.
**Decision:** Enable "Require two-factor authentication and disallow tokens" on
the npm account. OIDC publishing keeps working with this on.
**Consequences:** Removes long-lived publish tokens as an attack surface.
**Status:** Done 2026-07-23 — 2FA enabled + `maxpool` package publishing access
set to "require 2FA and disallow tokens"; OIDC publish unaffected.

### 2026-07-23 · #1 — Release-record posture: forward-only + in-repo, log-not-announce

**Context:** alPool is a ToS gray-area tool; the public GitHub Release page is
the first npm-linked, search-indexed "what this does" surface, and commit
subjects can describe quota/rate mechanics.
**Decision:** Keep the rich record **in-repo** (`CHANGELOG.md`); go **forward-only**
on public GitHub Release bodies (do not bulk-populate the ~50 old ones); use
neutral, factual phrasing in anything release-surfaced. **Log everything, announce
almost nothing** — reserve any announcement for a major or security release.
**Consequences:** The low-profile posture is the default for all release work here.
