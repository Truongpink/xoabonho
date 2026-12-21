# iPhone Cleaner — xoabonho

Ứng dụng phân tích dung lượng và bộ nhớ cho iOS 16.3, hướng tới phân phối IPA qua TrollStore.

## Trạng thái triển khai
- [x] ECC SHIN rules và đánh giá tính khả thi.
- [x] UIKit app scaffold, deployment target iOS 16.3.
- [x] Màn hình tổng quan dung lượng bằng API hệ thống.
- [x] Màn hình RAM: đo resident memory của tiến trình và chỉ số khả dụng do iOS cung cấp.
- [x] GitHub Actions workflow đóng gói IPA unsigned dạng Payload, Artifact và GitHub Release.
- [ ] Build thành công trên GitHub Actions và kiểm tra IPA.
- [ ] Kiểm thử cài đặt/chạy trên iPhone iOS 16.3 bằng TrollStore.
- [ ] Xác minh entitlement và quyền truy cập container ứng dụng khác trên thiết bị đích.
- [ ] Chỉ sau khi xác minh mới triển khai xoá cache ứng dụng khác.

## Giới hạn an toàn
- iOS sandboxing nghĩa là cài TrollStore không tự động chứng minh mọi app container đều truy cập được.
- Tab Cache hiện chỉ thông báo phạm vi đang được xác minh; chưa xoá dữ liệu ứng dụng khác.
- RAM do iOS quản lý. Ứng dụng không ép đóng app khác và không tuyên bố “dọn sạch RAM”.
- Số liệu không đọc được sẽ được báo rõ, không thay bằng số 0 giả.

## Build IPA
GitHub Actions workflow: [Build TrollStore IPA](.github/workflows/build-ipa.yml). Có thể chạy thủ công bằng tab **Actions → Build TrollStore IPA → Run workflow**. Mỗi lần chạy tạo file có số thứ tự tự tăng `xoabonhoN.ipa`. Artifact `Xoabonho-TrollStore-IPA` chứa trực tiếp file IPA (GitHub đóng gói Artifact thành ZIP khi tải xuống); khi chạy thủ công thành công, cùng file IPA cũng được đính kèm trực tiếp trong GitHub Release để tải riêng, không cần giải nén Artifact. Kiểm tra IPA trên thiết bị thử nghiệm trước khi dùng chính.

## Tài liệu
- [ECC-SHIN/USER-GUIDE.md](ECC-SHIN/USER-GUIDE.md)
- [Technical feasibility](docs/TECHNICAL-FEASIBILITY.md)

## Target
- iOS 16.3
- UIKit
- TrollStore-compatible unsigned IPA packaging
- GitHub Actions macOS runner
