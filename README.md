# CornerCast

Bản thử nghiệm truyền vùng màn hình qua Wi-Fi từ iPhone iOS 15 trở lên có TrollStore sang Android 8 trở lên. Chỉ truyền hình. Không cần máy chủ.

1. Mở Android, chọn Bật cửa sổ nổi, cấp quyền hiển thị trên ứng dụng khác rồi quay lại và bật lần nữa.
2. Nhập IPv4 của Wi-Fi (thường là wlan0) và mã 32 ký tự vào CornerCast trên iPhone. Mã thay đổi khi tiến trình Android khởi động lại.
3. Chọn chiều màn hình của ứng dụng sẽ chia sẻ. Kéo trên sơ đồ màn hình hoặc chọn góc. Lưu, cho phép mạng cục bộ, nhấn biểu tượng phát và xác nhận với ReplayKit. Mở ứng dụng cần chia sẻ.
4. Kéo tiêu đề để di chuyển. Kéo ↘ sang trái hoặc phải để đổi kích thước. Nhấn × để tắt nhận. Dừng phát riêng trên iPhone bằng chỉ báo ghi màn hình. Để đổi vùng hãy dừng và phát lại.

Chỉ dùng mạng riêng tin cậy cho phép thiết bị kết nối trực tiếp TCP 49170. Không chuyển tiếp cổng ra Internet. Thông báo trong vùng có thể xuất hiện bên nhận. iOS có thể chặn nội dung được bảo vệ. Khi sai chiều màn hình hoặc tạm dừng, hình cũ có thể còn hiện tối đa khoảng 15 giây trước khi Android ngắt kết nối. Phát lại nếu mất kết nối.

## Build

Push hoặc chạy CornerCast trong GitHub Actions. Tải hai artifact Android và TrollStore rồi giải nén. APK debug giữa các lần build có thể khác chữ ký, cần gỡ bản cũ. IPA dùng XcodeGen và ldid, yêu cầu TrollStore tương thích. Cần kiểm tra đăng ký extension và quyền App Group trên máy thật.

## Kiểm tra

Kiểm tra từng góc với hình bốn màu bên dưới. Thử mã sai, đổi chiều, đóng overlay, kiểm tra nội dung ngoài vùng và đo trễ bằng đồng hồ trên hai máy. Mục tiêu khoảng 30 fps với cạnh dài tối đa 960 px. JPEG qua TCP có thể trễ khi mạng nghẽn.

Để thử Android độc lập, chạy trên máy cùng Wi-Fi với Python có pillow và cryptography.

    python test_sender.py IP_ANDROID

Nhập mã khi được hỏi. Khung dữ liệu gồm độ dài 4 byte big endian rồi nonce 12 byte, JPEG mã hóa AES-128-GCM và tag 16 byte.
