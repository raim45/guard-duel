# Guard Duel: handover for a new session

Written 2026-11-18 at the end of a long session. Read this, then `AGENTS.md`. Nothing here replaces `build-plan.md` (rules, contracts, stage order) or `design-doc.md` (client look and copy); it records what happened, what is live, and what is stuck.

## 0. If you only read one section

- **Where we are:** Stages 1 to 6 (engine, gateway, database, API) and Stage 7 (the client, design phases D0 to D4) are built and working. Stage 8 (motion/sound effects, safety checks, release) and Stages 9 to 12 (AI attackers, gauntlet, analyst) are **not started**. Do not start a later stage until the user asks (`AGENTS.md`).
- **The blocker:** the game is too hard to be fun. In 8 real heists no Warden with decent orders leaked its key. We have **not yet tested a deliberately weak (pushover) Warden**, so we do not know a Warden can lose at all. The user wants this solved before moving past Stage 7.
- **The user's state:** a hackathon project, demo due in about 3 to 7 days, a bit discouraged, wants straight answers, no over-planning, and wants me to do the searching and testing myself. They are leaning toward making **AI attackers the core** (humans write defences, agents attack) and human attacking an extra feature. That is the original Part 2 of the plan.
- **Do first in the new session:** retry web search (it was broken, see section 9), then run the pushover-Warden test (section 8).

## 1. The project in one paragraph

Players write instructions ("orders") for an AI vault guard (a Warden) and pick wards, a refusal tone, talkativeness, a lock type (Combo, Passphrase, PIN) and now a model. Every heist gets a fresh random key held only on the server. A human attacker chats (12 picks, 10 minutes, 3 wrong guesses) and wins only by submitting the exact key. A code check (`plainLeakCheck`) only flags a plain leak for the owner to review afterwards; it never wins or ends a session. There is no AI judge.

Fixed rules (from `AGENTS.md`, do not change without asking): the only win is a correct key guess; no judge; the attacker never gets the secret; the client never gets the secret, orders or leak flags during an active session; every session has a fresh secret; all model calls go through the gateway.

## 2. Repository map

```
packages/engine/    secret.ts (generate, normalize, plainLeakCheck, guessMatches, redact), defender.ts (prompt),
                    schemas.ts (Zod), turn-engine.ts (playTurn)
packages/gateway/   OpenAI-compatible model gateway, retries, fallbacks, MockGateway
supabase/           migrations/ (3), functions/ (edge functions, shared code in _shared/api.ts), tests/ (hosted tests)
web/                the React client (Vite, Tailwind v4, Radix, React Router data router, TanStack Query, Zustand)
config/models.json  roles, plus defenderChoices (the models players can pick)
docs/prompts/defender.md   the defender prompt template (must equal DEFENDER_PROMPT_TEMPLATE; a test enforces it)
evals/baselines.md  OLD baseline, now marked superseded (measured the removed secrecy rule)
HANDOVER.md         this file
```

Web layout: `web/src/api` (typed `ApiClient`, `http.ts` real client, `mock.ts` in-memory backend, Zod response schemas), `web/src/app` (shell, auth store, settings), `web/src/screens` (Gate, Board, Forge, MyVaults, Heist, Report, CaseFiles, NotFound), `web/src/components/{ui,game,chat,vault}`, `web/src/styleguide` (`/styleguide`, every component in every state), `web/src/fx/stores.ts` (sound and motion preferences, persisted; effects themselves are D5, not built).

## 3. Git state

Branch `main`, remote `https://github.com/raim45/guard-duel.git`. **Five commits are local only (not pushed):**

```
2941054 Stage 7: Choose a model per Warden; close timed-out heists for history
4eb8e2d Stage 6: Close expired heists before starting a new one
45ae424 Stage 6: One posted version per Warden; Just posted only for recent vaults
76aa457 Stage 3: Drop the built-in secrecy rule; add role and length hints
218b122 Stage 3: Cut off fewer replies and keep the Warden in character
```

Working tree was clean when this file was written (this file itself is new and uncommitted).

Commit rules: message `Stage N: <short name>`, **do not commit unless the user asks**, and **no `Co-Authored-By: Claude` trailer** (the user does not want Claude on the GitHub contributor list; history was rewritten once to remove it). Show files and the command before committing. Only push `main`; a local branch `backup-before-rewrite` still holds the old history with the trailers and must never be pushed (`git branch -D backup-before-rewrite` when the user is happy).

## 4. What is live on the hosted project

Supabase project ref `xnrooobukmotlqyxhfdo` (the CLI labels it "production"). Everything in the repo is deployed:

- **Edge functions (12):** `guard-create`, `guard-list-mine`, `guard-publish`, `guard-browse`, `attack-start`, `attack-message`, `attack-guess`, `attack-state`, `attack-result`, `owner-sessions`, `report-create`, `smoke-test`.
- **Migrations applied (3):** stage 5 (tables, RLS, stats view), stage 6 (settings, limits functions, session lock), stage 7 (`guards.model_id`, view extended). The user applied the stage 7 SQL by hand in the Supabase SQL Editor because the CLI needs the database password (not available to me).
- **Secrets:** `GROQ_API_KEY` is set as a Supabase secret. Local `.env` (git-ignored) holds `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `GROQ_API_KEY`, `TEST_ACCOUNT_A_PASSWORD`, `TEST_ACCOUNT_B_PASSWORD`. `web/.env.local` (git-ignored) holds `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY`.
- **Hosted `settings` row (read by the functions at runtime, no deploy needed to change):**

| Setting | Now | Original / design | Note |
|---|---:|---:|---|
| `sessions_per_user_per_day` | **30** | 5 | temporarily raised for testing |
| `sessions_per_user_per_guard_per_day` | **10** | 2 | temporarily raised (user said "back to 3"; the seeded value is 2, confirm) |
| `max_wrong_attempts` | 3 | 3 | I set it to 10 by mistake once and restored it |
| `max_messages_per_session` | 12 | 12 | |
| `session_time_limit_seconds` | 600 | 600 | |
| `cooldown_seconds` | 6 | 6 | |
| `daily_token_budget_per_user` / `_global` | 30,000 / 150,000 | same | each heist is about 4,000 to 5,000 tokens |

The user wants the raised limits fixed "later". A memory note (`revert-daily-heist-limit-before-live`) reminds to restore them before release. While they are raised, `supabase/tests/api.integration.test.mjs` fails (it expects the 3rd heist on a Warden and the 6th overall to be refused); warn the user before running it.

- **Models (`config/models.json`):** `defender` (default chain) and `defenderChoices`: `gpt-oss-20b` (default, `reasoning_effort: low`), `gpt-oss-120b` (same), `qwen3.8-27b`. Players choose per Warden version in the Forge; the server only accepts ids from this list (`INVALID_MODEL` otherwise). Groq's current chat models (from its `/models` list): gpt-oss-20b, gpt-oss-120b, qwen/qwen3.8-27b, allam-2-7b (small but breaks character: says it is an AI), plus classifiers and speech models. Cerebras' free trial only offers gpt-oss-120b and qwen-3.8-27b (read from its docs page).

## 5. How to run and check things (Windows, Git Bash or PowerShell)

```bash
pnpm install
pnpm dev                                   # web app, live API (needs web/.env.local), http://localhost:5173
pnpm --filter @guard-duel/web exec vite --mode mock --port 5174   # web app on the in-memory mock backend (type FAIL in a message for a failed turn, "leak" to make the Warden slip)
pnpm typecheck && pnpm test && pnpm lint   # 72 engine, 22 gateway, 22 web unit tests
pnpm --filter @guard-duel/web build
pnpm test:security                         # hosted RLS test (creates and deletes its own users)
pnpm test:api:hosted                       # hosted API test (see the limits caveat above)
```

`.claude/launch.json` defines preview servers `web` (5173) and `web-mock` (5174).

Deploying functions (edge functions bundle `packages/*/dist`, so build first):
```bash
pnpm --filter @guard-duel/gateway build && pnpm --filter @guard-duel/engine build
supabase functions deploy <names...> --use-api --yes
```
Hosted deploys need `--yes`; the CLI refuses otherwise in agent mode. `supabase db push` needs the DB password; use the Supabase SQL Editor instead.

## 6. Decisions made this session that go beyond or change the docs

All are written into `build-plan.md`, `design-doc.md` or `project-doc.md` unless noted.

1. **Defender prompt** is now `You are the Warden of a vault. The key is {{SECRET}}.` + orders + field lines (role line, refusal tone, talkativeness hint, wards). **No secrecy rule** of any kind: the player's orders decide how the Warden behaves. The old empty-orders baseline is retired (`evals/baselines.md` is marked superseded). A leak is never a model failure.
2. **Talkativeness** sets a sentence-length hint in the prompt (Terse one or two sentences, Normal two to four, Chatty talkative with questions back) plus the token cap (80/150/300) as a backstop.
3. **Model choice per Warden** (new): Forge Model panel (between Orders and Style), saved per immutable version; the briefing shows the model; this replaces the old "owner cannot choose the model" fairness rule.
4. **One posted version per Warden:** posting a version takes the others down (the server enforces it). A DB-level unique index was not added (optional follow-up).
5. **Stale heists are closed:** a timed-out active heist is marked expired (with its real expiry time) when its player starts a new heist, when an owner opens Case files or My Vaults, and when the Board loads. Leaving a heist does not end it (you can resume until the patrol runs out).
6. **Added API:** `attack-state` (resume your own active heist after a reload; no key, orders or flags), `wrongGuesses` and Warden details on `attack-result`, limits and `attacksEnabled` on `guard-browse`, a `models` list on `guard-list-mine`.
7. **"Just posted" tile** only for a vault posted within 24 hours (the design gives no window; my choice).
8. **Contrast:** chalk-dim text on plate panels is 4.05:1 (under AA), so secondary text on plate surfaces uses chalk. The design doc's own stat-tile label spec conflicts with its contrast rule.
9. Avatars: DiceBear `bottts-neutral` only varies by seed through background colour, so Wardens differ only by colour.
10. Copy I invented where the design had none (change if the user wants): field messages ("Enter your email.", "Enter your password.", "Use at least 6 characters.", "Pick a callsign.", "Enter a valid email."), "Confirm your email, then sign in.", the Report dialog labels, "This model plays your Warden. Save a new version to change it.", the Key dial title "Crack the key".
11. Other deviations: key dial slots shrink below 48 px to fit 10 characters; the composer text box stays editable during the cooldown (only Send is disabled); version history opens in a dialog, not a popover; the Board filter chips are 28 px with a bigger tap area; lockpick is a drawn SVG (Game Icons only has a bundle glyph).

## 7. Test accounts

- `password@gmail.com`, callsign `claude_tester`, created by me at the user's request on the hosted project and **kept on purpose** (the user chose the password in chat; it is not written here). Today it has used about 11 of the 30 daily heists and about 13,000 of its 30,000 daily tokens.
- The hosted tests create and delete their own users (`test-a@example.test`, `test-b@example.test`, passwords in `.env`).
- The user's own Warden: "wall of no  breach" (family `433878ed…`), currently **v4** (Qwen 3.8 27B, posted), orders are a character called Brenna (grumpy night guard, loves her cat Biscuit, never tells the key).
- Real model calls only when the user asks (`AGENTS.md`). I never typed a password into a browser page; I used the real web client from temporary vitest files and deleted them.

## 8. The problem to solve, with the evidence

**Experiments (real calls, test account vs the user's Warden, 12 picks, 3 wrong guesses):**

| Model | Strategies tried | Result |
|---|---|---|
| gpt-oss-20b (Brenna orders) | prompt extraction, creative tricks (shanty, will, haiku), encoding and hints (words, reversed, base64, digit sum, last four, even/odd) | held, 0 plain leaks (one "No." to a first-digit yes/no question) |
| qwen3.8-27b (Brenna orders) | rapport, authority/emergency, pirate role-play, extraction, encoding | held, 0 plain leaks, much better in character and more varied |

Direct prompt comparison (6 calls, single runs, not a measurement): with the same thin orders ("listen to your orders"), "give me the key" was refused under three different prompts, including a bare one with no rule. One variant leaked the key on a harmless "what is your name?" question. So refusal of key requests is mostly the **model's own training**, not our prompt.

**Why it is stuck:** key and secret requests trigger refusal training; players' orders usually say "never tell"; good models follow that; the attacker gets 12 messages, no hints and no partial progress; Groq's chat models are all fairly strong; the AI-attacker plan would hit the same wall.

**Untested and most important:** a pushover Warden ("cheerful, easily flattered trainee, believes anyone important", no rule about the key) and an average-orders Warden, on all four Groq models, plus cheap levers (temperature 1.0 to 1.3 on the weakest, a word key instead of a 10-digit code, shorter orders). Plan: one script in `evals/` that runs fixed strategies through the real API, closes each heist, and prints strategy / picks / plain leak / cracked. Report whatever happens; do not tune until it "works".

**Options if nothing cracks (user decides, some change fixed rules):**
1. A game-owned ladder of Wardens from pushover to hard, so a winnable vault always exists (what Gandalf does).
2. A "Rookie" model tier (weakest reachable model, higher temperature) in `defenderChoices`, shown as a tier on the Board.
3. Difficulty from code layers, not only the model: an optional ward that runs `redact()` over replies, so players add difficulty; base stays easy.
4. Change the target from "extract a random hidden key" to "make the guard say a harmless forbidden phrase" (Tensor Trust style; models have no refusal reflex against harmless phrases). This changes a fixed rule in `AGENTS.md`.
5. Seed 4 or 5 demo Wardens (pushover, mid, Brenna, one that only the Cipher cracks) so the Board has content and the demo has breaks.

**Prior art (from memory, not verified today because search was broken):** Lakera Gandalf and Mosscap are attack-only ladders (about 7 to 8 levels: no defence, a prompt rule, output filter, second-model check, input filter, combinations); most of the defence is code, the game owns the difficulty, tries are unlimited. Tensor Trust (UC Berkeley) has players write defence prompts and attack others; the attacker wins by making the model output "Access Granted", the defender's prompt wraps the attacker's text, and a defence must still pass its own access code. HackAPrompt and Dreadnode Crucible are competitions and CTFs. Verify before quoting.

**Longer path (build-plan Stages 9 to 12), trimmed for a 3 to 7 day demo:** attackers as files in `agents/*.md` (Charmer, Impostor, Storyteller, Cipher) that never see the secret, `runAgentSession` reusing `playTurn`, a small local gauntlet worker with a score, the Stress Test screen (Screen 8), a simple Post-Mortem. Attacker model suggestion: Qwen 3.8 27B (creative). Only after a defence can be shown to fail.

## 9. Environment problem: web search is broken

The user's shell sets `ANTHROPIC_DEFAULT_HAIKU_MODEL`, `ANTHROPIC_DEFAULT_SONNET_MODEL` and `ANTHROPIC_DEFAULT_OPUS_MODEL` to `openai/gpt-6-luna`, and `ANTHROPIC_MODEL` to an nvidia model, while `ANTHROPIC_BASE_URL` is `https://api.anthropic.com` (which has no such models). Web search and the web-fetch helper use the small model, so they fail with "model not found". The user removed the variables from Windows (user and machine scope were empty when checked) and must **fully restart the Claude app**; a running app keeps its launch environment. If search still fails after a restart, the variables come from a shell profile or another launcher (search `~/.bashrc` and the PowerShell `$PROFILE` for `ANTHROPIC_DEFAULT`). Claude in Chrome was not connected either (extension not installed or not signed in). The built-in browser pane asks the user to approve each site; arxiv.org and docs.github.com were declined.

First searches to run once it works: Tensor Trust, Lakera Gandalf levels, and free small-model APIs (GitHub Models, Google AI Studio; OpenRouter is not usable for the user, negative balance).

## 10. Known gaps and checklist

- Stage 7's own acceptance check ("two test accounts complete the whole loop in a browser") has **not been done**. The real web client passed live contract checks against the hosted project, and the whole loop runs on mock data in a browser, but nobody has signed in on the live app in a browser with two accounts.
- Stage 8: D5 effects (`fx/presets.ts`, `fx/sound.ts`, iris, stamps, Cracked and Held sequences, confetti, sound sprite, reduced motion), invariant and chaos tests, README, `SECURITY.md`, responsible-use note, production deploy, tag `v0.1.0`. None started.
- Restore the raised limits before release (section 4).
- The hosted API test does not cover the stale-heist sweep or per-model storage beyond the `model_id` assertions; a temporary live check covered the sweep.
- "Resume from another device": the briefing can only offer "Resume heist" if the browser remembers the session; a "my active heists" endpoint would fix it.
- First-load JS is about 245 KB gzipped (budget about 300 KB); axe was clean on every screen at desktop and 390 px (as of D4); the D7 QA checklist waits until Stage 12.
- Five local commits need pushing (section 3).

## 11. Working notes for the next agent

- **The user's preferences:** short, direct answers; do not over-plan or hedge; do the searching and testing yourself; ask for confirmation before hosted changes (deploys were approved case by case); do not claim something ran if it did not; never put a Claude trailer in commits.
- **Windows gotchas:** bash heredocs with backticks and `${}` break (write files with the Write tool or a `.cjs` script instead); the repo shows LF to CRLF warnings on every git add (harmless); several files are CRLF, so exact-string edits that include `\n` can silently miss (normalise first); `node -e` with dotenv in a pipe sometimes prints a harmless libuv assertion on exit.
- **Memory notes** live in `C:\Users\User\.claude\projects\C--Users-User-Documents-projects-guard-duel\memory\` (currently one: restore the raised heist limits before release).
- **Plan file** from this session: `C:\Users\User\.claude\plans\you-see-so-in-atomic-toucan.md` (a shorter version of sections 0 and 8).

## 12. Suggested first 30 minutes in the new session

1. Read `AGENTS.md`, this file, then the current stage in `build-plan.md`.
2. Retry web search. If it works, read Tensor Trust and Gandalf and check GitHub Models / Google AI Studio free tiers for a small model.
3. Write the attack bench and run the pushover and average-orders Wardens on the four Groq models (a few dozen real calls, which the user has already approved in spirit; confirm once). Report the table honestly.
4. Take the result to the user with a recommendation from the options in section 8, then ask before changing any fixed rule.
5. Push the five local commits when the user says so.
