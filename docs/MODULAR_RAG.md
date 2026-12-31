# Modular RAG cho Snapie trong ExpenseSnap

Đánh giá cục bộ ngày 30/12/2026 trên nhánh `feature/rag-content-evaluation`. Dịch vụ chạy ở chế độ modular. Kho PostgreSQL có 24 đoạn TF-IDF, chưa có vector semantic. Câu hỏi kiến thức đủ căn cứ vẫn có thể gọi Gemini để sinh câu trả lời khi có khóa. Đợt kiểm thử này không gọi Gemini thật.

## Trước và sau

Luồng cũ nhận câu hỏi qua Gateway và Django REST Framework, kiểm tra khóa, tra cache, tìm tài liệu rồi gọi Gemini. Khi thiếu khóa, nó có thể chọn tài liệu trùng nhiều từ nhất để trả lời mẫu. Lời chào, câu hỏi cần làm rõ và truy vấn tài khoản đều có thể đi qua luồng tìm tài liệu. Không có bước riêng để kiểm tra một tài liệu liên quan có đủ căn cứ trả lời hay chưa.

Bản đang làm trước khi nâng cấp đã có chuẩn hóa tiếng Việt, TF-IDF, cosine và RRF. RRF dùng hằng số 60 và chỉ lấy Top-K từng nhánh trước khi gộp. Hai chế độ ingest dùng cùng một cột JSON với hai cách biểu diễn thay thế nhau. Trên cơ sở dữ liệu đang chạy chỉ có `local-tfidf-v2`.

Bản mới dùng lại Django, PostgreSQL, tài liệu Markdown, Gemini REST và cache. Các bước định tuyến, tìm kiếm, lọc, kiểm tra căn cứ, dựng prompt và xử lý lỗi có thể kiểm thử riêng. Không thêm thư viện AI, dịch vụ lưu vector, bảng hay migration.

```mermaid
flowchart TD
    U[Flutter / Gateway] --> V[JWT, giới hạn tần suất, kiểm tra câu hỏi]
    V --> N[Giữ câu gốc và chuẩn hóa tiếng Việt]
    N --> R{Định tuyến}
    R -->|Chào, xã giao| T[Mẫu Snapie]
    R -->|Ngoài phạm vi, mơ hồ| F[Giới hạn phạm vi hoặc hỏi lại]
    R -->|Tài khoản| P[API nội bộ với JWT hiện tại]
    P -->|Không đủ thông tin| F
    R -->|Kiến thức, chưa rõ| G{Cần dữ liệu ngoài kho?}
    G -->|Có| F
    G -->|Không| C{Cache tri thức}
    C -->|Trượt| L[TF-IDF]
    C -->|Trượt| S[Semantic khi có chỉ mục và khóa]
    S -->|Lỗi hoặc thiếu vector| L
    S --> H[RRF theo ID đoạn]
    L --> H
    H --> E[Lọc liên quan và kiểm tra căn cứ]
    E -->|Thiếu| F
    E -->|Đủ| B{Có khóa?}
    B -->|Có| M[Prompt JSON và Gemini]
    B -->|Không| X[Trích tài liệu hoặc báo gián đoạn]
    M -->|Lỗi| X
    M -->|Thiếu căn cứ| F
    C -->|Trúng| A[answer, sources]
    M -->|Trả lời| A
    F --> A
    T --> A
    P --> A
    X --> A
```

Sơ đồ mô tả các nhánh logic. Hai bộ tìm kiếm chạy trong cùng tiến trình. Khi nhà cung cấp lỗi và không có trích đoạn tin cậy, API vẫn có thể trả 502/503 với `detail` theo hợp đồng sẵn có.

## Luồng xử lý và giới hạn

1. **Đầu vào.** `POST /api/chat/` vẫn nhận `{"question":"..."}`. Phải có JWT, câu hỏi dài 1–500 ký tự sau khi bỏ khoảng trắng biên. Hạn mức mặc định 10 yêu cầu/phút/người dùng. HTTP 200 chỉ có `answer` và `sources` với `title`, `source`. Không thêm metadata vào Android. Các lỗi xác thực, dữ liệu sai và giới hạn tần suất tương ứng 401, 400, 429.
2. **Tiền xử lý.** Giữ nguyên `original_query` sau serializer cho embedding và generation. NFC, casefold, tách token, loại dấu, đổi đ thành d và chuẩn hóa khoảng cách cho `normalized_query`. Bảo toàn ngày, phần trăm và giá trị số. `focused_query` giữ dấu cho so khớp chính tả. Phần chào hoặc cảm ơn ở biên được bỏ khỏi nội dung dùng để phân loại nếu còn yêu cầu chính.
3. **Định tuyến.** `GREETING` và `SMALL_TALK` trả lời cục bộ. `OUT_OF_DOMAIN` giới thiệu phạm vi hỗ trợ. `AMBIGUOUS_QUERY` hỏi lại vì hợp đồng hiện chỉ có một câu hỏi. Bốn nhóm này không cần truy xuất hay AI. `KNOWLEDGE_QUERY` và `UNKNOWN` được thử tìm bằng chứng. Từ khóa dữ liệu thị trường, tỷ giá, lãi suất hiện hành và yêu cầu về cấu hình nhạy cảm được kiểm tra trước khi gọi mô hình. Không tự tìm trên Internet.
4. **Tài khoản.** `PERSONAL_FINANCE_QUERY` dùng service registry và chỉ chuyển Authorization của request đã xác thực cho API đọc, tắt chuyển hướng. Không nhận user ID do người hỏi cung cấp. Không gửi dữ liệu lấy về cho mô hình, không lưu vào cache chung, không viết SQL. Trả lời theo kỳ được hỗ trợ hoặc báo giới hạn nếu thiếu quyền, API lỗi, bộ lọc hoặc thời gian chưa đủ rõ.
5. **Truy xuất.** TF-IDF tính trọng số theo kho, dùng unigram, bigram, cosine, độ phủ từ và dấu của từ ngắn. Sau ngưỡng lexical, cụm chủ đề xuất hiện trọn vẹn trong tiêu đề được ưu tiên. Ví dụ, hai hướng dẫn thêm khoản thu và khoản chi có nhiều từ chung. Cụm “thêm khoản chi” giúp chọn đúng hướng dẫn. Nhánh semantic chỉ tạo vector của câu hỏi khi có vector tài liệu tương thích. Nếu không thể dùng, luồng chuyển sang TF-IDF. Chế độ `semantic_only` tôn trọng kết quả rỗng hợp lệ.
6. **RRF.** Lấy tối đa 12 ứng viên mỗi nhánh, cộng `1 / (k + rank)` với rank bắt đầu ở 1, k mặc định 60. Mỗi ID có tối đa một phiếu mỗi nhánh. Điểm RRF chỉ để xếp hạng. Ngưỡng cosine 0,13 và 0,5 áp dụng riêng trước khi gộp. Không cộng cosine vào RRF. Giữ ngưỡng lexical theo kết quả hồi quy. Ngưỡng semantic kế thừa từ cấu hình cũ, chưa được hiệu chỉnh bằng embedding thật.
7. **Bằng chứng.** Kiểm tra nội dung rỗng, tín hiệu semantic, từ chung, cụm từ, tiêu đề và từ khóa trong câu hỏi định nghĩa. Sau lọc giữ tối đa 4 đoạn, chỉ liệt kê một lần mỗi nguồn. Các trạng thái là `ANSWERABLE`, `NO_RELEVANT_DOCUMENT`, `INSUFFICIENT_CONTEXT`, `NEED_CLARIFICATION`. Những nhánh không cần đánh giá dùng `NOT_APPLICABLE`. Đây là quy tắc ước lượng. Một đoạn về lãi kép chưa đủ để công bố lãi suất hiện tại của ngân hàng.
8. **Sinh câu trả lời.** Prompt chỉ dựng khi có tài liệu và khóa. Câu hỏi và tài liệu được đặt trong JSON riêng với chỉ dẫn hệ thống. Prompt yêu cầu chỉ dùng bằng chứng, bỏ qua chỉ dẫn bên trong dữ liệu và trả `KHONG_CO_THONG_TIN` nếu thiếu căn cứ. Nguồn do backend lấy từ các đoạn đưa vào prompt. Đây là danh sách ngữ cảnh, chưa xác minh từng mệnh đề. Chỉ cache câu trả lời kiến thức thành công theo phiên bản kho, model, cấu hình và câu hỏi. Các nhánh suy giảm không được cache.
9. **Xử lý sự cố.** Retry có giới hạn cho lỗi mạng, timeout và HTTP 408/429/500/502/503/504. Thời gian chờ tăng theo cấp số nhân kèm jitter. Nếu Retry-After vượt thời gian còn lại, dừng thử. Không thử lại HTTP 400/401/402/403. Timeout embedding 5 giây, generation 12 giây, ngân sách dùng chung mặc định 16 giây cho phần AI, dưới timeout gateway 20 giây. Đây là giới hạn theo thời gian còn lại của từng lần gọi, không phải cam kết trễ đầu cuối. Khi phù hợp, trả tối đa khoảng 480 ký tự trích từ tài liệu, kèm nguồn. Khi thiếu khóa vẫn giữ tiền tố `[Dữ liệu mẫu]` để tương thích bộ đánh giá cũ. Không có tài liệu phù hợp thì không sinh câu trả lời tự do.

### API cá nhân được dùng lại

| Nhu cầu | Service và API GET | Phạm vi |
| --- | --- | --- |
| Tổng chi | report-service `/api/summary/?period=...&date=...` | Hôm nay, hôm qua, tuần này, tháng này, tháng trước, năm nay. Kiểm tra kỳ trả về. |
| Số dư | wallet-service `/api/wallets/summary/` | Tổng số dư ví đang hoạt động tại thời điểm hỏi |
| Khoản thu | wallet-service `/api/incomes/` | Lọc theo ngày, tháng hoặc năm từ created_at với múi giờ của Django. API trả toàn bộ danh sách người dùng. |
| Lịch sử chi | expense-service `/api/expenses/?from=...&to=...&status=completed` | Trong ngày, tối đa 5 dòng theo danh mục và số tiền, kèm tổng số dòng |

### Lưu trữ và tương thích

Giữ `DocumentChunk.embedding` dạng JSON. Chỉ mục local có thể là từ điển tần suất cũ. Khi có cả hai nhánh, JSON gồm `lexical` và `semantic`. Phần semantic lưu version 1, model, dimension, hash và values. Chỉ dùng khi model, phiên bản, hash và chiều vector hợp lệ. Vector kiểu list cũ chỉ có metadata model, được kiểm tra thêm kích thước khi so với vector câu hỏi. Kho cũ có thể cần nạp lại để có đầy đủ metadata. Đổi nội dung làm mất hiệu lực vector cũ. Nạp local giữ vector semantic của đoạn không đổi. Không tạo vector tài liệu khi xử lý chat.

## Kết quả chạy cục bộ

File `Backend/api_tests/rag/test_retrieval.py` không có trong checkout khi bắt đầu. Đã dựng lại bộ chạy từ 20 câu và nguồn trong `cases.json`, biến thể tiếng Việt cùng các ca kiểm tra riêng. Không sửa `cases.json` hoặc kết quả mong đợi của test Django. Cùng bộ chạy được dùng trước và sau nâng cấp. Không thể xác minh từng câu trùng hoàn toàn với file lịch sử chưa có trong Git.

| Phép đo | Trước | Sau |
| --- | ---: | ---: |
| Retrieval cơ bản | 44/44 | 44/44 |
| Retrieval mở rộng, gồm cả các biến thể cơ bản | 123/123 | 123/123 |
| Django toàn bộ rag-service | 18/18 | 47/47 |
| TF-IDF trung bình, 220 lần, ms | 8,19 | 7,84 |
| TF-IDF P50, ms | 7,93 | 7,74 |
| TF-IDF P95, ms | 11,70 | 9,75 |
| Số đoạn trong PostgreSQL | 24 | 24 |

Bộ cơ bản gồm 20 câu có dấu, 20 câu không dấu và 4 ca riêng. Mở rộng có thêm các biến thể một phần dấu, chữ hoa, dư khoảng trắng và câu không có nguồn. Nhóm 20 phép thử không có nguồn đều trả rỗng, có cả lời chào và câu hỏi giá thị trường. Điểm này được tách khỏi chỉ số phân loại ngoài phạm vi.

Đối chiếu source, vị trí, tiêu đề, nội dung và content_hash của 24 đoạn đều khớp Markdown. SHA-256 của tập đối chiếu kèm ID trước và sau là `5b31996019e15eedf503a9e4ce5e0968ef83fa11dca10c16b6b52d335555c21a`. Không chạy ingest vào database chính, không reset hoặc xóa dữ liệu. Ingest trong test dùng database tạm của Django.

### So sánh hai chế độ trên cùng dữ liệu

`benchmark_modular.py` chạy 3 vòng, luân phiên thứ tự, tắt cache câu trả lời và chặn HTTP. Dùng PostgreSQL thật, ép lexical_only, thay riêng hàm generate bằng mock. Không cung cấp JWT cá nhân cho benchmark. Số đo tính trong tiến trình Python, không gồm mạng, Gateway, Android và thời gian suy luận thật. Chế độ classic bỏ định tuyến thông thường và bước lọc mới, giữ biện pháp tách tài khoản và bảo vệ đầu vào. Đây là hai cấu hình của cùng phiên bản phần mềm. Số đo retrieval trước khi sửa được ghi riêng ở bảng trên.

| Chỉ số | Classic phát triển | Modular phát triển | Classic holdout | Modular holdout |
| --- | ---: | ---: | ---: | ---: |
| Câu hỏi mỗi vòng | 127 | 127 | 33 | 33 |
| Top-1 theo nguồn tài liệu gán nhãn | 20/20 | 20/20 | 7/7 | 7/7 |
| Hit Rate@4 | 100% | 100% | 100% | 100% |
| MRR theo nguồn | 1,00 | 1,00 | 1,00 | 1,00 |
| Đúng ý định | — | 127/127 | — | 31/33 |
| Precision / recall / F1 ngoài phạm vi | — | 100% / 100% / 100% | — | 100% / 100% / 100% |
| FPR ngoài phạm vi | — | 0/105 | — | 0/27 |
| Phản hồi cục bộ phù hợp | 20/71 | 71/71 | 6/22 | 20/22 |
| Trung bình (ms) | 6,313 | 2,942 | 6,627 | 2,234 |
| P50 (ms) | 6,516 | 0,060 | 7,150 | 0,095 |
| P95 (ms) | 9,539 | 9,764 | 9,941 | 9,501 |
| Lượt embedding | 0 | 0 | 0 | 0 |
| Lượt gọi hàm sinh đã mock mỗi vòng | 49 | 43 | 11 | 7 |
| Giảm lượt gọi hàm sinh mô phỏng | — | 12,24% | — | 36,36% |

Chỉ có các câu gán nguồn chuẩn tham gia Top-1, Hit@4 và MRR. Dùng danh sách nguồn sau loại trùng theo tài liệu. Các chỉ số phân loại dành cho modular vì classic không có bộ phân loại đầy đủ. Fallback được đo bằng nhóm mẫu phản hồi phù hợp, không có nguồn và không gọi sinh trên tập lời chào, xã giao, mơ hồ, ngoài phạm vi và thiếu dữ liệu thị trường. Chấp nhận cả thông báo từ chối chung khi thiếu dữ liệu thị trường. Không chấm đúng sai nội dung Gemini bằng mock. P95 trên tập phát triển tăng nhẹ dù trung bình giảm, cần đo lại dưới tải thực.

### Những gì đã kiểm tra

- Router độc lập đạt 105/105 gồm 20 lời chào, 15 xã giao, 20 kiến thức, 20 ngoài phạm vi, 10 mơ hồ, 10 tài khoản và 10 câu hỗn hợp. Thêm 20 câu có nguồn và 2 câu thiếu dữ liệu tạo thành 127 câu cho benchmark phát triển.
- Django chạy 47 test gồm 18 test ban đầu và 29 test bổ sung. Đã kiểm tra auth, throttle, hợp đồng JSON, không truy xuất khi chào, câu hỏi hỗn hợp, xử lý lỗi HTTP, timeout, thiếu khóa, Retry-After, RRF, trùng ID, model/chiều/hash sai, ingest và giữ cả hai chỉ mục. Các ca vector, sinh và API tài khoản dùng mock. Có kiểm tra hai JWT khác nhau, không dùng chung kết quả. Đã kiểm tra riêng bộ đánh giá loại đoạn trích dự phòng khi Gemini lỗi.
- Docker báo healthy. `manage.py check` sạch, `makemigrations --dry-run --check` không có thay đổi. Sáu câu qua Gateway local với JWT kiểm thử đều trả HTTP 200, đúng hai trường và nguồn rỗng. Các câu gồm “xin chao”, “cam on ban”, “Thời tiết hôm nay thế nào?”, “Giúp tôi với”, “Giá Bitcoin hôm nay bao nhiêu?” và “Bạn có thể làm gì?”.
- Holdout gồm 33 câu khác tập phát triển sau chuẩn hóa, gồm diễn đạt lại, lỗi gõ, câu hỗn hợp, câu ngoài phạm vi có từ tài chính và câu thiếu dữ liệu. Giữ nguyên quy tắc định tuyến sau khi chấm. Lời chào 4/4, xã giao 3/4, kiến thức 11/11, tài khoản 4/4, ngoài phạm vi 6/6, mơ hồ 3/4. Hai lỗi dưới đây đồng thời làm giảm điểm phản hồi cục bộ.

| Câu chưa đạt | Mong đợi | Thực tế |
| --- | --- | --- |
| Hi, bạn là ai vậy? | SMALL_TALK | KNOWLEDGE_QUERY |
| Cụ thể hơn? | AMBIGUOUS_QUERY | UNKNOWN |

**Chưa đạt** mục tiêu intent 95% trên holdout (93,94%) và xã giao 95% (75%). Tập nhỏ nên chưa thể suy rộng mức chính xác. Cần một tập độc lập mới khi tiếp tục phát triển cách xử lý trợ từ và câu rút gọn. Lọc căn cứ dựa trên quy tắc vẫn có thể chọn sai hoặc bỏ sót cách diễn đạt khác.

**Chưa chạy** hybrid với vector Gemini thật, chấm câu trả lời Gemini thật, kiểm tra xuyên suốt tài khoản thật, bản deploy và thao tác giao diện Android. Container có cấu hình khóa, chưa xác minh khóa hoặc quota. Không có chi phí API Gemini đo được từ benchmark. Không suy ra tỷ lệ tiết kiệm chi phí thực tế từ số lượt gọi mock.

## Các file liên quan

Đường dẫn trong bảng tính từ thư mục gốc. `chat/` viết tắt cho `Backend/services/rag_service/chat/`. Một số file đã có sửa đổi cục bộ trước khi nâng cấp, gồm cả `lexical.py` chưa được Git theo dõi.

| File | Thay đổi |
| --- | --- |
| `chat/rag.py` | Điều phối classic/modular, cache, đo thời gian, giữ giao diện search và answer_question |
| `chat/routing.py` | Mới, biểu diễn câu hỏi và phân loại theo quy tắc |
| `chat/lexical.py` | Mở rộng mã có sẵn, chuẩn hóa, trả điểm, so tiêu đề và đọc hai dạng chỉ mục |
| `chat/retrieval.py` | Mới, đọc vector tương thích, cosine, chuyển chế độ, RRF |
| `chat/evidence.py` | Mới, lọc mức liên quan, khả năng trả lời và điều kiện trích dẫn |
| `chat/personal.py` | Mới, truy vấn API tài khoản đã xác thực |
| `chat/responses.py`, `chat/prompts.py` | Mới, mẫu Snapie, trích dẫn và prompt có giới hạn nguồn |
| `chat/gemini.py` | Timeout, retry, kiểm tra phản hồi, không đưa nội dung lỗi của nhà cung cấp vào log |
| `chat/views.py` | Chuyển request đã xác thực vào pipeline, giữ hợp đồng HTTP |
| `chat/management/commands/ingest_documents.py` | Giữ chỉ mục local và semantic theo hash, retry khi ingest |
| `Backend/services/rag_service/config/settings.py`, `Backend/.env.example` | Cờ tính năng, ngưỡng, timeout, cấu hình log và ví dụ |
| `Backend/.dockerignore` | Loại file kiểm thử Django mới của riêng rag-service khỏi image chạy thật |
| `chat/tests.py` | Thiết lập khóa giả trong test RRF đã mock embedding để cô lập môi trường. Giữ nguyên assertions. |
| `chat/test_hybrid_retrieval.py`, `chat/test_fallback.py`, `chat/test_modular_rag.py` | Mới, test Django với database riêng |
| `Backend/api_tests/rag/test_retrieval.py`, `test_query_router.py` | Dựng lại bộ đo TF-IDF, thêm kiểm thử router |
| `Backend/api_tests/rag/benchmark_modular.py`, `holdout.py`, `check_live.py` | Mới, benchmark, tập giữ riêng và phép thử nhà cung cấp độc lập |
| `Backend/api_tests/rag/evaluate.py`, `README.md` | Loại phản hồi trích dự phòng khi chấm generation và cập nhật hướng dẫn |
| `docs/MODULAR_RAG.md` | Tài liệu này |

## Vận hành

Cấu hình qua `Backend/.env`, tham khảo `Backend/.env.example`. Không đưa khóa hoặc JWT vào Git, log hay ảnh chụp. Chỉ rag-service cần được tạo lại sau khi chỉnh môi trường.

| Biến | Mặc định | Ý nghĩa |
| --- | --- | --- |
| RAG_PIPELINE_MODE | modular | Đặt classic để quay lại luồng tìm kiếm trực tiếp, vẫn bảo vệ dữ liệu tài khoản |
| RAG_ENABLE_ROUTER | true | Bật định tuyến cục bộ ở modular |
| RAG_RETRIEVAL_MODE | hybrid | lexical_only, semantic_only hoặc hybrid |
| RAG_ENABLE_HYBRID | true | Khi tắt, yêu cầu hybrid dùng lexical_only |
| RAG_ENABLE_SEMANTIC | true | Bật dùng API embedding khi có khóa và chỉ mục phù hợp |
| RAG_ENABLE_FALLBACK | true | Cho phép trích tài liệu khi thiếu khóa hoặc sinh lỗi. Tắt cờ này vẫn bảo vệ truy vấn cá nhân và cho phép chuyển về TF-IDF. |
| RAG_TOP_K / RAG_CANDIDATES / RAG_RRF_K | 4 / 12 / 60 | Số đoạn cuối, số ứng viên mỗi nhánh, hằng số RRF |
| RAG_LEXICAL_THRESHOLD / RAG_MIN_SCORE | 0.13 / 0.5 | Ngưỡng lexical và semantic. RAG_LOCAL_MIN_SCORE còn được đọc nếu chưa đặt biến lexical mới. |
| RAG_MAX_RETRIES / RAG_TIMEOUT_SECONDS | 2 / 16 | Số lần thử lại ngoài lượt đầu, thời gian tính theo giây |
| GEMINI_API_KEY | trống | Khi thiếu khóa, các phản hồi có thể dùng trích dẫn local |
| LLM_MODEL / EMBEDDING_MODEL | gemini-3.1-flash-lite / gemini-embedding-001 | Mô hình sinh và mô hình embedding |
| ANSWER_CACHE_SECONDS / CHAT_RATE_LIMIT | 3600 / 10/minute | Thời hạn cache và giới hạn chat |

### Chạy tại thư mục gốc bằng PowerShell

Với các dịch vụ nền PostgreSQL, registry và gateway đang chạy, build riêng rag-service rồi chạy kiểm thử ngoại tuyến. Đã có đủ 24 đoạn dữ liệu thì không cần nạp lại.

```powershell
docker compose up -d --build --no-deps --wait rag-service
docker compose exec -T rag-service python manage.py check
docker compose run --rm -T --no-deps -e GEMINI_API_KEY= -v "${PWD}\Backend\services\rag_service\chat:/app/services/rag_service/chat:ro" rag-service python manage.py test --noinput
python -X utf8 Backend/api_tests/rag/test_query_router.py
python -X utf8 Backend/api_tests/rag/test_retrieval.py
python -X utf8 Backend/api_tests/rag/test_retrieval.py --extended
python -X utf8 Backend/api_tests/rag/test_retrieval.py --benchmark
python -X utf8 Backend/api_tests/rag/benchmark_modular.py
python -X utf8 Backend/api_tests/rag/benchmark_modular.py --holdout
```

Khi thực sự cần đồng bộ Markdown, kiểm tra đủ các file và thư mục nguồn trước khi nạp. Trình nạp giữ hành vi dọn các đoạn đã gỡ khỏi bộ tài liệu. Chỉ chạy lệnh sau trên kho cần đồng bộ.

```powershell
docker compose exec -T rag-service python manage.py ingest_documents --local
```

### Kiểm tra Gemini thật riêng biệt

Các lệnh dưới đây có thể tiêu tốn quota. Đổi khóa hoặc chuyển chế độ bằng cách cập nhật cấu hình rồi tạo lại container. Nếu thay model embedding hoặc thiếu chỉ mục, chạy lệnh nạp không có `--local` sau khi kiểm tra đầy đủ kho như trên. Bước nạp này có thể gọi API cho nhiều đoạn tài liệu. Với dữ liệu đã đủ, có thể chỉ chạy `check_live.py` cho một câu, không retry. Script kiểm tra metadata trước khi gọi và không sửa kho. Bộ `evaluate.py --local` riêng ở README gửi cả 20 câu và một câu kiểm soát qua gateway, có thể dùng quota thật.

```powershell
docker compose up -d --no-deps --force-recreate --wait rag-service
docker compose exec -T rag-service python manage.py ingest_documents
python -X utf8 Backend/api_tests/rag/check_live.py
```

Để quay lại classic, đặt `RAG_PIPELINE_MODE=classic` rồi chạy lại lệnh tạo lại container ở trên. Để buộc TF-IDF, đặt `RAG_RETRIEVAL_MODE=lexical_only`. Việc này chỉ tắt embedding khi truy vấn. Generation vẫn có thể gọi Gemini khi có khóa.

### Kiểm tra Android Emulator

Khởi động máy ảo, kiểm tra serial trong `adb devices`. Với emulator-5554 và gateway local ở cổng 8000, chạy từ thư mục gốc.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Frontend\run_app.ps1 -d emulator-5554
```

Script tự cấu hình adb reverse. Đăng nhập tài khoản kiểm thử, ở Trang chủ bấm biểu tượng Snapie **Hỏi trợ lý AI**. Kiểm tra theo bảng. Câu hỏi kiến thức với khóa hợp lệ có thể gọi generation thật.

| Gửi trong chat | Quan sát |
| --- | --- |
| xin chao, cam on ban | Nhắn từng câu riêng. Lời chào và cảm ơn có phản hồi cục bộ, nguồn rỗng. |
| Xin chào, lãi kép là gì? | Nguồn lai_kep.md khi sinh hoặc trích thành công |
| Xin chào, cách thêm khoản chi? | Nguồn them_khoan_chi.md |
| Giúp tôi với | Hỏi lại chủ đề |
| Giá Bitcoin hôm nay bao nhiêu? | Nêu giới hạn dữ liệu thời gian thực, không đưa giá |
| Tháng này tôi đã chi bao nhiêu? | Đối chiếu tổng với Báo cáo của cùng tài khoản. Nếu thiếu quyền hoặc dịch vụ lỗi phải báo giới hạn. |

Theo dõi `docker compose logs --tail 40 rag-service`. Log JSON có request_id, pipeline, detected_intent, selected_route, retrieval_mode, lexical_latency_ms, semantic_latency_ms, retrieval_latency_ms, generation_latency_ms, total_latency_ms, retrieved_chunk_count, context_chunk_count, answerability_status, fallback_used, fallback_reason, generation_called, embedding_called và số lần gọi. Với lời chào, retrieval_mode là none và hai cờ gọi AI đều false. Khi không có vector phù hợp, kiểm tra semantic_skipped và lexical_only. Không ghi câu hỏi, câu trả lời, số dư hoặc token vào bản ghi này.

## Commit đề xuất

`feat(rag): add modular query routing, hybrid retrieval and grounded fallbacks`
