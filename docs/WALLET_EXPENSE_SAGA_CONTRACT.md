# Hợp đồng Saga giữa Expense Service và Wallet Service

**Mục đích:** Thống nhất cách Expense Service và Wallet Service phối hợp khi tạo, sửa hoặc xóa khoản chi. Đây là hợp đồng giữa hai service; mỗi service vẫn tự quản lý database của mình.

## 1. Quy ước chung

- Các service trao đổi bất đồng bộ qua RabbitMQ, exchange `expensesnap.events`.
- Routing key của RabbitMQ phải trùng với trường `type` trong event.
- Mọi event dùng envelope chung:

```json
{
  "event_id": "87598145-5923-49fb-a741-d7ca0bb0ba2e",
  "type": "expense.created",
  "version": 1,
  "occurred_at": "2026-12-17T10:30:00+07:00",
  "user_id": 7,
  "request_id": "3f0c0000-0000-4000-8000-000000000000",
  "data": {}
}
```

- `event_id`: UUID riêng cho event, dùng để nhận biết event bị gửi lại.
- `user_id`: ID số của người dùng lấy từ JWT; trường này nằm ở envelope, không nằm trong `data`.
- `request_id`: ID của request gốc; có thể là `null` nếu event không phát sinh từ HTTP request.
- `version`: bắt đầu từ `1`.
- `amount`: số tiền VND nguyên, gửi dưới dạng JSON number, ví dụ `45000`. Không gửi số âm hoặc số lẻ.
- Service phát event phải ghi event vào transactional outbox trong cùng transaction với thay đổi dữ liệu nghiệp vụ.

## 2. Các event trong hợp đồng

| Chiều gửi | Event (`type`) | Các trường bắt buộc trong `data` | Ý nghĩa |
|---|---|---|---|
| Expense → Wallet | `expense.created` | `expense_id`, `wallet_id`, `amount` | Yêu cầu Wallet kiểm tra và trừ tiền |
| Wallet → Expense | `wallet.debited` | `expense_id`, `wallet_id`, `amount` | Wallet đã trừ tiền và ghi sổ cái thành công |
| Wallet → Expense | `wallet.debit_rejected` | `expense_id`, `wallet_id`, `reason` | Wallet không trừ tiền; Expense chuyển khoản chi sang bị từ chối |
| Wallet → service quan tâm | `wallet.balance_negative` | `expense_id`, `wallet_id`, `balance`, `attempted_amount`, `projected_balance` | Thông báo khoản chi sẽ làm số dư âm; Wallet từ chối giao dịch |
| Expense → Wallet | `expense.updated` | `expense_id`, `wallet_id`, `amount` | Yêu cầu Wallet đảo bút toán cũ rồi ghi nhận giá trị mới |
| Expense → Wallet | `expense.deleted` | `expense_id` | Yêu cầu Wallet đảo bút toán của khoản chi đã ghi nợ |

Trong `wallet.debit_rejected`, `wallet_id` được phép là `null` nếu ví không tồn tại hoặc không thuộc người dùng đó. `reason` là chuỗi mô tả, ví dụ `Insufficient wallet balance.` hoặc `Wallet does not exist.`.

`wallet.balance_negative` chỉ được phát cùng lúc với `wallet.debit_rejected` khi số dư dự kiến sau khi trừ tiền nhỏ hơn 0. Wallet không thực sự cho phép số dư trở thành âm.

## 3. Ví dụ payload

Ví dụ dưới đây chỉ là phần `data`; publisher đặt payload trong envelope ở mục 1.

### Expense yêu cầu trừ tiền

```json
{
  "expense_id": 152,
  "wallet_id": 9,
  "amount": 45000
}
```

### Wallet xác nhận đã trừ tiền

```json
{
  "expense_id": 152,
  "wallet_id": 9,
  "amount": 45000
}
```

### Wallet từ chối do không đủ số dư

```json
{
  "expense_id": 152,
  "wallet_id": 9,
  "reason": "Insufficient wallet balance."
}
```

### Expense thông báo sửa khoản chi

`wallet_id` và `amount` là **giá trị mới** của khoản chi:

```json
{
  "expense_id": 152,
  "wallet_id": 12,
  "amount": 52000
}
```

### Expense thông báo xóa khoản chi

```json
{
  "expense_id": 152
}
```

## 4. Trình tự xử lý và trạng thái

```text
Expense tạo khoản chi: PENDING
        │ phát expense.created
        ▼
Wallet kiểm tra ví và số dư
   ┌────┴─────────────────────┐
   │                          │
   ▼                          ▼
wallet.debited          wallet.debit_rejected
   │                          │
   ▼                          ▼
Expense: CONFIRMED       Expense: REJECTED
   │
   ├─ expense.updated → Wallet đảo bút toán cũ, ghi bút toán mới
   └─ expense.deleted → Wallet ghi bút toán đảo, giữ nguyên lịch sử cũ
```

- Expense tạo khoản chi ở trạng thái `PENDING`, rồi phát `expense.created`.
- Wallet xác thực ví thuộc `user_id`, khóa bản ghi ví, kiểm tra số dư, cập nhật số dư, ghi ledger và phát `wallet.debited` trong cùng transaction/outbox.
- Nếu ví không tồn tại hoặc số dư không đủ, Wallet không thay đổi số dư và phát `wallet.debit_rejected`. Nếu số dư dự kiến âm, Wallet đồng thời phát `wallet.balance_negative`.
- Expense chỉ chuyển khoản chi sang `CONFIRMED` sau khi nhận `wallet.debited`; chuyển sang `REJECTED` sau khi nhận `wallet.debit_rejected`. Khi xác nhận hoặc từ chối, Expense phát tiếp `expense.confirmed` hoặc `expense.rejected` theo hợp đồng Expense–Report.
- Khi sửa khoản chi đã được ghi nợ, Expense phát `expense.updated` với `expense_id`, `wallet_id` và `amount` mới. Wallet ghi bút toán đảo cho số tiền/ví cũ rồi thử ghi nợ theo giá trị mới. Nếu ghi nợ mới thất bại, bút toán cũ vẫn được đảo và Wallet phát `wallet.debit_rejected`.
- Khi xóa khoản chi đã được ghi nợ, Expense phát `expense.deleted`. Wallet hoàn số tiền bằng một ledger entry loại `EXPENSE_REVERSAL`; Wallet không sửa hoặc xóa ledger entry cũ.
- Wallet không phát lại `wallet.debited` sau khi xử lý `expense.updated`, vì Expense đã xử lý yêu cầu cập nhật. Nếu cập nhật không thể ghi nợ thì Wallet phát `wallet.debit_rejected`.
- Nếu event bị gửi lại, consumer bỏ qua cùng `event_id`. Wallet còn chống ghi nợ trùng theo `(user_id, expense_id)` và chống ghi ledger trùng bằng `source_key` duy nhất.
- Lỗi hạ tầng được xử lý bởi retry/DLX của messaging chung; không tự chuyển khoản chi sang `REJECTED` chỉ vì service tạm thời không kết nối được.

## 5. Sửa/xóa và thứ tự event

- `expense.updated` phải mang snapshot mới đầy đủ gồm `wallet_id` và `amount`, không chỉ mang các trường thay đổi.
- `expense.deleted` chỉ cần `expense_id`; Wallet tra cứu khoản ghi nợ trước đó để tạo bút toán đảo.
- Wallet lưu trạng thái theo `expense_id` để tránh trừ lại khi event bị gửi lại. Nếu nhận `expense.deleted` trước `expense.created`, Wallet lưu dấu xóa để event tạo đến muộn không làm phát sinh khoản ghi nợ.
- Sửa nội dung không ảnh hưởng đến ví hoặc số tiền vẫn phát `expense.updated`; Wallet sẽ đảo bút toán cũ và ghi bút toán mới để các ledger phản ánh lần cập nhật.

## 6. Chuyển tiền giữa hai tài khoản trong app

Chuyển tiền giữa hai người dùng là chức năng riêng của Wallet, không thuộc saga Expense. Request cung cấp `recipient_user_id` và `destination_wallet_id`. Wallet xác thực ví gửi thuộc người đang đăng nhập và ví nhận thuộc `recipient_user_id`, khóa cả hai ví, rồi ghi trừ tiền, cộng tiền, bản ghi chuyển tiền và hai ledger entry trong cùng một database transaction.

Chuyển tiền này chỉ cập nhật số dư nội bộ của ExpenseSnap; không kết nối hoặc chuyển tiền thật qua ngân hàng/MoMo.

## 7. Checklist thống nhất với Expense Service

- [ ] Expense phát `expense.created` với `expense_id`, `wallet_id`, `amount`.
- [ ] Expense nhận `wallet.debited` và `wallet.debit_rejected`.
- [ ] Expense phát `expense.confirmed` sau khi nhận `wallet.debited`; phát `expense.rejected` sau khi nhận `wallet.debit_rejected`.
- [ ] Expense phát `expense.updated` với snapshot mới (`wallet_id`, `amount`) và `expense.deleted` với `expense_id`.
- [ ] Hai service dùng cùng `user_id` từ JWT, đơn vị VND nguyên và cách truyền `request_id`.
- [ ] Nhóm xác nhận các payload ở trên trước khi xem hợp đồng version 1 là đã chốt.
