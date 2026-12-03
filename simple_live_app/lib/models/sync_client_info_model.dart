import 'dart:convert';

import 'sync_account_type.dart';

T? asT<T>(dynamic value) {
  if (value is T) {
    return value;
  }
  return null;
}

class SyncClientInfoModel {
  SyncClientInfoModel({
    required this.name,
    required this.version,
    required this.address,
    required this.port,
    required this.type,
    this.supportedAccountTypes,
  });

  factory SyncClientInfoModel.fromJson(Map<String, dynamic> json) =>
      SyncClientInfoModel(
        type: asT<String>(json['type'])!,
        name: asT<String>(json['name'])!,
        version: asT<String>(json['version'])!,
        address: asT<String>(json['address'])!,
        port: asT<int>(json['port'])!,
        supportedAccountTypes: json.containsKey('supportedAccountTypes')
            ? _readAccountTypes(json['supportedAccountTypes'])
            : null,
      );
  String type;
  String name;
  String version;
  String address;
  int port;
  final Set<String>? supportedAccountTypes;

  Set<String> get accountSiteIdsForProfile =>
      supportedAccountTypes ?? SyncAccountType.legacy;

  static Set<String> _readAccountTypes(Object? value) => Set.unmodifiable(
        value is List
            ? value.map(SyncAccountType.parse).whereType<String>()
            : const <String>[],
      );

  @override
  String toString() {
    return jsonEncode(this);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'name': name,
        'version': version,
        'address': address,
        'port': port,
        'type': type,
        if (supportedAccountTypes != null)
          'supportedAccountTypes': supportedAccountTypes!.toList(),
      };
}
