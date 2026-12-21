import UIKit
import Darwin
import os

final class DashboardViewController: UITabBarController {
    override func viewDidLoad() {
        super.viewDidLoad()

        configureTabBarAppearance()

        let storage = StorageViewController()
        let cache = CacheViewController()
        let memory = MemoryViewController()

        let storageNavigation = UINavigationController(rootViewController: storage)
        let cacheNavigation = UINavigationController(rootViewController: cache)
        let memoryNavigation = UINavigationController(rootViewController: memory)

        storageNavigation.tabBarItem = storage.tabBarItem
        cacheNavigation.tabBarItem = cache.tabBarItem
        memoryNavigation.tabBarItem = memory.tabBarItem

        viewControllers = [storageNavigation, cacheNavigation, memoryNavigation]
    }

    private func configureTabBarAppearance() {
        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.backgroundColor = .systemBackground

        let normalColor = UIColor.secondaryLabel
        let selectedColor = UIColor.systemBlue

        for itemAppearance in [
            appearance.stackedLayoutAppearance,
            appearance.inlineLayoutAppearance,
            appearance.compactInlineLayoutAppearance
        ] {
            itemAppearance.normal.iconColor = normalColor
            itemAppearance.normal.titleTextAttributes = [.foregroundColor: normalColor]
            itemAppearance.selected.iconColor = selectedColor
            itemAppearance.selected.titleTextAttributes = [.foregroundColor: selectedColor]
        }

        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
        tabBar.tintColor = selectedColor
        tabBar.unselectedItemTintColor = normalColor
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

        let stack = UIStackView(arrangedSubviews: [
            makeLabel("Tổng quan bộ nhớ", size: 24, weight: .bold),
            details,
            refresh,
            makeLabel("Ứng dụng chỉ hiển thị số liệu mà iOS cho phép truy cập. Không tự ý xoá dữ liệu cá nhân.", size: 14)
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
            let values = try URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey
            ])
            guard let total = values.volumeTotalCapacity,
                  let available = values.volumeAvailableCapacityForImportantUsage else {
                details.text = "iOS chưa cung cấp đủ dữ liệu dung lượng trên thiết bị này."
                return
            }
            details.text = """
            Tổng dung lượng: \(ByteCountFormatter.string(fromByteCount: Int64(total), countStyle: .file))
            Khả dụng cho tác vụ quan trọng: \(ByteCountFormatter.string(fromByteCount: available, countStyle: .file))
            """
        } catch {
            details.text = "Không đọc được dung lượng: \(error.localizedDescription)"
        }
    }
}

final class CacheViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Cache"
        tabBarItem = UITabBarItem(title: "Cache", image: UIImage(systemName: "trash"), selectedImage: nil)
        view.backgroundColor = .systemGroupedBackground

        let label = makeLabel(
            "Bản hiện tại chưa có khả năng liệt kê và đọc cache của các ứng dụng khác. Việc cài bằng TrollStore không tự chứng minh rằng ứng dụng có quyền truy cập mọi container. Xoabonho sẽ chỉ hiển thị số liệu khi đọc được dữ liệu thực tế; không tự ý xoá dữ liệu cá nhân hoặc dữ liệu chưa phân loại.",
            size: 16
        )
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            label.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 28)
        ])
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

        let stack = UIStackView(arrangedSubviews: [
            makeLabel("Theo dõi bộ nhớ", size: 24, weight: .bold),
            details,
            refresh,
            makeLabel("iOS tự quản lý RAM toàn hệ thống. Ứng dụng không ép đóng app khác và không tuyên bố đã giải phóng RAM.", size: 14)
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
        var count = mach_msg_type_number_t(
            MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }

        guard result == KERN_SUCCESS else {
            details.text = "Không đọc được mức sử dụng RAM của tiến trình."
            return
        }

        let resident = ByteCountFormatter.string(
            fromByteCount: Int64(info.resident_size),
            countStyle: .memory
        )
        let availableToApp = os_proc_available_memory()
        details.text = """
        RAM resident của tiến trình: \(resident)
        Dung lượng app còn có thể cấp phát trong hạn mức: \(ByteCountFormatter.string(fromByteCount: Int64(availableToApp), countStyle: .memory))
        Đây không phải số RAM trống toàn hệ thống.
        """
    }
}
