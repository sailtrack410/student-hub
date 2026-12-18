import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartcampus_app/models/grade_models.dart';
import 'package:smartcampus_app/pages/schedule/grade_query_page.dart';

void main() {
  testWidgets('empty grades show empty state without sample courses', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GradeQueryPage(loadReport: () async => const GradeReport()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('暂无成绩'), findsOneWidget);
    expect(find.text('高等数学 (下)'), findsNothing);
    expect(find.text('入学以来GPA'), findsNothing);
  });
  testWidgets('failure retries and never shows fake GPA', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: GradeQueryPage(
          loadReport: () async {
            calls++;
            if (calls == 1) throw Exception('教务认证已失效');
            return const GradeReport();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('教务认证'), findsOneWidget);
    expect(find.text('3.99'), findsNothing);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('暂无成绩'), findsOneWidget);
  });
  testWidgets(
    'term switch keeps overall GPA clearly labelled and courses scoped',
    (tester) async {
      final report = GradeReport.fromJson({
        'summary': {'averageGradePoint': '3.77', 'earnedCredits': '99'},
        'terms': [
          {
            'termName': '2026-2027第一学期',
            'credits': '3',
            'courses': [
              {
                'courseName': '本学期课程',
                'credit': '3',
                'gradePoint': '0',
                'score': '不及格',
                'passed': false,
              },
            ],
          },
          {
            'termName': '2025-2026第二学期',
            'credits': '8',
            'courses': [
              {
                'courseName': '上学期课程',
                'credit': '8',
                'gradePoint': '4.2',
                'score': '优秀',
                'passed': true,
              },
            ],
          },
        ],
      });
      await tester.pumpWidget(
        MaterialApp(home: GradeQueryPage(loadReport: () async => report)),
      );
      await tester.pumpAndSettle();
      expect(find.text('本学期课程'), findsOneWidget);
      expect(find.text('上学期课程'), findsNothing);
      expect(find.text('未通过'), findsOneWidget);
      expect(find.text('入学以来GPA'), findsOneWidget);
      expect(find.text('3.77'), findsOneWidget);
      expect(find.text('3.0'), findsOneWidget);
      expect(find.text('99.0'), findsNothing);
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2025-2026第二学期').last);
      await tester.pumpAndSettle();
      expect(find.text('上学期课程'), findsOneWidget);
      expect(find.text('本学期课程'), findsNothing);
      expect(find.text('8.0'), findsOneWidget);
      expect(find.text('通过'), findsOneWidget);
      expect(find.text('3.77'), findsOneWidget);
    },
  );
  testWidgets('missing grade point stays absent rather than zero', (
    tester,
  ) async {
    final report = GradeReport.fromJson({
      'terms': [
        {
          'termName': '本学期',
          'credits': 1,
          'courses': [
            {'courseName': '等级制课程', 'credit': 1, 'score': '合格', 'passed': true},
          ],
        },
      ],
    });
    expect(report.summary, isNull);
    expect(report.terms.single.courses.single.gradePoint, isNull);
    await tester.pumpWidget(
      MaterialApp(home: GradeQueryPage(loadReport: () async => report)),
    );
    await tester.pumpAndSettle();
    expect(find.text('绩点 —'), findsOneWidget);
    expect(find.text('0.00'), findsNothing);
    expect(find.text('合格'), findsOneWidget);
  });
}
