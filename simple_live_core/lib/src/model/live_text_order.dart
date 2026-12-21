import 'package:lpinyin/lpinyin.dart';

/// 每次排序共用一份缓存，避免在比较器中反复转写同一名称。
class LiveTextOrder {
  final _keys = <String, String>{};

  String _key(String value) => _keys.putIfAbsent(value, () {
        final text = value.trim().toLowerCase();
        if (text.isEmpty) return '';
        return PinyinHelper.getPinyinE(
          text,
          separator: '',
          defPinyin: '',
          format: PinyinFormat.WITHOUT_TONE,
        ).replaceAll(RegExp(r'\s+'), '');
      });

  int compare(String left, String right) {
    final order = _key(left).compareTo(_key(right));
    return order != 0 ? order : left.compareTo(right);
  }
}
