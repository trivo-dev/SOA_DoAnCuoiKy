# soa_common.messaging – giao tiếp bất đồng bộ qua RabbitMQ

Gói dùng chung để phát (FR-12) và nhận (FR-13) sự kiện giữa các service. Không service nào gọi RabbitMQ trực tiếp: phát thì gọi `publish()`, nhận thì kế thừa `EventConsumer`.

## 1. Luồng xử lý

```text
   SERVICE PHÁT (vd expense-service)                          SERVICE NHẬN (vd wallet-service)

 transaction.atomic():                                      python manage.py consume_events
   lưu Expense ─┐                                             ┌──────────────────────────────┐
   publish() ───┴─► bảng OutboxEvent                          │ transaction.atomic():        │
                        │                                     │   ProcessedEvent(event_id)   │
   python manage.py relay_outbox                              │   handler(event)             │
                        │ chờ broker xác nhận                 └───▲──────────────┬───────────┘
                        ▼                                         │              │ handler lỗi
             exchange expensesnap.events ──► <service>.events ────┘              ▼
                    (topic, routing key = type)    ▲    │          <service>.retry (chờ 5 giây)
                                                   └────┼────────────────────────┘
                                                        │ quá 3 lần thử lại hoặc message hỏng
                                                        ▼
                              exchange expensesnap.dlx ──► <service>.dead
```

- **Không mất sự kiện:** sự kiện được ghi vào database cùng giao dịch với dữ liệu nghiệp vụ. RabbitMQ tắt thì sự kiện nằm chờ trong outbox, có lại là gửi tiếp.
- **Không xử lý lặp:** RabbitMQ bảo đảm gửi *ít nhất một lần*, nên một sự kiện có thể tới hai lần. `ProcessedEvent` ghi lại `event_id` đã xử lý để bỏ qua bản lặp.
- **Truy vết:** sự kiện mang `request_id` của request đã sinh ra nó. Sự kiện phát tiếp trong handler tự mang cùng `request_id` (FR-14).

## 2. Hợp đồng sự kiện

`publish()` tự tạo envelope, routing key là `type`:

```json
{
  "event_id": "87598145-5923-49fb-a741-d7ca0bb0ba2e",
  "type": "expense.created",
  "version": 1,
  "occurred_at": "2026-12-16T22:33:31+07:00",
  "user_id": 7,
  "request_id": "3f0c…",
  "data": {"expense_id": 12, "amount": "45000.00"}
}
```

`Decimal`, `date`, `datetime`, `UUID` trong `data` được đổi thành chuỗi. Thêm trường mới vào `data` thì giữ nguyên `version`; đổi nghĩa hoặc bỏ trường thì tăng `version`. Consumer bỏ qua version lớn hơn `max_version` của nó.

## 3. Bật cho một service

```python
# services/<service>/config/settings.py
INSTALLED_APPS += ['soa_common.messaging']

# Chỉ khai báo khi service có nhận sự kiện
EVENT_CONSUMER = 'wallets.consumers.WalletConsumer'
```

```powershell
python manage.py migrate          # tạo bảng outbox và processed event
python manage.py relay_outbox     # tiến trình gửi, chạy nếu service có phát sự kiện
python manage.py consume_events   # tiến trình nhận, chạy nếu service có nhận sự kiện
```

Trong `Backend/docker-compose.yml`, mỗi tiến trình trên là một container. Chép khối dưới đây, đổi tên service:

```yaml
  wallet-relay:
    <<: *worker
    working_dir: /app/services/wallet_service
    environment:
      <<: *backend-env
      DATABASE_URL: postgres://expensesnap:expensesnap@postgres:5432/wallet
    command: python manage.py relay_outbox
    depends_on:
      wallet-service: {condition: service_healthy}
      rabbitmq: {condition: service_healthy}
```

Khi chạy bằng `run_services.ps1` thì thêm lệnh vào `Workers` của service đó.

## 4. Phát sự kiện

Gọi `publish()` trong **cùng** `transaction.atomic()` với thao tác ghi dữ liệu:

```python
from django.db import transaction

from soa_common.messaging import publish


class ExpenseViewSet(viewsets.ModelViewSet):
    def perform_create(self, serializer):
        with transaction.atomic():
            expense = serializer.save(user_id=self.request.user.id)
            publish(
                'expense.created',
                {'expense_id': expense.pk, 'wallet_id': expense.wallet_id, 'amount': expense.amount},
                user_id=expense.user_id,
            )
```

Giao dịch rollback thì sự kiện cũng biến mất. Gọi ngoài `atomic()` vẫn ghi được nhưng có cảnh báo trong log.

## 5. Nhận sự kiện

```python
# services/wallet_service/wallets/consumers.py
from decimal import Decimal

from soa_common.messaging import EventConsumer, publish
from wallets.models import Wallet


class WalletConsumer(EventConsumer):
    handlers = {'expense.created': 'on_expense_created'}

    def on_expense_created(self, event):
        data = event['data']
        wallet = (
            Wallet.objects.select_for_update().filter(pk=data['wallet_id'], user_id=event['user_id']).first()
        )
        if wallet is None:
            publish(
                'expense.rejected',
                {'expense_id': data['expense_id'], 'reason': 'Ví không tồn tại.'},
                user_id=event['user_id'],
            )
            return
        wallet.balance -= Decimal(data['amount'])
        wallet.save(update_fields=['balance'])
        if wallet.balance < 0:
            publish(
                'wallet.balance_negative',
                {'wallet_id': wallet.pk, 'wallet_name': wallet.name, 'balance': wallet.balance},
                user_id=event['user_id'],
            )
```

Quy tắc viết handler:

1. **Lỗi nghiệp vụ đã lường trước thì phát sự kiện từ chối, không ném lỗi.** Ném lỗi làm rollback rồi thử lại, mà ví không tồn tại thì thử lại bao nhiêu lần cũng vậy. Chỉ để ngoại lệ thoát ra khi thử lại có ích (database bận, khóa...).
2. **Không gọi HTTP trong handler.** Handler đang giữ giao dịch và một suất trong hàng đợi. Cần dữ liệu gì thì đưa vào `data` của sự kiện. Việc bắt buộc gọi ra ngoài (vd gửi push) đặt trong `transaction.on_commit(..., robust=True)`.
3. Không tự mở giao dịch hay ack: `EventConsumer` đã làm.
4. Không dựa vào thứ tự tuyệt đối: sự kiện được thử lại sẽ tới sau sự kiện phát sau nó.

## 6. Ba queue của mỗi service

| Queue | Nội dung | Message đi đâu tiếp |
|-------|----------|---------------------|
| `<service>.events` | Sự kiện chờ xử lý, bind theo các routing key trong `handlers` | Xong thì ack; lỗi thì sang `.retry`; hỏng hoặc hết lượt thì sang `.dead` |
| `<service>.retry` | Sự kiện lỗi, chờ `EVENT_RETRY_DELAY_MS` (5 giây). Không có consumer | Hết hạn thì broker tự đưa về `.events`, header `x-retries` đã tăng 1 |
| `<service>.dead` | Sự kiện hỏng hoặc vẫn lỗi sau `EVENT_MAX_RETRIES` (3) lần thử lại | Nằm lại để kiểm tra. Sửa lỗi xong thì đưa về `.events` bằng *Move messages* trên trang quản trị (cần bật plugin: `docker exec rabbitmq rabbitmq-plugins enable rabbitmq_shovel_management`) |

Xem queue tại <http://127.0.0.1:15672>.

- Đổi `EVENT_RETRY_DELAY_MS` thì phải xóa queue `<service>.retry` cũ. RabbitMQ không cho đổi tham số của queue đã tạo và sẽ báo `PRECONDITION_FAILED`.
- Bỏ một routing key khỏi `handlers` không tự gỡ binding cũ trên broker. Sự kiện đó vẫn tới nhưng được ack và ghi cảnh báo. Muốn gỡ hẳn thì unbind trên trang quản trị.

## 7. Chạy test

```powershell
cd Backend
docker start rabbitmq   # tùy chọn: không có thì hai test tích hợp tự bỏ qua
python -m django test soa_common.messaging --settings=soa_common.messaging.test_settings
```
