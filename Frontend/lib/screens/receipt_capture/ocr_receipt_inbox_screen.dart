import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/receipt.dart';
import '../../models/scan_job.dart';
import '../../services/api_exception.dart';
import '../../services/expense_service.dart';
import '../../services/receipt_service.dart';
import '../../services/scan_service.dart';
import '../expenses/expense_form_screen.dart';

class OcrReceiptInboxScreen extends StatefulWidget {
  const OcrReceiptInboxScreen({super.key});

  @override
  State<OcrReceiptInboxScreen> createState() => _OcrReceiptInboxScreenState();
}

class _OcrReceiptInboxScreenState extends State<OcrReceiptInboxScreen> {
  final _receiptService = ReceiptService();
  final _scanService = ScanService();
  final _expenseService = ExpenseService();
  List<_ReceiptRow> _rows = const [];
  bool _loading = true;
  String? _error;
  int? _busyReceiptId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final values = await Future.wait([_receiptService.listReceipts(), _scanService.listScans()]);
      final receipts = values[0] as List<Receipt>;
      final scans = values[1] as List<ScanJob>;
      final links = await _expenseService.savedScanLinks(scans.map((scan) => scan.id).toList());
      final latestByReceipt = <int, ScanJob>{};
      for (final scan in scans) {
        final previous = latestByReceipt[scan.receiptId];
        if (previous == null || scan.id > previous.id) latestByReceipt[scan.receiptId] = scan;
      }
      if (!mounted) return;
      setState(() {
        _rows = receipts
            .map(
              (receipt) => _ReceiptRow(
                receipt: receipt,
                scan: latestByReceipt[receipt.id],
                savedExpense: latestByReceipt[receipt.id] == null ? null : links[latestByReceipt[receipt.id]!.id],
              ),
            )
            .toList();
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Không tải được danh sách hóa đơn.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _status(_ReceiptRow row) {
    final scan = row.scan;
    if (scan == null) return 'Chưa OCR';
    if (!scan.saveTracking) return 'OCR cũ · Chưa xác định trạng thái lưu';
    if (scan.status == 'queued' || scan.status == 'processing') return 'Đang OCR';
    if (scan.status == 'failed') return 'OCR thất bại';
    if (row.savedExpense == null) return 'Đã OCR · Chưa lưu';
    final expenseStatus = row.savedExpense!['status'] as String? ?? '';
    if (expenseStatus == 'completed') return 'Đã lưu';
    if (expenseStatus == 'rejected') return 'Đã lưu · Ví từ chối';
    return 'Đã lưu · Đang xử lý';
  }

  Future<void> _retryOcr(_ReceiptRow row) async {
    if (row.scan != null && !row.scan!.saveTracking) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Quét lại hóa đơn cũ?'),
          content: const Text(
            'Dự án không có liên kết khoản chi cho các lượt OCR cũ. Hãy kiểm tra danh sách khoản chi trước khi lưu lại để tránh tạo giao dịch trùng.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Để sau')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Quét lại')),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    await _runAction(row.receipt.id, () async {
      await _scanService.scanReceipt(row.receipt.id);
      await _load();
    });
  }

  Future<void> _saveExpense(_ReceiptRow row) async {
    final scan = row.scan;
    if (scan == null || scan.status != 'completed' || row.savedExpense != null) return;
    await _runAction(row.receipt.id, () async {
      final image = await _receiptService.downloadReceiptImage(row.receipt);
      if (!mounted) return;
      final saved = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => ExpenseFormScreen(scanJob: scan, scanService: _scanService, initialImage: image),
        ),
      );
      if (saved == true) await _load();
    });
  }

  Future<void> _delete(_ReceiptRow row) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa ảnh hóa đơn?'),
        content: const Text('Ảnh sẽ bị xóa khỏi kho hóa đơn của bạn.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Hủy')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Xóa ảnh')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runAction(row.receipt.id, () async {
      await _receiptService.deleteReceipt(row.receipt.id);
      await _load();
    }, success: 'Đã xóa ảnh hóa đơn.');
  }

  Future<void> _runAction(int receiptId, Future<void> Function() action, {String? success}) async {
    setState(() => _busyReceiptId = receiptId);
    try {
      await action();
      if (success != null && mounted) _message(success);
    } on ApiException catch (error) {
      if (mounted) _message(error.message);
    } catch (_) {
      if (mounted) _message('Thao tác thất bại. Vui lòng thử lại.');
    } finally {
      if (mounted) setState(() => _busyReceiptId = null);
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _showImage(_ReceiptRow row) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(title: const Text('Ảnh hóa đơn')),
          body: InteractiveViewer(child: Center(child: Image.network(row.receipt.imageUrl))),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        title: const Text('Hóa đơn OCR'),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!),
                  TextButton(onPressed: _load, child: const Text('Thử lại')),
                ],
              ),
            )
          : _rows.isEmpty
          ? const Center(child: Text('Chưa có ảnh hóa đơn nào.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: _rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, index) => _buildCard(_rows[index]),
              ),
            ),
    );
  }

  Widget _buildCard(_ReceiptRow row) {
    final scan = row.scan;
    final busy = _busyReceiptId == row.receipt.id;
    final canSave = scan?.saveTracking == true && scan?.status == 'completed' && row.savedExpense == null;
    final canRetry =
        row.savedExpense == null &&
        (scan == null || !scan.saveTracking || scan.status == 'failed' || scan.status == 'completed');
    final isActive = scan?.status == 'queued' || scan?.status == 'processing';
    return Card(
      color: AppColors.paper,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GestureDetector(
                  onTap: () => _showImage(row),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      row.receipt.imageUrl,
                      width: 76,
                      height: 96,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const SizedBox(width: 76, height: 96, child: Icon(Icons.receipt_long)),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_status(row), style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text('Quét: ${row.receipt.createdAt.toLocal().toString().substring(0, 16)}'),
                      Text('Cửa hàng: ${scan?.merchant.isNotEmpty == true ? scan!.merchant : 'Chưa nhận diện'}'),
                      Text(scan?.totalAmount == null ? 'Tổng tiền: —' : 'Tổng tiền: ${_money(scan!.totalAmount!)} đ'),
                      if (scan?.status == 'failed' && scan!.error.isNotEmpty)
                        Text(
                          scan.error,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.red),
                        ),
                    ],
                  ),
                ),
                if (busy || isActive)
                  const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
            const SizedBox(height: 8),
            const Text('Nội dung OCR: tổng tiền và tên cửa hàng nếu nhận diện được.'),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: () => _showImage(row),
                  icon: const Icon(Icons.image_outlined),
                  label: const Text('Xem ảnh'),
                ),
                if (canSave)
                  FilledButton.icon(
                    onPressed: busy ? null : () => _saveExpense(row),
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Chỉnh sửa & lưu'),
                  ),
                if (canRetry)
                  TextButton.icon(
                    onPressed: busy ? null : () => _retryOcr(row),
                    icon: const Icon(Icons.refresh),
                    label: const Text('OCR lại'),
                  ),
                if (!isActive)
                  TextButton.icon(
                    onPressed: busy ? null : () => _delete(row),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Xóa'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _money(int amount) => amount.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
}

class _ReceiptRow {
  const _ReceiptRow({required this.receipt, required this.scan, required this.savedExpense});

  final Receipt receipt;
  final ScanJob? scan;
  final Map<String, dynamic>? savedExpense;
}
