import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/community_models.dart';

/// 官方导入文章与普通社区文章共用：保留块顺序、表格和附件原始地址。
class CommunityArticleBlocks extends StatelessWidget {
  final List<CommunityContentBlock> blocks;
  final Future<void> Function(Uri)? onOpenLink;

  const CommunityArticleBlocks({
    super.key,
    required this.blocks,
    this.onOpenLink,
  });

  Future<void> _open(BuildContext context, String? value) async {
    final uri = Uri.tryParse(value ?? '');
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty) {
      return;
    }
    try {
      if (onOpenLink != null) {
        await onOpenLink!(uri);
      } else if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('无法打开链接');
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法打开链接')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const textStyle = TextStyle(
      fontSize: 14,
      height: 1.75,
      color: Color(0xFF475569),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: blocks.map((block) {
        Widget child;
        switch (block.type) {
          case 'TEXT':
            child = Text(block.text ?? '', style: textStyle);
          case 'MARKDOWN':
            child = MarkdownBody(
              data: block.text ?? '',
              selectable: true,
              onTapLink: (_, href, _) => _open(context, href),
              styleSheet: MarkdownStyleSheet(
                p: textStyle,
                a: textStyle.copyWith(color: const Color(0xFF2563EB)),
                tableBody: textStyle,
                tableHead: textStyle.copyWith(fontWeight: FontWeight.w600),
                tableCellsPadding: const EdgeInsets.all(8),
                tableColumnWidth: const IntrinsicColumnWidth(),
                tableBorder: TableBorder.all(color: const Color(0xFFE2E8F0)),
                blockSpacing: 12,
              ),
            );
          case 'ATTACHMENT':
            child = OutlinedButton.icon(
              onPressed: () => _open(context, block.url),
              icon: const Icon(Icons.attach_file, size: 20),
              label: Text(block.text ?? '附件', softWrap: true),
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
              ),
            );
          case 'IMAGE':
            child = ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                block.url ?? '',
                width: double.infinity,
                fit: BoxFit.fitWidth,
                errorBuilder: (_, _, _) => Container(
                  height: 180,
                  color: const Color(0xFFF1F5F9),
                  alignment: Alignment.center,
                  child: const Icon(
                    Icons.broken_image_outlined,
                    color: Color(0xFF94A3B8),
                  ),
                ),
              ),
            );
          default:
            child = Text(block.text ?? '', style: textStyle);
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: child,
        );
      }).toList(),
    );
  }
}
