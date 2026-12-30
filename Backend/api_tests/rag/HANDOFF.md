# Bàn giao nội dung RAG và thông báo hóa đơn

Trần Quốc Tuân · 30/12/2026 · `feature/rag-content-evaluation` → `develop`

Khi kiểm tra, HEAD và `develop` cục bộ cùng ở `3049696`. Nhánh `origin/develop` đi trước một commit `26c03ac` chỉ thay đổi Frontend. Phạm vi bàn giao gồm 27 file trong Backend. Giữ nguyên 5 file đăng ký plugin Flutter đã thay đổi sẵn trên máy.

## Kết quả kiểm tra cục bộ

**Chưa nghiệm thu độ chính xác RAG.** Cả 20 câu đều lấy đúng đường dẫn tài liệu qua gateway ở chế độ mẫu. Không có khóa Gemini nên chưa chạy embedding và sinh câu trả lời thật. Không dùng tỷ lệ khớp nguồn để công bố độ chính xác của mô hình.

| Hạng mục | Bằng chứng |
| --- | --- |
| Kho tri thức | 20 file, 5 chủ đề, 24 đoạn. Đoạn dài nhất 743 ký tự. Tất cả tiêu đề, nội dung và vị trí khớp với dữ liệu nạp qua kiểm tra hash, 0 vector. |
| Bộ đề | 20 ID và 20 câu khác nhau, 4 câu mỗi chủ đề. Cả 20 đường dẫn đều có tài liệu. 11 đường dẫn mã nguồn app trong tài liệu đều tồn tại. |
| Gateway local | Hai lượt chạy 20 câu qua `POST /api/chat/`. Lượt cuối có 20 HTTP 200, 20 phản hồi mẫu, 20 nguồn khớp, 0 PASS nghiệm thu. [Câu trả lời và nguồn từng câu](results.local.md). |
| Câu ngoài tài liệu | CTRL-01 thất bại. Hỏi mã giảm giá vé tàu nhưng nhận đoạn chia hạn mức tuần. |
| Django | 37/37 test thông báo, 9/9 test Scan và 11/11 test Chat đạt. Các test Chat giả lập Gemini hoặc sử dụng chế độ mẫu. |
| Flutter | Trên emulator-5554 đã mở Giao dịch, Thêm khoản chi, Chụp hóa đơn, Cá nhân, Ví của tôi và Ghi khoản thu. Chỉ đối chiếu giao diện, không lưu giao dịch. |
| Chưa kiểm tra | Chất lượng Gemini, bản deploy, truyền qua broker và nhận push FCM thật trên điện thoại. |

Máy local dùng PostgreSQL cũ thiếu database `rag`, khiến container khởi động lại liên tục. Đã tạo riêng database này và chạy migration có sẵn của dịch vụ. Đã nạp tài liệu qua `ingest_documents` và build lại `notification-consumer`. Không thêm migration, cột, API hay thư viện cho ứng dụng.

## Phân tích sai lệch và điểm cần phối hợp với Võ Minh Trí

Bên cạnh bộ đề chính, kiểm tra trực tiếp hàm tìm đoạn mẫu với 8 câu diễn đạt khác. Ban đầu 6/8 trỏ đúng file. Câu tính phần trăm hạn mức bị đưa sang lập ngân sách tháng, câu giao dịch bị từ chối bị đưa sang đối chiếu số dư. Đã sửa hai tiêu đề và bổ sung từ «biên lai» cho mục thêm khoản chi thủ công để tránh nhầm sang mục ví. Lần cuối 8/8 trỏ đúng file. Kiểm tra bổ sung này chỉ đo tìm kiếm theo từ trùng.

[Hàm trả dữ liệu mẫu](../../services/rag_service/chat/rag.py) luôn chọn đoạn có nhiều từ trùng nhất khi kho có tài liệu. Hành vi này giải thích kết quả CTRL-01. Thêm đáp án cho câu đối chứng vào kho sẽ làm mất ý nghĩa của bài kiểm tra. Cần chạy lại khi có khóa, kiểm tra nhánh từ chối khi thiếu thông tin và đối chiếu từng câu với nguồn trước khi xác nhận tối thiểu 16/20. Xem [lệnh tích hợp, kiểm thử và cách chấm](README.md).

## Lỗi số tiền khi quét

[Scan Service](../../services/scan_service/scans/receipt_access.py) kiểm tra quyền truy cập ảnh với Receipt Service. [Worker](../../services/scan_service/scans/management/commands/run_scan_worker.py) ghi `scan.completed` với `data.total_amount` vào outbox. Relay chuyển sự kiện qua RabbitMQ. Consumer cũ đọc `total`, khiến thông báo mất số tiền. Hộp thư và FCM dùng chung nội dung `body`. OCR mới trên thiết bị không gửi sự kiện này.

- Trước khi sửa, test tái hiện được lỗi với 567938 và 0. Sau khi sửa, thông báo hiện đúng 567.938 đ và 0 đ. Thiếu khóa hoặc nhận null thì vẫn có lời nhắc, không điền số tiền. Tên cửa hàng nếu có vẫn hiển thị.
- Test PostgreSQL cô lập thao tác đóng kết nối trong helper, vì Django TestCase đã mở giao dịch bao quanh test. Xử lý kết nối khi chạy thật giữ nguyên.
- Kiểm tra bổ sung dùng ảnh thử của kịch bản Tesseract trong vùng tạm, hai database SQLite trong bộ nhớ và worker thực. Chuyển cùng một envelope từ outbox thẳng vào `handle_message` hai lần. Nhận hai ACK, một thông báo và một lần gọi hàm gửi push giả lập. Không gửi đến thiết bị thật.

> Đã đọc xong hóa đơn
>
> 60.567 đ. Chạm để kiểm tra và lưu khoản chi.

## Danh sách file

Hai file có sẵn được bổ sung nguồn và ví dụ là `50_30_20.md` và `quan_ly_vi.md`. 18 file kiến thức còn lại được tạo mới.

| Thư mục trong knowledge | File |
| --- | --- |
| `01_quan_ly_tai_chinh` | [nhat_ky_chi_tieu.md](../../services/rag_service/knowledge/01_quan_ly_tai_chinh/nhat_ky_chi_tieu.md), [nhu_cau_va_mong_muon.md](../../services/rag_service/knowledge/01_quan_ly_tai_chinh/nhu_cau_va_mong_muon.md), [doi_chieu_so_chi.md](../../services/rag_service/knowledge/01_quan_ly_tai_chinh/doi_chieu_so_chi.md), [50_30_20.md](../../services/rag_service/knowledge/01_quan_ly_tai_chinh/50_30_20.md) |
| `02_phan_tich_chi_tieu` | [ngan_sach_thang.md](../../services/rag_service/knowledge/02_phan_tich_chi_tieu/ngan_sach_thang.md), [han_muc_danh_muc.md](../../services/rag_service/knowledge/02_phan_tich_chi_tieu/han_muc_danh_muc.md), [vuot_ngan_sach.md](../../services/rag_service/knowledge/02_phan_tich_chi_tieu/vuot_ngan_sach.md), [han_muc_tuan.md](../../services/rag_service/knowledge/02_phan_tich_chi_tieu/han_muc_tuan.md) |
| `03_tiet_kiem` | [muc_tieu_tiet_kiem.md](../../services/rag_service/knowledge/03_tiet_kiem/muc_tieu_tiet_kiem.md), [quy_du_phong.md](../../services/rag_service/knowledge/03_tiet_kiem/quy_du_phong.md), [thoi_quen_tiet_kiem.md](../../services/rag_service/knowledge/03_tiet_kiem/thoi_quen_tiet_kiem.md), [chi_phi_dinh_ky.md](../../services/rag_service/knowledge/03_tiet_kiem/chi_phi_dinh_ky.md) |
| `04_tai_chinh_co_ban` | [lai_kep.md](../../services/rag_service/knowledge/04_tai_chinh_co_ban/lai_kep.md), [dong_tien.md](../../services/rag_service/knowledge/04_tai_chinh_co_ban/dong_tien.md), [chi_phi_vay.md](../../services/rag_service/knowledge/04_tai_chinh_co_ban/chi_phi_vay.md), [du_no_the.md](../../services/rag_service/knowledge/04_tai_chinh_co_ban/du_no_the.md) |
| `05_huong_dan_expensesnap` | [quet_hoa_don.md](../../services/rag_service/knowledge/05_huong_dan_expensesnap/quet_hoa_don.md), [them_khoan_chi.md](../../services/rag_service/knowledge/05_huong_dan_expensesnap/them_khoan_chi.md), [tim_khoan_chi.md](../../services/rag_service/knowledge/05_huong_dan_expensesnap/tim_khoan_chi.md), [quan_ly_vi.md](../../services/rag_service/knowledge/05_huong_dan_expensesnap/quan_ly_vi.md) |

- Đã sửa [consumers.py](../../services/notification_service/notifications/consumers.py) và [tests.py](../../services/notification_service/notifications/tests.py) trong Notification Service.
- Tạo [cases.json](cases.json), [evaluate.py](evaluate.py), [README.md](README.md), [results.local.md](results.local.md) và `HANDOFF.md` trong `Backend/api_tests/rag/`.

## Commit đề xuất

```text
feat(rag): bổ sung 5 chủ đề kiến thức và bộ đánh giá 20 câu qua gateway
fix(notification): hiển thị tổng tiền từ total_amount khi quét xong hóa đơn
```

## Nội dung Pull Request

**Tiêu đề** — Bổ sung tài liệu và bộ kiểm thử RAG, sửa thông báo thiếu tổng tiền hóa đơn

**Phạm vi** — Thêm 18 tài liệu, cập nhật 2 tài liệu có sẵn theo 5 chủ đề, bổ sung bộ câu hỏi kèm đáp án và script gọi gateway. Sửa consumer đọc đúng trường tổng tiền, có regression test cho số dương, 0, null và thiếu trường. Dùng hợp đồng API và model hiện có.

**Kiểm thử** — 57 test Django đạt. Đã nạp 24 đoạn và kiểm tra 20 câu qua gateway local. Các phản hồi mẫu khớp nguồn 20/20 nhưng chưa đạt điều kiện nghiệm thu mô hình. Câu ngoài tài liệu chưa được từ chối trong chế độ mẫu.

**Cần kiểm tra trước khi nghiệm thu** — Nạp lại tài liệu với cấu hình Gemini của nhóm, chạy lại bộ đề, duyệt ít nhất 16 câu đúng có căn cứ và kiểm tra CTRL-01. Khi có URL và quyền, lặp lại trên gateway deploy.
