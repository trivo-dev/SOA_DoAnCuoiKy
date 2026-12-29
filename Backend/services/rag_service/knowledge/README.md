# Cách viết tài liệu cho trợ lý

File này không được nạp vào trợ lý. Mỗi chủ đề là một thư mục, mỗi mục là một file `.md`:

- `01_quan_ly_tai_chinh/`: thu chi, 50/30/20, ngân sách tháng, thiết yếu và không thiết yếu
- `02_phan_tich_chi_tieu/`: thói quen, khoản chi bất hợp lý, cách giảm chi
- `03_tiet_kiem/`: mục tiêu, kế hoạch ngắn và dài hạn, quỹ dự phòng
- `04_tai_chinh_co_ban/`: lãi suất, nợ, thẻ tín dụng, dòng tiền
- `05_huong_dan_expensesnap/`: ví, hạn mức, giao dịch, biểu đồ

Quy tắc:

1. Dòng đầu là `# Tên tài liệu`. Mỗi ý hoặc câu hỏi là một mục `## ...`, dài khoảng 3 đến 8 câu.
2. Mỗi mục phải tự hiểu được khi đọc riêng, không viết "như đã nói ở trên".
3. Phần hướng dẫn app phải bấm thử trên app rồi mới viết, đúng tên nút đang hiển thị.
4. Số liệu hoặc quy định lấy từ bên ngoài thì ghi nguồn ở cuối mục.

Sửa xong thì chạy `python manage.py ingest_documents`.
