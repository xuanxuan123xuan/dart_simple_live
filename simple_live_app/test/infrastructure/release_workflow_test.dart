import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

void main() {
  for (final file in ['release_all_platforms.yml', 'release_tv.yml']) {
    test('$file parses and shell scripts have valid syntax', () async {
      final workflow =
          loadYaml(File('../.github/workflows/$file').readAsStringSync())
              as YamlMap;
      final jobs = workflow['jobs'] as YamlMap;
      for (final job in jobs.values.cast<YamlMap>()) {
        if (job['uses'] != null) continue;
        for (final step in (job['steps'] as YamlList).cast<YamlMap>()) {
          final script = step['run'];
          if (script is! String) continue;
          if (step['shell'] == 'pwsh' ||
              (step['shell'] == null &&
                  job['runs-on'].toString().contains('windows'))) continue;
          final bash = _bashPath();
          if (bash == null) {
            // 本机没有可用的 bash 时跳过这一步的 shell 语法校验，
            // 不让环境问题让整个测试失败；其余 YAML / release notes
            // 断言照跑。
            continue;
          }
          final process = await Process.start(bash, ['-n']);
          process.stdin.write(
              script.replaceAll(RegExp(r'\$\{\{.*?\}\}'), 'placeholder'));
          await process.stdin.close();
          expect(await process.exitCode, 0, reason: '$file: ${step['name']}');
        }
      }
      final steps =
          (jobs['release']['steps'] as YamlList).cast<YamlMap>().toList();
      final notes = steps.firstWhere(
          (s) => s['run']?.toString().contains('release_notes.py') ?? false);
      final notesScript = notes['run'].toString();
      final audience = file == 'release_tv.yml' ? 'TV' : 'App';
      expect(notesScript, contains('release_notes.py" $audience'));
      expect(notesScript, contains('--repo "\$GITHUB_WORKSPACE"'));
      expect(notesScript, contains('--tag "\$TAG"'));
      expect(notesScript, contains('--branch "\$GITHUB_REF_NAME"'));
      expect(notesScript, contains('--prerelease "\$PRERELEASE"'));
      expect(notesScript, isNot(contains('git log')));
      expect(notesScript, isNot(contains('sed -E')));
      if (file == 'release_tv.yml') {
        expect(notesScript, contains('tv_version_desc.txt'));
        final publish = steps
            .indexWhere((s) => s['uses'] == 'softprops/action-gh-release@v2');
        final sync =
            steps.indexWhere((s) => s['name'] == '同步 TV 版本元数据到 master');
        expect(sync, greaterThan(publish));
        expect(steps[sync]['if'], steps[publish]['if']);
        expect(steps[sync]['if'], isNot(contains('always()')));
        expect(jobs['release']['permissions']['contents'], 'write');
      }
    });
  }
}

/// Windows 上 `bash` 一般不在 PATH 里，得给绝对路径。查找顺序：先认显式指定的
/// `GIT_BASH`，再按系统盘 / `ProgramFiles` 推出 Git for Windows 的标准安装位置，
/// 最后试 PATH 上能不能直接找到 bash。
/// 一个都没找到时返回 null，让调用方跳过语法校验（环境问题不该算断言失败）。
String? _bashPath() {
  if (!Platform.isWindows) return 'bash';
  final candidates = <String>[];
  final gitBash = Platform.environment['GIT_BASH'];
  if (gitBash != null && gitBash.isNotEmpty) candidates.add(gitBash);
  final env = Platform.environment;
  final drive = env['SystemDrive'] ?? 'C:';
  for (final pf in <String?>[
    env['ProgramFiles'],
    env['ProgramFiles(x86)'],
    '$drive\\Program Files',
    '$drive\\Program Files (x86)',
  ]) {
    if (pf == null || pf.isEmpty) continue;
    candidates.add('$pf\\Git\\bin\\bash.exe');
  }
  for (final path in candidates) {
    if (File(path).existsSync()) return path;
  }
  // 以上都不是，再看 PATH。
  try {
    final where = Process.runSync('where', ['bash']);
    if (where.exitCode == 0) {
      final first = (where.stdout as String).trim().split('\n').first;
      if (first.isNotEmpty && File(first).existsSync()) return first;
    }
  } on ProcessException {
    // 连 `where` 都调不起来，当作不可用。
  }
  return null;
}
