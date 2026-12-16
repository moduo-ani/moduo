import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/themes/nipaplay/pages/settings/backup_restore_page.dart';

/// 完整备份的测试钩子（选保存位置、选文件绕过系统对话框）只在测试配置下认。
void main() {
  test('测试配置下认环境变量', () {
    final env = {'MODUO_PROFILE': 'recA', 'MODUO_TEST_BACKUP_DIR': r'D:\tmp\out'};
    expect(moTestBackupPath('MODUO_TEST_BACKUP_DIR', env), r'D:\tmp\out');
    expect(moTestBackupPath('MODUO_TEST_BACKUP_FILE', env), isNull);
  });

  test('正式配置（没设 MODUO_PROFILE）下不认，照常弹系统对话框', () {
    expect(moTestBackupPath('MODUO_TEST_BACKUP_DIR', {'MODUO_TEST_BACKUP_DIR': r'D:\tmp\out'}), isNull);
    expect(moTestBackupPath('MODUO_TEST_BACKUP_FILE', {'MODUO_PROFILE': '', 'MODUO_TEST_BACKUP_FILE': 'a.npb'}), isNull);
  });
}
