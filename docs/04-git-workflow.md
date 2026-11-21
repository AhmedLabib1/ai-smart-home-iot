# GitHub collaboration policy — v0.2 proposal

## Branches
- `main`: reviewed demo/release snapshots, tag `v0.x.y`.
- `develop`: integration trunk, protected against direct push.
- Long-lived **personal** branches only for onboarding: `member/01-door-backend`, `member/02-garage-flutter-ai`, `member/03-lighting-automation`, `member/04-climate-analytics`, `member/05-security-alerts`, `member/06-monitoring-qa`.
- Preferred work after onboarding: **short-lived** `feat/M3-lighting-telemetry`, `fix/M1-door-ack`, `docs/M6-wiring`. Branch off fresh `develop`, PR back to `develop`, delete after merge. Refresh personal branches from `develop` regularly, not as a months-long divergent integration dump.

## Review gates
1. No direct pushes/force pushes to `main`/`develop`.
2. One approving reviewer other than author, passing **Contracts CI** and all required checks. For changes to `contracts/`, `firebase/` or security, require both M1 and M2 reviews.
3. PR body must include affected contract and fixture, how tested, screenshots/serial log, migration notes if breaking.
4. Small PRs (prefer 1 feature, not multiple modules), integrate daily/after 1–2 working days.
5. Breaking contract change: ADR, coordinated version bump and migration; make old clients fail clearly, never silently reinterpret data.

## Local setup (after creating an empty private GitHub repo)
```bash
git init -b main
git add .
git commit -m "docs: propose architecture and contracts v0.2"
git remote add origin https://github.com/OWNER/REPO.git
git push -u origin main
```
Run `scripts/create-member-branches.ps1` in PowerShell to create the baseline develop + member branches. Do **not** run into a repo with conflicting remote commits; clone/migrate carefully in that case. Protect branches in GitHub Settings → Rules → Rulesets (availability depends on plan/repo). Add collaborators.
