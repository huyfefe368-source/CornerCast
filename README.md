# CornerCast

Chia sẻ một vùng màn hình iPhone đến cửa sổ nổi trên Android. Có thể dùng hai mạng khác nhau, kể cả 4G/5G. Chỉ truyền hình.

## Cài đặt và ghép nối

1. iPhone dùng Dopamine RootHide cài gói **CornerCast-RootHide.deb** bằng Sileo hoặc Zebra khi jailbreak đang hoạt động. Nếu đã cài bản IPA cũ, gỡ bản đó trước để tránh trùng bundle ID. Với iOS tương thích TrollStore, dùng IPA. Android 8 trở lên dùng APK. Android 0.3 vẫn dùng được với iPhone 0.4.
2. Trên iPhone chọn **Từ xa qua Internet**. Sao chép mã tự tạo hoặc nhập mã riêng, chọn vùng và lưu. Nên dùng mã ngẫu nhiên dài và giữ bí mật. Mã ngắn có thể bị người khác đoán. Mã phân biệt chữ hoa và thường.
3. Trên Android bật cùng chế độ, nhập đúng mã của iPhone. Nhấn **Kết nối và mở cửa sổ nổi**, cấp quyền vẽ trên ứng dụng khác rồi quay lại nhấn lần nữa.
4. Trên iPhone nhấn nút phát của ReplayKit. Nếu không thấy, mở Trung tâm điều khiển, nhấn giữ Ghi màn hình và chọn CornerCast. App hiển thị trạng thái ReplayKit, khung hình và xác nhận từ Android. Hình chỉ truyền từ iPhone sang Android. Chiều ngược lại chỉ có gói xác nhận vận chuyển, không truyền hình hay điều khiển.
5. Nhấn **Bật nút nổi chỉnh vùng** trên iPhone để dùng HUD thử nghiệm. Khi đang ở ứng dụng khác, chạm ✥, kéo tạo hình chữ nhật, nhấn Xong. Quay về CornerCast để tắt nút nổi. Nếu HUD không hoạt động trên phiên bản iOS của máy, chọn vùng trong CornerCast và lưu lại khi đang phát.
6. Android kéo tiêu đề để di chuyển, kéo ↘ ngang để thay đổi kích thước. Nhấn × để đóng nhận. Dừng phát riêng trên iPhone qua chỉ báo ghi màn hình. Phát lại nếu đổi mã, đổi kết nối hoặc mất mạng.

HUD dùng mã nguồn [TrollSpeed của Lessica](https://github.com/Lessica/TrollSpeed/tree/a609be2) theo MIT, gồm HUDMainWindow và phần khởi tạo, đăng ký cửa sổ, xử lý sự kiện đã sửa. Xem ios/App/HUD/LICENSE-TrollSpeed.txt. Bản này dùng API riêng và quyền nâng cao của TrollStore, chỉ dùng thao tác chạm bắt đầu trên nút nổi hoặc trong khung chỉnh vùng. Có thể phải bật lại HUD sau khi khóa máy. Cần kiểm tra trên máy thật.

Khi cùng Wi-Fi, có thể tắt chế độ từ xa ở cả hai máy và nhập IPv4 Android trên iPhone. Mạng nội bộ cần cho phép TCP 49170. Không mở cổng này ra Internet.

## Hiệu năng và quyền riêng tư

- Qua Internet, iOS cắt ảnh trước khi nén H.264 bằng VideoToolbox, tối đa 1280 px cạnh dài và mục tiêu 60 fps. Không dùng B-frame. MediaCodec trên Android bật chế độ độ trễ thấp nếu thiết bị hỗ trợ. Bitrate tự điều chỉnh trong khoảng 0,8–6 Mbps. 6 Mbps tương đương khoảng 2,7 GB mỗi giờ ở mỗi máy, chưa tính giao thức.
- Wi-Fi nội bộ dùng JPEG tối đa 960 px và khoảng 30 fps. FPS thực tế phụ thuộc ReplayKit, nhiệt độ máy và mạng. Không cam kết độ trễ. Chọn đúng góc nhỏ để tăng mật độ chi tiết. Khi xoay máy hãy kiểm tra lại vùng phát.
- AES-GCM bảo vệ nội dung từng khung hình. VPS chuyển tiếp qua WSS trên cổng 443, ghép phiên bằng SHA-256 của khóa dẫn xuất bằng PBKDF2 và không ghi video ra đĩa. VPS thấy địa chỉ mạng, mã định danh phòng, thời điểm và kích thước gói. Tránh để lộ mã ghép nối và thông báo riêng tư trong vùng phát. Nội dung được hệ thống bảo vệ có thể bị che.
- Mỗi phòng có một bên phát, một bên nhận. Máy chủ thử nghiệm giới hạn số kết nối và lưu lượng. Dịch vụ phụ thuộc VPS đang chạy và tên miền được cấu hình trong hai app.

## Build và thử nghiệm

GitHub Actions chạy Gradle và XcodeGen, đóng gói IPA bằng ldid. Trong Actions tải artifact Android, TrollStore hoặc RootHide theo máy. Mỗi lần build có thể dùng chữ ký debug khác nhau.

Chạy relay bằng Python 3.12 với relay/requirements.txt. Đặt reverse proxy TLS cho đường dẫn /cornercast/v1 tới 127.0.0.1:49171, cho phép WebSocket. Nếu tự triển khai cần cập nhật URL ở hai ứng dụng và bài thử. Tệp systemd mẫu dùng /opt/cornercast/server.py.

- python relay/check.py dùng FFmpeg, cryptography và websockets để kiểm tra H.264 mã hóa, phản hồi và tách phòng qua VPS. Thời gian phản hồi trong bài thử bao gồm cả chiều về. Để đo độ trễ hiển thị, quay hai thiết bị cùng lúc khi phát đồng hồ mili giây, so sánh hai số trong cùng một khung hình.
- python test_sender.py IP_ANDROID dùng pillow và cryptography để thử riêng Android ở chế độ Wi-Fi nội bộ.

Cần thử trên máy thật để xác nhận quyền App Group, đăng ký tiện ích ReplayKit, khả năng giải mã và độ trễ.
