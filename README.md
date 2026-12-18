# ExpenseSnap

Ứng dụng quản lý chi tiêu cá nhân: chụp và lưu ảnh hóa đơn, theo dõi các khoản chi.

## Công nghệ

- **Frontend:** Flutter / Dart, Firebase Auth (email/mật khẩu, Google), Firestore và Firebase Storage (hồ sơ cá nhân), Firebase Cloud Messaging (thông báo đẩy)
- **Backend:** Python, Django, Django REST Framework, Simple JWT, Firebase Admin, RabbitMQ, PostgreSQL (Docker) hoặc SQLite (chạy cục bộ). Kiến trúc **SOA**, xem [docs/ARCHITECTURE_SOA.md](docs/ARCHITECTURE_SOA.md)

## Cấu trúc dự án

```text
ExpenseSnap/
├── Backend/
│   ├── soa_common/            # Thư viện dùng chung: settings nền, registry client, Firebase, /health/
│   │   └── messaging/         # Phát và nhận sự kiện qua RabbitMQ (có README riêng)
│   ├── services/
│   │   ├── gateway/           # :8000 – điểm vào duy nhất của app
│   │   ├── auth_service/      # :8001 – tài khoản, JWT, quên mật khẩu
│   │   ├── receipt_service/   # :8002 – ảnh hóa đơn
│   │   ├── notification_service/ # :8007 – hộp thư, thông báo đẩy, nhắc ghi chép
│   │   └── registry_service/  # :8010 – danh bạ service
│   ├── docker-compose.yml     # Toàn bộ backend trong Docker
│   ├── run_services.ps1       # Khởi động từng service trong một cửa sổ, không cần Docker
│   └── requirements.txt
├── Frontend/
│   ├── lib/                   # Mã nguồn Flutter
│   ├── test/
│   └── run_app.ps1            # Chạy app trên mọi thiết bị (tự cấu hình adb reverse)
├── docker-compose.yml         # Gọi tới Backend/docker-compose.yml
└── docs/
```

<<<<<<< Updated upstream
Các service `expense` (8003), `report` (8004) và `scan` (8006) đang được phát triển. `wallet-service` (8005) quản lý ví, khoản thu, chuyển ví, sổ cái và tham gia saga chi tiêu qua RabbitMQ.
=======
Các service `expense` (8003), `wallet` (8005) và `scan` (8006) đang được phát triển. `report-service` (8004) cung cấp tổng kết chi tiêu và ngân sách; Gateway đã có đường dẫn tới các service nghiệp vụ.
>>>>>>> Stashed changes

## Yêu cầu

- Python 3.12 trở lên (nhóm đang dùng 3.14)
- Flutter 3.47, Android SDK (có `platform-tools`)
- Docker Desktop (chạy toàn bộ backend, hoặc chỉ RabbitMQ khi chạy cục bộ)
- Quyền truy cập Firebase project `expensesnap-bae4d`

## Cài đặt lần đầu

### 1. Backend

```powershell
cd Backend
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
Copy-Item .env.example .env
```

Nếu PowerShell báo _"running scripts is disabled"_: chạy `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`.

Điền `Backend/.env`:

| Biến                                                             | Giá trị                                                                                                                                                          |
| ---------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `DJANGO_SECRET_KEY`, `JWT_SIGNING_KEY`, `SERVICE_REGISTRY_TOKEN` | Ba chuỗi ngẫu nhiên khác nhau: `python -c "import secrets; print(secrets.token_urlsafe(48))"`                                                                    |
| `GOOGLE_APPLICATION_CREDENTIALS`                                 | Đường dẫn file key Firebase Admin (Firebase Console → Project settings → Service accounts → Generate new private key). Để file **ngoài** repo, **không commit**. |
| `FIREBASE_CREDENTIALS_FILE`                                      | Chỉ cần khi chạy Docker: cùng đường dẫn với dòng trên, để gắn file key vào container                                                                             |
| `EMAIL_HOST_USER`, `EMAIL_HOST_PASSWORD`, `DEFAULT_FROM_EMAIL`   | Gmail và App Password, dùng gửi OTP quên mật khẩu                                                                                                                |

### 2. Frontend

```powershell
cd Frontend
flutter pub get
```

File `android/app/google-services.json` **không được commit** (xem CODINGCONVENTION mục 1): mỗi thành viên tải từ Firebase Console (Project settings → app Android `com.example.frontend`) và đặt vào `Frontend/android/app/`.

Muốn **đăng nhập Google** trên máy của mình thì thêm SHA-1 debug của máy vào Firebase (Project settings → app Android `com.example.frontend` → Add fingerprint), rồi tải lại `android/app/google-services.json`. Lấy SHA-1:

```powershell
keytool -list -v -alias androiddebugkey -keystore "$env:USERPROFILE\.android\debug.keystore" -storepass android -keypass android
```

### 3. Thông báo đẩy (Firebase Cloud Messaging)

Ngoài `google-services.json` và file key Firebase Admin ở trên, cần làm một lần cho cả project:

1. Firebase Console → Project settings → **Cloud Messaging**: kiểm tra _Firebase Cloud Messaging API (V1)_ ở trạng thái **Enabled**. Nếu chưa, bấm menu ⋮ → Manage API in Google Cloud Console → **Enable**.
2. Dùng máy ảo thì chọn image có **Google Play**, vì FCM cần Google Play services.
3. Đăng nhập app và bấm **Cho phép** khi app xin quyền thông báo (Android 13 trở lên).

Thử nhanh khi backend đang chạy: `python manage.py send_reminders` trong `Backend/services/notification_service` gửi lời nhắc cho tài khoản chưa có khoản chi hôm nay và đã qua giờ nhắc (mặc định 21:00, đổi được trong app: Cá nhân → Nhắc nhở ghi chép).

Hiện chỉ hỗ trợ Android. iOS cần thêm APNs key và bật Push Notifications trong Xcode; web cần khóa VAPID. Trên các nền tảng đó hộp thư trong app vẫn dùng được.

## Chạy hằng ngày

### Chạy backend bằng Docker Compose

Compose trong nhánh này chạy bốn service hiện có: Registry, Auth, Receipt và Gateway. Mỗi service giữ SQLite riêng trong named volume; ảnh hóa đơn dùng volume riêng. Firebase Admin credentials được mount chỉ đọc vào Auth container.

```powershell
cd Backend
docker compose up -d --build
docker compose ps
```

Gateway dùng tại <http://127.0.0.1:8000>; danh mục service tại <http://127.0.0.1:8000/api/services/>. Chạy Flutter theo hướng dẫn bên dưới. Dừng backend bằng `docker compose down`; lệnh này giữ dữ liệu. Không thêm `-v` nếu muốn giữ database và ảnh.

### Cách 1 – Docker Compose

```powershell
docker stop rabbitmq          # nếu đang chạy container RabbitMQ riêng, vì trùng cổng 15672
docker compose up -d --build  # ở thư mục gốc repo
docker compose ps             # mọi service web phải "healthy"
```

- Gồm PostgreSQL (mỗi service một database), RabbitMQ, các service và tiến trình nền. Migration tự chạy khi container khởi động.
- Chỉ mở ra ngoài gateway <http://127.0.0.1:8000> và trang quản trị RabbitMQ <http://127.0.0.1:15672> (guest/guest, chỉ từ máy này).
- Xem log: `docker compose logs -f gateway notification-consumer`. Dừng: `docker compose down`, thêm `-v` để xóa luôn dữ liệu.
- Đối soát sổ cái Wallet: `docker compose exec wallet-service python manage.py reconcile_wallets`; thêm `--repair` để ghi bút toán điều chỉnh bất biến.
- Sửa `Backend/.env` xong thì chạy lại `docker compose up -d`.
- Dữ liệu trong Docker tách biệt với `db.sqlite3` khi chạy bằng script.

### Cách 2 – Từng cửa sổ PowerShell

```powershell
docker start rabbitmq         # lần đầu: docker run -d --name rabbitmq -p 5672:5672 -p 15672:15672 rabbitmq:3-management
cd Backend
.\run_services.ps1            # thêm -Migrate khi lần đầu chạy hoặc khi có model mới
```

Script mở mỗi service một cửa sổ, cộng hai cửa sổ tiến trình nền của notification-service (`consume_events`, `send_reminders --loop`). Sửa `.env` thì phải đóng các cửa sổ và chạy lại. Hai cách dùng chung cổng 8000 nên không chạy cùng lúc.

Với cả hai cách, <http://127.0.0.1:8000/api/services/> phải có 4 service ở trạng thái `UP`.

### Chạy app

```powershell
cd Frontend
.\run_app.ps1                 # hoặc .\run_app.ps1 -d <id thiết bị>
```

Chạy được trên **máy ảo Android, điện thoại thật (USB hoặc Wi-Fi debug), web, Windows** mà không cần sửa gì. Với Android, script chạy `adb reverse tcp:8000 tcp:8000` để cổng 8000 trên thiết bị trỏ về laptop, nên app luôn gọi `http://127.0.0.1:8000`. Vì vậy không cần biết IP laptop, không cần mở tường lửa và không cần sửa `DJANGO_ALLOWED_HOSTS`.

- Nếu dùng `flutter run` trực tiếp thì phải chạy `adb reverse tcp:8000 tcp:8000` trước. Rút cáp hoặc khởi động lại adb thì phải chạy lại lệnh này.
- Cài APK cho người khác (không có adb): `flutter build apk --debug --dart-define=API_BASE_URL=http://<IP-laptop>:8000`. Khi đó cần thêm IP đó vào `DJANGO_ALLOWED_HOSTS` và mở cổng 8000 trên tường lửa.

## API (qua gateway, cổng 8000)

Xác thực bằng header `Authorization: Bearer <access>`. Hợp đồng đầy đủ của từng service xem tại `http://127.0.0.1:<cổng>/api/docs/`.

<<<<<<< Updated upstream
| Method | URL | Mô tả |
|--------|-----|-------|
| POST | `/api/auth/firebase/` | Đổi Firebase ID token (`id_token`, `full_name` tùy chọn) lấy user + JWT |
| POST | `/api/auth/token/refresh/` | Làm mới access token |
| GET | `/api/auth/me/` | Thông tin người dùng hiện tại |
| POST | `/api/auth/password-reset/request/` · `verify/` · `complete/` | Quên mật khẩu bằng OTP qua email |
| GET / POST | `/api/receipts/` | Danh sách / upload ảnh hóa đơn (multipart, trường `image`, tối đa 10MB) |
| GET / DELETE | `/api/receipts/<id>/` | Xem / xóa ảnh hóa đơn |
| GET | `/api/receipts/stats/` | Số hóa đơn tổng và hôm nay |
<<<<<<< Updated upstream
| GET / POST | `/api/wallets/` | Danh sách ví (tự tạo ví Tiền mặt mặc định) / tạo ví (`name`, `type`, `opening_balance`, `note`; kết nối trình diễn dùng `connection_provider`, `connection_identifier` đã che và `is_demo_connection`) |
| GET | `/api/wallets/account/` | ID tài khoản hiện tại để nhận chuyển tiền nội bộ |
| GET / PATCH / DELETE | `/api/wallets/<id>/` | Xem, sửa thông tin và số dư (ghi sổ điều chỉnh), lưu trữ ví |
| GET | `/api/wallets/summary/` | Tổng số dư và số ví đang hoạt động |
| GET | `/api/wallets/<id>/ledger/` | Sổ cái của ví |
| GET / POST | `/api/incomes/` | Danh sách / ghi khoản thu (`wallet_id`, `amount`, `description`, `idempotency_key`) |
| GET / POST | `/api/transfers/` | Danh sách / chuyển tiền (`source_wallet_id`, `destination_wallet_id`, `amount`, `note`, `idempotency_key`; thêm `recipient_user_id` cho tài khoản khác) |
=======
| GET | `/api/summary/?period=day/week/month/year&date=YYYY-MM-DD` | Tổng chi, so sánh kỳ trước, nhóm theo danh mục và theo ngày trong kỳ |
| GET | `/api/summary/daily/?date=YYYY-MM-DD` | Tổng chi và danh mục trong một ngày |
| GET / POST | `/api/budgets/` | Danh sách / tạo ngân sách theo tháng (có thể giới hạn theo danh mục) |
| GET / PUT / DELETE | `/api/budgets/<id>/` | Xem / sửa / xóa ngân sách của bạn |
>>>>>>> Stashed changes
| POST | `/api/devices/` | Đăng ký thiết bị nhận thông báo đẩy (`fcm_token`, `platform`: `android`/`ios`/`web`) |
| DELETE | `/api/devices/<token>/` | Hủy thiết bị khi đăng xuất |
| GET | `/api/notifications/?unread=&page=` | Hộp thư 30 ngày gần nhất, 20 mục mỗi trang |
| GET | `/api/notifications/unread-count/` | Số thông báo chưa đọc |
| POST | `/api/notifications/<id>/read/` · `read-all/` | Đánh dấu đã đọc một / tất cả |
| GET / PUT | `/api/reminder-settings/` | Giờ nhắc ghi chép, bật/tắt, các loại thông báo không muốn nhận |
| GET | `/api/overview/` | API tổng hợp cho màn hình chính. Service nào hỏng thì phần đó là `null` và có tên trong `degraded` |
| GET | `/api/services/` | Danh mục service đang chạy |
=======
| Method       | URL                                                           | Mô tả                                                                                              |
| ------------ | ------------------------------------------------------------- | -------------------------------------------------------------------------------------------------- |
| POST         | `/api/auth/firebase/`                                         | Đổi Firebase ID token (`id_token`, `full_name` tùy chọn) lấy user + JWT                            |
| POST         | `/api/auth/token/refresh/`                                    | Làm mới access token                                                                               |
| GET          | `/api/auth/me/`                                               | Thông tin người dùng hiện tại                                                                      |
| POST         | `/api/auth/password-reset/request/` · `verify/` · `complete/` | Quên mật khẩu bằng OTP qua email                                                                   |
| GET / POST   | `/api/receipts/`                                              | Danh sách / upload ảnh hóa đơn (multipart, trường `image`, tối đa 10MB)                            |
| GET / DELETE | `/api/receipts/<id>/`                                         | Xem / xóa ảnh hóa đơn                                                                              |
| GET          | `/api/receipts/stats/`                                        | Số hóa đơn tổng và hôm nay                                                                         |
| POST         | `/api/devices/`                                               | Đăng ký thiết bị nhận thông báo đẩy (`fcm_token`, `platform`: `android`/`ios`/`web`)               |
| DELETE       | `/api/devices/<token>/`                                       | Hủy thiết bị khi đăng xuất                                                                         |
| GET          | `/api/notifications/?unread=&page=`                           | Hộp thư 30 ngày gần nhất, 20 mục mỗi trang                                                         |
| GET          | `/api/notifications/unread-count/`                            | Số thông báo chưa đọc                                                                              |
| POST         | `/api/notifications/<id>/read/` · `read-all/`                 | Đánh dấu đã đọc một / tất cả                                                                       |
| GET / PUT    | `/api/reminder-settings/`                                     | Giờ nhắc ghi chép, bật/tắt, các loại thông báo không muốn nhận                                     |
| GET          | `/api/overview/`                                              | API tổng hợp cho màn hình chính. Service nào hỏng thì phần đó là `null` và có tên trong `degraded` |
| GET          | `/api/services/`                                              | Danh mục service đang chạy                                                                         |
>>>>>>> Stashed changes

## Kiểm thử

```powershell
# Backend: thư viện dùng chung (chạy trong Backend/; hai test RabbitMQ tự bỏ qua nếu không có broker)
python -m django test soa_common --settings=soa_common.messaging.test_settings

# Backend: chạy trong từng thư mục Backend/services/<service>/
python manage.py test

# Kiểm thử tích hợp qua Gateway (cài Backend/api_tests/requirements.txt và cấu hình .env.test)
cd Backend/api_tests
pytest -v

# Frontend
cd Frontend
flutter analyze
flutter test
```

## Lỗi thường gặp

| Hiện tượng                                             | Cách xử lý                                                                                                                                                 |
| ------------------------------------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Đăng nhập/đăng ký xong bị đăng xuất ngay               | Đọc thông báo cuối màn hình. Thường do thiếu file key Firebase, backend chưa chạy, hoặc chưa `adb reverse`                                                 |
| _"Token used too early … clock"_                       | Đồng hồ máy chạy backend bị lệch: bật Settings → Time & language → Set time automatically → Sync now                                                       |
| _"Không kết nối được máy chủ"_                         | Backend chưa chạy, hoặc thiếu `adb reverse` (dùng `run_app.ps1`)                                                                                           |
| _"Dịch vụ … tạm thời không khả dụng"_                  | Service đó chưa chạy hoặc đang báo lỗi (`docker compose ps`, hoặc xem cửa sổ của nó). Vừa khởi động thì chờ tối đa 20 giây để service đăng ký với registry |
| `docker compose up` báo _port is already allocated_    | Container `rabbitmq` riêng hoặc `run_services.ps1` đang chạy. Tắt đi, hoặc đổi `GATEWAY_PUBLIC_PORT`, `RABBITMQ_MANAGEMENT_PORT` trong `Backend/.env`      |
| Có thông báo trong hộp thư nhưng điện thoại không rung | Xem log `notification-consumer`: _"Chưa cấu hình Firebase"_ là thiếu file key. Không có dòng nào thì app chưa đăng ký được thiết bị                        |
| Không có thông báo nào                                 | Xem queue tại <http://127.0.0.1:15672>: sự kiện nằm trong `notification-service.dead` là sai hợp đồng, lý do có trong log của consumer                     |
| Google: `[16] Account reauth failed`                   | Chưa thêm SHA-1 của máy vào Firebase                                                                                                                       |
| `flutter run` không thấy điện thoại                    | `adb devices`. Nếu `unauthorized` thì bấm Cho phép trên điện thoại; nếu `offline` thì `adb kill-server` rồi cắm lại cáp                                    |

Quy ước code, đặt tên nhánh và quy trình Git: [CODINGCONVENTION.md](CODINGCONVENTION.md).
