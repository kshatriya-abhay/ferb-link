# Agents

Instructions for coding agents working in this repository. People are welcome to follow them too.

## Code principles

Follow the code principles of [pstack](https://github.com/cursor/plugins/tree/main/pstack). If your agent has pstack installed, read a principle's own skill before you apply it. Each line below says, in short, what the principle asks for.

**Core**
- **Laziness Protocol:** make the smallest change that solves the problem, and prefer deleting code to adding layers.
- **Foundational Thinking:** get the types and data structures right before writing logic, so the logic that follows is obvious.
- **Redesign from First Principles:** fit a new requirement in as if the design had been built for it from the start.
- **Attack the Premise:** when two fixes built on the same assumption fail, test the assumption itself before trying a third.
- **Subtract Before You Add:** remove dead code first, then build on what's left.
- **Minimize Reader Load:** keep the path from a question to its answer short: fewer layers, fewer one-caller wrappers, less mutable state.
- **Outcome-Oriented Execution:** in a planned rewrite, head straight for the target design instead of keeping throwaway in-between states.
- **Experience First:** when scope or UX is traded off, choose what's better for the user over what's easier to build.
- **Exhaust the Design Space:** for a decision with no precedent here, try two or three designs side by side before choosing.
- **Build the Lever:** for non-trivial work, write the script or tool that does or checks it, so a reviewer can run it again.

**Architecture**
- **Model the Domain:** put the domain in one structure (a state machine, a typed model, a table) rather than in conditionals spread across files.
- **Boundary Discipline:** validate and handle errors where data comes in (network, config, other apps, the command line); trust it inside.
- **Type System Discipline:** make illegal states impossible to write, and parse outside data into types at the boundary.
- **Make Operations Idempotent:** a command run twice, or rerun after a crash, ends in the same state.
- **Migrate Callers Then Delete Legacy APIs:** move every caller to a new API and delete the old one in the same change.
- **Separate Before Serializing Shared State:** when two actors could write the same thing, remove the sharing before adding a lock.

**Verification**
- **Prove It Works:** before calling something done, check the real thing (run it, read the value, read the diff), not a proxy such as "it compiles".
- **Fix Root Causes:** trace a symptom back to where things first went wrong and fix it there; a guard is a fix only when the state it guards is legitimate.
- **Sequence Work into Verifiable Units:** split work into small steps that each end in a check, and check each before the next.
- **Test Behavior, Not Implementation:** test what callers can observe, so a test fails when behaviour breaks and not when internals move.
- **Explain the Number:** before trusting a measurement, find what limits it and rule out that it measured something else.

**Delegation and meta**
- **Guard the Context Window:** hand bulky reading to helpers and keep only summaries.
- **Never Block on the Human:** go ahead with reversible work and show the result, within this project's rules on what needs asking first.
- **Encode Lessons in Structure:** when the same correction comes up twice, turn it into a test, lint or script instead of more prose.

## How they apply here

- **Bugs and risks.** Call something a bug only when a run proves it: a test, a script or a reproduction that shows the wrong result. Until then it's a risk, with what would prove it.
- **Fixes start from a failing test.** Write a test that fails for the reason the bug report gives, see it fail, then fix the code and see it pass. Keep the test.
- **Refactors pin behaviour first.** Before restructuring code, make sure tests cover what it does now, and keep them passing through the change without editing them.

## This project's rules

These come first where they and the principles above differ.

The laptop side of Ferb (Ferb's repo, `on-device-assistant`): `server/` runs llama.cpp's `llama-server` as a systemd user service (`mise run server:*`), and `companion/` is Ferb Link, the Android app that holds the INTERNET permission Ferb must never have (`mise run companion:*`). Ferb calls it through `LinkContract`; Ferb keeps its own copy of those names, so change both together and bump `LinkContract.VERSION` when a meaning changes.

### Models run one at a time
Never start the server or any other model, or run a Gradle build, while Ferb's bench runs (`server:start` checks the bench's lock at `$FERB_REPO/build/bench/.lock`), and never send it several requests at once when timing it. Running models side by side ruins every timing and can push the laptop into swap.

### Testing
`mise run companion:test` (unit and contract tests, no model, server or phone) runs on every change. Model evaluations (`companion:harness`, clip runs, `server:chat`) run only when tuning a prompt or tool config, and a miss they find becomes a unit test. End to end (`server:ping`, Ferb's phone smoke checklist) runs only before an install-worthy release. After changing `LinkContract`, run `mise run companion:contract-write`, review the diff in `contract/v1/`, and tell Ferb's session to sync. Gradle: `--no-daemon`, never `./gradlew --stop`. Details: companion/README.md, Testing.

Agents drive the test emulator's UI with Google's Android CLI through `release/rc-ui.py` (`has`, `tap`, `wait`, `type`, `key`, `shot`), as rc:check does, and analyze the release build with `mise run analyze`; every call passes `--no-metrics`, and the CLI's version is pinned (docs/development.md, Android CLI).

A release is published only after the exact signed APK passes `mise run rc:check` on the test emulator (an upgrade from the last release with its data, a fresh install, and Ferb's last release beside it, each with an empty crash buffer), and the user confirms the phone checklist with `mise run rc:check phone`; `companion:publish` refuses without a passing `.rc` record. Steps: docs/development.md, Releasing.

### Credits
When adding a model, library or tool, add it to the Credits section of `README.md` in the same commit.

### Docs
- [README.md](README.md): what Ferb Link is, and Build from source.
- [companion/README.md](companion/README.md): the app, its contract with Ferb, and its tests.
- [server/README.md](server/README.md): the model server.
- [docs/development.md](docs/development.md): the test emulator and the release steps, including the release-candidate check.
- [PRIVACY.md](PRIVACY.md): what may leave the phone. A change must keep it true.
- [CHANGELOG.md](CHANGELOG.md): every release's notes.
