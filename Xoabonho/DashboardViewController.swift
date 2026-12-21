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

private func makeLabel(_ text: String, size: CGFloat = 17, weight: UIFont.Weight = .regular) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = .systemFont(ofSize: size, weight: weight)
    label.numberOfLines = 0
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
}

final class StorageViewController: UIViewController {
    private let details = makeLabel("Đang đọc dung lượng…", size: 18, weight: .medium)
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Dung lượng"
        tabBarItem = UITabBarItem(title: "Dung lượng", image: UIImage(systemName: "internaldrive"), selectedImage: nil)
        view.backgroundColor = .systemGroupedBackground
        let refresh = UIButton(type: .system)
        refresh.setTitle("Làm mới", for: .normal)
        refresh.addTarget(self, action: #selector(load), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [makeLabel("Tổng quan bộ nhớ", size: 24, weight: .bold), details, refresh, makeLabel("Chỉ hiển thị số liệu iOS cung cấp; không tự ý xoá dữ liệu cá nhân.", size: 14)])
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
            details.text = "Tổng dung lượng: \(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file))\nKhả dụng: \(ByteCountFormatter.string(fromByteCount: available, countStyle: .file))"
        } catch { details.text = "Không đọc được dung lượng: \(error.localizedDescription)" }
    }
}

private struct InstalledApp {
    let name: String
    let bundleID: String
    let version: String
    let containerURL: URL?
}

private enum InventoryError: LocalizedError {
    case unavailable(String)
    var errorDescription: String? {
        if case .unavailable(let message) = self { return message }
        return "Không thể đọc danh sách ứng dụng."
    }
}

private enum AppInventory {
    static func load() -> Result<[InstalledApp], InventoryError> {
        guard let workspaceClass = NSClassFromString("LSApplicationWorkspace"),
              let defaultMethod = class_getClassMethod(workspaceClass, NSSelectorFromString("defaultWorkspace")) else {
            return .failure(.unavailable("LaunchServices không cung cấp giao diện liệt kê ứng dụng trên thiết bị này."))
        }
        typealias DefaultIMP = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
        let defaultIMP = unsafeBitCast(method_getImplementation(defaultMethod), to: DefaultIMP.self)
        guard let workspace = defaultIMP(workspaceClass, NSSelectorFromString("defaultWorkspace"))?.takeUnretainedValue() as? NSObject else {
            return .failure(.unavailable("Không khởi tạo được LaunchServices workspace."))
        }
        // Try both LaunchServices inventory selectors; entitlement access remains device-dependent.
        var proxies: [NSObject]?
        for selectorName in ["allApplications", "allInstalledApplications"] {
            let selector = NSSelectorFromString(selectorName)
            guard workspace.responds(to: selector),
                  let result = workspace.perform(selector)?.takeUnretainedValue() as? [NSObject],
                  !result.isEmpty else { continue }
            proxies = result
            break
        }
        guard let proxies, !proxies.isEmpty else {
            return .failure(.unavailable("LaunchServices không trả về ứng dụng nào. Cần xác minh quyền liệt kê ứng dụng của bản TrollStore trên iOS 16.3."))
        }

        let apps = proxies.compactMap { proxy -> InstalledApp? in
            func string(_ selectorName: String) -> String? {
                let selector = NSSelectorFromString(selectorName)
                guard proxy.responds(to: selector),
                      let value = proxy.perform(selector)?.takeUnretainedValue() else { return nil }
                return value as? String
            }
            let bundleID = string("bundleIdentifier") ?? string("applicationIdentifier")
            guard let bundleID, !bundleID.isEmpty else { return nil }
            let name = string("localizedName") ?? string("itemName") ?? bundleID
            let version = string("shortVersionString") ?? "Không rõ"
            let containerSelector = NSSelectorFromString("dataContainerURL")
            let container = proxy.responds(to: containerSelector)
                ? proxy.perform(containerSelector)?.takeUnretainedValue() as? URL : nil
            return InstalledApp(name: name, bundleID: bundleID, version: version, containerURL: container)
        }
        return .success(apps.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
    }
}

private struct CacheScanResult {
    let bytes: Int64
    let files: Int
    let inaccessible: Int
}

private enum CacheScanner {
    static func scan(_ app: InstalledApp) -> CacheScanResult? {
        guard let container = app.containerURL else { return nil }
        let roots = [container.appendingPathComponent("Library/Caches", isDirectory: true),
                     container.appendingPathComponent("tmp", isDirectory: true)]
        var bytes: Int64 = 0
        var files = 0
        var inaccessible = 0
        for root in roots where FileManager.default.fileExists(atPath: root.path) {
            guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else {
                inaccessible += 1
                continue
            }
            for case let file as URL in enumerator {
                do {
                    let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    if values.isRegularFile == true {
                        bytes += Int64(values.fileSize ?? 0)
                        files += 1
                    }
                } catch { inaccessible += 1 }
            }
        }
        return CacheScanResult(bytes: bytes, files: files, inaccessible: inaccessible)
    }
}

final class CacheViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let status = makeLabel("Đang tải danh sách ứng dụng…", size: 14)
    private let search = UISearchBar()
    private let scanButton = UIButton(type: .system)
    private var apps: [InstalledApp] = []
    private var filtered: [InstalledApp] = []
    private var selectedIDs = Set<String>()
    private var scanned: [String: CacheScanResult] = [:]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Cache"
        tabBarItem = UITabBarItem(title: "Cache", image: UIImage(systemName: "trash"), selectedImage: nil)
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "‹ Trở về", style: .plain, target: self, action: #selector(returnToPreviousTab))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeCacheScreen))
        view.backgroundColor = .systemGroupedBackground
        search.placeholder = "Tìm ứng dụng"
        search.delegate = self
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = true
        scanButton.setTitle("Quét chi tiết ứng dụng đã chọn", for: .normal)
        scanButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        scanButton.addTarget(self, action: #selector(scanSelected), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [status, search, table, scanButton])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -8),
            table.heightAnchor.constraint(greaterThanOrEqualToConstant: 200)
        ])
        loadApps()
    }

    private func loadApps() {
        switch AppInventory.load() {
        case .success(let result):
            apps = result
            filtered = result
            status.text = result.isEmpty
                ? "LaunchServices trả về danh sách rỗng. Có thể ứng dụng chưa được cấp quyền liệt kê."
                : "Phát hiện \(result.count) ứng dụng. Chọn app rồi nhấn Quét chi tiết."
            updateEmptyState()
            table.reloadData()
        case .failure(let error):
            apps = []
            filtered = []
            status.text = error.localizedDescription
            updateEmptyState(message: error.localizedDescription)
            table.reloadData()
        }
    }

    private func updateEmptyState(message: String? = nil) {
        guard filtered.isEmpty else {
            table.backgroundView = nil
            return
        }
        let label = makeLabel(message ?? (search.text?.isEmpty == false
            ? "Không tìm thấy ứng dụng phù hợp."
            : "Không phát hiện ứng dụng nào. Kiểm tra quyền LaunchServices trên bản cài TrollStore."), size: 14)
        label.textAlignment = .center
        label.textColor = .secondaryLabel
        label.translatesAutoresizingMaskIntoConstraints = true
        table.backgroundView = label
    }

    @objc private func returnToPreviousTab() {
        if let navigationController, navigationController.viewControllers.count > 1 {
            navigationController.popViewController(animated: true)
        } else {
            tabBarController?.selectedIndex = 0
        }
    }

    @objc private func closeCacheScreen() {
        if presentingViewController != nil {
            dismiss(animated: true)
        } else if let navigationController, navigationController.viewControllers.count > 1 {
            navigationController.popToRootViewController(animated: true)
        } else {
            tabBarController?.selectedIndex = 0
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { filtered.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let identifier = "InstalledAppCell"
        let cell = tableView.dequeueReusableCell(withIdentifier: identifier) ?? UITableViewCell(style: .subtitle, reuseIdentifier: identifier)
        let app = filtered[indexPath.row]
        cell.imageView?.image = UIImage(systemName: "app.fill")
        cell.imageView?.tintColor = .secondaryLabel
        cell.textLabel?.text = app.name
        cell.detailTextLabel?.text = scanned[app.bundleID].map {
            "\(app.bundleID) · Cache đã đọc: \(ByteCountFormatter.string(fromByteCount: $0.bytes, countStyle: .file)) · \($0.files) tệp"
        } ?? "\(app.bundleID) · v\(app.version) · Chưa quét cache"
        cell.accessoryType = selectedIDs.contains(app.bundleID) ? .checkmark : .none
        cell.selectionStyle = .default
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let app = filtered[indexPath.row]
        selectedIDs.insert(app.bundleID)
        tableView.reloadRows(at: [indexPath], with: .none)
    }

    func tableView(_ tableView: UITableView, didDeselectRowAt indexPath: IndexPath) {
        selectedIDs.remove(filtered[indexPath.row].bundleID)
        tableView.reloadRows(at: [indexPath], with: .none)
    }

    @objc private func scanSelected() {
        let targets = apps.filter { selectedIDs.contains($0.bundleID) }
        guard !targets.isEmpty else {
            status.text = "Anh hãy chọn ít nhất một ứng dụng trước khi quét."
            return
        }
        scanButton.isEnabled = false
        status.text = "Đang quét chỉ đọc \(targets.count) ứng dụng…"
        DispatchQueue.global(qos: .userInitiated).async {
            var results: [String: CacheScanResult] = [:]
            var denied = 0
            for app in targets {
                if let result = CacheScanner.scan(app) { results[app.bundleID] = result }
                else { denied += 1 }
            }
            DispatchQueue.main.async {
                self.scanned.merge(results) { _, new in new }
                self.scanButton.isEnabled = true
                let total = results.values.reduce(Int64(0)) { $0 + $1.bytes }
                self.status.text = "Đã kiểm tra \(results.count)/\(targets.count) app · Cache/temp đọc được: \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file)) · Không có quyền container: \(denied). Chỉ là dữ liệu trong Library/Caches và tmp, chưa xóa gì."
                self.table.reloadData()
            }
        }
    }
}

extension CacheViewController: UISearchBarDelegate {
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        filtered = searchText.isEmpty ? apps : apps.filter {
            $0.name.localizedCaseInsensitiveContains(searchText) || $0.bundleID.localizedCaseInsensitiveContains(searchText)
        }
        updateEmptyState()
        table.reloadData()
    }
}

final class MemoryViewController: UIViewController {
    private let details = makeLabel("Đang đo bộ nhớ tiến trình…", size: 18, weight: .medium)
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "RAM"
        tabBarItem = UITabBarItem(title: "RAM", image: UIImage(systemName: "memorychip"), selectedImage: nil)
        view.backgroundColor = .systemGroupedBackground
        let refresh = UIButton(type: .system)
        refresh.setTitle("Cập nhật số liệu", for: .normal)
        refresh.addTarget(self, action: #selector(refreshStats), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [makeLabel("Theo dõi bộ nhớ", size: 24, weight: .bold), details, refresh, makeLabel("iOS tự quản lý RAM toàn hệ thống. Không ép đóng app khác hoặc giả lập giải phóng RAM.", size: 14)])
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
