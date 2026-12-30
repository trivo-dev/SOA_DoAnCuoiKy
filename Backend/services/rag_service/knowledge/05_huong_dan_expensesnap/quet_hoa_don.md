# Quét hóa đơn bằng OCR trong ExpenseSnap

## Quét xong thì ảnh đã được lưu chưa?

Chọn **Chụp hóa đơn**, rồi bấm nút chụp hoặc chọn **Thư viện**. Ứng dụng đọc ảnh trên thiết bị và gợi ý cửa hàng, tổng tiền, ngày chi khi nhận diện được. Kiểm tra ba trường trên form, sửa chỗ đọc sai, chọn danh mục và ví. Ví dụ, nếu máy đọc nhầm ngày in thành ngày mua, hãy bấm **Ngày chi** để chọn lại. Với ảnh quét mới, chỉ khi bấm **Lưu khoản chi** ứng dụng mới tải ảnh còn đính kèm lên Firebase và gửi yêu cầu tạo khoản chi. Thoát trước khi lưu sẽ bỏ bản tạm của lần quét, không tạo khoản chi.

Nguồn tham khảo — ExpenseSnap, `Frontend/lib/screens/receipt_capture/receipt_capture_screen.dart`, `Frontend/lib/screens/expenses/expense_form_screen.dart` và `Frontend/lib/services/expense_service.dart`.
