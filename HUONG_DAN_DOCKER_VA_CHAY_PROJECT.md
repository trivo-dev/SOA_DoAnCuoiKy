# Hướng dẫn cấu hình và chạy ExpenseSnap bằng Docker

> Tài liệu dành cho Windows, Android Emulator và thư mục project `D:\SOA_DoAnCuoiKy`. Docker Compose được chạy từ `Backend`.

## 1. Chuẩn bị Docker

1. Cài và mở Docker Desktop.
2. Chờ thanh trạng thái phía dưới hiện **Engine running**.
3. Mở PowerShell tại `D:\SOA_DoAnCuoiKy\Backend`.

Docker Desktop là nơi chạy Docker Engine. Không cần kéo source code vào giao diện Docker Desktop; Compose đọc `docker-compose.yml` và `Dockerfile` trực tiếp từ project.

## 2. Tạo cấu hình riêng `Backend/.env`

Tạo file `Backend/.env` trong thư mục `Backend`. File này chứa khóa riêng của máy, không commit lên Git và không gửi lên nhóm chat. Dùng các biến sau, mỗi biến bí mật phải có giá trị ngẫu nhiên riêng:

```dotenv
DJANGO_SECRET_KEY=<chuỗi-ngẫu-nhiên-riêng>
DJANGO_DEBUG=True
DJANGO_ALLOWED_HOSTS=127.0.0.1,localhost,10.0.2.2

JWT_SIGNING_KEY=<chuỗi-ngẫu-nhiên-khác>
SERVICE_REGISTRY_TOKEN=<chuỗi-ngẫu-nhiên-khác>

POSTGRES_PASSWORD=expensesnap
GATEWAY_PUBLIC_PORT=8000
RABBITMQ_MANAGEMENT_PORT=15672

# Đường dẫn file Firebase Admin trên máy Windows:
FIREBASE_CREDENTIALS_FILE=C:/Users/<ten-windows>/Downloads/<firebase-service-account>.json

# Dùng khi chạy service trực tiếp trên Windows. Trong Docker Compose,
# biến này được đặt lại thành /run/secrets/firebase.json trong container.
GOOGLE_APPLICATION_CREDENTIALS=C:/Users/<ten-windows>/Downloads/<firebase-service-account>.json

# Chỉ cần nếu sử dụng tính năng gửi email OTP:
EMAIL_HOST=smtp.gmail.com
EMAIL_PORT=587
EMAIL_USE_TLS=True
EMAIL_HOST_USER=<email>
EMAIL_HOST_PASSWORD=<google-app-password>
DEFAULT_FROM_EMAIL=<email>
EMAIL_DISPLAY_NAME=ExpenseSnap
```

Tạo chuỗi ngẫu nhiên bằng PowerShell hoặc Python, chạy riêng cho từng khóa:

```powershell
python -c "import secrets; print(secrets.token_urlsafe(48))"
```

### Firebase Admin

- Tải JSON service account từ Firebase Console → Project settings → Service accounts.
- Đặt JSON ở một đường dẫn trên máy và điền đường dẫn đó vào **cả** `FIREBASE_CREDENTIALS_FILE` và `GOOGLE_APPLICATION_CREDENTIALS` như mẫu.
- Compose gắn file chỉ đọc vào container tại `/run/secrets/firebase.json`; không chép nội dung JSON vào terminal hay tài liệu chia sẻ.
- Sau khi đổi đường dẫn Firebase, tạo lại Auth container để mount mới có hiệu lực:

```powershell
docker compose up -d --force-recreate auth-service
```

`FIREBASE_CREDENTIALS_FILE` là đường dẫn host để Docker mount. `GOOGLE_APPLICATION_CREDENTIALS` là đường dẫn mà Firebase Admin đọc bên trong container.

### Khóa đã bị lộ

Nếu đã gửi Gmail App Password hoặc các khóa `.env` lên chat, hãy thu hồi Gmail App Password và tạo khóa mới. Sau khi đổi `JWT_SIGNING_KEY`, tạo lại tất cả service ứng dụng để chúng cùng dùng khóa mới; người dùng cần đăng nhập lại. Không chia sẻ file `.env` hoặc service-account JSON.

## 3. Khởi động backend

Từ PowerShell tại `D:\SOA_DoAnCuoiKy\Backend`:

```powershell
docker compose up -d --build
docker compose ps
```

Compose sẽ chạy PostgreSQL, RabbitMQ, Registry, Gateway, Auth, Receipt, Notification và Expense; Expense có các container web, `expense-relay` và `expense-consumer`.

Xem log khi cần:

```powershell
docker compose logs -f gateway expense-service expense-relay expense-consumer
```

Dừng backend nhưng giữ dữ liệu database và RabbitMQ:

```powershell
docker compose down
```

Không thêm `-v` khi dừng nếu muốn giữ dữ liệu trong các volume.

## 4. Kết nối Flutter Android Emulator

Mở terminal khác tại `D:\SOA_DoAnCuoiKy\Frontend`, rồi chạy:

```powershell
.\run_app.ps1
```

Script thiết lập `adb reverse tcp:8000 tcp:8000`, vì vậy emulator gọi Gateway tại `http://127.0.0.1:8000`. Sau khi đổi code Flutter, dừng phiên Flutter cũ bằng `Ctrl+C` rồi chạy lại script để cài bản mới.

## 5. Chạy theo một chế độ backend duy nhất

Không chạy `Backend\run_services.ps1` song song với Docker Compose. Cả hai đều có thể khởi chạy Gateway trên cổng `8000` và các service cũ có thể làm app gọi nhầm backend. Khi dùng Docker, chỉ chạy:

```powershell
docker compose up -d
```

Nếu trước đó đã chạy `run_services.ps1`, đóng các cửa sổ PowerShell service cũ (đặc biệt `gateway :8000`) trước khi dùng Docker. Sau đó kiểm tra:

```powershell
docker compose ps
```

Gateway và Expense cần ở trạng thái `healthy`; relay và consumer cần ở trạng thái `Up`. Danh sách service qua Gateway:

```text
http://127.0.0.1:8000/api/services/
```

API Expense và Categories yêu cầu JWT. Phản hồi `401` khi gọi không có token cho biết request đã tới service nhưng chưa xác thực.

## 6. Tình trạng Expense, Wallet và Saga

- Expense Service sở hữu khoản chi và danh mục; ảnh hóa đơn lưu ở Firebase Storage.
- Form khoản chi cần Wallet Service để tải danh sách ví. Wallet Service hiện chưa có trong Docker Compose/nhánh project này, nên chọn ví và Saga đầu cuối chưa hoạt động cho tới khi service của Trường được tích hợp.
- Phía Expense đang dùng các lệnh riêng `expense.update_requested` và `expense.delete_requested`, tách khỏi fact `expense.updated`/`expense.deleted` cho service downstream.
- Để hoàn tất hợp đồng, Wallet cần xác nhận hỗ trợ `wallet.expense_updated` và `wallet.refunded`. Cập nhật phải đảo bút toán cũ và ghi bút toán mới trong cùng transaction; nếu debit mới thất bại thì rollback cả transaction để giữ bút toán cũ.
- Sau khi Trường tích hợp Wallet, hai bên cần thống nhất tên event/payload cuối cùng rồi mới kiểm tra Saga đầu cuối.

## 7. Firebase client và Firebase Admin là hai cấu hình khác nhau

`GOOGLE_APPLICATION_CREDENTIALS`/`FIREBASE_CREDENTIALS_FILE` cấu hình Firebase Admin phía backend. Flutter dùng cấu hình Firebase client riêng trong project (`firebase_options.dart`). Chỉ cấu hình service account backend không thay thế cấu hình Firebase client.
