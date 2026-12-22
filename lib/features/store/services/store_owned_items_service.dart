import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

class StoreOwnedItem {
  const StoreOwnedItem({
    required this.productId,
    required this.nameAr,
    required this.assetKey,
    required this.category,
    required this.source,
    required this.acquiredAtMs,
    required this.expiresAtMs,
    required this.active,
    required this.expired,
    required this.lifecycleState,
    this.equipped = false,
  });

  final String productId;
  final String nameAr;
  final String assetKey;
  final String category;
  final String source;
  final int acquiredAtMs;
  final int? expiresAtMs;
  final bool active;
  final bool expired;
  final String lifecycleState;
  final bool equipped;

  StoreOwnedItem copyWith({bool? equipped}) {
    return StoreOwnedItem(
      productId: productId,
      nameAr: nameAr,
      assetKey: assetKey,
      category: category,
      source: source,
      acquiredAtMs: acquiredAtMs,
      expiresAtMs: expiresAtMs,
      active: active,
      expired: expired,
      lifecycleState: lifecycleState,
      equipped: equipped ?? this.equipped,
    );
  }

  factory StoreOwnedItem.fromJson(Map<String, dynamic> value) {
    final id = value['productId']?.toString() ?? '';
    if (!RegExp(r'^[1-9][0-9]{5,8}$').hasMatch(id) ||
        value['assetKey'] != 'store.item.$id.icon' ||
        value['active'] is! bool ||
        value['expired'] is! bool ||
        value['acquiredAtMs'] is! int ||
        (value['acquiredAtMs'] as int) < 0 ||
        (value['expiresAtMs'] != null &&
            (value['expiresAtMs'] is! int ||
                (value['expiresAtMs'] as int) < 0)) ||
        !const {'purchase', 'admin_grant', 'reward'}.contains(value['source']) ||
        (value['equipped'] != null && value['equipped'] is! bool) ||
        (value['equipped'] == true && value['active'] != true)) {
      throw const FormatException('invalid_store_entitlement');
    }
    final rawState = value['lifecycleState'];
    if (rawState != null &&
        !const {'active', 'expired', 'revoked'}.contains(rawState)) {
      throw const FormatException('invalid_store_entitlement_state');
    }
    final state = rawState is String
        ? rawState
        : value['active'] == true
            ? 'active'
            : value['expired'] == true
                ? 'expired'
                : 'unavailable';
    return StoreOwnedItem(
      productId: id,
      nameAr: (value['nameAr'] ?? '').toString(),
      assetKey: value['assetKey'] as String,
      category: (value['category'] ?? '').toString(),
      source: value['source'] as String,
      acquiredAtMs: value['acquiredAtMs'] as int,
      expiresAtMs: value['expiresAtMs'] as int?,
      active: value['active'] as bool,
      expired: value['expired'] as bool,
      lifecycleState: state,
      equipped: value['equipped'] == true,
    );
  }
}

class StoreOwnedItemsResult {
  const StoreOwnedItemsResult(this.items, this.moreMayExist);
  final List<StoreOwnedItem> items;
  final bool moreMayExist;
}

class StoreOwnedItemsService {
  StoreOwnedItemsService({
    http.Client? client,
    String? baseUrl,
    Future<String?> Function()? tokenProvider,
  })  : _hasCustomDeps =
            client != null || baseUrl != null || tokenProvider != null,
        _client = client ?? http.Client(),
        _base = baseUrl ??
            const String.fromEnvironment(
              'SHADOW_CLOUDFLARE_API_BASE_URL',
              defaultValue: 'https://' 'shadow-live.ashraf-business-440.workers.dev/api',
            ),
        _tokenProvider = tokenProvider ?? _authToken;

  static String? _cachedUid;
  static StoreOwnedItemsResult? _cachedResult;

  static StoreOwnedItemsResult? cachedForCurrentUser() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || uid != _cachedUid) return null;
    return _cachedResult;
  }

  static Future<String?> _authToken() async {
    final user = FirebaseAuth.instance.currentUser;
    return user == null ? null : await user.getIdToken();
  }

  final bool _hasCustomDeps;
  final http.Client _client;
  final String _base;
  final Future<String?> Function() _tokenProvider;

  Future<StoreOwnedItemsResult> load({bool forceRefresh = false}) async {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    if (!_hasCustomDeps &&
        !forceRefresh &&
        currentUid != null &&
        currentUid == _cachedUid &&
        _cachedResult != null) {
      unawaited(_fetchAndCache(currentUid));
      return _cachedResult!;
    }
    return _fetchAndCache(currentUid);
  }

  Future<StoreOwnedItemsResult> _fetchAndCache(String? uid) async {
    final token = await _tokenProvider();
    if (token == null || token.isEmpty) {
      throw StateError('store_login_required');
    }
    final endpoint = Uri.parse(
      '${_base.replaceFirst(RegExp(r"/+$"), "")}/my-store-items',
    );
    final response = await _client.get(
      endpoint,
      headers: {'authorization': 'Bearer $token'},
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw StateError('store_items_unavailable');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map ||
        decoded['ok'] != true ||
        decoded['purchasingEnabled'] != false ||
        decoded['items'] is! List ||
        decoded['moreMayExist'] is! bool) {
      throw const FormatException('invalid_store_items_response');
    }
    final list = decoded['items'] as List;
    if (list.length > 100) {
      throw const FormatException('store_items_limit_exceeded');
    }
    final items = list.map((entry) {
      if (entry is! Map) {
        throw const FormatException('invalid_store_entitlement');
      }
      return StoreOwnedItem.fromJson(Map<String, dynamic>.from(entry));
    }).toList(growable: false);
    final result = StoreOwnedItemsResult(items, decoded['moreMayExist'] as bool);
    if (!_hasCustomDeps && uid != null) {
      _cachedUid = uid;
      _cachedResult = result;
    }
    return result;
  }

  Future<void> setEquipped(StoreOwnedItem item, {required bool equipped}) async {
    if (equipped && !item.active) throw StateError('store_item_unavailable');
    final token = await _tokenProvider();
    if (token == null || token.isEmpty) {
      throw StateError('store_login_required');
    }
    final endpoint = Uri.parse(
      '${_base.replaceFirst(RegExp(r"/+$"), "")}/store-equip',
    );
    final response = await _client.post(
      endpoint,
      headers: {
        'authorization': 'Bearer $token',
        'content-type': 'application/json',
      },
      body: jsonEncode(equipped
          ? {'action': 'equip', 'productId': item.productId}
          : {'action': 'unequip', 'category': item.category}),
    ).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) {
      throw StateError('store_equipment_unavailable');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map ||
        decoded['ok'] != true ||
        decoded['category'] != item.category ||
        decoded['productId'] != (equipped ? item.productId : null) ||
        decoded['changed'] is! bool) {
      throw const FormatException('invalid_store_equipment_response');
    }

    if (!_hasCustomDeps && _cachedResult != null) {
      final updated = _cachedResult!.items.map((entry) {
        if (entry.category != item.category) return entry;
        if (equipped && entry.productId == item.productId) {
          return entry.copyWith(equipped: true);
        }
        return entry.copyWith(equipped: false);
      }).toList(growable: false);
      _cachedResult = StoreOwnedItemsResult(updated, _cachedResult!.moreMayExist);
    }
  }

  void close() => _client.close();
}
