import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartcampus_app/models/community_models.dart';
import 'package:smartcampus_app/widgets/community_article_blocks.dart';

void main() {
  testWidgets('窄屏收费表格横向滚动，保留完整列和数字', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: CommunityArticleBlocks(
              blocks: [
                CommunityContentBlock(
                  type: 'MARKDOWN',
                  text: '| 收费项目 | 学院 | 专业名称 | 统招收费标准 | 单招收费标准 |\n| --- | --- | --- | --- | --- |\n| 学费 | 商学院 | 财务管理 | 16960元/生/年 | 16000元/生/年 |',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final horizontal = find.byWidgetPredicate(
      (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
    );
    expect(horizontal, findsOneWidget);
    await tester.drag(horizontal, const Offset(-250, 0));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('官方正文保留表格、长文和附件并打开原始下载地址', (tester) async {
    Uri? opened;
    const url =
        'https://jwc.mycc.edu.cn/system/_content/download.jsp?wbfileid=123';
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CommunityArticleBlocks(
              blocks: const [
                CommunityContentBlock(
                  type: 'MARKDOWN',
                  text: '## 选课安排\n\n| 项目 | 时间 |\n| --- | --- |\n| 选课 | 周五 |',
                ),
                CommunityContentBlock(type: 'TEXT', text: '最后段落'),
                CommunityContentBlock(
                  type: 'ATTACHMENT',
                  text: '选课申请.docx',
                  url: url,
                ),
              ],
              onOpenLink: (uri) async {
                opened = uri;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);
    expect(find.text('最后段落'), findsOneWidget);
    await tester.tap(find.text('选课申请.docx'));
    await tester.pump();
    expect(opened.toString(), url);
    expect(tester.takeException(), isNull);
  });
}
