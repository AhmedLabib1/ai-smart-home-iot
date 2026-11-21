# Flutter — OWNER M2, sections owned by M1–M5; monitoring by M6

Suggested structure: `lib/core/` auth/config/navigation, `lib/features/{dashboard,door,garage,lighting,climate,security,assistant,authorized_faces,monitoring,alerts}/`, `lib/data/{firebase_repositories,models,services}/`.

No Firebase SDK reads in widgets. Use repository/service abstractions so feature screens can use fixture/mock data before device completion. Display requested vs acknowledged state separately. RTDB listeners must handle loading/empty/error/offline, and user login/logout. Integrate feature screens through PRs, not copy-paste at final week.

Device feature owner M1–M5 also owns his/her screen. M6 owns monitoring section. Test real phone connectivity to laptop FastAPI; sensitive uploads need HTTPS.
