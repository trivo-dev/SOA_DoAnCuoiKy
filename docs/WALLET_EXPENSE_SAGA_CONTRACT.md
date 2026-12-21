# Hợp đồng Saga giữa Expense Service và Wallet Service

**Mục đích:** Thống nhất cách Expense Service và Wallet Service phối hợp khi tạo, sửa hoặc xóa khoản chi. Đây là hợp đồng giữa hai service; mỗi service vẫn tự quản lý database của mình.

**Phiên bản:** 1.1 (bản đề xuất cập nhật để hai service xác nhận trước khi triển khai).

### Tóm tắt thay đổi so với bản 1.0

- Đổi command sửa/xóa thành `expense.update_requested` và `expense.delete_requested` để tách biệt với fact `expense.updated`/`expense.deleted` gửi downstream.
- Bổ sung phản hồi thành công bắt buộc từ Wallet: `wallet.expense_updated` và `wallet.refunded`; nếu thiếu các phản hồi này, Expense không thể kết thúc thao tác sửa/xóa.
- Quy định cập nhật ledger theo nguyên tắc tất cả hoặc không gì cả: nếu debit mới thất bại, Wallet rollback phần đảo ledger cũ.
- Bổ sung luồng xóa khi khoản chi vẫn đang chờ lần ghi nợ đầu tiên và quy đổi trạng thái nghiệp vụ sang trạng thái API Expense.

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
- Consumer phải xử lý idempotent: event gửi lại không được tạo thêm thay đổi số dư hoặc ledger.

## 2. Các event trong hợp đồng

| Chiều gửi | Event (`type`) | Các trường bắt buộc trong `data` | Ý nghĩa |
|---|---|---|---|
| Expense → Wallet | `expense.created` | `expense_id`, `wallet_id`, `amount` | Yêu cầu Wallet kiểm tra và trừ tiền |
| Wallet → Expense | `wallet.debited` | `expense_id`, `wallet_id`, `amount` | Wallet đã trừ tiền và ghi sổ cái thành công |
| Wallet → Expense | `wallet.debit_rejected` | `expense_id`, `wallet_id` (có thể `null`), `reason` | Wallet từ chối ghi nợ; Expense từ chối khoản tạo mới hoặc giữ nguyên khoản cũ khi sửa thất bại |
| Wallet → service quan tâm | `wallet.balance_negative` | `expense_id`, `wallet_id`, `balance`, `attempted_amount`, `projected_balance` | Thông báo khoản chi sẽ làm số dư âm; Wallet từ chối giao dịch |
| Expense → Wallet | `expense.update_requested` | `expense_id`, `wallet_id`, `amount` | Yêu cầu Wallet đảo bút toán cũ rồi ghi nhận giá trị mới |
| Wallet → Expense | `wallet.expense_updated` | `expense_id`, `wallet_id`, `amount` | Wallet đã cập nhật ledger thành công |
| Expense → Wallet | `expense.delete_requested` | `expense_id` | Yêu cầu Wallet đảo bút toán của khoản chi đã ghi nợ |
| Wallet → Expense | `wallet.refunded` | `expense_id`, `wallet_id` (có thể `null`), `amount` | Wallet đã hoàn vào ví; nếu không có debit trước đó thì `amount` là `0` |

Trong `wallet.debit_rejected`, `wallet_id` được phép là `null` nếu ví không tồn tại hoặc không thuộc người dùng đó. `reason` là chuỗi mô tả, ví dụ `Insufficient wallet balance.` hoặc `Wallet does not exist.`.

`wallet.balance_negative` chỉ được phát cùng lúc với `wallet.debit_rejected` khi số dư dự kiến sau khi trừ tiền nhỏ hơn 0. Wallet không thực sự cho phép số dư trở thành âm.

## 3. Ví dụ payload

Ví dụ dưới đây chỉ là phần `data`; publisher đặt payload trong envelope ở mục 1.

### Expense yêu cầu trừ tiền (`expense.created`)

```json
{
  "expense_id": 152,
  "wallet_id": 9,
  "amount": 45000
}
```

### Wallet xác nhận đã trừ tiền (`wallet.debited`)

```json
{
  "expense_id": 152,
  "wallet_id": 9,
  "amount": 45000
}
```

### Wallet từ chối do không đủ số dư (`wallet.debit_rejected`)

```json
{
  "expense_id": 152,
  "wallet_id": 9,
  "reason": "Insufficient wallet balance."
}
```

### Expense yêu cầu sửa khoản chi (`expense.update_requested`)

`wallet_id` và `amount` là **giá trị mới** của khoản chi:

```json
{
  "expense_id": 152,
  "wallet_id": 12,
  "amount": 52000
}
```

### Expense yêu cầu xóa khoản chi (`expense.delete_requested`)

```json
{
  "expense_id": 152
}
```

### Wallet xác nhận sửa thành công (`wallet.expense_updated`)

```json
{
  "expense_id": 152,
  "wallet_id": 12,
  "amount": 52000
}
```

### Wallet xác nhận hoàn tiền thành công (`wallet.refunded`)

```json
{
  "expense_id": 152,
  "wallet_id": 12,
  "amount": 52000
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
   ├─ expense.update_requested → Wallet đảo bút toán cũ, ghi bút toán mới
   │     ├─ wallet.expense_updated → Expense áp dụng snapshot mới, kết thúc yêu cầu sửa
   │     └─ wallet.debit_rejected → Expense giữ snapshot cũ, kết thúc yêu cầu sửa với lỗi
   └─ expense.delete_requested → Wallet ghi bút toán đảo, giữ nguyên lịch sử cũ
         └─ wallet.refunded → Expense ẩn khoản chi, kết thúc yêu cầu xóa
```

- Expense tạo khoản chi ở trạng thái `pending`, rồi phát `expense.created`.
- Wallet xác thực ví thuộc `user_id`, khóa bản ghi ví, kiểm tra số dư, cập nhật số dư, ghi ledger và phát `wallet.debited` trong cùng transaction/outbox.
- Nếu ví không tồn tại hoặc số dư không đủ, Wallet không thay đổi số dư và phát `wallet.debit_rejected`. Nếu số dư dự kiến âm, Wallet đồng thời phát `wallet.balance_negative`.
- Expense chỉ chuyển khoản chi sang `CONFIRMED` sau khi nhận `wallet.debited`; chuyển sang `REJECTED` sau khi nhận `wallet.debit_rejected`. Khi xác nhận hoặc từ chối, Expense phát tiếp `expense.confirmed` hoặc `expense.rejected` theo hợp đồng Expense–Report.
- Khi sửa khoản chi đã được ghi nợ, Expense phát `expense.update_requested` với `expense_id`, `wallet_id` và `amount` mới. Wallet đảo bút toán cũ và ghi nhận giá trị mới nguyên tử. Thành công thì Wallet phát `wallet.expense_updated`; thất bại thì Wallet phải rollback toàn bộ thay đổi ledger và phát `wallet.debit_rejected`, để Expense giữ snapshot cũ.
- Khi xóa khoản chi đã được ghi nợ, Expense phát `expense.delete_requested`. Wallet cộng lại số tiền vào ví nội bộ bằng một ledger entry loại `EXPENSE_REVERSAL`, không sửa hoặc xóa ledger entry cũ, rồi phát `wallet.refunded` để Expense hoàn tất saga. Đây không phải giao dịch hoàn tiền qua ngân hàng.
- `wallet.expense_updated` và `wallet.refunded` là phản hồi hoàn tất bắt buộc. Không dùng lại `wallet.debited` cho cập nhật, và không để Expense phát `expense.updated`/`expense.deleted` trước khi thao tác Wallet hoàn tất.
- Sau khi saga thành công, Expense mới phát các fact `expense.updated` hoặc `expense.deleted` cho downstream. Các fact này không phải command và Wallet không được xử lý chúng như yêu cầu mới.
- Nếu event bị gửi lại, consumer bỏ qua cùng `event_id`. Wallet còn chống ghi nợ trùng theo `(user_id, expense_id)` và chống ghi ledger trùng bằng `source_key` duy nhất.
- Lỗi hạ tầng được xử lý bởi retry/DLX của messaging chung; không tự chuyển khoản chi sang `REJECTED` chỉ vì service tạm thời không kết nối được.
- Hợp đồng không quy định thời hạn tự kết thúc Saga. Khoản chi giữ trạng thái chờ cho tới khi nhận được event kết quả tương ứng; UI polling chỉ tải lại trạng thái, không tự hoàn tất Saga. Cần cảnh báo/vận hành theo outbox, queue và DLQ khi phản hồi bị trễ.

Trong API/database của Expense, `pending` tương ứng `PENDING`, `completed` tương ứng `CONFIRMED`, `rejected` tương ứng `REJECTED`, `cancel_pending` là đang chờ Wallet hoàn tất xóa và `cancelled` là đã xóa mềm. Khi thao tác cập nhật bị từ chối, khoản chi gốc vẫn `completed`, giữ nguyên dữ liệu và chỉ lưu lỗi của yêu cầu sửa.

## 5. Sửa/xóa và thứ tự event

- `expense.update_requested` mang các giá trị mới `wallet_id` và `amount` cùng `expense_id`; Expense lưu snapshot đầy đủ để chỉ áp dụng sau khi nhận `wallet.expense_updated`.
- `expense.delete_requested` chỉ cần `expense_id`; Wallet tra cứu khoản ghi nợ trước đó để tạo bút toán đảo.
- Wallet lưu trạng thái theo `expense_id` để tránh trừ lại khi event bị gửi lại. Nếu nhận `expense.delete_requested` trước `expense.created`, Wallet lưu dấu xóa để event tạo đến muộn không làm phát sinh khoản ghi nợ.
- Sửa nội dung không ảnh hưởng đến ví hoặc số tiền vẫn phát `expense.update_requested`; Wallet cần xác nhận thành công bằng `wallet.expense_updated`, không bỏ phản hồi vì ledger không đổi.
- Nếu người dùng xóa một khoản chi vẫn đang chờ lần ghi nợ đầu tiên, Expense đánh dấu yêu cầu hủy và chưa phát `expense.delete_requested`. Nếu nhận `wallet.debited`, Expense mới phát `expense.delete_requested`; nếu nhận `wallet.debit_rejected`, Expense hủy mềm bản ghi mà không cần hoàn tiền.
- Wallet chỉ phát phản hồi thành công sau khi cập nhật ví và ledger đã commit. `wallet.expense_updated` phản ánh giá trị mới; `wallet.refunded` phản ánh ví và số tiền đã được hoàn. Nếu Wallet không có debit cho `expense_id`, Wallet lưu tombstone để chặn debit đến muộn rồi trả `wallet.refunded` với `wallet_id: null`, `amount: 0`. Các phản hồi phải giữ cùng `user_id` và `expense_id` để Expense ghép đúng operation đang chờ.

## 6. Chuyển tiền giữa hai tài khoản trong app

Chuyển tiền giữa hai người dùng là chức năng riêng của Wallet, không thuộc saga Expense. Request cung cấp `recipient_user_id` và `destination_wallet_id`. Wallet xác thực ví gửi thuộc người đang đăng nhập và ví nhận thuộc `recipient_user_id`, khóa cả hai ví, rồi ghi trừ tiền, cộng tiền, bản ghi chuyển tiền và hai ledger entry trong cùng một database transaction.

Chuyển tiền này chỉ cập nhật số dư nội bộ của ExpenseSnap; không kết nối hoặc chuyển tiền thật qua ngân hàng/MoMo.

## 7. Checklist triển khai và xác nhận

- [ ] Expense phát `expense.created` với `expense_id`, `wallet_id`, `amount`.
- [ ] Expense nhận `wallet.debited` và `wallet.debit_rejected`.
- [ ] Expense phát `expense.confirmed` sau khi nhận `wallet.debited`; phát `expense.rejected` sau khi nhận `wallet.debit_rejected`.
- [ ] Expense phát `expense.update_requested` (`expense_id`, `wallet_id`, `amount`) và `expense.delete_requested` (`expense_id`).
- [ ] Wallet phản hồi `wallet.expense_updated` khi cập nhật thành công và `wallet.refunded` khi hoàn tiền thành công.
- [ ] Command gửi Wallet không trùng tên với fact `expense.updated`/`expense.deleted` phát cho downstream sau khi Saga kết thúc.
- [ ] Hai service dùng cùng `user_id` từ JWT, đơn vị VND nguyên và cách truyền `request_id`.
- [ ] Wallet rollback giao dịch cập nhật nếu debit mới thất bại, để số dư và ledger cũ vẫn khớp với Expense.
- [ ] Hai service owner xác nhận payload và thứ tự xử lý trước khi coi phiên bản 1.1 là hợp đồng đã chốt.
