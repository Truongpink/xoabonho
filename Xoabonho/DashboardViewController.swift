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

// MARK: - Runtime Capabilities & Entitlements Probe

private struct RuntimeCapabilities {
    let uid: uid_t
    let euid: uid_t
    let noSandbox: Bool?
    let appDataContainers: Bool?
    let canMapLSDatabase: Bool?
    let platformApplication: Bool?
    let dataRootAccess: String

    var summaryLine: String {
        func flag(_ value: Bool?) -> String {
            switch value {
            case .some(true): return "OK"
            case .some(false): return "NO"
            case .none: return "?"
            }
        }
        return "uid=\(uid)/\(euid) · no-sandbox:\(flag(noSandbox)) · AppData:\(flag(appDataContainers)) · LS:\(flag(canMapLSDatabase)) · platform:\(flag(platformApplication)) · DataRoot:\(dataRootAccess)"
    }

    static func probe() -> RuntimeCapabilities {
        let uid = getuid()
        let euid = geteuid()

        typealias SecTaskCreateFn = @convention(c) (CFAllocator?) -> UnsafeMutableRawPointer?
        typealias SecTaskCopyValFn = @convention(c) (UnsafeMutableRawPointer, CFString, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> UnsafeMutableRawPointer?

        var noSandbox: Bool?
        var appDataContainers: Bool?
        var canMapLSDatabase: Bool?
        var platformApplication: Bool?

        if let handle = dlopen(nil, RTLD_NOW),
           let createSym = dlsym(handle, "SecTaskCreateFromSelf"),
           let copySym = dlsym(handle, "SecTaskCopyValueForEntitlement") {
            let createFn = unsafeBitCast(createSym, to: SecTaskCreateFn.self)
            let copyFn = unsafeBitCast(copySym, to: SecTaskCopyValFn.self)
            if let taskPtr = createFn(kCFAllocatorDefault) {
                defer { Unmanaged<AnyObject>.fromOpaque(taskPtr).release() }
                func readBool(_ key: String) -> Bool? {
                    guard let valPtr = copyFn(taskPtr, key as CFString, nil) else { return false }
                    let obj = Unmanaged<AnyObject>.fromOpaque(valPtr).takeRetainedValue()
                    if let num = obj as? NSNumber { return num.boolValue }
                    return nil
                }
                noSandbox = readBool("com.apple.private.security.no-sandbox")
                appDataContainers = readBool("com.apple.private.security.storage.AppDataContainers")
                canMapLSDatabase = readBool("com.apple.private.coreservices.canmaplsdatabase")
                platformApplication = readBool("platform-application")
            }
        }

        let dataRootPath = "/var/mobile/Containers/Data/Application"
        let dataRootAccess: String
        if let dir = opendir(dataRootPath) {
            closedir(dir)
            dataRootAccess = "đọc được"
        } else {
            let err = errno
            dataRootAccess = "lỗi \(err) (\(String(cString: strerror(err))))"
        }

        return RuntimeCapabilities(
            uid: uid,
            euid: euid,
            noSandbox: noSandbox,
            appDataContainers: appDataContainers,
            canMapLSDatabase: canMapLSDatabase,
            platformApplication: platformApplication,
            dataRootAccess: dataRootAccess
        )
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
    let groupContainerURLs: [URL]
    let containerSource: String

    var hasAnyContainer: Bool {
        containerURL != nil || !groupContainerURLs.isEmpty
    }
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

private func isLikelyDataContainerURL(_ url: URL) -> Bool {
    guard url.isFileURL else { return false }
    let path = url.standardizedFileURL.path
    if path.isEmpty || path == "/" { return false }
    // Guard against LSApplicationProxy.containerURL returning the .app bundle container instead of data container.
    if path.contains("/Containers/Bundle/") || path.hasPrefix("/Applications/") || path.hasPrefix("/System/Applications/") {
        return false
    }
    if url.pathExtension.lowercased() == "app" {
        return false
    }
    return true
}

private enum ContainerLookup {
    private static let containerRoots = [
        "/var/mobile/Containers/Data/Application",
        "/var/containers/Data/System"
    ]

    struct IndexResult {
        let index: [String: URL]
        let errors: [String]
    }

    // Read-only fallback used by TrollStore tools when LaunchServices omits dataContainerURL.
    static func buildIndex() -> IndexResult {
        var index: [String: URL] = [:]
        var errors: [String] = []
        let fm = FileManager.default

        for rootPath in containerRoots {
            guard let dir = opendir(rootPath) else {
                let err = errno
                if err != ENOENT {
                    errors.append("\(rootPath): errno \(err)")
                }
                continue
            }
            defer { closedir(dir) }

            let rootURL = URL(fileURLWithPath: rootPath, isDirectory: true)
            while let entry = readdir(dir) {
                guard let name = SafePathGuard.entryName(from: entry) else { continue }
                let containerURL = rootURL.appendingPathComponent(name, isDirectory: true)
                let metadataURL = containerURL.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
                guard let data = try? Data(contentsOf: metadataURL),
                      let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                      let identifier = plist["MCMMetadataIdentifier"] as? String,
                      !identifier.isEmpty else { continue }
                if index[identifier] == nil && fm.fileExists(atPath: containerURL.path) {
                    index[identifier] = containerURL
                }
            }
        }
        return IndexResult(index: index, errors: errors)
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
        let caps = RuntimeCapabilities.probe()

        guard launchServicesFramework != nil else {
            let reason = dlerror().map { String(cString: $0) } ?? "không rõ nguyên nhân"
            return .failure(.unavailable("Không nạp được MobileCoreServices: \(reason)\n\(caps.summaryLine)"))
        }

        guard let workspaceClass = NSClassFromString("LSApplicationWorkspace"),
              let defaultMethod = class_getClassMethod(workspaceClass, NSSelectorFromString("defaultWorkspace")) else {
            return .failure(.unavailable("Không tìm thấy LSApplicationWorkspace.defaultWorkspace sau khi nạp framework.\n\(caps.summaryLine)"))
        }

        typealias DefaultIMP = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
        let defaultIMP = unsafeBitCast(method_getImplementation(defaultMethod), to: DefaultIMP.self)
        guard let workspace = defaultIMP(workspaceClass, NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject else {
            return .failure(.unavailable("Không tạo được LaunchServices workspace.\n\(caps.summaryLine)"))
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
            return .failure(.unavailable("LaunchServices hoạt động nhưng không liệt kê được ứng dụng (\(status); type 0: \(type0Count); type 1: \(type1Count)).\n\(caps.summaryLine)"))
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

        func groupURLs(from object: NSObject) -> [URL] {
            guard let rawDict = objectValue(object, selector: "groupContainerURLs") as? NSDictionary else {
                return []
            }
            var seen = Set<String>()
            var urls: [URL] = []
            for value in rawDict.allValues {
                let candidate = (value as? URL) ?? (value as? NSURL).map { $0 as URL }
                guard let url = candidate, isLikelyDataContainerURL(url) else { continue }
                let canonical = SafePathGuard.canonicalURL(url)
                if seen.insert(canonical.path).inserted {
                    urls.append(canonical)
                }
            }
            return urls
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
            let recordObj = objectValue(object, selector: "correspondingApplicationRecord") as? NSObject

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
                guard let recordObj else { return false }
                return containsHiddenTag(objectValue(recordObj, selector: "appTags")) || boolValue(recordObj, selector: "isLaunchProhibited")
            }()
            let launchProhibited = boolValue(object, selector: "isLaunchProhibited")
            let isWebApp = bundleID.range(of: "com.apple.webapp", options: .caseInsensitive) != nil
            let isHidden = appTagsHidden || bundleTagsHidden || recordHidden || launchProhibited || isWebApp

            // Strictly pick a data container (never mistake a .app bundle container for dataContainerURL).
            var containerURL: URL?
            var containerSource = "Không có"
            if let direct = urlValue(object, selector: "dataContainerURL"), isLikelyDataContainerURL(direct) {
                containerURL = direct
                containerSource = "LaunchServices"
            } else if let recordObj,
                      let recordData = urlValue(recordObj, selector: "dataContainerURL"),
                      isLikelyDataContainerURL(recordData) {
                containerURL = recordData
                containerSource = "LSRecord"
            } else if let fallback = urlValue(object, selector: "containerURL"), isLikelyDataContainerURL(fallback) {
                containerURL = fallback
                containerSource = "LSContainer"
            }
            if containerURL == nil { missingContainers = true }

            var groups = groupURLs(from: object)
            if groups.isEmpty, let recordObj {
                groups = groupURLs(from: recordObj)
            }

            let version = stringValue(object, selector: "shortVersionString") ?? "Không rõ"
            let candidate = InstalledApp(
                name: name,
                bundleID: bundleID,
                version: version,
                category: category,
                isHidden: isHidden,
                containerURL: containerURL,
                groupContainerURLs: groups,
                containerSource: containerSource
            )

            if let existing = rawApps[bundleID] {
                let mergedContainer = existing.containerURL ?? candidate.containerURL
                let mergedSource = existing.containerURL != nil ? existing.containerSource : candidate.containerSource
                var mergedGroups = existing.groupContainerURLs
                let existingGroupPaths = Set(mergedGroups.map(\.path))
                for group in candidate.groupContainerURLs where !existingGroupPaths.contains(group.path) {
                    mergedGroups.append(group)
                }
                rawApps[bundleID] = InstalledApp(
                    name: existing.name,
                    bundleID: bundleID,
                    version: existing.version,
                    category: existing.category,
                    isHidden: existing.isHidden && candidate.isHidden,
                    containerURL: mergedContainer,
                    groupContainerURLs: mergedGroups,
                    containerSource: mergedSource
                )
            } else {
                rawApps[bundleID] = candidate
            }
        }

        guard !rawApps.isEmpty else {
            return .failure(.unavailable("LaunchServices trả về \(proxies.count) proxy qua \(usedSelector), nhưng không đọc được bundle identifier hợp lệ nào.\n\(caps.summaryLine)"))
        }

        var mcmIndex: [String: URL] = [:]
        var mcmErrors: [String] = []
        var mcmResolvedCount = 0
        if missingContainers {
            let lookup = ContainerLookup.buildIndex()
            mcmIndex = lookup.index
            mcmErrors = lookup.errors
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
                groupContainerURLs: app.groupContainerURLs,
                containerSource: "MCM metadata"
            )
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        let withContainer = resolvedApps.filter { $0.hasAnyContainer }.count
        let totalGroups = resolvedApps.reduce(0) { $0 + $1.groupContainerURLs.count }
        let visibleCount = resolvedApps.filter { !$0.isHidden }.count
        var diagParts = [
            "API: \(usedSelector)",
            "App: \(resolvedApps.count) (hiện: \(visibleCount))",
            "Container: \(withContainer)/\(resolvedApps.count)",
            "AppGroup: \(totalGroups)",
            "MCM: \(mcmResolvedCount)"
        ]
        if !mcmErrors.isEmpty {
            diagParts.append("MCM lỗi: \(mcmErrors.joined(separator: "; "))")
        }
        let diagnostics = "\(diagParts.joined(separator: " · "))\n\(caps.summaryLine)"
        return .success(AppInventorySnapshot(apps: resolvedApps, diagnostics: diagnostics))
    }
}

// MARK: - Safe Cache Scanning & Deletion Engine

private enum CacheRootKind: String {
    case caches = "Library/Caches"
    case tmp = "tmp"
    case snapshots = "Library/SplashBoard/Snapshots"
    case groupCaches = "AppGroup/Library/Caches"
    case groupTmp = "AppGroup/tmp"

    var components: [String] {
        switch self {
        case .caches, .groupCaches: return ["Library", "Caches"]
        case .tmp, .groupTmp: return ["tmp"]
        case .snapshots: return ["Library", "SplashBoard", "Snapshots"]
        }
    }

    var isGroup: Bool {
        switch self {
        case .groupCaches, .groupTmp: return true
        case .caches, .tmp, .snapshots: return false
        }
    }
}

private struct CacheRootSpec {
    let containerURL: URL
    let kind: CacheRootKind
}

private struct CacheSummary {
    let bytes: Int64
    let files: Int
    let inaccessible: Int
    let skippedSymlinks: Int
    let sampleError: String?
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

    var readableBytes: Int64 {
        if case .readable(let summary) = self { return summary.bytes }
        return 0
    }

    var shortDescription: String {
        switch self {
        case .pending: return "Đang quét cache…"
        case .noContainer: return "Không có data/group container"
        case .denied(let reason): return "Không có quyền: \(reason)"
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
    let sampleError: String?
}

private struct CacheDeleteReport {
    let deletedFiles: Int
    let deletedDirectories: Int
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

    static func normalizedPath(_ path: String) -> String {
        if path.count > 1 && path.hasSuffix("/") {
            return String(path.dropLast())
        }
        return path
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

    static func isStrictlyInsidePath(_ candidatePath: String, rootPath: String) -> Bool {
        let root = normalizedPath(rootPath)
        let candidate = normalizedPath(candidatePath)
        guard candidate.count > root.count else { return false }
        if root == "/" {
            return candidate.hasPrefix("/")
        }
        return candidate.hasPrefix(root + "/")
    }

    static func isValidAllowedRoot(_ root: URL, forContainer container: URL, kind: CacheRootKind) -> Bool {
        let canonicalContainer = canonicalURL(container)
        let expectedRoot = canonicalURL(kind.components.reduce(canonicalContainer) { $0.appendingPathComponent($1, isDirectory: true) })
        return canonicalURL(root).path == expectedRoot.path
    }

    static func entryName(from direntPtr: UnsafeMutablePointer<dirent>) -> String? {
        let nameLen = Int(direntPtr.pointee.d_namlen)
        guard nameLen > 0 else { return nil }
        return withUnsafePointer(to: &direntPtr.pointee.d_name) { tuplePtr in
            tuplePtr.withMemoryRebound(to: CChar.self, capacity: nameLen + 1) { cStr in
                if nameLen == 1 && cStr[0] == 46 { return nil }
                if nameLen == 2 && cStr[0] == 46 && cStr[1] == 46 { return nil }
                return FileManager.default.string(withFileSystemRepresentation: cStr, length: nameLen)
            }
        }
    }

    static func posixDescription(_ code: Int32) -> String {
        "POSIX \(code) (\(String(cString: strerror(code))))"
    }

    enum StatResult {
        case missing
        case denied(Int32)
        case error(Int32)
        case symlink
        case directory
        case regularFile(bytes: Int64)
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
        if kind == S_IFREG {
            let allocated = st.st_blocks > 0 ? Int64(st.st_blocks) * 512 : 0
            let logical = Int64(max(0, st.st_size))
            return .regularFile(bytes: allocated > 0 ? allocated : logical)
        }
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
}

private enum CacheScanner {
    static func rootSpecs(for app: InstalledApp) -> [CacheRootSpec] {
        var specs: [CacheRootSpec] = []
        if let container = app.containerURL {
            specs.append(CacheRootSpec(containerURL: container, kind: .caches))
            specs.append(CacheRootSpec(containerURL: container, kind: .tmp))
            specs.append(CacheRootSpec(containerURL: container, kind: .snapshots))
        }
        for groupURL in app.groupContainerURLs {
            specs.append(CacheRootSpec(containerURL: groupURL, kind: .groupCaches))
            specs.append(CacheRootSpec(containerURL: groupURL, kind: .groupTmp))
        }
        return specs
    }

    static func scanOverview(for app: InstalledApp, isCancelled: () -> Bool = { false }) -> CacheScanStatus {
        let specs = rootSpecs(for: app)
        guard !specs.isEmpty else { return .noContainer }

        var totalBytes: Int64 = 0
        var totalFiles = 0
        var totalInaccessible = 0
        var totalSkippedSymlinks = 0
        var sawReadableRoot = false
        var sawExistingContainer = false
        var firstError: String?
        var rootPermissionError: String?

        var checkedContainers = Set<String>()

        for spec in specs {
            if isCancelled() { return .pending }
            let canonicalContainer = SafePathGuard.canonicalURL(spec.containerURL)
            if checkedContainers.insert(canonicalContainer.path).inserted {
                switch SafePathGuard.lstatPath(canonicalContainer.path) {
                case .directory:
                    sawExistingContainer = true
                case .denied(let code):
                    rootPermissionError = rootPermissionError ?? SafePathGuard.posixDescription(code)
                case .error(let code):
                    firstError = firstError ?? SafePathGuard.posixDescription(code)
                case .missing, .symlink, .regularFile, .other:
                    break
                }
            }

            let rootURL = spec.kind.components.reduce(canonicalContainer) { $0.appendingPathComponent($1, isDirectory: true) }
            switch SafePathGuard.lstatPath(rootURL.path) {
            case .missing:
                continue
            case .denied(let code):
                totalInaccessible += 1
                rootPermissionError = rootPermissionError ?? "\(spec.kind.rawValue): \(SafePathGuard.posixDescription(code))"
                continue
            case .symlink:
                totalSkippedSymlinks += 1
                continue
            case .error(let code):
                totalInaccessible += 1
                firstError = firstError ?? "\(spec.kind.rawValue): \(SafePathGuard.posixDescription(code))"
                continue
            case .regularFile, .other:
                continue
            case .directory:
                sawExistingContainer = true
            }

            let canonicalRoot = SafePathGuard.canonicalURL(rootURL)
            let stats = measureEntry(canonicalRoot.path, allowedRootPath: canonicalRoot.path, isCancelled: isCancelled)
            if isCancelled() { return .pending }
            if stats.inaccessible > 0 && stats.files == 0 && stats.bytes == 0 && stats.sampleError != nil {
                rootPermissionError = rootPermissionError ?? stats.sampleError
            } else {
                sawReadableRoot = true
            }
            totalBytes += stats.bytes
            totalFiles += stats.files
            totalInaccessible += stats.inaccessible
            totalSkippedSymlinks += stats.skippedSymlinks
            if firstError == nil { firstError = stats.sampleError }
        }

        if !sawReadableRoot {
            if let rootPermissionError {
                return .denied(rootPermissionError)
            }
            if !sawExistingContainer {
                return .noContainer
            }
            if let firstError {
                return .failed(firstError)
            }
        }

        return .readable(CacheSummary(
            bytes: totalBytes,
            files: totalFiles,
            inaccessible: totalInaccessible,
            skippedSymlinks: totalSkippedSymlinks,
            sampleError: firstError
        ))
    }

    static func deepScan(apps: [InstalledApp], isCancelled: () -> Bool = { false }) -> DeepScanOutcome {
        var items: [DeepCacheItem] = []
        var deniedApps: [String] = []
        var noContainerApps: [String] = []
        var totalInaccessible = 0
        var totalSkippedSymlinks = 0
        var sampleError: String?

        for app in apps {
            if isCancelled() { break }
            let specs = rootSpecs(for: app)
            guard !specs.isEmpty else {
                noContainerApps.append(app.name)
                continue
            }

            var appSawAnyContainer = false
            var appSawAnyReadableRoot = false
            var appDenied = false

            for spec in specs {
                if isCancelled() { break }
                let canonicalContainer = SafePathGuard.canonicalURL(spec.containerURL)
                let rawRoot = spec.kind.components.reduce(canonicalContainer) { $0.appendingPathComponent($1, isDirectory: true) }

                switch SafePathGuard.lstatPath(rawRoot.path) {
                case .missing:
                    if case .directory = SafePathGuard.lstatPath(canonicalContainer.path) {
                        appSawAnyContainer = true
                        appSawAnyReadableRoot = true
                    } else if case .denied(let code) = SafePathGuard.lstatPath(canonicalContainer.path) {
                        appDenied = true
                        totalInaccessible += 1
                        sampleError = sampleError ?? "\(app.name): \(SafePathGuard.posixDescription(code))"
                    }
                    continue
                case .denied(let code):
                    appDenied = true
                    totalInaccessible += 1
                    sampleError = sampleError ?? "\(app.name)/\(spec.kind.rawValue): \(SafePathGuard.posixDescription(code))"
                    continue
                case .symlink:
                    totalSkippedSymlinks += 1
                    continue
                case .error(let code):
                    totalInaccessible += 1
                    sampleError = sampleError ?? "\(app.name)/\(spec.kind.rawValue): \(SafePathGuard.posixDescription(code))"
                    continue
                case .regularFile, .other:
                    continue
                case .directory:
                    appSawAnyContainer = true
                }

                let canonicalRoot = SafePathGuard.canonicalURL(rawRoot)
                guard let dir = opendir(canonicalRoot.path) else {
                    let err = errno
                    if err == EACCES || err == EPERM {
                        appDenied = true
                    }
                    totalInaccessible += 1
                    sampleError = sampleError ?? "\(app.name)/\(spec.kind.rawValue): \(SafePathGuard.posixDescription(err))"
                    continue
                }
                appSawAnyReadableRoot = true

                var childNames: [String] = []
                while let entry = readdir(dir) {
                    if let name = SafePathGuard.entryName(from: entry) {
                        childNames.append(name)
                    }
                }
                closedir(dir)

                for childName in childNames {
                    if isCancelled() { break }
                    let childPath = SafePathGuard.normalizedPath(canonicalRoot.path) + "/" + childName
                    guard SafePathGuard.isStrictlyInsidePath(childPath, rootPath: canonicalRoot.path) else {
                        totalSkippedSymlinks += 1
                        continue
                    }

                    let stat = SafePathGuard.lstatPath(childPath)
                    let isDir: Bool
                    let stats: CacheSummary
                    switch stat {
                    case .symlink:
                        totalSkippedSymlinks += 1
                        continue
                    case .missing, .other:
                        continue
                    case .denied(let code), .error(let code):
                        totalInaccessible += 1
                        sampleError = sampleError ?? "\(childName): \(SafePathGuard.posixDescription(code))"
                        continue
                    case .regularFile(let bytes):
                        isDir = false
                        stats = CacheSummary(bytes: bytes, files: 1, inaccessible: 0, skippedSymlinks: 0, sampleError: nil)
                    case .directory:
                        isDir = true
                        stats = measureEntry(childPath, allowedRootPath: canonicalRoot.path, isCancelled: isCancelled)
                    }

                    totalInaccessible += stats.inaccessible
                    totalSkippedSymlinks += stats.skippedSymlinks
                    if sampleError == nil { sampleError = stats.sampleError }

                    let relPath = "\(spec.kind.rawValue)/\(childName)"
                    let containerTag = spec.kind.isGroup ? canonicalContainer.lastPathComponent : "data"
                    let childURL = URL(fileURLWithPath: childPath, isDirectory: isDir)
                    items.append(DeepCacheItem(
                        id: "\(app.bundleID)|\(containerTag)|\(relPath)",
                        appName: app.name,
                        bundleID: app.bundleID,
                        rootKind: spec.kind,
                        canonicalContainerURL: canonicalContainer,
                        canonicalRootURL: canonicalRoot,
                        targetURL: childURL,
                        displayName: childName,
                        relativePath: spec.kind.isGroup ? "[\(String(containerTag.prefix(8)))] \(relPath)" : relPath,
                        bytes: stats.bytes,
                        files: stats.files,
                        inaccessible: stats.inaccessible,
                        skippedSymlinks: stats.skippedSymlinks,
                        isDirectory: isDir
                    ))
                }
            }

            if !appSawAnyReadableRoot {
                if appDenied {
                    deniedApps.append(app.name)
                } else if !appSawAnyContainer {
                    noContainerApps.append(app.name)
                }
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
            totalSkippedSymlinks: totalSkippedSymlinks,
            sampleError: sampleError
        )
    }

    static func measureDirectorySummary(at rootURL: URL, isCancelled: () -> Bool = { false }) -> CacheSummary {
        let canonicalPath = SafePathGuard.canonicalURL(rootURL).path
        return measureEntry(canonicalPath, allowedRootPath: canonicalPath, isCancelled: isCancelled)
    }

    private static func measureEntry(_ entryPath: String, allowedRootPath: String, isCancelled: () -> Bool) -> CacheSummary {
        switch SafePathGuard.lstatPath(entryPath) {
        case .symlink:
            return CacheSummary(bytes: 0, files: 0, inaccessible: 0, skippedSymlinks: 1, sampleError: nil)
        case .missing:
            return CacheSummary(bytes: 0, files: 0, inaccessible: 0, skippedSymlinks: 0, sampleError: nil)
        case .denied(let code), .error(let code):
            return CacheSummary(bytes: 0, files: 0, inaccessible: 1, skippedSymlinks: 0, sampleError: SafePathGuard.posixDescription(code))
        case .regularFile(let bytes):
            return CacheSummary(bytes: bytes, files: 1, inaccessible: 0, skippedSymlinks: 0, sampleError: nil)
        case .other:
            return CacheSummary(bytes: 0, files: 0, inaccessible: 0, skippedSymlinks: 0, sampleError: nil)
        case .directory:
            break
        }

        var bytes: Int64 = 0
        var files = 0
        var inaccessible = 0
        var skippedSymlinks = 0
        var sampleError: String?

        let normalizedAllowed = SafePathGuard.normalizedPath(allowedRootPath)
        var stack: [String] = [SafePathGuard.normalizedPath(entryPath)]

        while let currentDir = stack.popLast() {
            if isCancelled() { break }
            if currentDir != normalizedAllowed && !SafePathGuard.isStrictlyInsidePath(currentDir, rootPath: normalizedAllowed) {
                skippedSymlinks += 1
                continue
            }

            guard let dir = opendir(currentDir) else {
                let err = errno
                inaccessible += 1
                if sampleError == nil {
                    sampleError = SafePathGuard.posixDescription(err)
                }
                continue
            }

            while let entry = readdir(dir) {
                if isCancelled() { break }
                guard let name = SafePathGuard.entryName(from: entry) else { continue }
                let childPath = currentDir + "/" + name
                switch SafePathGuard.lstatPath(childPath) {
                case .symlink:
                    skippedSymlinks += 1
                case .regularFile(let fileBytes):
                    bytes += fileBytes
                    files += 1
                case .directory:
                    stack.append(childPath)
                case .denied(let code), .error(let code):
                    inaccessible += 1
                    if sampleError == nil {
                        sampleError = SafePathGuard.posixDescription(code)
                    }
                case .missing, .other:
                    break
                }
            }
            closedir(dir)
        }

        return CacheSummary(
            bytes: bytes,
            files: files,
            inaccessible: inaccessible,
            skippedSymlinks: skippedSymlinks,
            sampleError: sampleError
        )
    }
}

private enum CacheCleaner {
    static func deleteSafely(items: [DeepCacheItem], appsForRescan: [InstalledApp]) -> (CacheDeleteReport, DeepScanOutcome) {
        let bytesBefore = items.reduce(Int64(0)) { $0 + $1.bytes }
        var deletedFiles = 0
        var deletedDirectories = 0
        var skippedSymlinks = 0
        var blockedOutOfScope = 0
        var failedItems = 0
        var sampleError: String?

        let selfBundleID = Bundle.main.bundleIdentifier
        if let selfBundleID, items.contains(where: { $0.bundleID == selfBundleID }) {
            URLCache.shared.removeAllCachedResponses()
        }

        func recordFailure(_ message: String) {
            failedItems += 1
            if sampleError == nil { sampleError = message }
        }

        func tryUnlink(_ path: String, parentDir: String) -> Bool {
            if unlink(path) == 0 {
                deletedFiles += 1
                return true
            }
            let err = errno
            if err == ENOENT { return true }
            if err == EACCES || err == EPERM {
                _ = chmod(parentDir, 0o755)
                _ = chmod(path, 0o644)
                if unlink(path) == 0 {
                    deletedFiles += 1
                    return true
                }
                let retryErr = errno
                recordFailure("\(URL(fileURLWithPath: path).lastPathComponent): \(SafePathGuard.posixDescription(retryErr))")
                return false
            }
            recordFailure("\(URL(fileURLWithPath: path).lastPathComponent): \(SafePathGuard.posixDescription(err))")
            return false
        }

        func tryRmdir(_ path: String, parentDir: String) -> Bool {
            if rmdir(path) == 0 {
                deletedDirectories += 1
                return true
            }
            let err = errno
            if err == ENOENT { return true }
            if err == EACCES || err == EPERM {
                _ = chmod(parentDir, 0o755)
                _ = chmod(path, 0o755)
                if rmdir(path) == 0 {
                    deletedDirectories += 1
                    return true
                }
                let retryErr = errno
                recordFailure("\(URL(fileURLWithPath: path).lastPathComponent): \(SafePathGuard.posixDescription(retryErr))")
                return false
            }
            recordFailure("\(URL(fileURLWithPath: path).lastPathComponent): \(SafePathGuard.posixDescription(err))")
            return false
        }

        func deleteSubtree(targetPath: String, allowedRootPath: String) {
            let normalizedAllowed = SafePathGuard.normalizedPath(allowedRootPath)
            let normalizedTarget = SafePathGuard.normalizedPath(targetPath)
            guard SafePathGuard.isStrictlyInsidePath(normalizedTarget, rootPath: normalizedAllowed) else {
                blockedOutOfScope += 1
                return
            }

            switch SafePathGuard.lstatPath(normalizedTarget) {
            case .missing:
                return
            case .symlink, .other:
                skippedSymlinks += 1
                return
            case .denied(let code), .error(let code):
                recordFailure("\(URL(fileURLWithPath: normalizedTarget).lastPathComponent): \(SafePathGuard.posixDescription(code))")
                return
            case .regularFile:
                let parent = (normalizedTarget as NSString).deletingLastPathComponent
                _ = tryUnlink(normalizedTarget, parentDir: parent)
                return
            case .directory:
                break
            }

            // Iterative post-order traversal so deep directory trees never overflow the stack.
            var stack: [(path: String, expanded: Bool)] = [(normalizedTarget, false)]
            while let current = stack.popLast() {
                guard SafePathGuard.isStrictlyInsidePath(current.path, rootPath: normalizedAllowed) else {
                    blockedOutOfScope += 1
                    continue
                }

                if current.expanded {
                    let parent = (current.path as NSString).deletingLastPathComponent
                    _ = tryRmdir(current.path, parentDir: parent)
                    continue
                }

                guard let dir = opendir(current.path) else {
                    let err = errno
                    if err == EACCES || err == EPERM {
                        _ = chmod(current.path, 0o755)
                        if let retryDir = opendir(current.path) {
                            var childNames: [String] = []
                            while let entry = readdir(retryDir) {
                                if let name = SafePathGuard.entryName(from: entry) {
                                    childNames.append(name)
                                }
                            }
                            closedir(retryDir)
                            stack.append((current.path, true))
                            for name in childNames {
                                let childPath = current.path + "/" + name
                                switch SafePathGuard.lstatPath(childPath) {
                                case .symlink, .other: skippedSymlinks += 1
                                case .missing: break
                                case .denied(let code), .error(let code):
                                    recordFailure("\(name): \(SafePathGuard.posixDescription(code))")
                                case .regularFile:
                                    _ = tryUnlink(childPath, parentDir: current.path)
                                case .directory:
                                    stack.append((childPath, false))
                                }
                            }
                            continue
                        }
                    }
                    recordFailure("\(URL(fileURLWithPath: current.path).lastPathComponent): \(SafePathGuard.posixDescription(err))")
                    continue
                }

                var childNames: [String] = []
                while let entry = readdir(dir) {
                    if let name = SafePathGuard.entryName(from: entry) {
                        childNames.append(name)
                    }
                }
                closedir(dir)

                stack.append((current.path, true))
                for name in childNames {
                    let childPath = current.path + "/" + name
                    guard SafePathGuard.isStrictlyInsidePath(childPath, rootPath: normalizedAllowed) else {
                        blockedOutOfScope += 1
                        continue
                    }
                    switch SafePathGuard.lstatPath(childPath) {
                    case .symlink, .other:
                        skippedSymlinks += 1
                    case .missing:
                        break
                    case .denied(let code), .error(let code):
                        recordFailure("\(name): \(SafePathGuard.posixDescription(code))")
                    case .regularFile:
                        _ = tryUnlink(childPath, parentDir: current.path)
                    case .directory:
                        stack.append((childPath, false))
                    }
                }
            }
        }

        for item in items {
            // Hard allowlist check: must be strictly inside a verified cache/tmp root of its owning container.
            guard SafePathGuard.isValidAllowedRoot(item.canonicalRootURL, forContainer: item.canonicalContainerURL, kind: item.rootKind),
                  SafePathGuard.isStrictlyInside(item.targetURL, root: item.canonicalRootURL) else {
                blockedOutOfScope += 1
                continue
            }
            deleteSubtree(targetPath: item.targetURL.path, allowedRootPath: item.canonicalRootURL.path)
        }

        // Re-scan after deletion to report verified remaining size.
        let rescan = CacheScanner.deepScan(apps: appsForRescan)
        let deletedIDs = Set(items.map(\.id))
        let bytesAfter = rescan.items
            .filter { deletedIDs.contains($0.id) }
            .reduce(Int64(0)) { $0 + $1.bytes }

        let report = CacheDeleteReport(
            deletedFiles: deletedFiles,
            deletedDirectories: deletedDirectories,
            skippedSymlinks: skippedSymlinks,
            blockedOutOfScope: blockedOutOfScope,
            failedItems: failedItems,
            sampleError: sampleError,
            bytesBefore: bytesBefore,
            bytesAfter: bytesAfter
        )
        return (report, rescan)
    }

    static func cleanSelfCaches() -> (deletedFiles: Int, failedItems: Int, bytesBefore: Int64, bytesAfter: Int64, sampleError: String?) {
        let homeURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let fm = FileManager.default
        let cacheURL = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? homeURL.appendingPathComponent("Library/Caches", isDirectory: true)
        let tmpURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)

        var roots: [URL] = []
        var seen = Set<String>()
        for url in [cacheURL, tmpURL] {
            let canonical = SafePathGuard.canonicalURL(url)
            if seen.insert(canonical.path).inserted {
                roots.append(canonical)
            }
        }

        let bytesBefore = roots.reduce(Int64(0)) { $0 + CacheScanner.measureDirectorySummary(at: $1).bytes }
        var deletedFiles = 0
        var failedItems = 0
        var sampleError: String?

        URLCache.shared.removeAllCachedResponses()

        for root in roots {
            let rootPath = SafePathGuard.normalizedPath(root.path)
            guard let dir = opendir(rootPath) else { continue }
            var names: [String] = []
            while let entry = readdir(dir) {
                if let name = SafePathGuard.entryName(from: entry) { names.append(name) }
            }
            closedir(dir)

            for name in names {
                let childPath = rootPath + "/" + name
                guard SafePathGuard.isStrictlyInsidePath(childPath, rootPath: rootPath) else { continue }
                let childURL = URL(fileURLWithPath: childPath)
                let stat = SafePathGuard.lstatPath(childPath)
                switch stat {
                case .symlink, .missing, .other:
                    continue
                case .denied(let code), .error(let code):
                    failedItems += 1
                    sampleError = sampleError ?? SafePathGuard.posixDescription(code)
                case .regularFile:
                    if unlink(childPath) == 0 {
                        deletedFiles += 1
                    } else {
                        let err = errno
                        failedItems += 1
                        sampleError = sampleError ?? SafePathGuard.posixDescription(err)
                    }
                case .directory:
                    do {
                        let subCount = CacheScanner.measureDirectorySummary(at: childURL).files
                        try fm.removeItem(at: childURL)
                        deletedFiles += subCount
                    } catch {
                        failedItems += 1
                        sampleError = sampleError ?? error.localizedDescription
                    }
                }
            }
        }

        let bytesAfter = roots.reduce(Int64(0)) { $0 + CacheScanner.measureDirectorySummary(at: $1).bytes }
        return (deletedFiles, failedItems, bytesBefore, bytesAfter, sampleError)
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
    private let selectWithCacheButton = UIButton(type: .system)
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
        table.estimatedRowHeight = 62

        configureCompactButton(selectWithCacheButton, title: "Chọn có cache", action: #selector(selectAppsWithCache))
        configureCompactButton(selectVisibleButton, title: "Chọn hết", action: #selector(selectVisible))
        configureCompactButton(clearSelectionButton, title: "Bỏ chọn", action: #selector(clearSelection))
        configureCompactButton(showHiddenButton, title: "Hiện ẩn", action: #selector(toggleHiddenApps))
        updateShowHiddenButton()

        let actionsRow = UIStackView(arrangedSubviews: [selectWithCacheButton, selectVisibleButton, clearSelectionButton, UIView(), showHiddenButton])
        actionsRow.axis = .horizontal
        actionsRow.spacing = 6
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
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 3, bottom: 4, trailing: 3)
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var outgoing = incoming
            outgoing.font = .systemFont(ofSize: 12, weight: .medium)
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
        config.title = showHiddenApps ? "Đang hiện ẩn" : "Hiện ẩn"
        config.baseForegroundColor = showHiddenApps ? .systemOrange : .secondaryLabel
        showHiddenButton.configuration = config
    }

    private func updateActionButtons() {
        let count = selectedIDs.count
        let selectedBytes = selectedIDs.reduce(Int64(0)) { $0 + (scanStatuses[$1]?.readableBytes ?? 0) }
        var config = deepScanButton.configuration ?? .filled()
        if count > 0 {
            config.title = "Quét sâu & xoá (\(count) app · ~\(formatBytes(selectedBytes)))"
        } else {
            config.title = "Chọn ứng dụng để quét sâu & xoá"
        }
        deepScanButton.configuration = config
        deepScanButton.isEnabled = count > 0
        clearSelectionButton.isEnabled = count > 0
        selectVisibleButton.isEnabled = !filteredApps.isEmpty
        selectWithCacheButton.isEnabled = filteredApps.contains { (scanStatuses[$0.bundleID]?.readableBytes ?? 0) > 0 }
    }

    @objc private func reloadInventoryAndScan() {
        let token = scanToken.next()
        scanQueue.cancelAllOperations()
        activityIndicator.startAnimating()
        statusLabel.text = "Đang liệt kê ứng dụng đã cài & kiểm tra quyền…"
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
                        (app.bundleID, app.hasAnyContainer ? .pending : .noContainer)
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
        let targets = apps.filter { $0.hasAnyContainer }
        guard !targets.isEmpty else {
            refreshOverviewBanner()
            return
        }

        for app in targets {
            scanStatuses[app.bundleID] = .pending
        }
        refreshOverviewBanner()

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
                let status = CacheScanner.scanOverview(for: app) { [weak self, weak op] in
                    guard let self, let op else { return true }
                    return op.isCancelled || self.scanToken.current() != token
                }
                guard op?.isCancelled == false,
                      self?.scanToken.current() == token else { return }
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
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: flushUI)
                    }
                }
            }
            scanQueue.addOperation(op)
        }
    }

    private func refreshOverviewBanner() {
        let withContainer = allApps.filter { $0.hasAnyContainer }
        guard !withContainer.isEmpty else {
            activityIndicator.stopAnimating()
            statusLabel.text = "Phát hiện \(allApps.count) app nhưng chưa app nào có container URL."
            return
        }

        var done = 0
        var readable = 0
        var withCache = 0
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
                if summary.bytes > 0 { withCache += 1 }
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
            statusLabel.text = "Đang quét \(done)/\(total) app · Tạm tính: \(formatBytes(totalBytes))"
        } else {
            activityIndicator.stopAnimating()
            var summary = "Đã quét \(done) app · Đọc được: \(readable) (có cache: \(withCache)) · Từ chối: \(denied)"
            if failed > 0 { summary += " · Lỗi: \(failed)" }
            summary += " · Tổng cache: \(formatBytes(totalBytes))"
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

    @objc private func selectAppsWithCache() {
        for app in filteredApps {
            if (scanStatuses[app.bundleID]?.readableBytes ?? 0) > 0 {
                selectedIDs.insert(app.bundleID)
            }
        }
        updateActionButtons()
        table.reloadData()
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

        let groupInfo = app.groupContainerURLs.isEmpty ? "" : " · +\(app.groupContainerURLs.count) group"
        cell.detailTextLabel?.numberOfLines = 2
        cell.detailTextLabel?.font = .systemFont(ofSize: 12)
        cell.detailTextLabel?.text = "\(app.bundleID) · \(app.category.rawValue) · \(app.containerSource)\(groupInfo)\n\(status.shortDescription)"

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
    private let statusLabel = makeLabel("Đang quét sâu cache & tmp…", size: 13, color: .secondaryLabel)
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let selectAllButton = UIButton(type: .system)
    private let clearAllButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)

    private let scanToken = ScanTokenBox()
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

    deinit {
        scanToken.next()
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
            "Chỉ quét & xoá: Library/Caches, tmp, SplashBoard/Snapshots và AppGroup (Caches/tmp). Loại trừ Documents, Preferences, Application Support, Keychain, Cookies, HTTPStorages. Bỏ qua symlink.",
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
                let errSuffix = outcome.sampleError.map { " (\($0))" } ?? ""
                parts.append("\(outcome.totalInaccessible) lỗi đọc\(errSuffix)")
            }
            statusLabel.text = parts.joined(separator: " · ")
        }

        if outcome.items.isEmpty {
            let emptyText: String
            if !outcome.deniedApps.isEmpty {
                let errDetail = outcome.sampleError.map { "\nChi tiết: \($0)" } ?? ""
                emptyText = "Không có quyền đọc container của: \(outcome.deniedApps.joined(separator: ", ")).\(errDetail)"
            } else {
                emptyText = "Không còn mục cache nào trong các thư mục an toàn của ứng dụng đã chọn."
            }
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
        let token = scanToken.next()
        isBusy = true
        activityIndicator.startAnimating()
        statusLabel.text = "Đang quét sâu \(targetApps.count) ứng dụng…"
        updateButtons()

        let apps = targetApps
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = CacheScanner.deepScan(apps: apps) { [weak self] in
                guard let self else { return true }
                return self.scanToken.current() != token
            }
            DispatchQueue.main.async {
                guard let self, self.scanToken.current() == token else { return }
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
        Phạm vi: Library/Caches, tmp, SplashBoard/Snapshots và AppGroup (Caches/tmp).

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
                    "Đã xoá: \(report.deletedFiles) tệp · \(report.deletedDirectories) thư mục"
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

                let alertTitle: String
                let statusText: String
                if report.deletedFiles == 0 && report.deletedDirectories == 0 && report.failedItems > 0 {
                    alertTitle = "Không xoá được do quyền/khoá tệp"
                    statusText = "Thất bại · 0 tệp xoá · \(report.failedItems) lỗi · Còn lại: \(formatBytes(report.bytesAfter))"
                } else {
                    alertTitle = "Kết quả xoá & quét lại"
                    statusText = "Hoàn tất · Đã xoá \(report.deletedFiles) tệp · Giải phóng ~\(formatBytes(report.estimatedFreed)) · Còn lại: \(formatBytes(report.bytesAfter))"
                }

                self.applyDeepScanOutcome(rescan, selectAll: false, customStatus: statusText)
                self.onDidModifyCache(apps)

                let resultAlert = UIAlertController(
                    title: alertTitle,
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
        switch item.rootKind {
        case .tmp, .groupTmp: cell.imageView?.tintColor = .systemOrange
        case .snapshots: cell.imageView?.tintColor = .systemPurple
        case .groupCaches: cell.imageView?.tintColor = .systemTeal
        case .caches: cell.imageView?.tintColor = .systemBlue
        }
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

private func formatMemoryBytes(_ bytes: UInt64) -> String {
    let clamped = bytes > UInt64(Int64.max) ? Int64.max : Int64(bytes)
    return ByteCountFormatter.string(fromByteCount: clamped, countStyle: .memory)
}

private struct SystemMemorySnapshot {
    let totalPhysical: UInt64
    let active: UInt64
    let inactive: UInt64
    let wired: UInt64
    let compressed: UInt64
    let free: UInt64
    let speculative: UInt64
    let purgeable: UInt64
    let fileCache: UInt64
    let processResident: UInt64
    let processFootprint: UInt64
    let processAvailable: UInt64
    let urlCacheMemory: UInt64
    let urlCacheDisk: UInt64
    let selfDiskCache: Int64
    let selfDiskFiles: Int
    let hostVMError: kern_return_t?

    var usedBytes: UInt64 {
        active &+ wired &+ compressed
    }

    var freeAndSpeculative: UInt64 {
        free &+ speculative
    }

    var usageRatio: Float {
        guard totalPhysical > 0 else { return 0 }
        return min(1.0, max(0.0, Float(Double(usedBytes) / Double(totalPhysical))))
    }

    static func capture(includeDiskCache: Bool, selfDiskCache: Int64 = 0, selfDiskFiles: Int = 0) -> SystemMemorySnapshot {
        let totalPhysical = ProcessInfo.processInfo.physicalMemory

        var active: UInt64 = 0
        var inactive: UInt64 = 0
        var wired: UInt64 = 0
        var compressed: UInt64 = 0
        var free: UInt64 = 0
        var speculative: UInt64 = 0
        var purgeable: UInt64 = 0
        var fileCache: UInt64 = 0
        var hostVMError: kern_return_t?

        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        var pageSize: vm_size_t = 0
        let pageResult = host_page_size(host, &pageSize)
        var vmStats = vm_statistics64_data_t()
        var vmCount = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let vmResult = withUnsafeMutablePointer(to: &vmStats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(vmCount)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &vmCount)
            }
        }

        if pageResult == KERN_SUCCESS && vmResult == KERN_SUCCESS {
            let page = UInt64(pageSize)
            active = UInt64(vmStats.active_count) &* page
            inactive = UInt64(vmStats.inactive_count) &* page
            wired = UInt64(vmStats.wire_count) &* page
            compressed = UInt64(vmStats.compressor_page_count) &* page
            free = UInt64(vmStats.free_count) &* page
            speculative = UInt64(vmStats.speculative_count) &* page
            purgeable = UInt64(vmStats.purgeable_count) &* page
            fileCache = UInt64(vmStats.external_page_count) &* page
        } else {
            hostVMError = vmResult != KERN_SUCCESS ? vmResult : pageResult
        }

        var basicInfo = mach_task_basic_info()
        var basicCount = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.stride / MemoryLayout<integer_t>.stride)
        let basicResult = withUnsafeMutablePointer(to: &basicInfo) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(basicCount)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &basicCount)
            }
        }
        let resident: UInt64 = basicResult == KERN_SUCCESS ? UInt64(basicInfo.resident_size) : 0

        var taskVM = task_vm_info_data_t()
        var taskVMCount = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let taskVMResult = withUnsafeMutablePointer(to: &taskVM) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(taskVMCount)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &taskVMCount)
            }
        }
        let footprint: UInt64 = taskVMResult == KERN_SUCCESS ? UInt64(taskVM.phys_footprint) : resident

        let available = UInt64(os_proc_available_memory())
        let urlMem = UInt64(max(0, URLCache.shared.currentMemoryUsage))
        let urlDisk = UInt64(max(0, URLCache.shared.currentDiskUsage))

        var diskBytes = selfDiskCache
        var diskFiles = selfDiskFiles
        if includeDiskCache {
            let fm = FileManager.default
            let homeURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            let cacheURL = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? homeURL.appendingPathComponent("Library/Caches", isDirectory: true)
            let tmpURL = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            var seen = Set<String>()
            var bytesAcc: Int64 = 0
            var filesAcc = 0
            for url in [cacheURL, tmpURL] {
                let canonical = SafePathGuard.canonicalURL(url)
                guard seen.insert(canonical.path).inserted else { continue }
                let summary = CacheScanner.measureDirectorySummary(at: canonical)
                bytesAcc += summary.bytes
                filesAcc += summary.files
            }
            diskBytes = bytesAcc
            diskFiles = filesAcc
        }

        return SystemMemorySnapshot(
            totalPhysical: totalPhysical,
            active: active,
            inactive: inactive,
            wired: wired,
            compressed: compressed,
            free: free,
            speculative: speculative,
            purgeable: purgeable,
            fileCache: fileCache,
            processResident: resident,
            processFootprint: footprint,
            processAvailable: available,
            urlCacheMemory: urlMem,
            urlCacheDisk: urlDisk,
            selfDiskCache: diskBytes,
            selfDiskFiles: diskFiles,
            hostVMError: hostVMError
        )
    }
}

private func releaseProcessMallocPressure() -> Int {
    typealias MallocReliefFn = @convention(c) (UnsafeMutableRawPointer?, Int) -> Int
    guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "malloc_zone_pressure_relief") else {
        return 0
    }
    let fn = unsafeBitCast(sym, to: MallocReliefFn.self)
    return fn(nil, 0)
}

final class MemoryViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let usageProgress = UIProgressView(progressViewStyle: .default)
    private let headlineLabel = makeLabel("Đang đo RAM & bộ nhớ đệm…", size: 17, weight: .semibold)
    private let systemDetailsLabel = makeLabel("", size: 14, color: .label)
    private let processDetailsLabel = makeLabel("", size: 14, color: .label)
    private let lastActionLabel = makeLabel("Chưa chạy dọn dẹp trong phiên này.", size: 13, color: .secondaryLabel)
    private let cleanButton = UIButton(type: .system)
    private let openCacheTabButton = UIButton(type: .system)
    private let activityIndicator = UIActivityIndicatorView(style: .medium)

    private var refreshTimer: Timer?
    private var isCleaning = false
    private var lastSelfDiskBytes: Int64 = 0
    private var lastSelfDiskFiles = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "RAM"
        view.backgroundColor = .systemGroupedBackground

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .refresh,
            target: self,
            action: #selector(refreshAllStats)
        )

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])

        usageProgress.trackTintColor = .systemFill
        usageProgress.progressTintColor = .systemBlue
        usageProgress.heightAnchor.constraint(equalToConstant: 8).isActive = true
        usageProgress.layer.cornerRadius = 4
        usageProgress.clipsToBounds = true

        let headerRow = UIStackView(arrangedSubviews: [headlineLabel, activityIndicator])
        headerRow.axis = .horizontal
        headerRow.spacing = 8
        headerRow.alignment = .center

        let systemCard = makeCard(title: "RAM hệ thống (host_statistics64)", arranged: [headerRow, usageProgress, systemDetailsLabel])
        let processCard = makeCard(title: "Bộ nhớ & cache của Xoabonho", arranged: [processDetailsLabel, lastActionLabel])

        var cleanConfig = UIButton.Configuration.filled()
        cleanConfig.baseBackgroundColor = .systemBlue
        cleanConfig.cornerStyle = .medium
        cleanConfig.title = "Dọn cache & trả RAM đệm Xoabonho"
        cleanButton.configuration = cleanConfig
        cleanButton.heightAnchor.constraint(equalToConstant: 48).isActive = true
        cleanButton.addTarget(self, action: #selector(cleanSelfCacheAndMemory), for: .touchUpInside)

        var cacheTabConfig = UIButton.Configuration.tinted()
        cacheTabConfig.cornerStyle = .medium
        cacheTabConfig.title = "Mở tab Cache để quét & xoá cache app khác"
        openCacheTabButton.configuration = cacheTabConfig
        openCacheTabButton.heightAnchor.constraint(equalToConstant: 44).isActive = true
        openCacheTabButton.addTarget(self, action: #selector(switchToCacheTab), for: .touchUpInside)

        let noteLabel = makeLabel(
            "Lưu ý: iOS tự quản lý RAM toàn hệ thống (VM compressor & Jetsam) và không cho phép ép đóng app khác hoặc giải phóng RAM của tiến trình khác. Nút dọn phía trên xoá thật URLCache, Library/Caches, tmp của Xoabonho và gọi malloc_zone_pressure_relief để trả heap rảnh về nhân iOS.",
            size: 13,
            color: .secondaryLabel
        )

        let contentStack = UIStackView(arrangedSubviews: [
            systemCard,
            processCard,
            cleanButton,
            openCacheTabButton,
            noteLabel
        ])
        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.translatesAutoresizingMaskIntoConstraints = false

        scrollView.addSubview(contentStack)
        NSLayoutConstraint.activate([
            contentStack.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 16),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -16),
            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 16),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            contentStack.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor, constant: -32)
        ])

        refreshAllStats()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshAllStats()
        startTimer()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopTimer()
    }

    deinit {
        stopTimer()
    }

    private func makeCard(title: String, arranged: [UIView]) -> UIView {
        let container = UIView()
        container.backgroundColor = .secondarySystemGroupedBackground
        container.layer.cornerRadius = 14
        container.translatesAutoresizingMaskIntoConstraints = false

        let header = makeLabel(title, size: 13, weight: .semibold, color: .secondaryLabel)
        let stack = UIStackView(arrangedSubviews: [header] + arranged)
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -14)
        ])
        return container
    }

    private func startTimer() {
        stopTimer()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self, !self.isCleaning else { return }
            let snap = SystemMemorySnapshot.capture(
                includeDiskCache: false,
                selfDiskCache: self.lastSelfDiskBytes,
                selfDiskFiles: self.lastSelfDiskFiles
            )
            self.render(snapshot: snap)
        }
    }

    private func stopTimer() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    @objc private func refreshAllStats() {
        guard !isCleaning else { return }
        activityIndicator.startAnimating()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let snap = SystemMemorySnapshot.capture(includeDiskCache: true)
            DispatchQueue.main.async {
                guard let self else { return }
                self.activityIndicator.stopAnimating()
                self.lastSelfDiskBytes = snap.selfDiskCache
                self.lastSelfDiskFiles = snap.selfDiskFiles
                self.render(snapshot: snap)
            }
        }
    }

    private func render(snapshot: SystemMemorySnapshot) {
        let total = formatMemoryBytes(snapshot.totalPhysical)
        if let err = snapshot.hostVMError {
            headlineLabel.text = "Tổng RAM vật lý: \(total)"
            usageProgress.setProgress(0, animated: false)
            systemDetailsLabel.text = "Không đọc được host_statistics64 (kern_return_t = \(err))."
        } else {
            let pct = Int((snapshot.usageRatio * 100).rounded())
            headlineLabel.text = "Đang dùng: \(formatMemoryBytes(snapshot.usedBytes)) / \(total) (\(pct)%)"
            usageProgress.setProgress(snapshot.usageRatio, animated: true)
            usageProgress.progressTintColor = snapshot.usageRatio > 0.85 ? .systemRed : (snapshot.usageRatio > 0.7 ? .systemOrange : .systemBlue)

            systemDetailsLabel.text = [
                "Active (đang hoạt động): \(formatMemoryBytes(snapshot.active))",
                "Wired (nhân iOS giữ): \(formatMemoryBytes(snapshot.wired))",
                "Compressed (đã nén): \(formatMemoryBytes(snapshot.compressed))",
                "Inactive (tạm nghỉ): \(formatMemoryBytes(snapshot.inactive))",
                "Free + Speculative (trống): \(formatMemoryBytes(snapshot.freeAndSpeculative))",
                "File Cache (external pages): \(formatMemoryBytes(snapshot.fileCache))",
                "Purgeable (hệ thống tự dọn được): \(formatMemoryBytes(snapshot.purgeable))"
            ].joined(separator: "\n")
        }

        processDetailsLabel.text = [
            "Physical footprint (Jetsam): \(formatMemoryBytes(snapshot.processFootprint))",
            "RAM resident của Xoabonho: \(formatMemoryBytes(snapshot.processResident))",
            "Còn có thể cấp phát (app): \(formatMemoryBytes(snapshot.processAvailable))",
            "URLCache (RAM / ổ đĩa): \(formatMemoryBytes(snapshot.urlCacheMemory)) / \(formatMemoryBytes(snapshot.urlCacheDisk))",
            "Cache ổ đĩa riêng (Caches + tmp): \(formatBytes(snapshot.selfDiskCache)) (\(snapshot.selfDiskFiles) tệp)"
        ].joined(separator: "\n")
    }

    @objc private func switchToCacheTab() {
        tabBarController?.selectedIndex = 1
    }

    @objc private func cleanSelfCacheAndMemory() {
        guard !isCleaning else { return }
        isCleaning = true
        cleanButton.isEnabled = false
        navigationItem.rightBarButtonItem?.isEnabled = false
        activityIndicator.startAnimating()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let before = SystemMemorySnapshot.capture(includeDiskCache: true)
            let diskResult = CacheCleaner.cleanSelfCaches()
            let reclaimedHeap = releaseProcessMallocPressure()
            let after = SystemMemorySnapshot.capture(includeDiskCache: true)

            DispatchQueue.main.async {
                guard let self else { return }
                self.isCleaning = false
                self.cleanButton.isEnabled = true
                self.navigationItem.rightBarButtonItem?.isEnabled = true
                self.activityIndicator.stopAnimating()

                self.lastSelfDiskBytes = after.selfDiskCache
                self.lastSelfDiskFiles = after.selfDiskFiles
                self.render(snapshot: after)

                let freedDisk = max(0, diskResult.bytesBefore - diskResult.bytesAfter)
                let summaryLines = [
                    "Cache ổ đĩa Xoabonho: \(formatBytes(diskResult.bytesBefore)) → \(formatBytes(diskResult.bytesAfter)) (giải phóng \(formatBytes(freedDisk)), xoá \(diskResult.deletedFiles) tệp)",
                    "URLCache RAM: \(formatMemoryBytes(before.urlCacheMemory)) → \(formatMemoryBytes(after.urlCacheMemory))",
                    "Footprint app: \(formatMemoryBytes(before.processFootprint)) → \(formatMemoryBytes(after.processFootprint))",
                    "Resident app: \(formatMemoryBytes(before.processResident)) → \(formatMemoryBytes(after.processResident))",
                    "Heap malloc_zone_pressure_relief: \(formatMemoryBytes(UInt64(max(0, reclaimedHeap))))",
                    "RAM trống hệ thống: \(formatMemoryBytes(before.freeAndSpeculative)) → \(formatMemoryBytes(after.freeAndSpeculative))"
                ]
                var finalLines = summaryLines
                if diskResult.failedItems > 0 {
                    let errDetail = diskResult.sampleError.map { " (\($0))" } ?? ""
                    finalLines.append("Tệp không xoá được/đang khoá: \(diskResult.failedItems)\(errDetail)")
                }

                self.lastActionLabel.text = "Lần dọn gần nhất: xoá \(diskResult.deletedFiles) tệp · giải phóng \(formatBytes(freedDisk)) cache riêng · footprint \(formatMemoryBytes(before.processFootprint)) → \(formatMemoryBytes(after.processFootprint))"

                let alert = UIAlertController(
                    title: "Kết quả dọn cache & RAM đệm",
                    message: finalLines.joined(separator: "\n"),
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "Đóng", style: .default))
                self.present(alert, animated: true)
            }
        }
    }
}
