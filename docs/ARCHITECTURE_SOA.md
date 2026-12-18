# Kiến trúc SOA của ExpenseSnap

Backend ExpenseSnap được xây dựng theo **kiến trúc hướng dịch vụ (SOA)**. Mỗi nghiệp vụ là một service độc lập: chạy ở tiến trình và cổng riêng, có database riêng. Các service giao tiếp theo hai cách:

- **Đồng bộ** qua HTTP/JSON: client gọi vào gateway, gateway gọi service.
- **Bất đồng bộ** qua sự kiện trên RabbitMQ: service này báo cho service khác biết chuyện đã xảy ra mà không cần chờ trả lời.

## 1. Sơ đồ tổng quan

```text
                     ┌──────────────────────────────┐   tra địa chỉ   ┌──────────────────────┐
  Flutter app ─────► │ API Gateway            :8000 │ ──────────────► │ Registry       :8010 │
       ▲             │ định tuyến · /api/overview/  │                 │ danh bạ + heartbeat  │
       │             └──────────────┬───────────────┘                 └──────────▲───────────┘
       │                            │ HTTP/JSON + JWT + X-Request-Id             │ mọi service
       │      ┌─────────┬───────────┼─────────┬─────────┬──────────┐             │ tự đăng ký
       │      ▼         ▼           ▼         ▼         ▼          ▼             │
       │  ┌───────┐ ┌─────────┐ ┌────────┐ ┌───────┐ ┌───────┐ ┌──────────────┐  │
       │  │ Auth  │ │ Receipt │ │Expense*│ │Report │ │Wallet*│ │ Scan*        │ ─┘
       │  │ :8001 │ │ :8002   │ │ :8003  │ │ :8004 │ │ :8005 │ │ :8006        │
       │  └───┬───┘ └─────────┘ └───┬────┘ └───┬───┘ └───┬───┘ └──────┬───────┘
       │      │ phát / nhận sự kiện │          │         │            │
       │  ════▼═════════════════════▼══════════▼═════════▼════════════▼═══════
       │     RabbitMQ   exchange expensesnap.events (topic) · expensesnap.dlx
       │  ═════════════════════════════════╤═════════════════════════════════
       │                                   ▼
       │        Firebase Cloud     ┌────────────────────┐
       └─────── Messaging ◄─────── │ Notification :8007 │ ◄── gateway
                                   └────────────────────┘

  * expense, wallet và scan đang được phát triển; gateway trả 503 cho tới khi các service đó chạy
```

| Service | Cổng | Trách nhiệm | Dữ liệu sở hữu | Trạng thái |
|---------|------|-------------|----------------|------------|
| `api-gateway` | 8000 | Điểm vào duy nhất cho client; định tuyến; API tổng hợp `/api/overview/`; danh mục `/api/services/` | Không có | Đã có |
| `auth-service` | 8001 | Đổi Firebase ID token lấy JWT (`/api/auth/firebase/`), làm mới token, `me`, quên mật khẩu bằng OTP qua email | User, liên kết Firebase UID | Đã có |
| `receipt-service` | 8002 | Upload / liệt kê / xem / xóa / thống kê ảnh hóa đơn | Receipt, file ảnh | Đã có |
| `expense-service` | 8003 | Khoản chi và danh mục (`/api/expenses/`, `/api/categories/`) | Khoản chi, danh mục | Đang phát triển |
| `report-service` | 8004 | Tổng hợp chi tiêu và ngân sách (`/api/summary/`, `/api/summary/daily/`, `/api/budgets/`) | Tổng hợp ngày/danh mục, ngân sách | Đã có |
| `wallet-service` | 8005 | Ví, khoản thu, chuyển tiền (`/api/wallets/`, `/api/incomes/`, `/api/transfers/`) | Ví, số dư, khoản thu | Đang phát triển |
| `scan-service` | 8006 | Đọc nội dung hóa đơn từ ảnh (`/api/scans/`) | Lượt quét | Đang phát triển |
| `notification-service` | 8007 | Hộp thư thông báo, đẩy tới điện thoại, nhắc ghi chép (`/api/notifications/`, `/api/devices/`, `/api/reminder-settings/`) | Thiết bị, thông báo, cài đặt nhắc | Đã có |
| `registry-service` | 8010 | Service đăng ký, gửi heartbeat và tra cứu nhau | ServiceInstance | Đã có |

Thư viện `soa_common/` chứa phần dùng chung: settings nền, client gọi registry, endpoint `/health/`, `/api/schema/`, `/api/docs/`, cơ chế heartbeat, `X-Request-Id` và gói `messaging` để phát, nhận sự kiện.

`report-service` tổng hợp những khoản chi đã xác nhận từ sự kiện `expense.confirmed`, `expense.updated` và `expense.deleted`. Bảng `ExpenseContribution` giữ trạng thái mới nhất theo từng khoản để có thể trừ lại kỳ/danh mục cũ khi một khoản đổi hoặc bị xóa; `DailyTotal` là dữ liệu đọc cho biểu đồ. `GET /api/summary/` nhận `period=day|week|month|year` và `date=YYYY-MM-DD`; `/api/summary/daily/` luôn trả một ngày. `GET/POST /api/budgets/` và `GET/PUT/DELETE /api/budgets/<id>/` chỉ truy cập ngân sách của user trong JWT. Consumer phát `budget.threshold_reached` một lần ở mỗi mốc 80% và 100% của ngân sách trong tháng.

## 2. Áp dụng các nguyên tắc SOA

Bảng dưới đi theo 8 nguyên tắc thiết kế service của Thomas Erl. Danh sách "7 tính chất" trong giáo trình là tập con của 8 nguyên tắc này (tùy tài liệu, mục *Hợp đồng chuẩn hóa* hoặc *Khả năng kết hợp* được gộp vào mục khác).

| # | Nguyên tắc | Áp dụng trong ExpenseSnap | Code |
|---|-----------|---------------------------|------|
| 1 | **Hợp đồng dịch vụ chuẩn hóa** (Standardized Service Contract) | Mọi service dùng cùng chuẩn: REST + JSON, JWT `Bearer`, định dạng lỗi DRF (`{"detail": ...}` hoặc `{"<field>": [...]}`). Mỗi service tự sinh hợp đồng **OpenAPI 3** tại `/api/schema/` và trang Swagger tại `/api/docs/`. | `soa_common/settings_base.py` (`REST_FRAMEWORK`, `SPECTACULAR_SETTINGS`), `soa_common/views.py` |
| 2 | **Liên kết lỏng** (Loose Coupling) | Không service nào import code hay khóa ngoại sang database của service khác. `Receipt` chỉ lưu `user_id` (số nguyên) thay cho `ForeignKey(User)`. Gateway không biết địa chỉ cố định của service nào mà tra cứu lúc chạy. `notification-service` không gọi service nào: nó phản ứng theo sự kiện, bên phát không cần biết ai đang nghe. | `receipt_service/receipts/models.py`, `gateway/routing/client.py`, `soa_common/messaging/` |
| 3 | **Trừu tượng hóa** (Service Abstraction) | Client chỉ biết địa chỉ gateway và hợp đồng API, còn cổng nội bộ, database, nơi lưu file đều bị ẩn. Link ảnh trả về dùng host của gateway (`X-Forwarded-Host` + `USE_X_FORWARDED_HOST`), ảnh được phục vụ lại qua `/media/` của gateway. Gateway chỉ chuyển tiếp các header được phép. | `gateway/routing/views.py`, `receipt_service/config/settings.py` |
| 4 | **Tái sử dụng** (Service Reusability) | `auth-service` là dịch vụ xác thực chung: token nó phát hành được mọi service chấp nhận. `receipt-service` không phụ thuộc client nên Flutter, trang web hay admin đều gọi được. `/api/receipts/stats/` được dùng lại trong API tổng hợp. Thư viện `soa_common` được mọi service dùng chung. | `soa_common/`, `receipts/views.py` (`stats`) |
| 5 | **Tự trị** (Service Autonomy) | Mỗi service có `manage.py`, settings, database, migration và cổng riêng, khởi động và tắt độc lập. `receipt-service` tự kiểm tra JWT bằng khóa ký chung nên **vẫn chạy khi auth-service tắt**. Tắt `receipt-service` thì đăng nhập vẫn hoạt động, gateway chỉ trả `503` cho phần hóa đơn. RabbitMQ tắt thì sự kiện nằm chờ trong bảng outbox, API vẫn ghi dữ liệu bình thường. | `services/*/config/settings.py`, `JWTStatelessUserAuthentication` |
| 6 | **Phi trạng thái** (Service Statelessness) | Không dùng session: đã bỏ `SessionMiddleware`. Mỗi request tự mang JWT. Gateway không có database. `receipt-service` nhận diện người dùng từ claim `user_id` trong token, không truy vấn bảng User. | `soa_common/settings_base.py` (`MIDDLEWARE`), `gateway/config/settings.py` (`DATABASES = {}`) |
| 7 | **Khả năng khám phá** (Service Discoverability) | Khi khởi động, service tự đăng ký với `registry-service` (tên, phiên bản, URL, link hợp đồng, mô tả) và gửi heartbeat mỗi 20 giây. Service quá 60 giây không gửi heartbeat bị coi là `DOWN` và không được trả về khi tra cứu. Có thể xem danh mục tại `GET /api/services/`. | `soa_common/apps.py`, `soa_common/registry_client.py`, `registry_service/registry/` |
| 8 | **Khả năng kết hợp** (Service Composability) | `GET /api/overview/` của gateway gọi song song auth, receipt, report, wallet, notification rồi ghép thành một API cho màn hình chính. Service nào hỏng thì phần đó là `null` và có tên trong `degraded`, các phần còn lại vẫn hiển thị. Chỉ `auth-service` là bắt buộc. | `gateway/routing/views.py` (`OverviewView`), `OVERVIEW_SOURCES` trong `gateway/config/settings.py` |

## 3. Đăng nhập với Firebase

Firebase Auth là **nơi duy nhất giữ mật khẩu** (email/mật khẩu, Google). Hệ thống chỉ có một tài khoản cho mỗi người:

```text
Flutter ──(1) đăng nhập / đăng ký──► Firebase Auth ──► Firebase ID token
Flutter ──(2) POST /api/auth/firebase/ {id_token}──► Gateway ──► auth-service
                       auth-service: verify_id_token() → tìm hoặc tạo User → trả JWT hệ thống
Flutter ──(3) Authorization: Bearer <JWT>──► Gateway ──► receipt-service (tự kiểm tra JWT)
```

- Chỉ `auth-service` xác thực với Firebase. Các service khác chỉ tin JWT nội bộ, nên muốn thay nhà cung cấp đăng nhập thì chỉ phải sửa `auth-service` (Loose Coupling, Abstraction). `notification-service` cũng dùng `soa_common/firebase.py` nhưng chỉ để gửi thông báo đẩy.
- User trong database có mật khẩu không dùng được (`set_unusable_password`). Bảng `FirebaseAccount` liên kết Firebase UID với User.
- Quên mật khẩu: auth-service gửi OTP qua Gmail SMTP, xác minh OTP, rồi đổi mật khẩu trên Firebase bằng Firebase Admin.
- JWT hết hạn (30 phút) thì app tự lấy Firebase ID token mới và đổi lại JWT (`ReceiptService` thử lại một lần khi gặp 401).
- Gateway chuyển tiếp `X-Forwarded-For`, nhờ đó giới hạn tần suất gửi OTP (3 lần/giờ) được tính theo IP của người dùng, không theo gateway.

Cần cấu hình trong `Backend/.env`: `GOOGLE_APPLICATION_CREDENTIALS` (file service account) và các biến `EMAIL_*`. Thiếu cấu hình thì các endpoint liên quan trả `503`.

## 4. Luồng một request

Ví dụ: upload ảnh hóa đơn `POST /api/receipts/`.

1. Flutter gửi request multipart kèm `Authorization: Bearer <access>` tới gateway `:8000`.
2. Gateway khớp tiền tố `api/receipts/` trong `GATEWAY_ROUTES` → service `receipt-service`.
3. Gateway hỏi registry `GET /registry/services/receipt-service/` → `http://127.0.0.1:8002`. Kết quả được cache 10 giây.
4. Gateway chuyển tiếp nguyên body và các header được phép, thêm `X-Forwarded-Host`.
5. `receipt-service` kiểm tra chữ ký JWT, lưu ảnh với `user_id` lấy từ token, rồi trả về link ảnh theo host của gateway.
6. Gateway trả response về Flutter. Nếu service không chạy, gateway trả `503 {"detail": "..."}`.

**Truy vết (FR-14, NFR-14).** Gateway sinh `X-Request-Id` cho mỗi request (hoặc giữ giá trị client gửi), chuyển tiếp cho service và trả lại trong response. Giá trị này có trong mọi dòng log và trong sự kiện phát ra, nên tìm một mã là thấy toàn bộ đường đi: gateway → service → sự kiện → consumer.

```text
2026-12-16 22:38:18,627 INFO [api-gateway] [req-123] soa_common.request: GET /api/receipts/ -> 200 (2 ms)
```

## 5. Giao tiếp bằng sự kiện

Cơ chế nằm trong `soa_common/messaging/`, hướng dẫn dùng ở [README của gói](../Backend/soa_common/messaging/README.md).

```text
 service phát                                                    service nhận
 ┌─────────────────────────────┐                                ┌─────────────────────────────┐
 │ một giao dịch database:     │                                │ một giao dịch database:     │
 │  dữ liệu + bảng outbox      │                                │  event_id đã xử lý + dữ liệu│
 └──────────────┬──────────────┘                                └──────────────▲──────────────┘
                ▼                                                              │
          relay_outbox ──► expensesnap.events ──► <service>.events ──► consume_events
                                                        ▲                      │ lỗi
                                                        └── <service>.retry ◄──┤ tối đa 3 lần, cách 5 giây
                                                            <service>.dead  ◄──┘ hết lượt hoặc message hỏng
```

| Vấn đề | Cách xử lý |
|--------|-----------|
| Lưu dữ liệu xong nhưng chưa kịp gửi sự kiện thì tiến trình chết | Transactional outbox: sự kiện ghi cùng giao dịch với dữ liệu, `relay_outbox` gửi sau và chỉ đánh dấu đã gửi khi broker xác nhận |
| RabbitMQ gửi một sự kiện hai lần | Bảng `ProcessedEvent` ghi `event_id` đã xử lý, bản lặp bị bỏ qua |
| Handler lỗi tạm thời | Chờ 5 giây trong queue `.retry` rồi thử lại, không chặn sự kiện khác |
| Sự kiện hỏng hoặc lỗi mãi | Chuyển vào queue `.dead` để kiểm tra bằng tay |

### Các sự kiện

| Sự kiện | Service phát | `notification-service` làm gì |
|---------|--------------|-------------------------------|
| `expense.created` | expense | Ghi nhận ngày có khoản chi, để không nhắc ghi chép hôm đó |
| `expense.rejected` | wallet | Báo khoản chi không được ghi nhận |
| `wallet.balance_negative` | wallet | Báo ví bị âm, mỗi ví tối đa một lần một ngày |
| `budget.threshold_reached` | report | Cảnh báo ngân sách, mỗi ngưỡng một lần một tháng |
| `scan.completed`, `scan.failed` | scan | Báo kết quả đọc hóa đơn |
| `user.deleted` | auth (chưa phát, vì chưa có chức năng xóa tài khoản) | Xóa mọi dữ liệu của người dùng |

Các trường trong `data` mà `notification-service` cần:

| Sự kiện | Bắt buộc | Tùy chọn |
|---------|----------|----------|
| `expense.created` | – | `spent_at` (ngày hoặc ngày giờ ISO 8601; thiếu thì dùng `occurred_at`) |
| `expense.rejected` | `expense_id` | `amount`, `reason` |
| `wallet.balance_negative` | `wallet_id`, `balance` | `wallet_name` |
| `budget.threshold_reached` | `budget_id`, `month` (`2026-12`), `threshold` (phần trăm), `spent`, `limit` | `category_name` |
| `scan.completed` | `scan_id` | `merchant`, `total` |
| `scan.failed` | `scan_id` | `reason` |
| `user.deleted` | – (dùng `user_id` của envelope) | |

### Saga khoản chi – ví

Khoản chi thuộc `expense-service`, số dư thuộc `wallet-service`, mỗi bên một database nên không có giao dịch chung. Tính nhất quán đạt được bằng saga kiểu choreography, không có service điều phối:

```text
 expense-service                  wallet-service                  notification-service
 ───────────────                  ──────────────                  ────────────────────
 lưu khoản chi, trả lời app ngay
 expense.created ───────────────► trừ số dư
                                    ├─ thành công, số dư âm
                                    │    wallet.balance_negative ► báo ví bị âm
                                    └─ không trừ được (ví không tồn tại, không thuộc người dùng)
 đánh dấu khoản chi bị từ chối ◄──────── expense.rejected ───────► báo khoản chi bị từ chối
 (bước bù trừ của saga)
```

Phần của `notification-service` và cơ chế sự kiện đã chạy. Phần của `expense-service` và `wallet-service` là thiết kế, do các thành viên phụ trách hiện thực.

### Nhắc ghi chép

`send_reminders --loop` chạy mỗi phút. Người dùng được nhắc khi có thiết bị đăng ký, đang bật nhắc, đã qua giờ nhắc (mặc định 21:00, giờ Việt Nam) và hôm nay chưa có khoản chi. Bảng `SentMarker` bảo đảm mỗi ngày nhắc tối đa một lần.

## 6. Chạy hệ thống

Chi tiết cài đặt và xử lý lỗi nằm trong [README](../README.md).

| | Docker Compose | `run_services.ps1` |
|---|---|---|
| Lệnh | `docker compose up -d --build` | `docker start rabbitmq`, rồi `.\run_services.ps1 -Migrate` trong `Backend/` |
| Database | PostgreSQL, mỗi service một database | SQLite, mỗi service một file |
| Cổng mở ra ngoài | Chỉ gateway `8000` và trang quản trị RabbitMQ `15672` (NFR-05) | Mọi cổng |
| Địa chỉ service | Tên container, ví dụ `http://auth-service:8001` | `127.0.0.1:<cổng>` |
| Phù hợp | Demo, kiểm thử toàn hệ thống | Viết code: tự nạp lại khi sửa |

Trong Docker, mọi container dùng chung một image và chỉ khác thư mục làm việc với lệnh chạy. Mỗi service có một container web (gunicorn); service phát sự kiện có thêm container `relay_outbox`, service nhận sự kiện có thêm container `consume_events`. Hiện có `notification-consumer` và `notification-scheduler`; chưa có container relay vì chưa service nào phát sự kiện.

App chạy bằng `Frontend/run_app.ps1`: với Android, script tự `adb reverse tcp:8000 tcp:8000` để app luôn gọi gateway ở `http://127.0.0.1:8000`.

| Kiểm tra | URL |
|---------|-----|
| Danh mục service | http://127.0.0.1:8000/api/services/ |
| Tình trạng gateway | http://127.0.0.1:8000/health/ |
| Queue và message RabbitMQ | http://127.0.0.1:15672 |
| Registry (chỉ khi chạy bằng script) | http://127.0.0.1:8010/registry/services/ |
| Hợp đồng / Swagger từng service (chỉ khi chạy bằng script) | `http://127.0.0.1:<cổng>/api/docs/` |
| Tình trạng từng service (chỉ khi chạy bằng script) | `http://127.0.0.1:<cổng>/health/` |

Chạy test: vào từng thư mục `Backend/services/<service>/` rồi chạy `python manage.py test`. Test của `soa_common` chạy trong `Backend/` bằng `python -m django test soa_common --settings=soa_common.messaging.test_settings`.

## 7. Giới hạn hiện tại và hướng mở rộng

- JWT ký bằng HS256 với khóa chung `JWT_SIGNING_KEY`, nên service nào có khóa cũng tạo được token. Nếu cần chặt hơn, chuyển sang **RS256**: auth giữ private key, các service khác chỉ giữ public key.
- Registry chỉ có một bản, nếu tắt thì gateway vẫn dùng địa chỉ đã cache nhưng service mới không đăng ký được. Khi triển khai thật có thể thay bằng Consul hoặc Eureka.
- Mỗi service hiện chạy một instance. Registry lưu theo tên nên chưa cân bằng tải giữa nhiều instance.
- `auth-service` giữ mã OTP và bộ đếm giới hạn tần suất trong bộ nhớ tiến trình, nên gunicorn chỉ chạy một worker nhiều luồng. Muốn chạy nhiều worker cần chuyển sang cache dùng chung như Redis.
- Bảng `OutboxEvent` và `ProcessedEvent` chưa có lệnh dọn bản ghi cũ.
- Thông báo đẩy mới hỗ trợ Android.
