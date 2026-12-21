# Technical feasibility — iOS 16.3 / TrollStore

## VERIFIED — repository state
1. The current app source implements storage capacity reporting and own-process RAM telemetry.
2. The current Cache screen does not enumerate installed apps, inspect app containers, calculate per-app cache, or delete cache.
3. The current Xcode project has no dedicated entitlements file or build setting that supplies cross-app container access.
4. The GitHub workflow builds an unsigned IPA. A successful unsigned build does not prove that the installed app receives any particular private entitlement.

## VERIFIED — platform and TrollStore capability model
1. Apple's iOS security model sandboxes third-party apps and prevents one app from freely reading/modifying another app's data. Access outside the app's own container requires system-provided services or valid entitlements.
2. TrollStore's own TSAppInfo source explicitly distinguishes unsandboxed execution from unrestricted app-data-container access. It inspects entitlements including `com.apple.private.security.no-sandbox`, `com.apple.private.security.container-required`, and `com.apple.private.security.storage.AppDataContainers`. These are distinct capabilities; installation by TrollStore alone does not prove that all are present.
3. `LSApplicationWorkspace` / `LSApplicationProxy` are private LaunchServices interfaces commonly used by TrollStore-era tools to enumerate installed-app metadata. Their availability and returned fields depend on the installed entitlement/capability context and OS version; this project has not yet demonstrated them on the target iPhone.
4. Memory usage and memory pressure are managed by iOS. An app can measure its own footprint and observe available process/system telemetry where exposed, but cannot promise a universal "clear all RAM" operation or safely purge other apps' live memory.

## USER-REPORTED
- Target device OS: iOS 16.3.
- Desired installation: TrollStore.
- Desired feature groups: system/storage cleanup, per-app cache cleanup, RAM monitoring/optimization.

## ASSUMED / NOT YET VERIFIED ON TARGET DEVICE
- Whether this installed build can enumerate third-party and system app metadata through LaunchServices.
- Whether the installed build has the exact app-data-container entitlement needed to access other apps' containers.
- Whether a given app tolerates cache removal without relogin, data loss, or corruption.
- Which paths inside each app are truly regenerable cache.
- Any measurable system-wide RAM reclamation attributable to this app.

## Implementation gates
### Gate A — app inventory
Use the private LaunchServices inventory interface only behind runtime availability/error handling. Verify the actual installed-app count and metadata on the target iOS 16.3 device before calling the feature complete. If enumeration fails, show an explicit unavailable state rather than a partial or fabricated list.

### Gate B — cross-app container access
Before scanning, verify the actual signed/installed entitlements and attempt a read-only access check against each returned data-container URL. Do not infer access from a non-nil URL or from TrollStore installation alone. Report per-app access as readable, denied, or unknown.

### Gate C — cache classification
Only count files in known regenerable cache/temp locations after successfully reading them. Exclude Documents, databases, preferences, credentials, messages, photos, app support, and unknown paths. Never use total container size as cache size. Never recursively delete an entire app container.

### Gate D — deletion
Keep deletion disabled until the app has demonstrated read access, a reviewed allowlist of cache locations, and a reliable per-file deletion result. Require explicit confirmation listing the selected apps and estimated bytes. Re-scan after deletion and report actual results.

### Gate E — RAM
Keep truthful own-process telemetry. Any cleanup action must be limited to releasing this app's own caches/resources and must not claim system-wide RAM was freed without measured evidence.

## Sources
- Apple Platform Security, runtime process security and sandboxing: https://support.apple.com/guide/security/security-of-runtime-process-sec15bfe098e/web
- Apple Developer, Files and directories: https://developer.apple.com/documentation/technologyoverviews/files-and-directories
- TrollStore project source, entitlement/capability inspection: https://github.com/opa334/TrollStore/blob/main/TrollStore/TSAppInfo.m
- Community report of LSApplicationWorkspace enumeration differing between TrollStore-distributed and Xcode-installed apps: https://stackoverflow.com/questions/78835604/trollstore-ios-swift-get-installed-apps-about-lsapplicationworkspace-default-a

## Current conclusion
A truthful app inventory may be feasible with TrollStore-specific private capabilities, but this project has not verified those capabilities on the target iPhone. A universal per-app cache scanner/deleter is not yet established. Build the inventory and read-only container checks first; keep deletion fail-closed until each target's cache paths are verified.
