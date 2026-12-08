# GoHealth iOS agent rules

SwiftUI patient app. The backend (Supabase migrations, RPCs, Edge Functions) lives only in hannihalabi/gohealth-backend.

- Call only database functions, Edge Functions and storage buckets listed in gohealth-backend `contracts/rpc.json`, with the listed parameter names. Keep the request and response types in `GoHealth/BackendContract.swift` in step with the backend's `contracts/fixtures`.
- A change that touches the backend uses the same branch name in both repositories; merge and deploy the backend first. Older app builds stay installed: never rely on a backend change that breaks the current calls; use a new versioned function instead.
- Never change the hosted database or Supabase settings without the owner's explicit approval. Use synthetic data only; never read patient rows.
- Only the publishable Supabase key belongs in the app; never a service role key or other secrets. `GoHealth/RadiologyDemo/` is gitignored and must never be committed.
- Health-data rules shared with the backend and portal: a night of sleep belongs to the morning it ends (before 12:00); steps are counted per Swedish calendar day with Garmin first when the watch was worn; timestamps are sent as ISO 8601 UTC.
- For a new version, add it on top of `AppVersions.releases` and raise `CURRENT_PROJECT_VERSION` to match.
- Run `scripts/run-tests.sh ../gohealth-backend` and build with Xcode before opening a PR.
