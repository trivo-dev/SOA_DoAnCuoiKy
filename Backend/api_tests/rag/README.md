# Kiểm thử nội dung ExpenseSnap RAG

Xem [kiến trúc Modular RAG, benchmark và lệnh kiểm thử](../../../docs/MODULAR_RAG.md).

## Kiểm thử ngoại tuyến

Từ thư mục gốc, dùng rag-service đã build và kho PostgreSQL đã nạp. Các lệnh này không gọi Gemini.

```powershell
python -X utf8 Backend/api_tests/rag/test_query_router.py
python -X utf8 Backend/api_tests/rag/test_retrieval.py
python -X utf8 Backend/api_tests/rag/test_retrieval.py --extended
python -X utf8 Backend/api_tests/rag/test_retrieval.py --benchmark
python -X utf8 Backend/api_tests/rag/benchmark_modular.py
python -X utf8 Backend/api_tests/rag/benchmark_modular.py --holdout
```

Benchmark dùng TF-IDF thật, tắt cache và thay bước sinh bằng mock. `check_live.py` dành riêng cho kiểm tra một câu với Gemini thật khi đã có đủ vector semantic. Lệnh này có thể tốn quota.

## Chạy với vector cục bộ và Gemini 3.1 Flash-Lite

Chạy từ thư mục gốc sau khi cập nhật mã dịch vụ.

```powershell
docker compose up -d --build --no-deps --wait rag-service
docker compose exec -T rag-service python manage.py ingest_documents --local
```

Chế độ này lưu vector tần suất từ và cặp từ trong cột JSON của PostgreSQL. Khi truy vấn, dịch vụ tính trọng số TF-IDF theo kho hiện tại, xếp hạng bằng cosine và dùng tối đa RAG_TOP_K đoạn đạt RAG_LOCAL_MIN_SCORE (mặc định 0.13). Từ đồng nghĩa có thể khó khớp. Gemini vẫn cần khóa hoạt động để sinh câu trả lời. Lỗi 402 ở bước này cần kiểm tra tài khoản Gemini.

Cột JSON có thể giữ đồng thời tần suất từ và vector Gemini ở hai trường riêng. Lệnh nạp có khóa và bật semantic bổ sung vector cho đoạn thiếu hoặc đã thay đổi. `--local` giữ vector semantic tương thích của đoạn không đổi. Kiểm tra đủ năm thư mục trước khi nạp vì trình nạp đồng bộ cả những tài liệu bị gỡ.

[20 câu và đáp án chuẩn](cases.json) · [Kết quả local theo từng câu](results.local.md) · [Kho tài liệu](../../services/rag_service/knowledge)

## Phạm vi và tích hợp

Mỗi chủ đề có bốn file Markdown và bốn câu. Các tên thư mục giữ theo [quy ước của rag-service](../../services/rag_service/knowledge/README.md).

| ID | Chủ đề | Thư mục trong knowledge | Số đoạn |
| --- | --- | --- | ---: |
| RAG-01 đến 04 | Quản lý chi tiêu cá nhân | 01_quan_ly_tai_chinh | 6 |
| RAG-05 đến 08 | Lập ngân sách và hạn mức | 02_phan_tich_chi_tieu | 4 |
| RAG-09 đến 12 | Tiết kiệm | 03_tiet_kiem | 4 |
| RAG-13 đến 16 | Kiến thức tài chính cơ bản | 04_tai_chinh_co_ban | 4 |
| RAG-17 đến 20 | Hướng dẫn dùng ExpenseSnap | 05_huong_dan_expensesnap | 6 |

Trình nạp [documents.py](../../services/rag_service/chat/documents.py) đọc đệ quy các file Markdown trừ README. Dòng `#` đặt tên tài liệu. Mỗi mục `##` tạo một đoạn có tiêu đề, nội dung và nguồn riêng. Giới hạn của trình tách là 1.500 ký tự. Để bộ đề và báo cáo ở ngoài `knowledge/` để câu hỏi, đáp án và kết quả không lọt vào dữ liệu truy xuất.

Các ví dụ tiền tệ minh họa cách tính. Với truy vấn tài khoản được hỗ trợ, Snapie dùng API đã xác thực theo người đăng nhập. Dữ liệu trả về từ các API này không đi vào Gemini hoặc cache câu trả lời.

## Nạp và chạy từ thư mục gốc repo

Dùng Docker Compose với gateway, PostgreSQL, registry và rag-service của dự án. Máy chạy script cần Python 3.10 trở lên và `requests` trong [requirements.txt](../requirements.txt). Dùng cùng phiên bản code và kho tài liệu trên máy chạy backend. Với PostgreSQL cũ, nếu log báo thiếu database `rag`, chỉ chạy lệnh tạo một lần.

```powershell
docker compose exec -T postgres createdb -U expensesnap -O expensesnap rag
```

Để chạy mô hình thật, người giữ khóa đặt `GEMINI_API_KEY` trong `Backend/.env` trên máy chạy dịch vụ. Sau khi thay đổi môi trường, tạo lại riêng rag-service để nhận cấu hình. Docker Compose gắn thư mục tài liệu ở chế độ chỉ đọc. Nếu chỉ sửa Markdown thì bắt đầu từ lệnh nạp.

```powershell
docker compose up -d --no-deps --force-recreate --wait rag-service
docker compose exec -T rag-service python manage.py ingest_documents
python -X utf8 Backend/api_tests/rag/evaluate.py --local --output Backend/api_tests/rag/results.local.md
```

Nếu đạt giới hạn Gemini khi nạp, chạy lại khi quota cho phép. Khi chưa có khóa, dịch vụ vẫn nạp TF-IDF và có thể trả trích đoạn kèm nguồn. Sau khi thêm khóa, nạp lại để bổ sung vector semantic. Khi đánh giá generation, loại các phản hồi trích dẫn do lỗi dịch vụ khỏi số câu sinh thành công.

Chế độ `--local` dùng Simple JWT trong container rag-service để tạo token test tạm thời theo cách của [chat/tests.py](../../services/rag_service/chat/tests.py). Đích luôn là `http://127.0.0.1:8000/api/chat/`. Script không in hay lưu token. Khi kiểm tra bản deploy, đặt `GATEWAY_URL` là địa chỉ HTTPS gốc không kèm đường dẫn API và `RAG_TOKEN` là access token hợp lệ của tài khoản kiểm thử trong môi trường của tiến trình. Bỏ `--local`.

```powershell
python -X utf8 Backend/api_tests/rag/evaluate.py --output Backend/api_tests/rag/results.deploy.md
```

## Cách đọc kết quả

Mỗi lần chạy gửi 20 câu qua `POST /api/chat/` với JSON `{"question":"..."}` và một câu kiểm soát tính riêng. Script chờ theo `Retry-After` khi gặp HTTP 429, tối đa hai lần thử lại. Giới hạn mặc định là 10 câu mỗi phút nên mất khoảng hai phút hoặc hơn.

- Mỗi câu có ID, chủ đề, câu hỏi, ý đúng, nhóm từ khóa và đường dẫn tài liệu. Báo cáo thêm HTTP, câu trả lời, nguồn thực tế, PASS/FAIL và lý do. Trong một nhóm, dấu `|` phân cách các cách diễn đạt tương đương.
- Để PASS tự động cần HTTP 200, câu trả lời thật, đủ nhóm từ khóa trong phần nội dung và ít nhất một phần tử `sources` có `title` cùng đường dẫn `source` đúng. Dữ liệu mẫu luôn FAIL. Xem riêng tỷ lệ khớp nguồn để đánh giá việc nạp và tìm tài liệu.
- CTRL-01 hỏi về mã giảm giá vé tàu ngoài tài liệu. Cần báo «chưa có thông tin» và trả `sources: []`. Câu này không nằm trong mẫu số 20.
- Mã thoát 0 yêu cầu đủ 20 phản hồi thật, ít nhất 16 PASS tự động và CTRL-01 đạt. Mã 1 báo chưa đạt hoặc có lỗi. Trước khi nghiệm thu, đọc từng câu với tài liệu tương ứng. Trừ các câu sai phép tính, đảo ý, bịa tính năng, thêm dữ kiện ngoài nguồn hoặc gán ví dụ cho tài khoản cá nhân. Xét lại câu đúng ý nhưng dùng từ đồng nghĩa. Accuracy cuối cùng bằng số câu đúng đã duyệt chia cho 20.

## Chạy lại các test Django bằng PowerShell

`Backend/.dockerignore` loại các file `tests.py` khỏi image. Các lệnh sau gắn mã kiểm thử chỉ đọc và dùng database test riêng.

```powershell
docker compose run --rm --no-deps -v "${PWD}\Backend\services\notification_service\notifications:/app/services/notification_service/notifications:ro" notification-service python manage.py test notifications.tests
docker compose run --rm --no-deps -v "${PWD}\Backend\services\scan_service\scans:/app/services/scan_service/scans:ro" scan-worker python manage.py test scans.tests
docker compose run --rm -T --no-deps -e GEMINI_API_KEY= -v "${PWD}\Backend\services\rag_service\chat:/app/services/rag_service/chat:ro" rag-service python manage.py test --noinput
```

Sau khi cập nhật consumer trên máy chạy bản demo, chạy `docker compose up -d --build --no-deps notification-consumer`. Kiểm tra thông báo bằng sự kiện `scan.completed` từ scan-worker. Quét mới trên điện thoại chạy OCR cục bộ nên không phát sự kiện này.
