import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/models/chat_response.dart';
import 'package:frontend/screens/chat/chat_screen.dart';
import 'package:frontend/services/chat_service.dart';

class _ChatService implements ChatService {
  _ChatService(this.result);

  final ChatResponse result;

  @override
  Future<ChatResponse> ask(String question) async => result;
}

void main() {
  testWidgets('Snapie displays the full answer without source UI or a divider', (tester) async {
    const answer = 'A = P × (1 + r)^n\n1. Gốc 10 triệu.\n2. Sau hai năm 12,1 triệu.\nhttps://example.org/tinh';
    final result = ChatResponse.fromJson({
      'answer': answer,
      'sources': [
        {'title': 'Tài liệu nội bộ', 'source': '04_tai_chinh_co_ban/lai_kep.md'},
        {'title': 'Chương hai', 'source': 'knowledge/khac.md'},
      ],
    });
    expect(result.sources, hasLength(2));
    // Để avatar 3D ở trạng thái đang tải. Widget test không có WebView Android.
    await IOOverrides.runZoned(
      () => tester.pumpWidget(MaterialApp(home: ChatScreen(chatService: _ChatService(result)))),
      serverSocketBind: (address, port, {backlog = 0, v6Only = false, shared = false}) =>
          Completer<ServerSocket>().future,
    );
    expect(find.textContaining('kèm nguồn'), findsNothing);
    await tester.enterText(find.byType(TextField), 'Lãi kép là gì?');
    await tester.tap(find.byTooltip('Gửi câu hỏi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text(answer), findsOneWidget);
    expect(find.text('Lãi kép là gì?'), findsOneWidget);
    expect(find.textContaining('NGUỒN'), findsNothing);
    expect(find.textContaining('.md'), findsNothing);
    expect(find.textContaining('Tài liệu nội bộ'), findsNothing);
    expect(find.byIcon(Icons.menu_book_outlined), findsNothing);
    expect(find.byType(Divider), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
