# iPhone Cleaner — xoabonho

Ứng dụng phân tích dung lượng và bộ nhớ cho iOS 16.3, hướng tới phân phối IPA qua TrollStore.

## Trạng thái triển khai
- [x] ECC SHIN rules và đánh giá tính khả thi.
- [x] UIKit app scaffold, deployment target iOS 16.3.
- [x] Màn hình tổng quan dung lượng bằng API hệ thống.
- [x] Màn hình RAM: đo resident memory của tiến trình và chỉ số khả dụng do iOS cung cấp.
- [x] Cấu hình Codemagic đóng gói IPA unsigned dạng Payload và Artifact (tạm thời).
- [ ] Build thành công trên Codemagic và kiểm tra IPA.
- [ ] Kiểm thử cài đặt/chạy trên iPhone iOS 16.3 bằng TrollStore.
- [ ] Xác minh entitlement và quyền truy cập container ứng dụng khác trên thiết bị đích.
- [ ] Chỉ sau khi xác minh mới triển khai xoá cache ứng dụng khác.

## Giới hạn an toàn
- iOS sandboxing nghĩa là cài TrollStore không tự động chứng minh mọi app container đều truy cập được.
- Tab Cache hiện chỉ thông báo phạm vi đang được xác minh; chưa xoá dữ liệu ứng dụng khác.
- RAM do iOS quản lý. Ứng dụng không ép đóng app khác và không tuyên bố “dọn sạch RAM”.
- Số liệu không đọc được sẽ được báo rõ, không thay bằng số 0 giả.

## Build IPA (tạm thời qua Codemagic)
GitHub Actions build IPA đang được tạm ngưng; workflow gốc được giữ nguyên tại [build-ipa.yml.disabled](.github/workflows/build-ipa.yml.disabled) để khôi phục sau khi quota miễn phí reset.

Hiện dùng cấu hình [codemagic.yaml](codemagic.yaml). Thêm repository này vào Codemagic, mở **Start new build**, chọn nhánh `main` và workflow **Xoabonho TrollStore IPA**. Workflow chỉ chạy thủ công, không tự build khi push. Kết quả `xoabonhoN.ipa` được cung cấp trong mục Artifacts của build Codemagic. Cấu hình giữ nguyên quy trình Xcode build unsigned, ký entitlements bằng `ldid`, kiểm tra nội dung IPA và iOS tối thiểu 16.3. Chưa tự động phát hành GitHub Release; tải IPA từ Codemagic Artifacts. Kiểm tra IPA trên thiết bị thử nghiệm trước khi dùng chính.

## Tài liệu
- [ECC-SHIN/USER-GUIDE.md](ECC-SHIN/USER-GUIDE.md)
- [Technical feasibility](docs/TECHNICAL-FEASIBILITY.md)

## Target
- iOS 16.3
- UIKit
- TrollStore-compatible unsigned IPA packaging
- Codemagic macOS M2 runner (tạm thời; GitHub Actions workflow được giữ để khôi phục)
