import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/api_client.dart';
import '../../api/pdm_api.dart';
import '../../models/pdm_models.dart';
import '../../theme/app_theme.dart';
import 'pdm_growth_page.dart';

/// 我的 → PDM 连接管理
/// 支持粘贴链接导入、查看外部连接账号、同/跨账号替换确认、手动同步校验与解除本地连接。
class PdmConnectionPage extends StatefulWidget {
  final PdmConnection? initialConnection;

  const PdmConnectionPage({super.key, this.initialConnection});

  @override
  State<PdmConnectionPage> createState() => _PdmConnectionPageState();
}

class _PdmConnectionPageState extends State<PdmConnectionPage> {
  final TextEditingController _urlController = TextEditingController();
  PdmConnection? _connection;
  bool _loading = true;
  bool _submitting = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    if (widget.initialConnection != null) {
      _connection = widget.initialConnection;
      _loading = false;
    } else {
      _loadConnection();
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _loadConnection() async {
    setState(() {
      _loading = true;
      _errorText = null;
    });
    try {
      final conn = await PdmApi.connection();
      if (!mounted) return;
      setState(() {
        _connection = conn;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorText = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorText = '获取连接状态失败，请稍后重试';
      });
    }
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      _showToast('剪贴板为空');
      return;
    }
    setState(() {
      _urlController.text = text;
    });
  }

  Future<void> _handleImport({bool replace = false}) async {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      _showToast('请先粘贴完整的 PDM 学生端链接');
      return;
    }
    setState(() {
      _submitting = true;
      _errorText = null;
    });
    try {
      final conn = await PdmApi.importLink(url: url, replace: replace);
      if (!mounted) return;
      setState(() {
        _connection = conn;
        _submitting = false;
        _urlController.clear();
      });
      _showToast('PDM 链接导入成功');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (e.code == 'PDM_409_02' && !replace) {
        final confirmed = await _confirmReplaceDialog();
        if (confirmed == true && mounted) {
          await _handleImport(replace: true);
        }
        return;
      }
      _showToast(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showToast('导入失败，请核对链接是否完整有效');
    }
  }

  Future<bool?> _confirmReplaceDialog() {
    final oldAccount = _connection?.account;
    final oldLabel = oldAccount == null
        ? '当前已连接的 PDM 账号'
        : '${oldAccount.name ?? ''} (${oldAccount.studentNo})'.trim();
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          '确认替换连接的 PDM 账号？',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: Text(
          '新链接对应的 PDM 账号与 $oldLabel 不同。\n\n'
          '继续替换将清理旧账号的本地通知已读标记和历史记录引用，但不会修改您当前的“码上办”平台身份。',
          style: const TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('保留原连接'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.brand,
              foregroundColor: Colors.white,
            ),
            child: const Text('确认替换'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSync() async {
    setState(() => _submitting = true);
    try {
      final res = await PdmApi.sync();
      if (!mounted) return;
      setState(() {
        _connection = res.content.connection;
        _submitting = false;
      });
      _showToast('已同步最新 PDM 概览数据');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showToast(e.message);
      await _loadConnection();
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showToast('同步失败，请稍后重试');
    }
  }

  Future<void> _handleDisconnect() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          '解除 PDM 本地连接',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: const Text(
          '解除后将删除本平台加密托管的 PDM 凭证、本地通知已读状态及记录引用，不会退出学校侧会话。确定解除吗？',
          style: TextStyle(fontSize: 13, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.danger,
              foregroundColor: Colors.white,
            ),
            child: const Text('解除连接'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _submitting = true);
    try {
      await PdmApi.disconnect();
      if (!mounted) return;
      await _loadConnection();
      setState(() => _submitting = false);
      _showToast('已解除 PDM 本地连接');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showToast(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showToast('解除连接失败，请重试');
    }
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final conn = _connection ?? const PdmConnection();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: AppColors.textPrimary,
          ),
          onPressed: () => Navigator.of(context).pop(_connection),
        ),
        title: const Text(
          'PDM 成长连接',
          style: TextStyle(
            fontSize: AppTypography.navTitleSize,
            fontWeight: AppTypography.navTitleWeight,
            color: AppColors.textPrimary,
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
          : RefreshIndicator(
              onRefresh: _loadConnection,
              color: AppColors.brand,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  _buildStatusCard(conn),
                  const SizedBox(height: 14),
                  _buildImportCard(conn),
                  const SizedBox(height: 14),
                  _buildBoundaryNoticeCard(),
                ],
              ),
            ),
    );
  }

  Widget _buildStatusCard(PdmConnection conn) {
    final (Color badgeColor, Color badgeBg, IconData icon) = switch (
      conn.status
    ) {
      'CONNECTED' => (
        const Color(0xFF059669),
        const Color(0xFFECFDF5),
        Icons.check_circle_rounded,
      ),
      'REAUTH_REQUIRED' => (
        const Color(0xFFD97706),
        const Color(0xFFFFFBEB),
        Icons.warning_amber_rounded,
      ),
      'UNAVAILABLE' => (
        const Color(0xFFDC2626),
        const Color(0xFFFEF2F2),
        Icons.cloud_off_rounded,
      ),
      _ => (
        AppColors.textSecondary,
        const Color(0xFFF1F5F9),
        Icons.link_off_rounded,
      ),
    };

    final account = conn.account;
    return Container(
      key: const ValueKey('pdm-connection-status-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.feedDivider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: badgeColor),
                    const SizedBox(width: 5),
                    Text(
                      conn.statusLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: badgeColor,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: const Text(
                  '外部只读连接 · 不变更平台身份',
                  style: TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 10),
            Text(
              _errorText!,
              style: const TextStyle(fontSize: 12, color: AppColors.danger),
            ),
          ],
          const SizedBox(height: 14),
          if (account != null) ...[
            Text(
              account.name?.isNotEmpty == true ? account.name! : '已连接 PDM 账号',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            _buildInfoRow('连接学号', account.studentNo),
            if (account.className?.isNotEmpty == true)
              _buildInfoRow('班级', account.className!),
            if (account.academicYearName?.isNotEmpty == true ||
                account.academicYear?.isNotEmpty == true)
              _buildInfoRow(
                '当前学年学期',
                account.termDisplayText,
              ),
            _buildInfoRow(
              '最近同步',
              formatPdmTimestamp(conn.lastSyncedAt ?? conn.lastValidatedAt),
            ),
            if (conn.isReauthRequired) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'PDM 会话凭证已过期，请从钉钉重新复制链接并在下方粘贴导入。原连接的已读状态将在同账号重新导入后保留。',
                  style: TextStyle(
                    fontSize: 12,
                    color: Color(0xFFB45309),
                    height: 1.4,
                  ),
                ),
              ),
            ],
            if (conn.isUnavailable) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  '学校 PDM 服务暂时不可用或超时，您的加密凭证已保留，可稍后点击“立即同步”恢复。',
                  style: TextStyle(
                    fontSize: 12,
                    color: Color(0xFFB91C1C),
                    height: 1.4,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                if (conn.isConnected || conn.isUnavailable)
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('pdm-sync-button'),
                      onPressed: _submitting ? null : _handleSync,
                      icon: const Icon(Icons.sync_rounded, size: 17),
                      label: const Text('立即同步'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.brand,
                        side: const BorderSide(color: AppColors.brand),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                if (conn.isConnected) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      key: const ValueKey('pdm-open-growth-button'),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const PdmGrowthPage(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.insights_rounded, size: 17),
                      label: const Text('查看成长档案'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.brand,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                key: const ValueKey('pdm-disconnect-button'),
                onPressed: _submitting ? null : _handleDisconnect,
                icon: const Icon(
                  Icons.link_off_rounded,
                  size: 16,
                  color: AppColors.danger,
                ),
                label: const Text(
                  '解除本地连接',
                  style: TextStyle(fontSize: 12, color: AppColors.danger),
                ),
              ),
            ),
          ] else ...[
            const Text(
              '尚未连接 PDM 个人发展管理系统',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              '连接后可在首页、我的待办、消息通知与成长页查看目标总结、导师评价、五维能力与学分进度。',
              style: TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImportCard(PdmConnection conn) {
    final isUpdate = conn.account != null;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.feedDivider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                isUpdate ? '更新 / 替换 PDM 链接' : '导入 PDM 学生链接',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _submitting ? null : _pasteFromClipboard,
                icon: const Icon(Icons.content_paste_rounded, size: 15),
                label: const Text('粘贴', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextField(
            key: const ValueKey('pdm-import-url-input'),
            controller: _urlController,
            minLines: 2,
            maxLines: 4,
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              hintText:
                  'https://pdm.mycc.edu.cn/pdm/pdmui/student/mb/index.html?Authorization=...',
              hintStyle: const TextStyle(
                fontSize: 12,
                color: AppColors.textTertiary,
              ),
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              contentPadding: const EdgeInsets.all(12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              key: const ValueKey('pdm-import-submit-button'),
              onPressed: _submitting ? null : () => _handleImport(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.brand,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      isUpdate ? '验证并更新连接' : '验证并导入连接',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBoundaryNoticeCard() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.shield_outlined,
                size: 16,
                color: AppColors.textSecondary,
              ),
              SizedBox(width: 6),
              Text(
                '如何获取链接与安全说明',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          Text(
            '1. 在钉钉工作台打开学校「PDM 个人发展管理系统」，点击右上角菜单选择「复制链接」。\n'
            '2. 本系统仅支持只读查询成长数据，凭证使用 AES-GCM 加密托管，不会回显于页面或日志。\n'
            '3. 导入的 PDM 账号仅作外部数据展示，不核对本人归属，也不会覆盖您的“码上办”平台实名身份。',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }
}
