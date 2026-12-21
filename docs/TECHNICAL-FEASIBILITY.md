# Technical feasibility — iOS 16.3 / TrollStore

## VERIFIED — platform constraints
1. Apple's iOS security model sandboxes third-party apps and prevents one app from freely reading/modifying another app's data. Access outside the app's own container requires system-provided services or valid signed entitlements.
2. Apple defines app-specific cache and temporary locations. Cache data is discardable and may be purged by iOS, but an ordinary app can safely manage only its own files.
3. TrollStore supports special entitlements and can install certain apps with expanded capabilities. TrollStore's own project code inspects unsandboxed state and accessible-container entitlements. These are distinct capabilities; "installed by TrollStore" alone does not prove unrestricted access.
4. Memory usage and memory pressure are managed by iOS. An app can measure its own footprint and observe available process/system telemetry where exposed, but cannot promise a universal "clear all RAM" operation or safely purge other apps' live memory.

## USER-REPORTED
- Target device OS: iOS 16.3.
- Desired installation: TrollStore.
- Desired feature groups: system/storage cleanup, per-app cache cleanup, RAM monitoring/optimization.

## ASSUMED / NOT YET VERIFIED ON TARGET DEVICE
- Which exact TrollStore entitlement set will be accepted on the user's iOS 16.3 device.
- Whether the installed build can enumerate third-party app data containers on that device.
- Whether each target app stores regenerable cache in identifiable paths.
- Whether a given app tolerates cache removal without relogin, data loss, or corruption.
- Any measurable system-wide RAM reclamation attributable to this app.

## Implementation gates
### Gate A — storage inventory
Use documented filesystem capacity APIs for total/free capacity. Enumerate only locations actually accessible to the process. Report unknown/unreadable categories as unknown, never zero.

### Gate B — other-app cache
Before implementation, verify the exact TrollStore entitlement mechanism and container enumeration on iOS 16.3. Treat app data as protected by default. Only target clearly regenerable cache directories after explicit confirmation. Never recursively delete an entire app container.

### Gate C — RAM
Implement truthful telemetry first: own-process footprint and supported memory-pressure signals. Any "optimize" action must be limited to releasing this app's own caches/resources and must report that iOS controls system-wide reclamation. Do not kill apps or claim RAM was freed without before/after measurements.

## Sources
- Apple Platform Security, runtime process security and sandboxing: https://support.apple.com/guide/security/security-of-runtime-process-sec15bfe098e/web
- Apple Developer, Files and directories: https://developer.apple.com/documentation/technologyoverviews/files-and-directories
- OWASP MASTG, App Sandbox Directories: https://mas.owasp.org/MASTG-KNOW-0108/
- TrollStore project source (entitlement/capability inspection): https://github.com/opa334/TrollStore/blob/main/TrollStore/TSAppInfo.m

## Current conclusion
A useful cleaner is feasible, but a universal cache cleaner for every app and a one-tap system RAM purge are not established capabilities. Build the safe storage inventory and truthful RAM monitor first; keep cross-app deletion behind a device-verified capability gate.
