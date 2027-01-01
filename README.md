# CornerCast

Chia sẻ một vùng màn hình iPhone đến cửa sổ nổi trên Android. Có thể dùng hai mạng khác nhau, kể cả 4G/5G. Chỉ truyền hình.

## Cài đặt và ghép nối

1. Cài APK Android 8 trở lên. Nếu máy báo xung đột chữ ký với APK debug cũ, gỡ bản cũ trước.
2. Bật **Từ xa qua Internet**, nhấn **Bật cửa sổ nổi**, cấp quyền hiển thị trên ứng dụng khác, quay lại và nhấn bật lần nữa.
3. Cài IPA bằng TrollStore trên iPhone iOS 15 trở lên có TrollStore tương thích. Bật **Từ xa qua Internet** và nhập mã 32 ký tự từ Android. Giữ kín mã. Mã đổi khi tiến trình Android khởi động lại.
4. Chọn chiều màn hình của app cần chia sẻ. Kéo trên sơ đồ hoặc nhấn nút chọn góc. Nhấn lưu rồi xác nhận phát bằng ReplayKit. Mở ứng dụng muốn chia sẻ.
5. Trên Android kéo tiêu đề để di chuyển, kéo ↘ ngang để đổi kích thước. Nhấn × để đóng cửa sổ nhận. **Dừng phát riêng trên iPhone** qua chỉ báo ghi màn hình. Dừng trước khi thay vùng hoặc đổi chế độ. Phát lại nếu iPhone mất kết nối.

Khi cùng Wi-Fi, có thể tắt chế độ từ xa ở cả hai máy và nhập IPv4 Android trên iPhone. Mạng nội bộ cần cho phép TCP 49170. Không mở cổng này ra Internet.

## Hiệu năng và quyền riêng tư

- Qua Internet, iOS cắt ảnh trước khi nén H.264 bằng VideoToolbox, tối đa 1280 px cạnh dài và mục tiêu 60 fps. Không dùng B-frame. MediaCodec trên Android bật chế độ độ trễ thấp nếu thiết bị hỗ trợ. Bitrate tự điều chỉnh trong khoảng 0,8–6 Mbps. 6 Mbps tương đương khoảng 2,7 GB mỗi giờ ở mỗi máy, chưa tính giao thức.
- Wi-Fi nội bộ dùng JPEG tối đa 960 px và khoảng 30 fps. FPS thực tế phụ thuộc ReplayKit, nhiệt độ máy và mạng. Không cam kết độ trễ. Chọn đúng góc nhỏ để tăng mật độ chi tiết. Khi đổi chiều, phát có thể tạm đứng và bên nhận có thể giữ hình cũ.
- AES-GCM bảo vệ nội dung từng khung hình. VPS chuyển tiếp qua WSS trên cổng 443, ghép phiên bằng SHA-256 của mã và không ghi video ra đĩa. VPS thấy địa chỉ mạng, mã định danh phòng, thời điểm và kích thước gói. Tránh để lộ mã ghép nối và thông báo riêng tư trong vùng phát. Nội dung được hệ thống bảo vệ có thể bị che.
- Mỗi phòng có một bên phát, một bên nhận. Máy chủ thử nghiệm giới hạn số kết nối và lưu lượng. Dịch vụ phụ thuộc VPS đang chạy và tên miền được cấu hình trong hai app.

## Build và thử nghiệm

GitHub Actions chạy Gradle và XcodeGen, đóng gói IPA bằng ldid. Trong Actions tải hai artifact Android và TrollStore. Mỗi lần build có thể dùng chữ ký debug khác nhau.

Chạy relay bằng Python 3.12 với relay/requirements.txt. Đặt reverse proxy TLS cho đường dẫn /cornercast/v1 tới 127.0.0.1:49171, cho phép WebSocket. Nếu tự triển khai cần cập nhật URL ở hai ứng dụng và bài thử. Tệp systemd mẫu dùng /opt/cornercast/server.py.

- python relay/check.py dùng FFmpeg, cryptography và websockets để kiểm tra H.264 mã hóa, phản hồi và tách phòng qua VPS. Thời gian phản hồi trong bài thử bao gồm cả chiều về. Để đo độ trễ hiển thị, quay hai thiết bị cùng lúc khi phát đồng hồ mili giây, so sánh hai số trong cùng một khung hình.
- python test_sender.py IP_ANDROID dùng pillow và cryptography để thử riêng Android ở chế độ Wi-Fi nội bộ.

Cần thử trên máy thật để xác nhận quyền App Group, đăng ký tiện ích ReplayKit, khả năng giải mã và độ trễ.
