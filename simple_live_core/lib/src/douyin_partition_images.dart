/// 判断字符串是否为可加载的 http(s) 图片地址。
///
/// 分区数据里常有无意义字符串（如分区 id 的 "101"），
/// 不能当作图片 URL 使用，需先经过该校验。
bool isHttpImageUrl(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) {
    return false;
  }
  final uri = Uri.tryParse(trimmed);
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}
