import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../models/chat_response.dart';
import '../../services/api_exception.dart';
import '../../services/chat_service.dart';
import '../../widgets/snapie_avatar.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, this.chatService});

  final ChatService? chatService;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  static const _suggestions = ['Làm sao thêm khoản chi?', 'Cách tạo ví mới?', 'Làm sao quét hóa đơn?'];

  late final ChatService _service = widget.chatService ?? ChatService();
  final _inputController = TextEditingController();
  final _scrollController = ScrollController();
  final List<_ChatItem> _messages = [];
  bool _sending = false;
  SnapieState _snapieState = SnapieState.wave;
  Timer? _waveTimer;

  @override
  void initState() {
    super.initState();
    _waveTimer = Timer(const Duration(milliseconds: 1700), () {
      if (mounted) setState(() => _snapieState = SnapieState.idle);
    });
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    _waveTimer?.cancel();
    super.dispose();
  }

  Future<void> _send([String? suggestedQuestion]) async {
    if (_sending) return;
    final question = (suggestedQuestion ?? _inputController.text).trim();
    if (question.isEmpty) return;

    _inputController.clear();
    setState(() {
      _messages.add(_ChatItem.user(question));
      _sending = true;
      _snapieState = SnapieState.thinking;
    });
    _scrollToBottom();

    try {
      final response = await _service.ask(question);
      if (!mounted) return;
      setState(() {
        _messages.add(_ChatItem.answer(response));
        _snapieState = _stateForAnswer(response.answer);
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _messages.add(_ChatItem.failure(question, error.message));
        _snapieState = SnapieState.concerned;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _messages.add(_ChatItem.failure(question, 'Không gửi được câu hỏi. Kiểm tra kết nối rồi thử lại.')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          if (_snapieState == SnapieState.thinking) _snapieState = SnapieState.idle;
        });
        _scrollToBottom();
      }
    }
  }

  SnapieState _stateForAnswer(String answer) {
    final normalized = answer.toLowerCase();
    if (normalized.contains('vượt ngân sách') ||
        normalized.contains('vượt hạn mức') ||
        normalized.contains('quá ngân sách')) {
      return SnapieState.concerned;
    }
    if (normalized.contains('mục tiêu tiết kiệm') ||
        normalized.contains('hoàn thành mục tiêu') ||
        normalized.contains('đã đạt mục tiêu')) {
      return SnapieState.happy;
    }
    return SnapieState.speaking;
  }

  void _retry(String question) {
    setState(() {
      if (_messages.isNotEmpty && _messages.last.isError) _messages.removeLast();
      if (_messages.isNotEmpty && _messages.last.isUser && _messages.last.text == question) {
        _messages.removeLast();
      }
      _inputController.text = question;
    });
    _send();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            SnapieAvatar(size: 34, state: _snapieState),
            const SizedBox(width: 9),
            const Text('Snapie'),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(child: _messages.isEmpty ? _buildWelcome() : _buildMessages()),
          _buildComposer(),
        ],
      ),
    );
  }

  Widget _buildWelcome() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 16),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SnapieAvatar(size: 82, state: SnapieState.wave),
              const SizedBox(height: 12),
              Icon(Icons.auto_awesome_outlined, color: AppColors.primary, size: 25),
              SizedBox(height: 12),
              Text('Snapie có thể giúp gì?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              SizedBox(height: 5),
              Text(
                'Hỏi về cách dùng ExpenseSnap hoặc kiến thức quản lý chi tiêu. '
                'Câu trả lời sẽ kèm nguồn tài liệu khi có.',
                style: TextStyle(fontSize: 13, height: 1.45, color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text('GỢI Ý CÂU HỎI', style: AppTheme.monoLabel),
        const SizedBox(height: 9),
        for (final question in _suggestions)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                label: Text(question),
                avatar: const Icon(Icons.arrow_outward, size: 15),
                onPressed: _sending ? null : () => _send(question),
                backgroundColor: Colors.white,
                side: const BorderSide(color: AppColors.softBorder),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildMessages() {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
      itemCount: _messages.length + (_sending ? 1 : 0),
      itemBuilder: (context, index) {
        if (_sending && index == _messages.length) return _buildTyping();
        final item = _messages[index];
        return item.isUser ? _buildUserBubble(item) : _buildAssistantBubble(item);
      },
    );
  }

  Widget _buildUserBubble(_ChatItem item) {
    return Align(
      alignment: Alignment.centerRight,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(16).copyWith(bottomRight: const Radius.circular(4)),
        ),
        child: Text(item.text, style: const TextStyle(color: Colors.white, height: 1.4)),
      ),
    );
  }

  Widget _buildAssistantBubble(_ChatItem item) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.88),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16).copyWith(bottomLeft: const Radius.circular(4)),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (item.isError) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline, size: 18, color: AppColors.ink),
                  const SizedBox(width: 8),
                  Expanded(child: Text(item.text, style: const TextStyle(height: 1.4))),
                ],
              ),
              TextButton.icon(
                onPressed: _sending ? null : () => _retry(item.failedQuestion!),
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Thử lại'),
              ),
            ] else ...[
              Text(item.text, style: const TextStyle(height: 1.5)),
              if (item.sources.isNotEmpty) ...[
                const Padding(padding: EdgeInsets.symmetric(vertical: 11), child: Divider(height: 1)),
                const Text('NGUỒN', style: AppTheme.monoLabel),
                const SizedBox(height: 6),
                for (final source in item.sources)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.menu_book_outlined, size: 15, color: AppColors.textSecondary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            source.source.isEmpty ? source.title : '${source.title} · ${source.source}',
                            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTyping() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.cardBorder),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 9),
            Text('Đang trả lời…', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ],
        ),
      ),
    );
  }

  Widget _buildComposer() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.cardBorder)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _inputController,
                minLines: 1,
                maxLines: 4,
                maxLength: 500,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: 'Nhập câu hỏi…',
                  counterText: '',
                  filled: true,
                  fillColor: AppColors.paper,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Gửi câu hỏi',
              onPressed: _sending ? null : () => _send(),
              icon: _sending
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatItem {
  const _ChatItem._({
    required this.text,
    this.isUser = false,
    this.isError = false,
    this.failedQuestion,
    this.sources = const [],
  });

  factory _ChatItem.user(String text) => _ChatItem._(text: text, isUser: true);

  factory _ChatItem.answer(ChatResponse response) => _ChatItem._(text: response.answer, sources: response.sources);

  factory _ChatItem.failure(String question, String error) =>
      _ChatItem._(text: error, isError: true, failedQuestion: question);

  final String text;
  final bool isUser;
  final bool isError;
  final String? failedQuestion;
  final List<ChatSource> sources;
}
