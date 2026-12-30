# Thêm khoản chi thủ công trong ExpenseSnap

## Có thể ghi khoản chi khi không có biên lai hay ảnh hóa đơn không?

Vào **Giao dịch** rồi bấm **Thêm khoản chi**. Nhập số tiền lớn hơn 0, chọn **Danh mục**, chọn ví ở **Trừ từ ví** và kiểm tra **Ngày chi**. Có thể ghi cửa hàng hay ghi chú và để trống ảnh hóa đơn. Ví dụ, để ghi tiền xe buýt 10.000 đ hôm qua, nhập 10000, chọn ngày hôm qua và ví đã dùng. Nhấn **Lưu khoản chi** rồi đợi ví xác nhận. Trạng thái **Đang xử lý** có nghĩa là chưa có kết quả cuối cùng.

Nguồn tham khảo — ExpenseSnap, `Frontend/lib/screens/expenses/expense_list_screen.dart`, `Frontend/lib/screens/expenses/expense_form_screen.dart` và `Backend/services/expense_service/expenses/models.py`.
