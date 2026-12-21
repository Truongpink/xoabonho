# ECC SHIN — iPhone Cleaner

## Working rules
- VERIFY FIRST — ACT SECOND.
- Preserve stable, working code; make the smallest change that satisfies the requirement.
- Do not claim a capability from a UI mock, entitlement name, or successful build alone.
- Classify findings as VERIFIED, USER-REPORTED, or ASSUMED.
- Every destructive operation must show the exact target, estimate, and confirmation.
- Never delete Documents, databases, preferences, credentials, messages, photos, or app support data as "cache".
- Do not kill other apps or manipulate jetsam to fabricate free RAM.
- Prefer documented APIs; isolate private/TrollStore-only capabilities and fail closed when unavailable.
- After each change, report changed files, evidence, build result, and user-verifiable steps.
- The user works from iPhone; provide GitHub UI and on-device verification steps, not computer-terminal instructions.

## Project target
- Product: iPhone Cleaner / xoabonho
- Minimum OS: iOS 16.3
- Distribution: TrollStore IPA
- Build: GitHub Actions on macOS
- Main areas: storage analysis, app-container cache inspection, memory telemetry/pressure.

## Evidence labels
- VERIFIED: supported by repository evidence, official documentation, or a reproducible build/test.
- USER-REPORTED: directly reported by the user.
- ASSUMED: not yet demonstrated; must not be presented as a working feature.
