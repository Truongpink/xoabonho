# iPhone Cleaner — xoabonho

Ứng dụng dọn dẹp và phân tích bộ nhớ cho iOS 16.3, phân phối IPA qua TrollStore.

## Trạng thái
- [x] Repository initialized.
- [x] ECC SHIN working rules added.
- [x] Initial iOS/TrollStore feasibility assessment documented.
- [ ] Storage inventory implementation.
- [ ] RAM telemetry implementation.
- [ ] Verify cross-app container access on target iOS 16.3 device.
- [ ] Safe cache deletion implementation.
- [ ] GitHub Actions IPA build and on-device verification.

## Important technical limits
iOS sandboxing means TrollStore installation alone is not proof that every app container is accessible. Cross-app cleanup must be gated by verified entitlements and target-device evidence. RAM is managed by iOS; the app will report measurable telemetry and release its own resources, not pretend to purge all system RAM.

## Project rules
See [ECC-SHIN/USER-GUIDE.md](ECC-SHIN/USER-GUIDE.md) and [technical feasibility](docs/TECHNICAL-FEASIBILITY.md).

## Target
- iOS 16.3
- TrollStore IPA
- GitHub Actions (macOS runner)
