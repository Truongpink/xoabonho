import UIKit
import Darwin
import os
import ObjectiveC.runtime

final class DashboardViewController: UITabBarController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let storage = StorageViewController()
        let cache = CacheViewController()
        let memory = MemoryViewController()
        let storageNavigation = UINavigationController(rootViewController: storage)
        let cacheNavigation = UINavigationController(rootViewController: cache)
        let memoryNavigation = UINavigationController(rootViewController: memory)
        storageNavigation.tabBarItem = UITabBarItem(title: "Dung lượng", image: UIImage(systemName: "internaldrive"), selectedImage: nil)
        cacheNavigation.tabBarItem = UITabBarItem(title: "Cache", image: UIImage(systemName: "trash"), selectedImage: nil)
        memoryNavigation.tabBarItem = UITabBarItem(title: "RAM", image: UIImage(systemName: "memorychip"), selectedImage: nil)
        storageNavigation.navigationBar.prefersLargeTitles = false
        cacheNavigation.navigationBar.prefersLargeTitles = false
        memoryNavigation.navigationBar.prefersLargeTitles = false
        viewControllers = [storageNavigation, cacheNavigation, memoryNavigation]
        selectedIndex = 0
        configureTabBarAppearance()
    }

    private func configureTabBarAppearance() {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundColor = .systemBackground
        let normalColor = UIColor.secondaryLabel
        let selectedColor = UIColor.systemBlue
        for item in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            item.normal.iconColor = normalColor
            item.normal.titleTextAttributes = [.foregroundColor: normalColor]
            item.selected.iconColor = selectedColor
            item.selected.titleTextAttributes = [.foregroundColor: selectedColor]
        }
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        tabBar.tintColor = selectedColor
        tabBar.unselectedItemTintColor = normalColor
        tabBar.isTranslucent = false
    }
}

private func makeLabel(_ text: String, size: CGFloat = 17, weight: UIFont.Weight = .regular, color: UIColor = .label) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = .systemFont(ofSize: size, weight: weight)
    label.textColor = color
    label.numberOfLines = 0
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
}

private func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
}

final class StorageViewController: UIViewController {
    private let details = makeLabel("Đang đọc dung lượng…", size: 18, weight: .medium)
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Dung lượng"
        view.backgroundColor = .systemGroupedBackground
        let refresh = UIButton(type: .system)
        refresh.setTitle("Làm mới", for: .normal)
        refresh.addTarget(self, action: #selector(load), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [
            makeLabel("Tổng quan bộ nhớ", size: 24, weight: .bold),
            details,
            refresh,
            makeLabel("Chỉ hiển thị số liệu iOS cung cấp; không tự ý xoá dữ liệu cá nhân.", size: 14, color: .secondaryLabel)
        ])
        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 28)
        ])
        load()
    }
    @objc private func load() {
        do {
            let values = try URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
            guard let total = values.volumeTotalCapacity, let available = values.volumeAvailableCapacityForImportantUsage else {
                details.text = "iOS chưa cung cấp đủ dữ liệu dung lượng."
                return
            }
            details.text = "Tổng dung lượng: \(formatBytes(Int64(total)))\nKhả dụng: \(formatBytes(available))"
        } catch {
            details.text = "Không đọc được dung lượng: \(error.localizedDescription)"
        }
    }
}

// MARK: - App inventory

private enum AppCategory: String {
    case user = "Người dùng"
    case system = "Hệ thống"
    case other = "Khác"
}

private struct InstalledApp {
    let name: String
    let bundleID: String
    let version: String
    let category: AppCategory
    let isHidden: Bool
    let containerURL: URL?
    let containerSource: String
}

private enum InventoryError: LocalizedError {
    case unavailable(String)
    var errorDescription: String? {
        if case .unavailable(let message) = self { return message }
        return "Không thể đọc danh sách ứng dụng."
    }
}

private struct AppInventorySnapshot {
    let apps: [InstalledApp]
    let diagnostics: String
}

private enum ContainerLookup {
    private static let userContainersRoot = "/var/mobile/Containers/Data/Application"

    // Read-only fallback used by TrollStore tools when LaunchServices omits dataContainerURL.
    static func buildIndex() -> [String: URL] {
        var index: [String: URL] = [:]
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: userContainersRoot) else {
            return index
        }
        let rootURL = URL(fileURLWithPath: userContainersRoot, isDirectory: true)
        for entry in entries {
            let containerURL = rootURL.appendingPathComponent(entry, isDirectory: true)
            let metadataURL = containerURL.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
            guard let data = try? Data(contentsOf: metadataURL),
                  let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                  let identifier = plist["MCMMetadataIdentifier"] as? String,
                  !identifier.isEmpty else { continue }
            if index[identifier] == nil {
                index[identifier] = containerURL
            }
        }
        return index
    }
}

private enum AppInventory {
    // LSApplicationWorkspace lives in MobileCoreServices.
    private static let launchServicesFramework: UnsafeMutableRawPointer? = {
        dlopen(
            "/System/Library/Frameworks/MobileCoreServices.framework/MobileCoreServices",
            RTLD_NOW | RTLD_GLOBAL
        )
    }()

    static func load() -> Result<AppInventorySnapshot, InventoryError> {
        guard launchServicesFramework != nil else {
            let reason = dlerror().map { String(cString: $0) } ?? "không rõ nguyên nhân"
            return .failure(.unavailable("Không nạp được MobileCoreServices: \(reason)"))
        }

        guard let workspaceClass = NSClassFromString("LSApplicationWorkspace"),
              let defaultMethod = class_getClassMethod(workspaceClass, NSSelectorFromString("defaultWorkspace")) else {
            return .failure(.unavailable("Không tìm thấy LSApplicationWorkspace.defaultWorkspace sau khi nạp framework."))
        }

        typealias DefaultIMP = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
        let defaultIMP = unsafeBitCast(method_getImplementation(defaultMethod), to: DefaultIMP.self)
        guard let workspace = defaultIMP(workspaceClass, NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject else {
            return .failure(.unavailable("Không tạo được LaunchServices workspace."))
        }

        // AltList (opa334) signature:
        // - (void)enumerateApplicationsOfType:(NSUInteger)type block:(void (^)(LSApplicationProxy*))block;
        let enumerationSelector = NSSelectorFromString("enumerateApplicationsOfType:block:")
        var type0Count = 0
        var type1Count = 0
        var proxies: [AnyObject] = []
        let enumerationAvailable = workspace.responds(to: enumerationSelector)

        if enumerationAvailable,
           let method = class_getInstanceMethod(workspaceClass, enumerationSelector) {
            typealias EnumerateIMP = @convention(c) (AnyObject, Selector, UInt, AnyObject) -> Void
            let enumerateIMP = unsafeBitCast(method_getImplementation(method), to: EnumerateIMP.self)

            let type0Block: @convention(block) (AnyObject) -> Void = { proxy in
                proxies.append(proxy)
                type0Count += 1
            }
            let type1Block: @convention(block) (AnyObject) -> Void = { proxy in
                proxies.append(proxy)
                type1Count += 1
            }
            withExtendedLifetime(type0Block) {
                enumerateIMP(workspace, enumerationSelector, 0, unsafeBitCast(type0Block, to: AnyObject.self))
            }
            withExtendedLifetime(type1Block) {
                enumerateIMP(workspace, enumerationSelector, 1, unsafeBitCast(type1Block, to: AnyObject.self))
            }
        }

        var usedSelector = enumerationAvailable && !proxies.isEmpty
            ? "enumerateApplicationsOfType:block: (0+1)"
            : ""

        if proxies.isEmpty {
            for selectorName in ["allInstalledApplications", "allApplications"] {
                let selector = NSSelectorFromString(selectorName)
                guard workspace.responds(to: selector),
                      let value = workspace.perform(selector)?.takeUnretainedValue(),
                      let returned = value as? [AnyObject],
                      !returned.isEmpty else { continue }
                proxies = returned
                usedSelector = selectorName
                break
            }
        }

        guard !proxies.isEmpty else {
            let status = enumerationAvailable
                ? "enumerateApplicationsOfType:block: trả về 0"
                : "không có enumerateApplicationsOfType:block:"
            return .failure(.unavailable("LaunchServices hoạt động nhưng không liệt kê được ứng dụng (\(status); type 0: \(type0Count); type 1: \(type1Count)). Hãy kiểm tra entitlements đã ký qua ldid và bản cài TrollStore."))
        }

        var rawApps: [String: InstalledApp] = [:]
        var missingContainers = false

        func objectValue(_ object: NSObject, selector selectorName: String, nilArgument: Bool = false) -> AnyObject? {
            let sel = NSSelectorFromString(selectorName)
            guard object.responds(to: sel) else { return nil }
            let result = nilArgument ? object.perform(sel, with: nil) : object.perform(sel)
            return result?.takeUnretainedValue()
        }

        func stringValue(_ object: NSObject, selector selectorName: String) -> String? {
            guard let raw = objectValue(object, selector: selectorName) as? String, !raw.isEmpty else { return nil }
            return raw
        }

        func boolValue(_ object: NSObject, selector selectorName: String) -> Bool {
            let sel = NSSelectorFromString(selectorName)
            guard let cls = object_getClass(object),
                  let method = class_getInstanceMethod(cls, sel) else { return false }
            typealias BoolIMP = @convention(c) (AnyObject, Selector) -> Bool
            let imp = unsafeBitCast(method_getImplementation(method), to: BoolIMP.self)
            return imp(object, sel)
        }

        func urlValue(_ object: NSObject, selector selectorName: String) -> URL? {
            let raw = objectValue(object, selector: selectorName)
            return (raw as? URL) ?? (raw as? NSURL).map { $0 as URL }
        }

        func containsHiddenTag(_ value: AnyObject?) -> Bool {
            guard let tags = value as? [Any] else { return false }
            return tags.contains { ($0 as? String)?.range(of: "hidden", options: .caseInsensitive) != nil }
        }

        func displayName(fromBundleURL bundleURL: URL?) -> String? {
            guard let bundleURL,
                  let bundle = Bundle(url: bundleURL) else { return nil }
            for key in ["CFBundleDisplayName", "CFBundleName", "CFBundleExecutable"] {
                if let value = bundle.object(forInfoDictionaryKey: key) as? String, !value.isEmpty {
                    return value
                }
            }
            return nil
        }

        for proxy in proxies {
            guard let object = proxy as? NSObject else { continue }
            guard let bundleID = stringValue(object, selector: "bundleIdentifier")
                ?? stringValue(object, selector: "applicationIdentifier") else { continue }

            let bundleURL = urlValue(object, selector: "bundleURL")
            let name = (objectValue(object, selector: "localizedNameForContext:", nilArgument: true) as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? stringValue(object, selector: "localizedName")
                ?? stringValue(object, selector: "itemName")
                ?? displayName(fromBundleURL: bundleURL)
                ?? bundleID

            let rawType = stringValue(object, selector: "applicationType") ?? ""
            let category: AppCategory
            switch rawType {
            case "User": category = .user
            case "System": category = .system
            default: category = .other
            }

            let appTagsHidden = containsHiddenTag(objectValue(object, selector: "appTags"))
            let bundleTagsHidden: Bool = {
                guard let bundleURL, let bundle = Bundle(url: bundleURL) else { return false }
                return containsHiddenTag(bundle.object(forInfoDictionaryKey: "SBAppTags") as AnyObject?)
            }()
            let recordHidden: Bool = {
                guard let record = objectValue(object, selector: "correspondingApplicationRecord") as? NSObject else { return false }
                return containsHiddenTag(objectValue(record, selector: "appTags")) || boolValue(record, selector: "isLaunchProhibited")
            }()
            let launchProhibited = boolValue(object, selector: "isLaunchProhibited")
            let isWebApp = bundleID.range(of: "com.apple.webapp", options: .caseInsensitive) != nil
            let isHidden = appTagsHidden || bundleTagsHidden || recordHidden || launchProhibited || isWebApp

            let containerURL = urlValue(object, selector: "dataContainerURL")
                ?? urlValue(object, selector: "containerURL")
            if containerURL == nil { missingContainers = true }

            let version = stringValue(object, selector: "shortVersionString") ?? "Không rõ"
            let candidate = InstalledApp(
                name: name,
                bundleID: bundleID,
                version: version,
                category: category,
                isHidden: isHidden,
                containerURL: containerURL,
                containerSource: containerURL != nil ? "LaunchServices" : "Không có"
            )

            if let existing = rawApps[bundleID] {
                if existing.containerURL == nil && candidate.containerURL != nil {
                    rawApps[bundleID] = candidate
                }
            } else {
                rawApps[bundleID] = candidate
            }
        }

        guard !rawApps.isEmpty else {
            return .failure(.unavailable("LaunchServices trả về \(proxies.count) proxy qua \(usedSelector), nhưng không đọc được bundle identifier hợp lệ nào."))
        }

        var mcmIndex: [String: URL] = [:]
        var mcmResolvedCount = 0
        if missingContainers {
            mcmIndex = ContainerLookup.buildIndex()
        }

        let resolvedApps: [InstalledApp] = rawApps.values.map { app in
            if app.containerURL != nil { return app }
            guard let fallback = mcmIndex[app.bundleID] else { return app }
            mcmResolvedCount += 1
            return InstalledApp(
                name: app.name,
                bundleID: app.bundleID,
                version: app.version,
                category: app.category,
                isHidden: app.isHidden,
                containerURL: fallback,
                containerSource: "MCM metadata"
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        let withContainer = resolvedApps.filter { $0.containerURL != nil }.count
        let visibleCount = resolvedApps.filter { !$0.isHidden }.count
        let diagnostics = "API: \(usedSelector) · Tổng: \(resolvedApps.count) (hiện: \(visibleCount)) · Container: \(withContainer)/\(resolvedApps.count) · MCM fallback: \(mcmResolvedCount)"
        return .success(AppInventorySnapshot(apps: resolvedApps, diagnostics: diagnostics))
    }
}

// MARK: - Safe Cache Scanning & Deletion Engine

private enum CacheRootKind: String {
    case caches = "Library/Caches"
    case tmp = "tmp"

    var components: [String] {
        switch self {
        case .caches: return ["Library", "Caches"]
        case .tmp: return ["tmp"]
        }
    }
}

private struct CacheSummary {
    let bytes: Int64
    let files: Int
    let inaccessible: Int
    let skippedSymlinks: Int
}

private enum CacheScanStatus {
    case pending
    case noContainer
    case denied(String)
    case readable(CacheSummary)
    case failed(String)

    var sortBytes: Int64 {
        if case .readable(let summary) = self { return summary.bytes }
        return -1
    }

    var shortDescription: String {
        switch self {
        case .pending: return "Đang quét cache…"
        case .noContainer: return "Không có data container"
        case .denied: return "Không có quyền đọc container"
        case .readable(let summary):
            var text = "Cache: \(formatBytes(summary.bytes)) (\(summary.files) tệp)"
            if summary.inaccessible > 0 {
                text += " · \(summary.inaccessible) lỗi"
            }
            if summary.skippedSymlinks > 0 {
                text += " · bỏ qua \(summary.skippedSymlinks) liên kết"
            }
            return text
        case .failed(let reason): return "Lỗi đọc: \(reason)"
        }
    }
}

private struct DeepCacheItem {
    let id: String
    let appName: String
    let bundleID: String
    let rootKind: CacheRootKind
    let canonicalContainerURL: URL
    let canonicalRootURL: URL
    let targetURL: URL
    let displayName: String
    let relativePath: String
    let bytes: Int64
    let files: Int
    let inaccessible: Int
    let skippedSymlinks: Int
    let isDirectory: Bool
}

private struct DeepScanOutcome {
    let items: [DeepCacheItem]
    let deniedApps: [String]
    let noContainerApps: [String]
    let totalInaccessible: Int
    let totalSkippedSymlinks: Int
}

private struct CacheDeleteReport {
    let deletedFiles: Int
    let skippedSymlinks: Int
    let blockedOutOfScope: Int
    let failedItems: Int
    let sampleError: String?
    let bytesBefore: Int64
    let bytesAfter: Int64

    var estimatedFreed: Int64 { max(0, bytesBefore - bytesAfter) }
}

private enum SafePathGuard {
    static func canonicalURL(_ url: URL) -> URL {
        url.standardizedFileURL.resolvingSymlinksInPath()
    }

    static func isStrictlyInside(_ candidate: URL, root: URL) -> Bool {
        let rootParts = canonicalURL(root).pathComponents
        let candidateParts = canonicalURL(candidate).pathComponents
        guard candidateParts.count > rootParts.count else { return false }
        for idx in 0..<rootParts.count {
            if candidateParts[idx] != rootParts[idx] { return false }
        }
        return true
    }

    static func isValidAllowedRoot(_ root: URL, forContainer container: URL, kind: CacheRootKind) -> Bool {
        let canonicalContainer = canonicalURL(container)
        let expectedRoot = canonicalURL(kind.components.reduce(canonicalContainer) { $0.appendingPathComponent($1, isDirectory: true) })
        return canonicalURL(root).path == expectedRoot.path
    }

    enum StatResult {
        case missing
        case denied(Int32)
        case error(Int32)
        case symlink
        case directory
        case regularFile
        case other
    }

    static func lstatPath(_ path: String) -> StatResult {
        var st = stat()
        if lstat(path, &st) != 0 {
            let err = errno
            if err == ENOENT || err == ENOTDIR { return .missing }
            if err == EACCES || err == EPERM { return .denied(err) }
            return .error(err)
        }
        let kind = st.st_mode & S_IFMT
        if kind == S_IFLNK { return .symlink }
        if kind == S_IFDIR { return .directory }
        if kind == S_IFREG { return .regularFile }
        return .other
    }

    static func isPermissionError(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain && (nsError.code == NSFileReadNoPermissionError || nsError.code == NSFileWriteNoPermissionError) {
            return true
        }
        if nsError.domain == NSPOSIXErrorDomain && (nsError.code == Int(EACCES) || nsError.code == Int(EPERM)) {
            return true
        }
        return false
    }

    static func sizeOfFile(at url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        if let totalAllocated = values.totalFileAllocatedSize, totalAllocated >= 0 {
            return Int64(totalAllocated)
        }
        if let allocated = values.fileAllocatedSize, allocated >= 0 {
            return Int64(allocated)
        }
        if let fileSize = values.fileSize, fileSize >= 0 {
            return Int64(fileSize)
        }
        return 0
    }
}

private enum CacheScanner {
    private static let resourceKeys: [URLResourceKey] = [
        .isRegularFileKey,
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .totalFileAllocatedSizeKey,
        .fileAllocatedSizeKey,
        .fileSizeKey
    ]

    static func scanOverview(for app: InstalledApp) -> CacheScanStatus {
        guard let container = app.containerURL else { return .noContainer }
        let canonicalContainer = SafePathGuard.canonicalURL(container)

        switch SafePathGuard.lstatPath(canonicalContainer.path) {
        case .denied(let code):
            return .denied("POSIX \(code)")
        case .missing:
            return .noContainer
        case .error(let code):
            return .failed("POSIX \(code)")
        case .symlink, .regularFile, .other:
            return .failed("Container không phải thư mục hợp lệ")
        case .directory:
            break
        }

        // Confirm container directory listing works so missing Caches/tmp isn't confused with EPERM.
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: canonicalContainer.path)
        } catch {
            if SafePathGuard.isPermissionError(error) {
                return .denied(error.localizedDescription)
            }
            return .failed(error.localizedDescription)
        }

        var totalBytes: Int64 = 0
        var totalFiles = 0
        var totalInaccessible = 0
        var totalSkippedSymlinks = 0
        var sawReadableRoot = false
        var rootPermissionError: String?

        for kind in [CacheRootKind.caches, CacheRootKind.tmp] {
            let rootURL = kind.components.reduce(canonicalContainer) { $0.appendingPathComponent($1, isDirectory: true) }
            switch SafePathGuard.lstatPath(rootURL.path) {
            case .missing:
                sawReadableRoot = true
                continue
            case .denied(let code):
                rootPermissionError = "Không có quyền truy cập \(kind.rawValue) (POSIX \(code))"
                continue
            case .symlink:
                totalSkippedSymlinks += 1
                continue
            case .error(let code):
                totalInaccessible += 1
                rootPermissionError = "Lỗi đọc \(kind.rawValue) (POSIX \(code))"
                continue
            case .regularFile, .other:
                continue
            case .directory:
                sawReadableRoot = true
            }

            let stats = measureEntry(SafePathGuard.canonicalURL(rootURL), allowedRoot: SafePathGuard.canonicalURL(rootURL))
            totalBytes += stats.bytes
            totalFiles += stats.files
            totalInaccessible += stats.inaccessible
            totalSkippedSymlinks += stats.skippedSymlinks
        }

        if !sawReadableRoot, let rootPermissionError {
            return .denied(rootPermissionError)
        }

        return .readable(CacheSummary(
            bytes: totalBytes,
            files: totalFiles,
            inaccessible: totalInaccessible,
            skippedSymlinks: totalSkippedSymlinks
        ))
    }

    static func deepScan(apps: [InstalledApp]) -> DeepScanOutcome {
        var items: [DeepCacheItem] = []
        var deniedApps: [String] = []
        var noContainerApps: [String] = []
        var totalInaccessible = 0
        var totalSkippedSymlinks = 0

        let fm = FileManager.default

        for app in apps {
            guard let container = app.containerURL else {
                noContainerApps.append(app.name)
                continue
            }
            let canonicalContainer = SafePathGuard.canonicalURL(container)

            do {
                _ = try fm.contentsOfDirectory(atPath: canonicalContainer.path)
            } catch {
                if SafePathGuard.isPermissionError(error) {
                    deniedApps.append(app.name)
                } else {
                    noContainerApps.append(app.name)
                }
                continue
            }

            var appDeniedAll = true
            var appSawAnyRoot = false

            for kind in [CacheRootKind.caches, CacheRootKind.tmp] {
                let rawRoot = kind.components.reduce(canonicalContainer) { $0.appendingPathComponent($1, isDirectory: true) }
                switch SafePathGuard.lstatPath(rawRoot.path) {
                case .missing:
                    appDeniedAll = false
                    appSawAnyRoot = true
                    continue
                case .denied:
                    totalInaccessible += 1
                    continue
                case .symlink:
                    totalSkippedSymlinks += 1
                    continue
                case .error:
                    totalInaccessible += 1
                    continue
                case .regularFile, .other:
                    continue
                case .directory:
                    appDeniedAll = false
                    appSawAnyRoot = true
                }

                let canonicalRoot = SafePathGuard.canonicalURL(rawRoot)
                guard let children = try? fm.contentsOfDirectory(
                    at: canonicalRoot,
                    includingPropertiesForKeys: resourceKeys,
                    options: []
                ) else {
                    totalInaccessible += 1
                    continue
                }

                for child in children {
                    let stat = SafePathGuard.lstatPath(child.path)
                    if case .symlink = stat {
                        totalSkippedSymlinks += 1
                        continue
                    }
                    let canonicalChild = SafePathGuard.canonicalURL(child)
                    guard SafePathGuard.isStrictlyInside(canonicalChild, root: canonicalRoot) else {
                        totalSkippedSymlinks += 1
                        continue
                    }

                    let isDir: Bool
                    switch stat {
                    case .directory: isDir = true
                    case .regularFile: isDir = false
                    case .missing, .other: continue
                    case .denied, .error:
                        totalInaccessible += 1
                        continue
                    case .symlink:
                        totalSkippedSymlinks += 1
                        continue
                    }

                    let stats = measureEntry(canonicalChild, allowedRoot: canonicalRoot)
                    totalInaccessible += stats.inaccessible
                    totalSkippedSymlinks += stats.skippedSymlinks

                    let relPath = "\(kind.rawValue)/\(child.lastPathComponent)"
                    items.append(DeepCacheItem(
                        id: "\(app.bundleID)|\(relPath)",
                        appName: app.name,
                        bundleID: app.bundleID,
                        rootKind: kind,
                        canonicalContainerURL: canonicalContainer,
                        canonicalRootURL: canonicalRoot,
                        targetURL: canonicalChild,
                        displayName: child.lastPathComponent,
                        relativePath: relPath,
                        bytes: stats.bytes,
                        files: stats.files,
                        inaccessible: stats.inaccessible,
                        skippedSymlinks: stats.skippedSymlinks,
                        isDirectory: isDir
                    ))
                }
            }

            if appDeniedAll && !appSawAnyRoot {
                deniedApps.append(app.name)
            }
        }

        items.sort {
            if $0.bytes != $1.bytes { return $0.bytes > $1.bytes }
            if $0.appName != $1.appName {
                return $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending
            }
            return $0.relativePath.localizedCaseInsensitiveCompare($1.relativePath) == .orderedAscending
        }

        return DeepScanOutcome(
            items: items,
            deniedApps: deniedApps,
            noContainerApps: noContainerApps,
            totalInaccessible: totalInaccessible,
            totalSkippedSymlinks: totalSkippedSymlinks
        )
    }

    private static func measureEntry(_ entry: URL, allowedRoot: URL) -> CacheSummary {
        switch SafePathGuard.lstatPath(entry.path) {
        case .symlink:
            return CacheSummary(bytes: 0, files: 0, inaccessible: 0, skippedSymlinks: 1)
        case .missing:
            return CacheSummary(bytes: 0, files: 0, inaccessible: 0, skippedSymlinks: 0)
        case .denied, .error:
            return CacheSummary(bytes: 0, files: 0, inaccessible: 1, skippedSymlinks: 0)
        case .regularFile:
            return CacheSummary(bytes: SafePathGuard.sizeOfFile(at: entry), files: 1, inaccessible: 0, skippedSymlinks: 0)
        case .other:
            return CacheSummary(bytes: 0, files: 0, inaccessible: 0, skippedSymlinks: 0)
        case .directory:
            break
        }

        var bytes: Int64 = 0
        var files = 0
        var inaccessible = 0
        var skippedSymlinks = 0

        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: entry,
            includingPropertiesForKeys: resourceKeys,
            options: [],
            errorHandler: { _, _ in
                inaccessible += 1
                return true
            }
        ) else {
            return CacheSummary(bytes: 0, files: 0, inaccessible: 1, skippedSymlinks: 0)
        }

        for case let fileURL as URL in enumerator {
            let stat = SafePathGuard.lstatPath(fileURL.path)
            if case .symlink = stat {
                skippedSymlinks += 1
                enumerator.skipDescendants()
                continue
            }
            let canonicalFile = SafePathGuard.canonicalURL(fileURL)
            guard SafePathGuard.isStrictlyInside(canonicalFile, root: allowedRoot) else {
                skippedSymlinks += 1
                enumerator.skipDescendants()
                continue
            }
            if case .regularFile = stat {
                bytes += SafePathGuard.sizeOfFile(at: canonicalFile)
                files += 1
            } else if case .denied = stat {
                inaccessible += 1
            } else if case .error = stat {
                inaccessible += 1
            }
        }

        return CacheSummary(bytes: bytes, files: files, inaccessible: inaccessible, skippedSymlinks: skippedSymlinks)
    }
}

private enum CacheCleaner {
    static func deleteSafely(items: [DeepCacheItem], appsForRescan: [InstalledApp]) -> (CacheDeleteReport, DeepScanOutcome) {
        let bytesBefore = items.reduce(Int64(0)) { $0 + $1.bytes }
        var deletedFiles = 0
        var skippedSymlinks = 0
        var blockedOutOfScope = 0
        var failedItems = 0
        var sampleError: String?

        let fm = FileManager.default

        func recordError(_ error: Error) {
            failedItems += 1
            if sampleError == nil {
                sampleError = error.localizedDescription
            }
        }

        func deleteRecursive(entry: URL, allowedRoot: URL) -> Bool {
            let stat = SafePathGuard.lstatPath(entry.path)
            switch stat {
            case .missing:
                return true
            case .symlink:
                skippedSymlinks += 1
                return false
            case .denied, .error:
                failedItems += 1
                if sampleError == nil { sampleError = "Không đủ quyền hoặc lỗi truy cập: \(entry.lastPathComponent)" }
                return false
            case .other:
                skippedSymlinks += 1
                return false
            case .regularFile:
                let canonicalEntry = SafePathGuard.canonicalURL(entry)
                guard SafePathGuard.isStrictlyInside(canonicalEntry, root: allowedRoot) else {
                    blockedOutOfScope += 1
                    return false
                }
                do {
                    try fm.removeItem(atPath: canonicalEntry.path)
                    deletedFiles += 1
                    return true
                } catch {
                    recordError(error)
                    return false
                }
            case .directory:
                let canonicalDir = SafePathGuard.canonicalURL(entry)
                guard SafePathGuard.isStrictlyInside(canonicalDir, root: allowedRoot) else {
                    blockedOutOfScope += 1
                    return false
                }
                let children: [URL]
                do {
                    children = try fm.contentsOfDirectory(at: canonicalDir, includingPropertiesForKeys: nil, options: [])
                } catch {
                    recordError(error)
                    return false
                }
                var allRemoved = true
                for child in children {
                    if !deleteRecursive(entry: child, allowedRoot: allowedRoot) {
                        allRemoved = false
                    }
                }
                if allRemoved {
                    do {
                        try fm.removeItem(atPath: canonicalDir.path)
                        return true
                    } catch {
                        recordError(error)
                        return false
                    }
                }
                return false
            }
        }

        for item in items {
            // Hard allowlist check: must be strictly inside <container>/Library/Caches or <container>/tmp.
            guard SafePathGuard.isValidAllowedRoot(item.canonicalRootURL, forContainer: item.canonicalContainerURL, kind: item.rootKind),
                  SafePathGuard.isStrictlyInside(item.targetURL, root: item.canonicalRootURL) else {
                blockedOutOfScope += 1
                continue
            }
            _ = deleteRecursive(entry: item.targetURL, allowedRoot: item.canonicalRootURL)
        }

        // Re-scan after deletion to report verified remaining size.
        let rescan = CacheScanner.deepScan(apps: appsForRescan)
        let deletedIDs = Set(items.map(\.id))
        let bytesAfter = rescan.items
            .filter { deletedIDs.contains($0.id) }
            .reduce(Int64(0)) { $0 + $1.bytes }

        let report = CacheDeleteReport(
            deletedFiles: deletedFiles,
            skippedSymlinks: skippedSymlinks,
            blockedOutOfScope: blockedOutOfScope,
            failedItems: failedItems,
            sampleError: sampleError,
            bytesBefore: bytesBefore,
            bytesAfter: bytesAfter
        )
        return (report, rescan)
    }
}

// MARK: - Scan Coordination

private final class ScanTokenBox {
    private let lock = NSLock()
    private var value = 0

    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }

    func current() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}

// MARK: - Cache Tab

final class CacheViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private enum SortMode {
        case name
        case cacheDesc
    }

    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let statusLabel = makeLabel("Đang tải danh sách ứng dụng…", size: 13, color: .secondaryLabel)
    private let diagnosticsLabel = makeLabel("", size: 11, color: .tertiaryLabel)
    private let filterControl = UISegmentedControl(items: ["Tất cả", "Người dùng", "Hệ thống"])
    private let searchBar = UISearchBar()
    private let selectVisibleButton = UIButton(type: .system)
    private let clearSelectionButton = UIButton(type: .system)
    private let showHiddenButton = UIButton(type: .system)
    private let deepScanButton = UIButton(type: .system)
    private let activityIndicator = UIActivityIndicatorView(style: .medium)

    private var allApps: [InstalledApp] = []
    private var filteredApps: [InstalledApp] = []
    private var selectedIDs = Set<String>()
    private var scanStatuses: [String: CacheScanStatus] = [:]
    private var sortMode: SortMode = .cacheDesc
    private var showHiddenApps = false
    private var hasLoadedOnce = false

    private let scanToken = ScanTokenBox()
    private let scanQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.shin.xoabonho.cache-overview"
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .utility
        return queue
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Cache"
        view.backgroundColor = .systemGroupedBackground

        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: sortTitle(),
            style: .plain,
            target: self,
            action: #selector(toggleSortMode)
        )
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .refresh,
            target: self,
            action: #selector(reloadInventoryAndScan)
        )

        filterControl.selectedSegmentIndex = 0
        filterControl.addTarget(self, action: #selector(filterChanged), for: .valueChanged)

        searchBar.placeholder = "Tìm tên ứng dụng hoặc bundle ID"
        searchBar.searchBarStyle = .minimal
        searchBar.delegate = self

        table.dataSource = self
        table.delegate = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 60

        configureCompactButton(selectVisibleButton, title: "Chọn đang hiện", action: #selector(selectVisible))
        configureCompactButton(clearSelectionButton, title: "Bỏ chọn", action: #selector(clearSelection))
        configureCompactButton(showHiddenButton, title: "Hiện app ẩn", action: #selector(toggleHiddenApps))
        updateShowHiddenButton()

        let actionsRow = UIStackView(arrangedSubviews: [selectVisibleButton, clearSelectionButton, UIView(), showHiddenButton])
        actionsRow.axis = .horizontal
        actionsRow.spacing = 8
        actionsRow.alignment = .center

        let statusRow = UIStackView(arrangedSubviews: [activityIndicator, statusLabel])
        statusRow.axis = .horizontal
        statusRow.spacing = 8
        statusRow.alignment = .center

        var ctaConfig = UIButton.Configuration.filled()
        ctaConfig.cornerStyle = .medium
        ctaConfig.title = "Quét sâu & chọn mục xoá"
        deepScanButton.configuration = ctaConfig
        deepScanButton.addTarget(self, action: #selector(openDeepScan), for: .touchUpInside)
        deepScanButton.heightAnchor.constraint(equalToConstant: 46).isActive = true

        let headerStack = UIStackView(arrangedSubviews: [
            statusRow,
            diagnosticsLabel,
            filterControl,
            searchBar,
            actionsRow
        ])
        headerStack.axis = .vertical
        headerStack.spacing = 6
        headerStack.translatesAutoresizingMaskIntoConstraints = false

        let mainStack = UIStackView(arrangedSubviews: [headerStack, table, deepScanButton])
        mainStack.axis = .vertical
        mainStack.spacing = 8
        mainStack.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(mainStack)
        NSLayoutConstraint.activate([
            mainStack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            mainStack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            mainStack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            mainStack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])

        updateActionButtons()
        reloadInventoryAndScan()
    }

    deinit {
        scanToken.next()
        scanQueue.cancelAllOperations()
    }

    private func configureCompactButton(_ button: UIButton, title: String, action: Selector) {
        var config = UIButton.Configuration.plain()
        config.title = title
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .systemFont(ofSize: 13, weight: .medium)
            return outgoing
        }
        button.configuration = config
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    private func sortTitle() -> String {
        sortMode == .cacheDesc ? "Sắp xếp: Cache ↓" : "Sắp xếp: Tên A–Z"
    }

    private func updateShowHiddenButton() {
        var config = showHiddenButton.configuration ?? .plain()
        config.title = showHiddenApps ? "Đang hiện app ẩn" : "Hiện app ẩn"
        config.baseForegroundColor = showHiddenApps ? .systemOrange : .secondaryLabel
        showHiddenButton.configuration = config
    }

    private func updateActionButtons() {
        let count = selectedIDs.count
        var config = deepScanButton.configuration ?? .filled()
        config.title = count > 0 ? "Quét sâu & xoá (\(count) app)" : "Chọn ứng dụng để quét sâu"
        deepScanButton.configuration = config
        deepScanButton.isEnabled = count > 0
        clearSelectionButton.isEnabled = count > 0
        selectVisibleButton.isEnabled = !filteredApps.isEmpty
    }

    @objc private func reloadInventoryAndScan() {
        let token = scanToken.next()
        scanQueue.cancelAllOperations()
        activityIndicator.startAnimating()
        statusLabel.text = "Đang liệt kê ứng dụng đã cài…"
        diagnosticsLabel.text = ""

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = AppInventory.load()
            DispatchQueue.main.async {
                guard let self, self.scanToken.current() == token else { return }
                self.hasLoadedOnce = true
                switch result {
                case .success(let snapshot):
                    self.allApps = snapshot.apps
                    let validIDs = Set(snapshot.apps.map(\.bundleID))
                    self.selectedIDs.formIntersection(validIDs)
                    self.scanStatuses = Dictionary(uniqueKeysWithValues: snapshot.apps.map { app in
                        (app.bundleID, app.containerURL == nil ? .noContainer : .pending)
                    })
                    self.diagnosticsLabel.text = snapshot.diagnostics
                    self.applyFilterAndSort(reloadTable: true)
                    self.startOverviewScans(for: snapshot.apps, token: token)

                case .failure(let error):
                    self.activityIndicator.stopAnimating()
                    self.allApps = []
                    self.filteredApps = []
                    self.selectedIDs.removeAll()
                    self.statusLabel.text = error.localizedDescription
                    self.updateEmptyState(message: error.localizedDescription)
                    self.updateActionButtons()
                    self.table.reloadData()
                }
            }
        }
    }

    private func startOverviewScans(for apps: [InstalledApp], token: Int) {
        let targets = apps.filter { $0.containerURL != nil }
        guard !targets.isEmpty else {
            refreshOverviewBanner()
            return
        }

        var pendingRefresh = false
        let flushUI: () -> Void = { [weak self] in
            guard let self, self.scanToken.current() == token else { return }
            pendingRefresh = false
            self.applyFilterAndSort(reloadTable: true)
            self.refreshOverviewBanner()
        }

        for app in targets {
            let op = BlockOperation()
            op.addExecutionBlock { [weak self, weak op] in
                guard op?.isCancelled == false,
                      self?.scanToken.current() == token else { return }
                let status = CacheScanner.scanOverview(for: app)
                DispatchQueue.main.async {
                    guard let self, self.scanToken.current() == token else { return }
                    self.scanStatuses[app.bundleID] = status
                    let stillPending = self.scanStatuses.values.contains {
                        if case .pending = $0 { return true }
                        return false
                    }
                    if !stillPending {
                        flushUI()
                    } else if !pendingRefresh {
                        pendingRefresh = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: flushUI)
                    }
                }
            }
            scanQueue.addOperation(op)
        }
    }

    private func refreshOverviewBanner() {
        let withContainer = allApps.filter { $0.containerURL != nil }
        guard !withContainer.isEmpty else {
            activityIndicator.stopAnimating()
            statusLabel.text = "Phát hiện \(allApps.count) app nhưng chưa app nào có container URL."
            return
        }

        var done = 0
        var readable = 0
        var denied = 0
        var failed = 0
        var totalBytes: Int64 = 0

        for app in withContainer {
            switch scanStatuses[app.bundleID] ?? .pending {
            case .pending:
                continue
            case .readable(let summary):
                done += 1
                readable += 1
                totalBytes += summary.bytes
            case .denied:
                done += 1
                denied += 1
            case .failed:
                done += 1
                failed += 1
            case .noContainer:
                done += 1
            }
        }

        let total = withContainer.count
        if done < total {
            activityIndicator.startAnimating()
            statusLabel.text = "Đang quét cache \(done)/\(total) app · Tạm tính: \(formatBytes(totalBytes))"
        } else {
            activityIndicator.stopAnimating()
            var summary = "Đã quét \(done) app · Đọc được: \(readable) · Từ chối quyền: \(denied)"
            if failed > 0 { summary += " · Lỗi: \(failed)" }
            summary += " · Tổng Library/Caches + tmp: \(formatBytes(totalBytes))"
            statusLabel.text = summary
        }
    }

    private func applyFilterAndSort(reloadTable: Bool) {
        let query = searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let categoryIndex = filterControl.selectedSegmentIndex

        var result = allApps.filter { app in
            if !showHiddenApps && app.isHidden { return false }
            if categoryIndex == 1 && app.category != .user { return false }
            if categoryIndex == 2 && app.category != .system { return false }
            if !query.isEmpty {
                return app.name.localizedCaseInsensitiveContains(query)
                    || app.bundleID.localizedCaseInsensitiveContains(query)
            }
            return true
        }

        switch sortMode {
        case .name:
            result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .cacheDesc:
            result.sort { lhs, rhs in
                let lb = scanStatuses[lhs.bundleID]?.sortBytes ?? -1
                let rb = scanStatuses[rhs.bundleID]?.sortBytes ?? -1
                if lb != rb { return lb > rb }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }

        filteredApps = result
        updateEmptyState()
        updateActionButtons()
        if reloadTable {
            table.reloadData()
        }
    }

    private func updateEmptyState(message: String? = nil) {
        guard filteredApps.isEmpty else {
            table.backgroundView = nil
            return
        }
        let text: String
        if let message {
            text = message
        } else if !hasLoadedOnce {
            text = "Đang tải danh sách ứng dụng…"
        } else if !(searchBar.text?.isEmpty ?? true) {
            text = "Không tìm thấy ứng dụng phù hợp."
        } else {
            text = "Không có ứng dụng nào trong bộ lọc này."
        }
        let label = makeLabel(text, size: 14, color: .secondaryLabel)
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = true
        table.backgroundView = label
    }

    @objc private func filterChanged() {
        applyFilterAndSort(reloadTable: true)
    }

    @objc private func toggleSortMode() {
        sortMode = (sortMode == .cacheDesc) ? .name : .cacheDesc
        navigationItem.leftBarButtonItem?.title = sortTitle()
        applyFilterAndSort(reloadTable: true)
    }

    @objc private func toggleHiddenApps() {
        showHiddenApps.toggle()
        updateShowHiddenButton()
        applyFilterAndSort(reloadTable: true)
    }

    @objc private func selectVisible() {
        for app in filteredApps {
            selectedIDs.insert(app.bundleID)
        }
        updateActionButtons()
        table.reloadData()
    }

    @objc private func clearSelection() {
        selectedIDs.removeAll()
        updateActionButtons()
        table.reloadData()
    }

    @objc private func openDeepScan() {
        let targets = allApps.filter { selectedIDs.contains($0.bundleID) }
        guard !targets.isEmpty else { return }
        let detailVC = CacheDeepScanViewController(apps: targets) { [weak self] updatedApps in
            guard let self else { return }
            let token = self.scanToken.current()
            self.startOverviewScans(for: updatedApps, token: token)
        }
        navigationController?.pushViewController(detailVC, animated: true)
    }

    // MARK: UITableViewDataSource & Delegate

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        filteredApps.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let identifier = "InstalledAppCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: identifier)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: identifier)
        configureCell(cell, with: filteredApps[indexPath.row])
        return cell
    }

    private func configureCell(_ cell: UITableViewCell, with app: InstalledApp) {
        let status = scanStatuses[app.bundleID] ?? .pending
        cell.imageView?.image = UIImage(systemName: app.category == .system ? "gearshape.fill" : "app.fill")
        cell.imageView?.tintColor = app.isHidden ? .systemOrange : (app.category == .system ? .secondaryLabel : .systemBlue)

        let titleSuffix = app.isHidden ? " (Ẩn)" : ""
        cell.textLabel?.text = "\(app.name)\(titleSuffix)"
        cell.textLabel?.font = .systemFont(ofSize: 16, weight: .medium)

        cell.detailTextLabel?.numberOfLines = 2
        cell.detailTextLabel?.font = .systemFont(ofSize: 12)
        cell.detailTextLabel?.text = "\(app.bundleID) · \(app.category.rawValue) · v\(app.version)\n\(status.shortDescription)"

        switch status {
        case .readable(let summary):
            cell.detailTextLabel?.textColor = summary.bytes > 0 ? .systemBlue : .secondaryLabel
        case .denied, .failed:
            cell.detailTextLabel?.textColor = .systemOrange
        case .pending, .noContainer:
            cell.detailTextLabel?.textColor = .secondaryLabel
        }

        cell.accessoryType = selectedIDs.contains(app.bundleID) ? .checkmark : .none
        cell.selectionStyle = .default
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        // Toggle directly and deselect immediately so UIKit selection never fights selectedIDs.
        tableView.deselectRow(at: indexPath, animated: true)
        let app = filteredApps[indexPath.row]
        if selectedIDs.contains(app.bundleID) {
            selectedIDs.remove(app.bundleID)
        } else {
            selectedIDs.insert(app.bundleID)
        }
        if let cell = tableView.cellForRow(at: indexPath) {
            configureCell(cell, with: app)
        }
        updateActionButtons()
    }
}

extension CacheViewController: UISearchBarDelegate {
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        applyFilterAndSort(reloadTable: true)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        searchBar.resignFirstResponder()
    }
}

// MARK: - Deep Scan & Safe Delete Screen

final class CacheDeepScanViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let targetApps: [InstalledApp]
    private let onDidModifyCache: ([InstalledApp]) -> Void

    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let statusLabel = makeLabel("Đang quét sâu Library/Caches và tmp…", size: 13, color: .secondaryLabel)
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let selectAllButton = UIButton(type: .system)
    private let clearAllButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)

    private var items: [DeepCacheItem] = []
    private var selectedItemIDs = Set<String>()
    private var isBusy = false

    fileprivate init(apps: [InstalledApp], onDidModifyCache: @escaping ([InstalledApp]) -> Void) {
        self.targetApps = apps
        self.onDidModifyCache = onDidModifyCache
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Quét sâu (\(targetApps.count) app)"
        view.backgroundColor = .systemGroupedBackground

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .refresh,
            target: self,
            action: #selector(runDeepScan)
        )

        let statusRow = UIStackView(arrangedSubviews: [activityIndicator, statusLabel])
        statusRow.axis = .horizontal
        statusRow.spacing = 8
        statusRow.alignment = .center

        let safetyNote = makeLabel(
            "Chỉ quét và xoá bên trong Library/Caches và tmp (loại trừ Documents, Preferences, Application Support, Keychain, Cookies, HTTPStorages). Bỏ qua symlink.",
            size: 12,
            color: .secondaryLabel
        )

        selectAllButton.setTitle("Chọn tất cả", for: .normal)
        selectAllButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        selectAllButton.addTarget(self, action: #selector(selectAllItems), for: .touchUpInside)

        clearAllButton.setTitle("Bỏ chọn hết", for: .normal)
        clearAllButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        clearAllButton.addTarget(self, action: #selector(clearAllItems), for: .touchUpInside)

        let actionsRow = UIStackView(arrangedSubviews: [selectAllButton, clearAllButton, UIView()])
        actionsRow.axis = .horizontal
        actionsRow.spacing = 16

        table.dataSource = self
        table.delegate = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 62

        var deleteConfig = UIButton.Configuration.filled()
        deleteConfig.baseBackgroundColor = .systemRed
        deleteConfig.cornerStyle = .medium
        deleteConfig.title = "Xoá an toàn mục đã chọn"
        deleteButton.configuration = deleteConfig
        deleteButton.addTarget(self, action: #selector(confirmDelete), for: .touchUpInside)
        deleteButton.heightAnchor.constraint(equalToConstant: 46).isActive = true

        let stack = UIStackView(arrangedSubviews: [statusRow, safetyNote, actionsRow, table, deleteButton])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])

        updateButtons()
        runDeepScan()
    }

    private func updateButtons() {
        let selectedItems = items.filter { selectedItemIDs.contains($0.id) }
        let selectedBytes = selectedItems.reduce(Int64(0)) { $0 + $1.bytes }
        var config = deleteButton.configuration ?? .filled()
        config.baseBackgroundColor = .systemRed
        if selectedItems.isEmpty {
            config.title = "Chọn mục cache để xoá"
        } else {
            config.title = "Xoá an toàn \(selectedItems.count) mục (\(formatBytes(selectedBytes)))"
        }
        deleteButton.configuration = config
        deleteButton.isEnabled = !isBusy && !selectedItems.isEmpty
        selectAllButton.isEnabled = !isBusy && !items.isEmpty
        clearAllButton.isEnabled = !isBusy && !selectedItemIDs.isEmpty
        navigationItem.rightBarButtonItem?.isEnabled = !isBusy
    }

    private func applyDeepScanOutcome(_ outcome: DeepScanOutcome, selectAll: Bool, customStatus: String? = nil) {
        items = outcome.items
        if selectAll {
            selectedItemIDs = Set(outcome.items.map(\.id))
        } else {
            let valid = Set(outcome.items.map(\.id))
            selectedItemIDs.formIntersection(valid)
        }

        if let customStatus {
            statusLabel.text = customStatus
        } else {
            let totalBytes = outcome.items.reduce(Int64(0)) { $0 + $1.bytes }
            let totalFiles = outcome.items.reduce(0) { $0 + $1.files }
            var parts: [String] = [
                "Tìm thấy \(outcome.items.count) mục (\(totalFiles) tệp · \(formatBytes(totalBytes)))"
            ]
            if !outcome.deniedApps.isEmpty {
                parts.append("Không có quyền: \(outcome.deniedApps.count) app")
            }
            if !outcome.noContainerApps.isEmpty {
                parts.append("Không có container: \(outcome.noContainerApps.count) app")
            }
            if outcome.totalSkippedSymlinks > 0 {
                parts.append("Bỏ qua \(outcome.totalSkippedSymlinks) symlink")
            }
            if outcome.totalInaccessible > 0 {
                parts.append("\(outcome.totalInaccessible) lỗi đọc")
            }
            statusLabel.text = parts.joined(separator: " · ")
        }

        if outcome.items.isEmpty {
            let emptyText = !outcome.deniedApps.isEmpty
                ? "Không có quyền đọc container của: \(outcome.deniedApps.joined(separator: ", "))."
                : "Không còn mục cache nào trong Library/Caches hoặc tmp của các ứng dụng đã chọn."
            let label = makeLabel(emptyText, size: 14, color: .secondaryLabel)
            label.textAlignment = .center
            label.translatesAutoresizingMaskIntoConstraints = true
            table.backgroundView = label
        } else {
            table.backgroundView = nil
        }

        table.reloadData()
        updateButtons()
    }

    @objc private func runDeepScan() {
        guard !isBusy else { return }
        isBusy = true
        activityIndicator.startAnimating()
        statusLabel.text = "Đang quét sâu \(targetApps.count) ứng dụng…"
        updateButtons()

        let apps = targetApps
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = CacheScanner.deepScan(apps: apps)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isBusy = false
                self.activityIndicator.stopAnimating()
                self.applyDeepScanOutcome(outcome, selectAll: true)
            }
        }
    }

    @objc private func selectAllItems() {
        selectedItemIDs = Set(items.map(\.id))
        table.reloadData()
        updateButtons()
    }

    @objc private func clearAllItems() {
        selectedItemIDs.removeAll()
        table.reloadData()
        updateButtons()
    }

    @objc private func confirmDelete() {
        let targets = items.filter { selectedItemIDs.contains($0.id) }
        guard !targets.isEmpty, !isBusy else { return }

        let uniqueApps = Set(targets.map(\.bundleID)).count
        let totalFiles = targets.reduce(0) { $0 + $1.files }
        let totalBytes = targets.reduce(Int64(0)) { $0 + $1.bytes }

        let message = """
        Ứng dụng: \(uniqueApps)
        Mục cache: \(targets.count) (\(totalFiles) tệp)
        Ước tính: \(formatBytes(totalBytes))
        Phạm vi: chỉ xoá nội dung bên trong Library/Caches và tmp.

        Một số ứng dụng có thể tải lại dữ liệu mạng hoặc mất dữ liệu tạm; ứng dụng khác sẽ không bị ép đóng.
        """

        let alert = UIAlertController(title: "Xác nhận xoá an toàn cache?", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Huỷ", style: .cancel))
        alert.addAction(UIAlertAction(title: "Xoá an toàn", style: .destructive) { [weak self] _ in
            self?.performSafeDeletion(targets)
        })
        present(alert, animated: true)
    }

    private func performSafeDeletion(_ targets: [DeepCacheItem]) {
        isBusy = true
        activityIndicator.startAnimating()
        statusLabel.text = "Đang xoá an toàn \(targets.count) mục và quét lại xác minh…"
        updateButtons()

        let apps = targetApps
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let (report, rescan) = CacheCleaner.deleteSafely(items: targets, appsForRescan: apps)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isBusy = false
                self.activityIndicator.stopAnimating()

                var summaryLines: [String] = [
                    "Trước xoá: \(formatBytes(report.bytesBefore)) → Sau quét lại: \(formatBytes(report.bytesAfter))",
                    "Ước tính đã giải phóng: \(formatBytes(report.estimatedFreed))",
                    "Đã xoá: \(report.deletedFiles) tệp"
                ]
                if report.skippedSymlinks > 0 {
                    summaryLines.append("Bỏ qua (symlink/không phải file thường): \(report.skippedSymlinks)")
                }
                if report.blockedOutOfScope > 0 {
                    summaryLines.append("Chặn ngoài phạm vi an toàn: \(report.blockedOutOfScope)")
                }
                if report.failedItems > 0 {
                    let errDetail = report.sampleError.map { " (\($0))" } ?? ""
                    summaryLines.append("Không xoá được/đang khoá: \(report.failedItems)\(errDetail)")
                }

                let statusText = "Hoàn tất · Đã xoá \(report.deletedFiles) tệp · Giải phóng ~\(formatBytes(report.estimatedFreed)) · Còn lại: \(formatBytes(report.bytesAfter))"
                self.applyDeepScanOutcome(rescan, selectAll: false, customStatus: statusText)
                self.onDidModifyCache(apps)

                let resultAlert = UIAlertController(
                    title: "Kết quả xoá & quét lại",
                    message: summaryLines.joined(separator: "\n"),
                    preferredStyle: .alert
                )
                resultAlert.addAction(UIAlertAction(title: "Đóng", style: .default))
                self.present(resultAlert, animated: true)
            }
        }
    }

    // MARK: UITableViewDataSource & Delegate

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let identifier = "DeepCacheItemCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: identifier)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: identifier)
        configureCell(cell, with: items[indexPath.row])
        return cell
    }

    private func configureCell(_ cell: UITableViewCell, with item: DeepCacheItem) {
        cell.imageView?.image = UIImage(systemName: item.isDirectory ? "folder.fill" : "doc.fill")
        cell.imageView?.tintColor = item.rootKind == .tmp ? .systemOrange : .systemBlue
        cell.textLabel?.text = "\(item.appName) — \(item.displayName)"
        cell.textLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        cell.detailTextLabel?.numberOfLines = 2
        cell.detailTextLabel?.font = .systemFont(ofSize: 12)
        cell.detailTextLabel?.textColor = .secondaryLabel
        var detail = "\(item.relativePath)\n\(formatBytes(item.bytes)) · \(item.files) tệp"
        if item.skippedSymlinks > 0 { detail += " · bỏ qua \(item.skippedSymlinks) symlink" }
        if item.inaccessible > 0 { detail += " · \(item.inaccessible) lỗi" }
        cell.detailTextLabel?.text = detail
        cell.accessoryType = selectedItemIDs.contains(item.id) ? .checkmark : .none
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard !isBusy else { return }
        let item = items[indexPath.row]
        if selectedItemIDs.contains(item.id) {
            selectedItemIDs.remove(item.id)
        } else {
            selectedItemIDs.insert(item.id)
        }
        if let cell = tableView.cellForRow(at: indexPath) {
            configureCell(cell, with: item)
        }
        updateButtons()
    }
}

// MARK: - RAM Tab

final class MemoryViewController: UIViewController {
    private let details = makeLabel("Đang đo bộ nhớ tiến trình…", size: 18, weight: .medium)
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "RAM"
        view.backgroundColor = .systemGroupedBackground
        let refresh = UIButton(type: .system)
        refresh.setTitle("Cập nhật số liệu", for: .normal)
        refresh.addTarget(self, action: #selector(refreshStats), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [
            makeLabel("Theo dõi bộ nhớ", size: 24, weight: .bold),
            details,
            refresh,
            makeLabel("iOS tự quản lý RAM toàn hệ thống. Không ép đóng app khác hoặc giả lập giải phóng RAM.", size: 14, color: .secondaryLabel)
        ])
        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 28)
        ])
        refreshStats()
    }
    @objc private func refreshStats() {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            details.text = "Không đọc được RAM của tiến trình."
            return
        }
        let resident = ByteCountFormatter.string(fromByteCount: Int64(info.resident_size), countStyle: .memory)
        let available = os_proc_available_memory()
        details.text = "RAM resident của Xoabonho: \(resident)\nBộ nhớ app còn có thể cấp phát: \(ByteCountFormatter.string(fromByteCount: Int64(available), countStyle: .memory))\nKhông phải RAM trống toàn hệ thống."
    }
}
