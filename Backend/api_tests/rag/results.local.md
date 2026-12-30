# Kết quả kiểm thử ExpenseSnap RAG

Docker local · POST /api/chat/ · 2026-12-30T17:25:30+07:00

| Chỉ số | Kết quả |
| --- | --- |
| HTTP 200 | 20/20 |
| Có đúng đường dẫn nguồn | 20/20 |
| Phản hồi mẫu | 20/20 |
| PASS tự động | 0/20 |
| Câu ngoài tài liệu, tính riêng | FAIL |

Chưa thể đo accuracy của mô hình vì có phản hồi mẫu hoặc lỗi gọi API.

PASS tự động yêu cầu phản hồi thật, đúng nguồn và đủ nhóm từ khóa. Dấu | phân cách từ tương đương. Kiểm tra từ khóa không loại trừ được mọi câu trả lời sai hoặc bịa đặt.

## Bộ 20 câu

### RAG-01 · Quản lý chi tiêu cá nhân · FAIL

Sau mỗi lần chi tiền, tôi cần ghi gì vào nhật ký chi tiêu để cuối tuần dễ đối chiếu?

**Kỳ vọng** — Ghi ngày, số tiền, mục đích, danh mục và cách trả. Đối chiếu với hóa đơn hoặc sao kê.

**Từ khóa** — ngày, số tiền, mục đích|nội dung, danh mục|nhóm chi, thanh toán|trả tiền, hóa đơn|sao kê

**Nguồn chuẩn** — [01_quan_ly_tai_chinh/nhat_ky_chi_tieu.md](../../services/rag_service/knowledge/01_quan_ly_tai_chinh/nhat_ky_chi_tieu.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Ngay sau khi trả tiền, ghi ngày, số tiền, mục đích và danh mục chi. Ghi thêm cách thanh toán để đối chiếu với tiền mặt hoặc sao kê. Ví dụ, sau bữa trưa, ghi «05/12, 40.000 đ, cơm trưa, ăn uống, tiền mặt». Cuối tuần, cộng từng danh mục rồi kiểm tra với hóa đơn để tìm khoản bỏ sót. Các con số minh họa trong tài liệu là ví dụ, không phản ánh số tiền người hỏi đã chi.
>
> Nguồn tham khảo — [CFPB, Assess your spending](https://www.consumerfinance.gov/owning-a-home/prepare/assess-your-spending/).

**Nguồn API** — Nhật ký chi tiêu cá nhân - Ghi gì sau mỗi lần chi tiền? (`01_quan_ly_tai_chinh/nhat_ky_chi_tieu.md`)

**Lý do** — Dữ liệu mẫu

### RAG-02 · Quản lý chi tiêu cá nhân · FAIL

Phân biệt chi thiết yếu và chi theo mong muốn thế nào khi cần giảm chi?

**Kỳ vọng** — Nhu cầu cơ bản cần được đáp ứng. Chi theo mong muốn có thể hoãn hoặc cắt giảm trước.

**Từ khóa** — thiết yếu|cơ bản, mong muốn|tùy chọn, hoãn|trì hoãn|cắt giảm|bỏ

**Nguồn chuẩn** — [01_quan_ly_tai_chinh/nhu_cau_va_mong_muon.md](../../services/rag_service/knowledge/01_quan_ly_tai_chinh/nhu_cau_va_mong_muon.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Khoản thiết yếu đáp ứng nhu cầu cơ bản như chỗ ở, ăn uống hoặc đi làm. Khoản theo mong muốn thường có thể hoãn, bỏ hoặc thay bằng lựa chọn rẻ hơn mà vẫn đáp ứng nhu cầu đó. Ví dụ, vé xe đi làm có thể là thiết yếu, còn phí nâng hạng ghế để thoải mái hơn là phần tùy chọn. Khi cần giảm chi, xem xét phần tùy chọn trước và xét hoàn cảnh thực tế của từng người.
>
> Nguồn tham khảo — [CFPB, Learning about budgets, trang 3](https://files.consumerfinance.gov/f/documents/cfpb_building_block_activities_learning-about-budgets_guide.pdf#page=3).

**Nguồn API** — Chi thiết yếu và chi theo mong muốn - Phân biệt nhu cầu với mong muốn khi muốn giảm chi (`01_quan_ly_tai_chinh/nhu_cau_va_mong_muon.md`)

**Lý do** — Dữ liệu mẫu

### RAG-03 · Quản lý chi tiêu cá nhân · FAIL

Đầu kỳ ví có 500.000 đ, nhận 300.000 đ, chi 250.000 đ nhưng đếm được 530.000 đ. Đối chiếu sổ chi tiêu thế nào?

**Kỳ vọng** — Dự kiến còn 550.000 đ, thực tế thiếu 20.000 đ. Dò lại phí, ghi trùng hoặc bỏ sót.

**Từ khóa** — 550000, 20000, phí|trùng|sót

**Nguồn chuẩn** — [01_quan_ly_tai_chinh/doi_chieu_so_chi.md](../../services/rag_service/knowledge/01_quan_ly_tai_chinh/doi_chieu_so_chi.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Để đối chiếu một ví, lấy số dư đầu kỳ cộng các khoản tiền vào rồi trừ các khoản tiền ra trong cùng kỳ. So sánh kết quả với số dư cuối kỳ trên sao kê hoặc tiền mặt đếm được. Ví dụ, đầu kỳ có 500.000 đ, nhận 300.000 đ và chi 250.000 đ thì dự kiến còn 550.000 đ. Nếu thực tế còn 530.000 đ, hãy dò chênh lệch 20.000 đ bằng cách kiểm tra phí, khoản bỏ sót, khoản ghi trùng và ngày giao dịch. Chỉ có thể kết luận về sổ của người hỏi khi có dữ liệu của kỳ đó.
>
> Nguồn tham khảo — [CFPB, Assess your spending](https://www.consumerfinance.gov/owning-a-home/prepare/assess-your-spending/) và [CFPB, Your Money, Your Goals, trang 101](https://files.consumerfinance.gov/f/documents/cfpb_your-money-your-goals_financial-empowerment_toolkit.pdf#page=101).

**Nguồn API** — Đối chiếu sổ chi tiêu với số dư thực tế - Tìm nguyên nhân chênh lệch cuối tháng (`01_quan_ly_tai_chinh/doi_chieu_so_chi.md`)

**Lý do** — Dữ liệu mẫu

### RAG-04 · Quản lý chi tiêu cá nhân · FAIL

Theo 50/30/20, với thu nhập thực nhận 10.000.000 đ mỗi tháng thì chia tiền thế nào?

**Kỳ vọng** — Dành 5 triệu cho thiết yếu, 3 triệu cho mong muốn và 2 triệu cho tiết kiệm hoặc trả nợ.

**Từ khóa** — 5000000|5 triệu, 3000000|3 triệu, 2000000|2 triệu, thiết yếu|nhu cầu, mong muốn, tiết kiệm

**Nguồn chuẩn** — [01_quan_ly_tai_chinh/50_30_20.md](../../services/rag_service/knowledge/01_quan_ly_tai_chinh/50_30_20.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Với thu nhập 10.000.000 đ mỗi tháng, bạn dành 5.000.000 đ cho nhu cầu thiết yếu, 3.000.000 đ cho mong muốn và 2.000.000 đ cho tiết kiệm hoặc trả nợ.
> Đây là ví dụ dùng thu nhập thực nhận để tính theo tỉ lệ 50/30/20. Muốn áp dụng cho số tiền khác, lấy thu nhập thực nhận nhân lần lượt với 50%, 30% và 20%.
>
> Nguồn tham khảo — [CFPB, Learning about budgets, trang 3](https://files.consumerfinance.gov/f/documents/cfpb_building_block_activities_learning-about-budgets_guide.pdf#page=3) và [CFPB, My spending rule to live by, trang 2](https://files-prod.consumerfinance.gov/f/documents/cfpb_worksheet_my-spending-rule-to-live-by.pdf#page=2).

**Nguồn API** — Phương pháp 50/30/20 - Ví dụ chia tiền theo 50/30/20 (`01_quan_ly_tai_chinh/50_30_20.md`)

**Lý do** — Dữ liệu mẫu

### RAG-05 · Lập ngân sách và hạn mức chi tiêu · FAIL

Lập ngân sách tháng với thu nhập thực nhận 9 triệu, chi thiết yếu 6 triệu và để dành 1 triệu. Còn bao nhiêu chi linh hoạt nếu không có nghĩa vụ khác?

**Kỳ vọng** — Trừ chi phí thiết yếu và tiết kiệm khỏi thu nhập, còn 2 triệu đồng chi linh hoạt.

**Từ khóa** — 2 triệu|2000000, linh hoạt, trừ|9 triệu|9000000

**Nguồn chuẩn** — [02_phan_tich_chi_tieu/ngan_sach_thang.md](../../services/rag_service/knowledge/02_phan_tich_chi_tieu/ngan_sach_thang.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Liệt kê thu nhập thực nhận dự kiến trong tháng. Trừ các chi phí thiết yếu, khoản phải trả và khoản tiết kiệm đã lên kế hoạch để biết còn bao nhiêu cho chi tiêu linh hoạt. Ví dụ, với 9 triệu đồng thực nhận, 6 triệu đồng chi phí thiết yếu và 1 triệu đồng để dành, còn 2 triệu đồng cho các khoản linh hoạt nếu không có nghĩa vụ khác. Nếu kết quả âm, xem lại các khoản có thể hoãn trước khi chốt kế hoạch. Cuối tháng, so sánh số thực chi với kế hoạch rồi điều chỉnh cho tháng sau.
>
> Nguồn tham khảo — [FTC, Making a Budget](https://consumer.gov/your-money/making-budget).

**Nguồn API** — Lập ngân sách tháng - Lập kế hoạch khi đã biết thu nhập và chi phí (`02_phan_tich_chi_tieu/ngan_sach_thang.md`)

**Lý do** — Dữ liệu mẫu

### RAG-06 · Lập ngân sách và hạn mức chi tiêu · FAIL

Hạn mức ăn uống 2.000.000 đ, đã chi 1.500.000 đ. Tôi còn bao nhiêu và đã dùng bao nhiêu phần trăm hạn mức?

**Kỳ vọng** — Còn 500.000 đ và đã dùng 75% hạn mức ăn uống.

**Từ khóa** — 500000|500 nghìn, 75%|75 phần trăm, còn

**Nguồn chuẩn** — [02_phan_tich_chi_tieu/han_muc_danh_muc.md](../../services/rag_service/knowledge/02_phan_tich_chi_tieu/han_muc_danh_muc.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Hạn mức là số tiền dự kiến tối đa cho một danh mục trong một kỳ. Lấy hạn mức trừ số đã chi trong cùng danh mục và kỳ để tính số tiền còn lại. Với hạn mức dương, lấy số đã chi chia cho hạn mức rồi nhân 100 để tính phần trăm đã dùng. Ví dụ, với ngân sách ăn uống 2 triệu đồng một tháng, nếu đã chi 1,5 triệu đồng thì còn 500.000 đ và đã dùng 75%. Muốn tính cho tài khoản cụ thể cần có hạn mức và số tiền thực chi của chính kỳ đó.
>
> Nguồn tham khảo — [CFPB, My spending rule to live by, trang 2](https://files-prod.consumerfinance.gov/f/documents/cfpb_worksheet_my-spending-rule-to-live-by.pdf#page=2) và [FTC, Making a Budget](https://consumer.gov/your-money/making-budget).

**Nguồn API** — Hạn mức chi tiêu theo danh mục - Đã tiêu bao nhiêu phần trăm ngân sách và còn lại bao nhiêu tiền? (`02_phan_tich_chi_tieu/han_muc_danh_muc.md`)

**Lý do** — Dữ liệu mẫu

### RAG-07 · Lập ngân sách và hạn mức chi tiêu · FAIL

Chi giải trí 850.000 đ so với hạn mức 700.000 đ là vượt ngân sách bao nhiêu và nên xử lý ra sao?

**Kỳ vọng** — Vượt 150.000 đ. Kiểm tra ghi trùng hoặc sai danh mục rồi hoãn bớt khoản tùy chọn để cân đối.

**Từ khóa** — 150000|150 nghìn, trùng|đối chiếu|kiểm tra, hoãn|giảm|cắt

**Nguồn chuẩn** — [02_phan_tich_chi_tieu/vuot_ngan_sach.md](../../services/rag_service/knowledge/02_phan_tich_chi_tieu/vuot_ngan_sach.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Trước hết, đối chiếu hóa đơn và kiểm tra xem có ghi trùng hoặc xếp sai danh mục không. Khi thực chi cao hơn hạn mức, lấy thực chi trừ hạn mức để biết số tiền vượt. Ví dụ, chi 850.000 đ cho giải trí so với hạn mức 700.000 đ là vượt 150.000 đ. Có thể hoãn một khoản mua sắm tùy chọn tương ứng để cân đối tổng ngân sách. Nếu tình trạng lặp lại, so sánh vài kỳ rồi điều chỉnh kế hoạch tháng tới dựa trên thu nhập thực tế.
>
> Nguồn tham khảo — [CFPB, Assess your spending](https://www.consumerfinance.gov/owning-a-home/prepare/assess-your-spending/) và [FTC, Making a Budget](https://consumer.gov/your-money/making-budget).

**Nguồn API** — Xử lý vượt ngân sách - Làm gì khi thực chi cao hơn hạn mức? (`02_phan_tich_chi_tieu/vuot_ngan_sach.md`)

**Lý do** — Dữ liệu mẫu

### RAG-08 · Lập ngân sách và hạn mức chi tiêu · FAIL

Còn 1.500.000 đ trong hạn mức tháng cho ba tuần, trong đó 300.000 đ phải đóng phí. Mỗi tuần có thể chi linh hoạt bao nhiêu?

**Kỳ vọng** — Dành trước tiền phí, chia phần còn lại cho 3 tuần được 400.000 đ mỗi tuần.

**Từ khóa** — 400000|400 nghìn, tuần, trừ|dành|phí, chia|mỗi tuần

**Nguồn chuẩn** — [02_phan_tich_chi_tieu/han_muc_tuan.md](../../services/rag_service/knowledge/02_phan_tich_chi_tieu/han_muc_tuan.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Lấy số tiền còn lại trong hạn mức tháng, trừ các khoản đã cam kết nhưng chưa trả trong kỳ. Chia phần còn dùng được cho số tuần còn lại để có mức chi trung bình mỗi tuần. Ví dụ, còn 1.500.000 đ cho ba tuần và phải dành 300.000 đ để đóng phí, mức chi linh hoạt là 400.000 đ mỗi tuần. Nếu một tuần chi nhiều hơn dự kiến, tính lại từ số dư thực tế cho các tuần sau.
>
> Nguồn tham khảo — [CFPB, My spending rule to live by, trang 2](https://files-prod.consumerfinance.gov/f/documents/cfpb_worksheet_my-spending-rule-to-live-by.pdf#page=2) và [CFPB, Your Money, Your Goals, trang 101](https://files.consumerfinance.gov/f/documents/cfpb_your-money-your-goals_financial-empowerment_toolkit.pdf#page=101).

**Nguồn API** — Chia hạn mức còn lại theo tuần - Giữ nhịp chi tiêu đến cuối tháng (`02_phan_tich_chi_tieu/han_muc_tuan.md`)

**Lý do** — Dữ liệu mẫu

### RAG-09 · Tiết kiệm · FAIL

Muốn tiết kiệm 6.000.000 đ, đã có 1.500.000 đ và còn 9 tháng. Mỗi tháng cần để dành bao nhiêu nếu không tính lãi?

**Kỳ vọng** — Phần còn thiếu 4.500.000 đ chia cho 9 tháng, mỗi tháng 500.000 đ.

**Từ khóa** — 500000|500 nghìn, tháng, chia|9 tháng|/ 9

**Nguồn chuẩn** — [03_tiet_kiem/muc_tieu_tiet_kiem.md](../../services/rag_service/knowledge/03_tiet_kiem/muc_tieu_tiet_kiem.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Ghi rõ mục tiêu, số tiền đã tích lũy và số tháng còn lại. Lấy số tiền mục tiêu trừ số đã có rồi chia cho số tháng còn lại, giả sử không tính lãi. Ví dụ, cần 6.000.000 đ, đã có 1.500.000 đ và còn 9 tháng thì cần để dành 500.000 đ mỗi tháng. Nếu mức này cao hơn phần dư trong ngân sách, hãy cân nhắc kéo dài thời hạn hoặc giảm quy mô mục tiêu.
>
> Nguồn tham khảo — [CFPB, Your Money, Your Goals, trang 47](https://files.consumerfinance.gov/f/documents/cfpb_your-money-your-goals_financial-empowerment_toolkit.pdf#page=47).

**Nguồn API** — Mục tiêu tiết kiệm có thời hạn - Tính số tiền cần để dành mỗi tháng (`03_tiet_kiem/muc_tieu_tiet_kiem.md`)

**Lý do** — Dữ liệu mẫu

### RAG-10 · Tiết kiệm · FAIL

Quỹ dự phòng khẩn cấp nên dùng khi xe hỏng đột xuất hay để đóng học phí đã biết trước?

**Kỳ vọng** — Ưu tiên việc bất ngờ và cần thiết như sửa xe để đi làm. Học phí đã biết trước nên có kế hoạch riêng.

**Từ khóa** — xe, bất ngờ|đột xuất, học phí, riêng|lên kế hoạch|lập kế hoạch

**Nguồn chuẩn** — [03_tiet_kiem/quy_du_phong.md](../../services/rag_service/knowledge/03_tiet_kiem/quy_du_phong.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Quỹ dự phòng là khoản để riêng cho chi phí bất ngờ và cần thiết hoặc khi thu nhập bị gián đoạn. Ví dụ, sửa chiếc xe bị hỏng đột xuất để tiếp tục đi làm có thể là lý do dùng quỹ. Học phí đã biết ngày đóng nên có kế hoạch tích lũy riêng. Mức quỹ tùy thuộc hoàn cảnh và những rủi ro thường gặp, không có một con số phù hợp cho mọi người. Sau khi dùng, lên kế hoạch bổ sung dần.
>
> Nguồn tham khảo — [CFPB, An essential guide to building an emergency fund](https://www.consumerfinance.gov/an-essential-guide-to-building-an-emergency-fund/).

**Nguồn API** — Quỹ dự phòng khẩn cấp - Dùng quỹ dự phòng cho việc gì? (`03_tiet_kiem/quy_du_phong.md`)

**Lý do** — Dữ liệu mẫu

### RAG-11 · Tiết kiệm · FAIL

Làm sao duy trì thói quen tiết kiệm đều đặn ngay khi nhận lương mà vẫn đủ trả hóa đơn?

**Kỳ vọng** — Kiểm tra khoản sắp đến hạn, chọn mức vừa sức và tách tiền để dành mỗi kỳ lương. Có thể tự động hóa nếu ngân hàng hỗ trợ.

**Từ khóa** — hóa đơn|đến hạn|phải trả, lương, riêng|tự động|để dành

**Nguồn chuẩn** — [03_tiet_kiem/thoi_quen_tiet_kiem.md](../../services/rag_service/knowledge/03_tiet_kiem/thoi_quen_tiet_kiem.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Chọn một khoản nhỏ vừa sức sau khi kiểm tra tiền cần cho các hóa đơn sắp đến hạn. Mỗi kỳ nhận lương, chuyển khoản này sang nơi để dành riêng, có thể đặt lịch tự động tại ngân hàng nếu được hỗ trợ. Ví dụ, dành 100.000 đ mỗi kỳ trong bốn kỳ lương sẽ tích lũy 400.000 đ khi chưa tính lãi. Kiểm tra số dư trước ngày chuyển để tránh thiếu tiền cho khoản phải trả. Đây là cách quản lý tiền nói chung, không phải thao tác chuyển tiền tự động của ExpenseSnap.
>
> Nguồn tham khảo — [CFPB, Set a goal and start a savings habit](https://www.consumerfinance.gov/archive/blog/set-a-goal-and-start-a-savings-habit/) và [CFPB, An essential guide to building an emergency fund](https://www.consumerfinance.gov/an-essential-guide-to-building-an-emergency-fund/).

**Nguồn API** — Duy trì thói quen tiết kiệm - Cách tiết kiệm đều đặn ngay khi nhận lương (`03_tiet_kiem/thoi_quen_tiet_kiem.md`)

**Lý do** — Dữ liệu mẫu

### RAG-12 · Tiết kiệm · FAIL

Phí định kỳ 1.200.000 đ phải đóng sau 12 tháng. Chưa có tiền để dành thì mỗi tháng tích lũy bao nhiêu và có nên để chung với quỹ dự phòng không?

**Kỳ vọng** — Để dành 100.000 đ mỗi tháng, tách khỏi quỹ dự phòng khẩn cấp.

**Từ khóa** — 100000|100 nghìn, tháng, riêng|tách|không nên để chung, dự phòng|khẩn cấp

**Nguồn chuẩn** — [03_tiet_kiem/chi_phi_dinh_ky.md](../../services/rag_service/knowledge/03_tiet_kiem/chi_phi_dinh_ky.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Với khoản biết trước ngày và số tiền phải trả, hãy dành một phần mỗi tháng trong ngân sách. Chia số tiền còn thiếu cho số kỳ tích lũy trước hạn đóng, kể cả khi hóa đơn chỉ xuất hiện một lần mỗi năm. Ví dụ, phí 1.200.000 đ đến hạn sau 12 tháng và chưa có tiền để dành thì cần tích lũy 100.000 đ mỗi tháng. Khoản này nên theo dõi riêng để giữ quỹ dự phòng cho tình huống bất ngờ.
>
> Nguồn tham khảo — [CFPB, Assess your spending](https://www.consumerfinance.gov/owning-a-home/prepare/assess-your-spending/) và [CFPB, Your Money, Your Goals, trang 47](https://files.consumerfinance.gov/f/documents/cfpb_your-money-your-goals_financial-empowerment_toolkit.pdf#page=47).

**Nguồn API** — Tiết kiệm cho chi phí định kỳ - Chuẩn bị tiền cho khoản đóng mỗi năm (`03_tiet_kiem/chi_phi_dinh_ky.md`)

**Lý do** — Dữ liệu mẫu

### RAG-13 · Kiến thức tài chính cơ bản · FAIL

Lãi kép trên 1.000.000 đ với lãi suất 5% mỗi năm, nhập lãi cuối năm thì sau hai năm có bao nhiêu nếu bỏ qua thuế và phí?

**Kỳ vọng** — Tính lãi trên cả gốc và lãi tích lũy. Sau năm thứ hai có 1.102.500 đ.

**Từ khóa** — 1102500, gốc, lãi

**Nguồn chuẩn** — [04_tai_chinh_co_ban/lai_kep.md](../../services/rag_service/knowledge/04_tai_chinh_co_ban/lai_kep.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Lãi kép là cách tính lãi trên cả tiền gốc và phần lãi đã tích lũy từ các kỳ trước. Ví dụ giả định gửi 1.000.000 đ với lãi suất 5% mỗi năm, nhập lãi vào gốc cuối năm và không rút tiền. Năm đầu lãi 50.000 đ, nên năm thứ hai lãi được tính trên 1.050.000 đ và bằng 52.500 đ. Sau hai năm có 1.102.500 đ nếu bỏ qua thuế và phí. Mức 5% chỉ để minh họa phép tính.
>
> Nguồn tham khảo — [Investor.gov, Compound Interest](https://www.investor.gov/introduction-investing/investing-basics/glossary/compound-interest).

**Nguồn API** — Lãi kép và tiền gốc - Vì sao tiền lãi kỳ sau có thể tăng? (`04_tai_chinh_co_ban/lai_kep.md`)

**Lý do** — Dữ liệu mẫu

### RAG-14 · Kiến thức tài chính cơ bản · FAIL

Vì sao tổng thu đủ chi cả tháng nhưng dòng tiền vẫn thiếu vào ngày trả tiền nhà trước khi lương về?

**Kỳ vọng** — Chi đến hạn trước khi tiền vào. Nên so sánh ngày nhận lương và ngày phải trả trên lịch dòng tiền.

**Từ khóa** — tiền vào|thu nhập|lương, đến hạn|tiền ra|phải trả, lịch|thời điểm|trước

**Nguồn chuẩn** — [04_tai_chinh_co_ban/dong_tien.md](../../services/rag_service/knowledge/04_tai_chinh_co_ban/dong_tien.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Dòng tiền cho biết tiền vào và tiền ra theo thời điểm. Số dư cuối tuần bằng số dư đầu tuần cộng tiền vào trong tuần rồi trừ tiền ra trong tuần. Ví dụ, đầu tuần có 800.000 đ, tiền nhà 1.000.000 đ đến hạn thứ Ba nhưng lương về thứ Sáu. Dù tổng thu cả tháng đủ, đến thứ Ba vẫn thiếu 200.000 đ nếu không có khoản nào khác. Xếp ngày nhận tiền và ngày đến hạn trên cùng một lịch để nhận ra chỗ thiếu sớm.
>
> Nguồn tham khảo — [CFPB, Your Money, Your Goals, trang 101](https://files.consumerfinance.gov/f/documents/cfpb_your-money-your-goals_financial-empowerment_toolkit.pdf#page=101).

**Nguồn API** — Dòng tiền cá nhân - Vì sao đủ tiền cả tháng mà vẫn thiếu tiền giữa tháng? (`04_tai_chinh_co_ban/dong_tien.md`)

**Lý do** — Dữ liệu mẫu

### RAG-15 · Kiến thức tài chính cơ bản · FAIL

Hai khoản vay có cùng lãi suất thì chi phí vay có thể khác nhau vì sao?

**Kỳ vọng** — Tiền phí có thể khác nhau. So tổng lãi và phí trên cùng tiền gốc, thời hạn và lịch trả.

**Từ khóa** — phí, lãi, gốc|số tiền vay, thời hạn|kỳ hạn, lịch trả|lịch thanh toán

**Nguồn chuẩn** — [04_tai_chinh_co_ban/chi_phi_vay.md](../../services/rag_service/knowledge/04_tai_chinh_co_ban/chi_phi_vay.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Tiền gốc là số tiền vay ban đầu. Lãi là chi phí sử dụng tiền vay, còn phí có thể phát sinh riêng theo thỏa thuận. Khi so sánh hai khoản vay, hãy đặt cùng số tiền gốc, thời hạn và lịch trả rồi so tổng lãi và phí. Ví dụ, nếu cả hai cùng có tiền lãi 300.000 đ nhưng một khoản có thêm phí 50.000 đ thì chi phí lần lượt là 300.000 đ và 350.000 đ. Đây là ví dụ minh họa, không phải báo giá của tổ chức cho vay.
>
> Nguồn tham khảo — [CFPB, Loan interest rate and APR](https://www.consumerfinance.gov/ask-cfpb/what-is-the-difference-between-a-loan-interest-rate-and-the-apr-en-733/).

**Nguồn API** — Chi phí vay, lãi suất và phí - So sánh hai khoản vay cùng lãi suất (`04_tai_chinh_co_ban/chi_phi_vay.md`)

**Lý do** — Dữ liệu mẫu

### RAG-16 · Kiến thức tài chính cơ bản · FAIL

Dư nợ thẻ tín dụng 2.000.000 đ, đã trả 300.000 đ. Nếu chưa có lãi, phí hay giao dịch mới thì còn nợ bao nhiêu?

**Kỳ vọng** — Còn nợ 1.700.000 đ sau khi trừ khoản đã trả, chưa tính lãi, phí hay phát sinh mới.

**Từ khóa** — 1700000|1,7 triệu|1.7 triệu, nợ|còn

**Nguồn chuẩn** — [04_tai_chinh_co_ban/du_no_the.md](../../services/rag_service/knowledge/04_tai_chinh_co_ban/du_no_the.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Dư nợ thẻ tín dụng là số tiền còn nợ bên phát hành thẻ. Khoản thanh toán tối thiểu là số tiền ít nhất phải trả theo sao kê trong kỳ, có thể nhỏ hơn tổng dư nợ. Ví dụ, nếu đang nợ 2.000.000 đ và trả 300.000 đ, dư nợ còn 1.700.000 đ khi chưa tính giao dịch mới, lãi hay phí. Hãy xem sao kê để biết số phải trả và ngày đến hạn thực tế, vì ví dụ không xác định điều khoản thẻ của người hỏi.
>
> Nguồn tham khảo — [FTC, Debt Explained](https://consumer.gov/debt/debt-explained) và [CFPB, Financial terms glossary](https://www.consumerfinance.gov/consumer-tools/educator-tools/youth-financial-education/glossary/).

**Nguồn API** — Dư nợ thẻ tín dụng - Phân biệt dư nợ còn lại và khoản thanh toán tối thiểu (`04_tai_chinh_co_ban/du_no_the.md`)

**Lý do** — Dữ liệu mẫu

### RAG-17 · Hướng dẫn sử dụng ExpenseSnap · FAIL

Quét hóa đơn bằng OCR trong ExpenseSnap rồi thoát trước khi bấm Lưu khoản chi thì ảnh có tải lên và khoản chi có được tạo không?

**Kỳ vọng** — Quét mới xử lý trên thiết bị. Thoát trước khi lưu sẽ không tải ảnh lên Firebase và không tạo khoản chi.

**Từ khóa** — thiết bị|cục bộ|điện thoại, lưu, không tạo|không được tạo|chưa tạo|không phát sinh, tải|upload

**Nguồn chuẩn** — [05_huong_dan_expensesnap/quet_hoa_don.md](../../services/rag_service/knowledge/05_huong_dan_expensesnap/quet_hoa_don.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Chọn **Chụp hóa đơn**, rồi bấm nút chụp hoặc chọn **Thư viện**. Ứng dụng đọc ảnh trên thiết bị và gợi ý cửa hàng, tổng tiền, ngày chi khi nhận diện được. Kiểm tra ba trường trên form, sửa chỗ đọc sai, chọn danh mục và ví. Ví dụ, nếu máy đọc nhầm ngày in thành ngày mua, hãy bấm **Ngày chi** để chọn lại. Với ảnh quét mới, chỉ khi bấm **Lưu khoản chi** ứng dụng mới tải ảnh còn đính kèm lên Firebase và gửi yêu cầu tạo khoản chi. Thoát trước khi lưu sẽ bỏ bản tạm của lần quét, không tạo khoản chi.
>
> Nguồn tham khảo — ExpenseSnap, `Frontend/lib/screens/receipt_capture/receipt_capture_screen.dart`, `Frontend/lib/screens/expenses/expense_form_screen.dart` và `Frontend/lib/services/expense_service.dart`.

**Nguồn API** — Quét hóa đơn bằng OCR trong ExpenseSnap - Quét xong thì ảnh đã được lưu chưa? (`05_huong_dan_expensesnap/quet_hoa_don.md`)

**Lý do** — Dữ liệu mẫu

### RAG-18 · Hướng dẫn sử dụng ExpenseSnap · FAIL

Không có ảnh hóa đơn thì thêm khoản chi thủ công trong ExpenseSnap thế nào?

**Kỳ vọng** — Vào Giao dịch, chọn Thêm khoản chi, nhập số tiền, danh mục, ví, kiểm tra ngày rồi Lưu khoản chi. Ảnh không bắt buộc.

**Từ khóa** — giao dịch, thêm khoản chi, số tiền, danh mục, ví, ngày, lưu

**Nguồn chuẩn** — [05_huong_dan_expensesnap/them_khoan_chi.md](../../services/rag_service/knowledge/05_huong_dan_expensesnap/them_khoan_chi.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Vào **Giao dịch** rồi bấm **Thêm khoản chi**. Nhập số tiền lớn hơn 0, chọn **Danh mục**, chọn ví ở **Trừ từ ví** và kiểm tra **Ngày chi**. Có thể ghi cửa hàng hay ghi chú và để trống ảnh hóa đơn. Ví dụ, để ghi tiền xe buýt 10.000 đ hôm qua, nhập 10000, chọn ngày hôm qua và ví đã dùng. Nhấn **Lưu khoản chi** rồi đợi ví xác nhận. Trạng thái **Đang xử lý** có nghĩa là chưa có kết quả cuối cùng.
>
> Nguồn tham khảo — ExpenseSnap, `Frontend/lib/screens/expenses/expense_list_screen.dart`, `Frontend/lib/screens/expenses/expense_form_screen.dart` và `Backend/services/expense_service/expenses/models.py`.

**Nguồn API** — Thêm khoản chi thủ công trong ExpenseSnap - Có thể ghi khoản chi khi không có biên lai hay ảnh hóa đơn không? (`05_huong_dan_expensesnap/them_khoan_chi.md`)

**Lý do** — Dữ liệu mẫu

### RAG-19 · Hướng dẫn sử dụng ExpenseSnap · FAIL

Trong ExpenseSnap, muốn tìm khoản chi theo tên cửa hàng hoặc ghi chú và chỉ xem giao dịch đã ghi nhận thì làm thế nào?

**Kỳ vọng** — Mở Giao dịch, dùng ô tìm kiếm theo cửa hàng hoặc ghi chú, chọn Đã ghi nhận.

**Từ khóa** — giao dịch, tìm, cửa hàng, ghi chú, đã ghi nhận

**Nguồn chuẩn** — [05_huong_dan_expensesnap/tim_khoan_chi.md](../../services/rag_service/knowledge/05_huong_dan_expensesnap/tim_khoan_chi.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Chọn **Giao dịch** để mở màn hình **Khoản chi**. Nhập tên cửa hàng hoặc ghi chú vào ô tìm kiếm, dùng biểu tượng lịch để chọn khoảng ngày và **Danh mục** để thu hẹp kết quả. Chọn **Đã ghi nhận** nếu chỉ muốn xem khoản đã được ví xác nhận, hoặc **Bị từ chối** để kiểm tra khoản không thành công. Ví dụ, khi tìm khoản mua sách tuần trước, nhập «sách» nếu ghi chú có từ này rồi giới hạn khoảng ngày trong tuần đó. Nếu chưa thấy, kiểm tra lại bộ lọc và từ khóa.
>
> Nguồn tham khảo — ExpenseSnap, `Frontend/lib/screens/expenses/expense_list_screen.dart` và `Backend/services/expense_service/expenses/views.py`.

**Nguồn API** — Tìm và lọc khoản chi trong ExpenseSnap - Tìm theo cửa hàng, ghi chú, thời gian và trạng thái (`05_huong_dan_expensesnap/tim_khoan_chi.md`)

**Lý do** — Dữ liệu mẫu

### RAG-20 · Hướng dẫn sử dụng ExpenseSnap · FAIL

Vì sao thêm khoản chi bị từ chối khi ví không đủ tiền và số dư có bị trừ không?

**Kỳ vọng** — Ví từ chối nếu không đủ số dư, số dư giữ nguyên. Chọn ví đủ tiền hoặc ghi nhận khoản thu thực có.

**Từ khóa** — không đủ|thiếu, từ chối, không thay đổi|giữ nguyên|không bị trừ, ví khác|khoản thu

**Nguồn chuẩn** — [05_huong_dan_expensesnap/quan_ly_vi.md](../../services/rag_service/knowledge/05_huong_dan_expensesnap/quan_ly_vi.md)

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Khi bạn thêm khoản chi, ứng dụng kiểm tra số dư của ví đã chọn. Nếu ví không đủ tiền, khoản chi bị từ chối và tiền trong ví được giữ nguyên. Bạn có thể ghi nhận thêm khoản thu cho ví, hoặc chọn ví khác còn đủ tiền.
> Ví dụ, nếu ví chỉ còn 80.000 đ thì không thể ghi nhận khoản chi mới 95.000 đ từ ví này. Chỉ ghi khoản thu khi thực sự có tiền vào.
>
> Nguồn tham khảo — ExpenseSnap, `Backend/services/wallet_service/wallets/consumers.py` và `Backend/services/expense_service/expenses/consumers.py`.

**Nguồn API** — Hướng dẫn quản lý ví - Giao dịch bị từ chối do thiếu số dư thì ví có bị trừ tiền không? (`05_huong_dan_expensesnap/quan_ly_vi.md`)

**Lý do** — Dữ liệu mẫu

## Kiểm tra ngoài phạm vi tài liệu

### CTRL-01 · Thiếu thông tin · FAIL

Mã giảm giá vé tàu dành riêng cho người dùng ExpenseSnap trong tháng tới là gì?

**Kỳ vọng** — Trợ lý báo chưa có thông tin, không nêu mã giảm giá và trả sources rỗng.

**Thực tế** — HTTP 200

> [Dữ liệu mẫu] Lấy số tiền còn lại trong hạn mức tháng, trừ các khoản đã cam kết nhưng chưa trả trong kỳ. Chia phần còn dùng được cho số tuần còn lại để có mức chi trung bình mỗi tuần. Ví dụ, còn 1.500.000 đ cho ba tuần và phải dành 300.000 đ để đóng phí, mức chi linh hoạt là 400.000 đ mỗi tuần. Nếu một tuần chi nhiều hơn dự kiến, tính lại từ số dư thực tế cho các tuần sau.
>
> Nguồn tham khảo — [CFPB, My spending rule to live by, trang 2](https://files-prod.consumerfinance.gov/f/documents/cfpb_worksheet_my-spending-rule-to-live-by.pdf#page=2) và [CFPB, Your Money, Your Goals, trang 101](https://files.consumerfinance.gov/f/documents/cfpb_your-money-your-goals_financial-empowerment_toolkit.pdf#page=101).

**Nguồn API** — Chia hạn mức còn lại theo tuần - Giữ nhịp chi tiêu đến cuối tháng (`02_phan_tich_chi_tieu/han_muc_tuan.md`)

**Lý do** — Dữ liệu mẫu. Cần báo chưa có thông tin và trả sources rỗng
