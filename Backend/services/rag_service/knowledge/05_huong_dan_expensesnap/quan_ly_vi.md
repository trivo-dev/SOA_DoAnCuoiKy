# Hướng dẫn quản lý ví

## Ví trong ExpenseSnap là gì

Ví trong ExpenseSnap dùng để theo dõi số dư và chi tiêu. Ví không kết nối với ngân hàng hay MoMo thật, nên các thao tác trong ứng dụng không làm thay đổi tiền trong tài khoản thật của bạn. Mỗi tài khoản có sẵn một ví mặc định tên là Tiền mặt.

Nguồn tham khảo — ExpenseSnap, `Backend/services/wallet_service/wallets/views.py` và `Frontend/lib/screens/wallet/wallet_screen.dart`.

## Cách thêm khoản thu vào ví

Vào **Cá nhân**, chọn **Ví của tôi**, rồi bấm **Ghi khoản thu**. Trong hộp **Ghi nhận khoản thu**, chọn **Ví nhận**, nhập số tiền dương, thêm mô tả nếu cần rồi bấm **Lưu**. Ví dụ, ghi nhận thành công 200.000 đ vào ví Tiền mặt sẽ tăng số dư ví đó thêm 200.000 đ.

Nguồn tham khảo — ExpenseSnap, `Frontend/lib/screens/profile/profile_screen.dart` và `Frontend/lib/screens/wallet/wallet_screen.dart`.

## Giao dịch bị từ chối do thiếu số dư thì ví có bị trừ tiền không?

Khi bạn thêm khoản chi, ứng dụng kiểm tra số dư của ví đã chọn. Nếu ví không đủ tiền, khoản chi bị từ chối và tiền trong ví được giữ nguyên. Bạn có thể ghi nhận thêm khoản thu cho ví, hoặc chọn ví khác còn đủ tiền.
Ví dụ, nếu ví chỉ còn 80.000 đ thì không thể ghi nhận khoản chi mới 95.000 đ từ ví này. Chỉ ghi khoản thu khi thực sự có tiền vào.

Nguồn tham khảo — ExpenseSnap, `Backend/services/wallet_service/wallets/consumers.py` và `Backend/services/expense_service/expenses/consumers.py`.
